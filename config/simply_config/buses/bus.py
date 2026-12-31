# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: This is the base class that models the "Component" class
# in the "Composite design pattern" used to model the recursive structure of
# a bus hierarchy.
# This class models a bus hierarchy node and implements its recursive operations.

from math import ceil, log2
from typing import Optional, cast
from factories import peripherals_factory
from general.addr_range import Addr_Ranges
from general.node import Node
from general.error import Unsupported_Value_Error, Conflict_Error, Out_Of_Range_Error
from peripherals.Peripheral import Peripheral
from factories.peripherals_factory import Peripherals_Factory
from general.env import Env
from general.logger import Logger

class Bus(Node):
	#General class parameters common to all the "Bus" istances

	# Bus types extend these legal-node sets.
	LEGAL_PERIPHERALS = ()
	LEGAL_PROTOCOLS = ()
	LEGAL_BUSES = ()
	DDR4_LEGAL_CHANNELS = ()

	# Bus Constructor
	def __init__(self, base_name: str, data_dict: dict, assigned_addr_ranges: Addr_Ranges, axi_addr_width: int,
					axi_data_width: int, clock_domain: str, clock_frequency: int,
					father: Optional["Bus"] = None):
		#Create Node object
		super().__init__(base_name, assigned_addr_ranges, clock_domain, clock_frequency)
		self.peripherals_factory = Peripherals_Factory.get_instance()
		from factories.buses_factory import Buses_Factory

		self.env = Env.get_instance()
		self.buses_factory = Buses_Factory.get_instance()
		self.logger = Logger.get_instance()
		self.father = father

        #General configuration parameters
		self.ID_WIDTH			 : int = data_dict["ID_WIDTH"]
		self.NUM_MI				 : int = len(data_dict["RANGE_NAMES"])
		self.NUM_SI				 : int = len(data_dict["MASTER_NAMES"])
		self.MASTER_NAMES        : list[str] = data_dict["MASTER_NAMES"].copy()
		self.PROTOCOL			 : str = data_dict["PROTOCOL"]
        #Axi widths
		self.ADDR_WIDTH: int = axi_addr_width
		self.DATA_WIDTH: int = axi_data_width
		#The number of ranges associated to each children node
		self.ADDR_RANGES: int = data_dict["ADDR_RANGES"]
        #Children Parameters internally used only to generate the children objects
		#should never use them directly, after creating the new nodes, just refer to them to get
		#ranges and clocks values
		self._RANGE_NAMES: list[str] = data_dict["RANGE_NAMES"].copy()
		self._RANGE_BASE_ADDR: list[int] = data_dict["RANGE_BASE_ADDR"].copy()
		self._RANGE_ADDR_WIDTH: list[int] = data_dict["RANGE_ADDR_WIDTH"].copy()
		#As default each bus just propagates its clock domain to its children
		#MBUS is special since redefines this according to the values specified in its .csv
		self._RANGE_CLOCK_DOMAINS: list[str] = [self.CLOCK_DOMAIN] * len(self._RANGE_NAMES)

		#List of children peripherals generated in "generate_children"
		self._children_peripherals : list[Peripheral] = []
		self.sub_buses: list[Bus] = []
		self.loopback_ranges: Addr_Ranges
		self.LOOPBACK: bool = data_dict.get("LOOPBACK", False)
		if self.DDR4_LEGAL_CHANNELS:
			self.peripherals_factory.set_ddr4_legal_channels(self.FULL_NAME, self.DDR4_LEGAL_CHANNELS)
		self.IS_CLOCK_GENERATOR: bool = (
			"LOOPBACK" in data_dict and (father is None or father.FULL_NAME not in clock_domain)
		)

		if self.LOOPBACK:
			base_addr = self.assigned_addr_ranges.get_base_addr()
			if base_addr & (base_addr - 1):
				raise Conflict_Error("LOOPBACK", "BASE_ADDR",
					f"{self.FULL_NAME} BASE_ADDR must be a power of 2 or 0 when using LOOPBACK.")

		#TODO: check if this is redundant
		#check on addr_width
		if any(addr_width > self.ADDR_WIDTH for addr_width in self._RANGE_ADDR_WIDTH):
			raise ValueError(
				f"Invalid RANGE_ADDR_WIDTH: exceeds ADDR_WIDTH={self.ADDR_WIDTH} in {self.FULL_NAME}"
			)

		#check protocol
		if self.PROTOCOL not in self.LEGAL_PROTOCOLS:
			raise Unsupported_Value_Error("PROTOCOL", self.PROTOCOL, self.LEGAL_PROTOCOLS, f"for {self.FULL_NAME}")

		# Check ID_WIDTH
		THREAD_ID_WIDTH = 2 # CVA6 requires this for atomics
		min_ID_WIDTH = ceil(log2(self.NUM_SI +1)) + THREAD_ID_WIDTH
		max_ID_WIDTH = 32 # from AXI spec
		if min_ID_WIDTH > self.ID_WIDTH or self.ID_WIDTH > max_ID_WIDTH:
			raise Out_Of_Range_Error("ID_WIDTH", self.ID_WIDTH, min_ID_WIDTH, max_ID_WIDTH)

	# functions used from children classes to implement the "COMPOSITE INTERFACE" functions

	# PRIVATE, used in "generate_children" implementation
	def _generate_peripherals(self, addr_ranges: int, range_names: list[str], base_addr: list[int],
						   addr_width: list[int], clock_domain: list[str]) -> list[Peripheral]:
		peripherals = []
		for i in range(len(range_names)):
			start_pos = i * addr_ranges
			p = self.peripherals_factory.create_peripheral(range_names[i], \
						base_addr[start_pos:(start_pos+addr_ranges)], \
						addr_width[start_pos:(start_pos+addr_ranges)], \
						clock_domain[i],
						self.FULL_NAME)
			peripherals.append(p)

		return peripherals


	# PRIVATE, used in "sanitize_addr_ranges" implementation
	def _sanitize_addr_ranges(self, nodes: list[Node]) -> None:
		for node1 in nodes:
			#check that nodes address ranges dont overlap
			for node2 in nodes:
				if (node1 != node2 and node1.assigned_addr_ranges.overlaps(node2.assigned_addr_ranges)):
					raise Conflict_Error("ADDR_RANGE", "ADDR_RANGE",
									f"{node1.FULL_NAME} overlaps with {node2.FULL_NAME} in {self.FULL_NAME}")

			#check that all nodes address ranges are contained
			#(using "__contains__" defined in addr_range.py)
			for addr_range in node1.assigned_addr_ranges:
				if addr_range not in self.assigned_addr_ranges:
					raise Conflict_Error("ADDR_RANGE", "ADDR_RANGE",
										f"{node1.FULL_NAME} is not "
										f"fully contained in {self.FULL_NAME}"
										)


	# PRIVATE, used in "check_legals" implementation
	def _check_legal_peripherals(self) -> None:
		for p in self._children_peripherals:
			if p.BASE_NAME not in self.LEGAL_PERIPHERALS:
				raise Unsupported_Value_Error("FULL_NAME", p.FULL_NAME, self.LEGAL_PERIPHERALS, f"for {self.FULL_NAME}")

	# PRIVATE, used in "add_reachability" implementation
	# iterate over each "children_peripheral" addr range, and
	# if they are contained in at least 1 Bus addr range, then add
	# reachability values to them
	def _add_reachability(self, nodes: list[Node]) -> None:
		# get the reachability values associated to each bus address range
		reaching_buses = self.assigned_addr_ranges.get_reachable_from(explicit=False)
		# buses that can reach all the address ranges of this bus
		if(self.FULL_NAME not in reaching_buses):
			common = self.assigned_addr_ranges.get_common_reachable_from()
		else:
			common = reaching_buses[self.FULL_NAME]

		for node in nodes:
			range_granularity = False
			# this is the case in which all the ranges of the bus have the same reachables
			# add to the each peripheral address range, the bus name and
			# the buses that can already reach the bus address range
			# in which the peripheral address range is contained
			for addr_range in node.assigned_addr_ranges:
				addr_range.add_list_to_reachable(common)
				for self_range in self.assigned_addr_ranges:
					if addr_range in self_range:
						addr_range.add_to_reachable(self_range.RANGE_NAME)
						range_granularity = True
				if (not range_granularity):
					addr_range.add_to_reachable(self.FULL_NAME)



	# Used when printing the object
	def __str__(self) -> str:
		children_str = ", ".join(str(child) for child in self._children_peripherals)

		return (
			f"{self.__class__.__name__}("
			f"NAME={self.BASE_NAME}, "
			f"ID_WIDTH={self.ID_WIDTH}, "
			f"NUM_MI={self.NUM_MI}, "
			f"NUM_SI={self.NUM_SI}, "
			f"ADDR_RANGES={self.ADDR_RANGES}, "
			f"MASTER_NAMES={self.MASTER_NAMES}, "
			f"PROTOCOL={self.PROTOCOL}, "
			f"ADDR_WIDTH={self.ADDR_WIDTH}, "
			f"DATA_WIDTH={self.DATA_WIDTH}, "
			f"clock_domain={self.CLOCK_DOMAIN}, "
			f"clock_frequency={self.CLOCK_FREQUENCY}, "
			f"children={children_str}"
			f")"
		)

	# Returns all nodes attached to a bus
	def get_nodes(self) -> list[Node]:
		children_nodes = cast(list[Node], self.sub_buses.copy())
		children_nodes += cast(list[Node], self.get_peripherals(recursive=False))
		return children_nodes

	def generate_children(self) -> None:
		peripherals_names: list[str] = []
		peripherals_bases: list[int] = []
		peripherals_widths: list[int] = []
		peripherals_clock_domains: list[str] = []

		for i, node_name in enumerate(self._RANGE_NAMES):
			start_pos = i * self.ADDR_RANGES
			bases = self._RANGE_BASE_ADDR[start_pos:start_pos + self.ADDR_RANGES]
			widths = self._RANGE_ADDR_WIDTH[start_pos:start_pos + self.ADDR_RANGES]
			domain = self._RANGE_CLOCK_DOMAINS[i]
			if "BUS" in node_name:
				bus = self.buses_factory.create_bus(node_name, bases, widths, domain,
					axi_addr_width=self.ADDR_WIDTH, father=self)
				self.sub_buses.append(bus)
			else:
				peripherals_names.append(node_name)
				peripherals_bases += bases
				peripherals_widths += widths
				peripherals_clock_domains.append(domain)

		self._children_peripherals = self._generate_peripherals(self.ADDR_RANGES, peripherals_names,
			peripherals_bases, peripherals_widths, peripherals_clock_domains)
		for bus in self.sub_buses:
			bus.generate_children()

	def sanitize_addr_ranges(self) -> None:
		self._sanitize_addr_ranges(self.get_nodes())
		for bus in self.sub_buses:
			bus.sanitize_addr_ranges()

	def check_legals(self) -> None:
		self._check_legal_peripherals()
		for bus in self.sub_buses:
			if bus.BASE_NAME not in self.LEGAL_BUSES:
				raise Unsupported_Value_Error("FULL_NAME", bus.FULL_NAME, self.LEGAL_BUSES)
		for bus in self.sub_buses:
			bus.check_legals()

	def activate_loopback(self) -> None:
		if self.LOOPBACK:
			if not self.father:
				raise Unsupported_Value_Error("LOOPBACK", self.LOOPBACK,
					details=f"Can't enable loopback on {self.FULL_NAME} without a father")
			self.father.MASTER_NAMES.append(self.FULL_NAME)
			self.father.NUM_SI += 1
			self._activate_child_loopback()
		for bus in self.sub_buses:
			bus.activate_loopback()

	def add_reachability(self) -> None:
		nodes = self.get_nodes()
		self._add_reachability(nodes)
		if self.LOOPBACK:
			if not self.father:
				raise Unsupported_Value_Error("LOOPBACK", self.LOOPBACK,
					details=f"Can't enable loopback on {self.FULL_NAME} without a father")
			reaching_buses = self.assigned_addr_ranges.get_reachable_from(explicit=False)
			loopback_nodes = cast(list[Node], self.father.get_peripherals(recursive=True))
			loopback_nodes.append(self.father)
			loopback_nodes.extend(cast(list[Node], self.father.get_buses(recursive=True) or []))
			for node in loopback_nodes:
				for addr_range in node.assigned_addr_ranges:
					if addr_range in self.loopback_ranges:
						addr_range.add_to_reachable(self.FULL_NAME)
						addr_range.add_list_to_reachable(reaching_buses[self.FULL_NAME])
		for bus in self.sub_buses:
			bus.add_reachability()

	def check_clock_domains(self) -> None:
		if not self.sub_buses:
			return
		clock_domains = set(self.env.get_def_clock_domains())
		children_nodes = self.get_nodes()
		for node in children_nodes:
			if node.IS_CLOCK_GENERATOR:
				clock_domains.add(node.CLOCK_DOMAIN)
		for node in children_nodes:
			if node.CLOCK_DOMAIN not in clock_domains:
				raise Conflict_Error("NODE", "CLOCK_DOMAIN",
					f"Node {node.FULL_NAME} on {self.FULL_NAME} "
					f"is clocked with a non existing clock domain ({node.CLOCK_DOMAIN})")
		if self.CLOCK_DOMAIN not in clock_domains:
			raise Conflict_Error("BUS", "CLOCK_DOMAIN",
				f"Bus {self.FULL_NAME} is clocked with a non existing clock domain ({self.CLOCK_DOMAIN})")
		for bus in self.sub_buses:
			bus.check_clock_domains()

	# if the "recursive" parameter is True, the function returns all the buses that the "self" bus can reach
	# if the "recursive" parameter is False, the function returns only the buses directly attached to the "self" bus
	def get_buses(self, recursive: bool) -> list["Bus"] | None:
		children_buses = self.sub_buses.copy()
		if recursive:
			for bus in self.sub_buses:
				children_buses.extend(bus.get_buses(recursive) or [])
		return children_buses or None

	# if the "recursive" parameter is True, the function returns all the peripherals that the "self" bus can reach
	# if the "recursive" parameter is False, the function returns only the peripherals directly attached to the "self" bus
	def get_peripherals(self, recursive: bool) -> list["Peripheral"]:
		peripherals = self._children_peripherals.copy()
		if recursive:
			for bus in self.sub_buses:
				peripherals.extend(bus.get_peripherals(recursive))
		return peripherals

	def _activate_child_loopback(self) -> None:
		if not self.father:
			raise Unsupported_Value_Error("LOOPBACK", self.LOOPBACK,
				details=f"Can't enable loopback on {self.FULL_NAME} without a father")

		father_0_base_addr = self.father.get_base_addr()
		this_base_addr = self.get_base_addr()
		father_0_addr_width = this_base_addr.bit_length() - 1
		this_end_addr = self.get_end_addr()
		father_1_base_addr = this_end_addr
		father_1_addr_width = (father_1_base_addr & -father_1_base_addr).bit_length() - 1
		father_1_end_addr = self.father.get_end_addr()
		base_addresses: list[int] = []
		addresses_widths: list[int] = []
		self.NUM_MI += 1

		if father_0_base_addr != this_base_addr and father_1_end_addr != this_end_addr:
			self.ADDR_RANGES = 2
		if father_0_base_addr != this_base_addr:
			base_addresses.append(father_0_base_addr)
			addresses_widths.append(father_0_addr_width)
		if father_1_end_addr != this_end_addr:
			base_addresses.append(father_1_base_addr)
			addresses_widths.append(father_1_addr_width)

		self.loopback_ranges = Addr_Ranges(self.father.FULL_NAME, base_addresses, addresses_widths)
		for addr_range in self.loopback_ranges:
			self.logger.simplyv_info(
				f"Created LOOPBACK range [{hex(addr_range.RANGE_BASE_ADDR)} "
				f"- {hex(addr_range.RANGE_END_ADDR - 1)}] on {self.father.FULL_NAME} "
				f"from {self.FULL_NAME}")

	def get_ordered_children_ranges(self) -> list[Addr_Ranges]:
		ranges = [peripheral.assigned_addr_ranges for peripheral in self._children_peripherals]
		ranges.extend(bus.assigned_addr_ranges for bus in self.sub_buses)
		if self.LOOPBACK:
			ranges.append(self.loopback_ranges)
		return sorted(ranges)

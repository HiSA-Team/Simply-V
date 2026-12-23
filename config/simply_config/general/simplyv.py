# Author: Vincenzo Maisto <vincenzo.maisto2@unina.it>
# Author: Manuel Maddaluno <manuel.maddaluno@unina.it>
# Author: Stefano Mercogliano <stefano.mercogliano@unina.it>
# Author: Valerio Di Domenico <valerio.didomenico@unina.it>
# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: This class is the starting point for all the configuration targets
# the purpose of this class is:
# .1 Create the "MBUS" object (which is the root node of the buses and peripherals tree)
# .2 Launch all the configurations checks through the "init_configurations" method of MBUS
# .3 Launch all the file generations/modifications that will be needed from the "sw" and "hw"
#	 flows
#
# all the targets of the makefile in the "config root" are compatible with the simplyv methods
# through the "simply_config.py" file that launches the correct methods based on the makefile target that
# launched the whole configuration

import os
import re
from buses.nonleafbus import NonLeafBus
from .error import Conflict_Error, Unsupported_Value_Error
from templates.dump_template import Dump_Template
from templates.halheader_template import HALheader_Template
from templates.crossbar_template import Crossbar_Template
from templates.clocks_template import Clocks_Template
from templates.ld_template import Ld_Template
from peripherals.ddr4 import DDR4
from peripherals.bram import Bram
from templates.bus_interconnect_template import Bus_Interconnect_Template
from templates.bus_crossbar_template import Bus_Crossbar_Template
from templates.sim_template import Sim_Flist_Template, prefix_unit
from pathlib import Path
from factories.buses_factory import Buses_Factory
from peripherals.peripheral import Peripheral
from peripherals.uart import Uart
from .singleton import Singleton
from buses.mbus import MBus
from general.node import Node
from .logger import Logger
from .env import Env

class SimplyV(metaclass=Singleton):
	SUPPORTED_CORES = (
			"CORE_PICORV32",
			"CORE_CV32E40P",
			"CORE_IBEX",
			"CORE_MICROBLAZEV_RV32",
			"CORE_MICROBLAZEV_RV64",
			"CORE_DUAL_MICROBLAZEV_RV32",
			"CORE_CV64A6",
			"CORE_CV64A6_ARA"
		)

	def __init__(self, system_data: dict):
		self.buses_factory = Buses_Factory.get_instance()
		self.logger = Logger.get_instance()
		self.env = Env.get_instance()
		self.CORE_SELECTOR: str = system_data["CORE_SELECTOR"]
		self.MAIN_CLOCK_DOMAIN: str = system_data["MAIN_CLOCK_DOMAIN"]
		self.VIO_RESETN_DEFAULT: int = system_data["VIO_RESETN_DEFAULT"]
		self.XLEN: int = system_data["XLEN"]
		self.PHYSICAL_ADDR_WIDTH: int = system_data["PHYSICAL_ADDR_WIDTH"]
		self.BOOT_MEMORY_BLOCK: str = system_data["BOOT_MEMORY_BLOCK"]
		self.XBAR_IMPL: str = system_data["XBAR_IMPL"]
		self.mbus: MBus

		main_clock_frqz = self.buses_factory.extract_clock_frequency(self.MAIN_CLOCK_DOMAIN)

		if (self.XLEN != 32) and (self.XLEN != 64):
			raise Unsupported_Value_Error("XLEN", self.XLEN, [32, 64])

		# CV64A6_ARA needs this particular check
		if ((main_clock_frqz > 50) and (self.CORE_SELECTOR == "CORE_CV64A6_ARA")):
			raise Conflict_Error("MAIN_CLOCK_DOMAIN", "CORE_SELECTOR", "CORE_CV64A6_ARA supports a maximum MAIN_CLOCK_DOMAIN frequency of 50 MHz.")

		# Check supported cores
		if (self.CORE_SELECTOR not in self.SUPPORTED_CORES):
			raise Unsupported_Value_Error("CORE_SELECTOR", self.CORE_SELECTOR, self.SUPPORTED_CORES)

		# MICROBLAZE needs this particular check
		if ("CORE_MICROBLAZEV" in self.CORE_SELECTOR):
			if (self.env.get_board() == "au280"):
				raise Conflict_Error("CORE_SELECTOR", "BOARD", "CORE_CV64A6_ARA CORE_MICROBLAZEV is not allowed when building for au280")

		# Create root node (MBUS)
		assigned_base_addr = [0]
		assigned_addr_width = [self.PHYSICAL_ADDR_WIDTH]
		clock_domain = self.MAIN_CLOCK_DOMAIN

		self.mbus = self.buses_factory.create_bus("MBUS", assigned_base_addr, assigned_addr_width, clock_domain,\
												axi_addr_width=self.PHYSICAL_ADDR_WIDTH, axi_data_width=self.XLEN)

		self.mbus.init_configurations()
		# get ALL the peripherals and buses on the configuration
		self.peripherals = self.mbus.get_peripherals(recursive=True)
		# Sort peripherals by base address range
		self.peripherals.sort(key=lambda p: p.assigned_addr_ranges)


		self.buses = [self.mbus]
		tree_buses = self.mbus.get_buses(recursive=True)
		if(tree_buses):
			self.buses.extend(tree_buses)

		# differentiate memories from normal devices
		self.devices: list[Peripheral] = []
		self.memories: list[Peripheral] = []

		for p in self.peripherals:
			if(p.IS_A_MEMORY):
				self.memories.append(p)
			else:
				self.devices.append(p)

		# Check BOOT_MEMORY
		m_names = [m.FULL_NAME for m in self.memories]
		if (self.BOOT_MEMORY_BLOCK not in m_names):
			raise Unsupported_Value_Error("BOOT_MEMORY_BLOCK", self.BOOT_MEMORY_BLOCK, m_names)

	# Create linker script used from the "sw" flow
	def create_linker_script(self, ld_root: str):
		template = Ld_Template(self.memories, self.BOOT_MEMORY_BLOCK)
		# Write Memory fragment
		template.write_to_file_memory(ld_root + "/memory.ld")
		# Write Sections fragment
		template.write_to_file_sections(ld_root + "/sections.ld")
		# Write Variables fragment
		template.write_to_file_variables(ld_root + "/variables.ld")


	# Dump reachability file containing all the main information about all the peripherals
	# in the configuration
	def dump_reachability(self, dump_file_name: str):
		dump_template = Dump_Template(self.peripherals)
		dump_template.write_to_file(dump_file_name)


	# Create HAL header used from the "sw" flow
	def create_hal_header(self, hal_header_file_name: str) -> None:
		nodes: list[Node] = []
		nodes.extend(self.buses)
		nodes.extend(self.peripherals)

		template = HALheader_Template(self.peripherals, self.devices, nodes, hal_header_file_name)
		template.write_to_file(hal_header_file_name)


	# Update the "sw" makefile with the corresponding XLEN selected
	def update_sw_makefile(self, sw_makefile: str) -> None:
		# read mk file
		sw_makefile_path = Path(sw_makefile)

		if not sw_makefile_path.is_file():
			raise FileNotFoundError(f"Missing file: {sw_makefile_path}")

		text = sw_makefile_path.read_text()

		# replace XLEN ?= <value>
		new_text = re.sub(
			r"XLEN\s*\?=.+",
			f"XLEN ?= {self.XLEN}",
			text
		)

		sw_makefile_path.write_text(new_text)


	# Generate all the configuration files of each bus:
	# SVINC files to use for crossbar ports declarations
	# config.tcl files to automatically configure the Xilinx Interconnect IP
	# CLOCK SVINC files (NonLeafBuses only) to configure the clock domains of the SOC
	# CROSSBAR SVINC files (MBUS, PBUS) with the crossbar address map
	def config_bus(self, target_bus: str, outputs: list[str], crossbar_svinc: str = None) -> bool:
		for bus in self.buses:
			if bus.FULL_NAME == target_bus.upper():
				crossbar_template = Crossbar_Template(bus)
				crossbar_template.write_to_file(outputs[0])
				bus_interconnect_template = Bus_Interconnect_Template(bus)
				bus_interconnect_template.write_to_file(outputs[1])
				# only NonLeafBus need to configure the clock svinc file
				if isinstance(bus, NonLeafBus):
					clock_template = Clocks_Template(bus)
					clock_template.write_to_file(outputs[2])
				if crossbar_svinc is not None:
					Bus_Crossbar_Template(bus, self.XBAR_IMPL).write_to_file(crossbar_svinc)
				return True

		# return false if the bus wasn't found
		return False


	# Generate the simulation filelist (Verilator and xsim), the sim-only include dir ($unit-scope
	# prelude) and the prefixed copies of the custom IPs.
	# sim_ips: the Xilinx IPs of the DUT, as funcsim netlists (BRAM as Xilinx behavioural model)
	# sim_units: the custom IPs of the DUT, from the filesets Vivado packaged for them
	# sim_macros: the macros the simulators define, which keep their name in the custom IPs
	def config_sim(self, flist_path: str, siminc_dir: str, sim_ips: list[str], sim_units: list[str], sim_macros: list[str]) -> None:
		root = os.environ.get("SIMPLYV_ROOT_DIR")
		if root is None:
			raise ValueError("SIMPLYV_ROOT_DIR not set: source settings.sh first")
		if not sim_units:
			raise ValueError("config_sim: no custom IP given (SIM_UNITS, set by make sim)")

		# 1. Prelude: puts the $unit-scope typedefs in front of every compilation
		os.makedirs(siminc_dir, exist_ok=True)
		xilinx_rtl = os.path.join(root, "hw", "xilinx", "rtl")
		headers_root = os.path.join(xilinx_rtl, "headers")
		prelude_path = os.path.join(siminc_dir, "_prelude.sv")
		Path(prelude_path).write_text(
			"// Auto-generated: puts the $unit-scope typedefs in front of every compilation\n"
			'`include "simplyv_axi.svh"\n'
			'`include "simplyv_mem.svh"\n')

		sim_dir = os.path.join(root, "hw", "xilinx", "sim")
		ips_root = Path(root, "hw", "xilinx", "ips")
		def gen_dir(ip):
			ip_dir = next(ips_root.glob(f"*/{ip}"), None)
			if ip_dir is None:
				raise ValueError(f"{ip} not found in {ips_root}")
			path = ip_dir / "build" / f"{ip}_prj.gen" / "sources_1" / "ip" / ip
			if not path.is_dir():
				raise ValueError(f"{ip} is not built: {path} not found")
			return path

		# Source of a build whose name follows the Vivado version: the only match of pattern
		def versioned(path, pattern):
			files = sorted(path.glob(pattern))
			if len(files) != 1:
				raise ValueError(f"one {pattern} expected in {path}, found {[f.name for f in files]}")
			return files[0]

		# 2. Custom IPs, from their builds: each one is an isolated code base, so it takes a copy of
		# its packaged fileset with every name prefixed with the IP name. The headers and the
		# package of the SoC are not copied: they are compiled once, from the tree
		shared = [
				os.path.join(headers_root, "simplyv_axi.svh"),
				os.path.join(headers_root, "simplyv_mem.svh"),
				os.path.join(xilinx_rtl, "simplyv_pkg.sv"),
			]
		unit_dirs = [os.path.join(os.path.dirname(flist_path), unit) for unit in sim_units]
		for unit, unit_dir in zip(sim_units, unit_dirs):
			prefix_unit(unit, gen_dir(unit), shared, unit_dir, sim_macros)

		# 3. Xilinx IPs, from their OOC builds: funcsim netlists; BRAM has an encrypted core, so
		# it takes the plaintext behavioural model (one shared blk_mem_gen)
		ip_files = [str(gen_dir(ip) / "sim" / f"{ip}.v") if ip.startswith("xlnx_bram_")
					else str(gen_dir(ip) / f"{ip}_sim_netlist.v") for ip in sim_ips]
		bram_ips = [ip for ip in sim_ips if ip.startswith("xlnx_bram_")]
		if bram_ips:
			ip_files.append(str(versioned(gen_dir(bram_ips[0]) / "simulation", "blk_mem_gen_*.v")))
		# xlnx_axi_dwidth_64_to_32_converter (64-bit SoCs): its netlist has an encrypted fifo_generator,
		# so it takes its plaintext sources. Only the top module of the FIFO is encrypted: the
		# plaintext behavioural model of the same build takes its name, in a generated copy.
		# The name follows the Vivado version (fifo_generator_v13_2_11 on 2024.2): it is read
		# from the source that instantiates it
		if self.XLEN == 64:
			dwidth_dir = gen_dir("xlnx_axi_dwidth_64_to_32_converter")
			data_fifo_path = versioned(dwidth_dir / "hdl", "axi_data_fifo_*_vl_rfs.v")
			fifo_names = set(re.findall(r"\bfifo_generator_v\d+_\d+_\d+\b", data_fifo_path.read_text()))
			if len(fifo_names) != 1:
				raise ValueError(f"one fifo_generator expected in {data_fifo_path}, found {sorted(fifo_names)}")
			fifo_model = (dwidth_dir / "simulation" / "fifo_generator_vlog_beh.v").read_text()
			fifo_model = re.sub(r"\bmodule fifo_generator_vlog_beh\b", "module " + fifo_names.pop(), fifo_model)
			fifo_path = os.path.join(os.path.dirname(flist_path), "fifo_generator.v")
			Path(fifo_path).write_text(fifo_model)
			ip_files.append(fifo_path)
			ip_files.append(str(data_fifo_path))
			ip_files.append(str(versioned(dwidth_dir / "hdl", "axi_dwidth_converter_*_vl_rfs.v")))
			ip_files.append(str(dwidth_dir / "sim" / "xlnx_axi_dwidth_64_to_32_converter.v"))

		flist_template = Sim_Flist_Template(
				incdirs=[xilinx_rtl, headers_root] + unit_dirs,
				prelude_files=[prelude_path],
				rtl_roots=unit_dirs + [xilinx_rtl],
				extra_files=ip_files + [os.path.join(sim_dir, "simplyv_sim_wrapper.sv")],
			)
		flist_template.write_to_file(flist_path)



	# Update the "hw" makefile with the corresponding "sys_targets" and "bus_targets" selected
	# used from Vivado
	def config_xilinx_makefile(self, xilinx_makefile: str) -> None:
		makefile_path = Path(xilinx_makefile)
		content = makefile_path.read_text()

		# System targets to replace
		sys_targets = ["CORE_SELECTOR", "VIO_RESETN_DEFAULT", "XLEN", "PHYSICAL_ADDR_WIDTH", "XBAR_IMPL"]

		# Replace system targets with "self" values
		for t in sys_targets:
			# Example pattern: "XLEN ?= 32"
			pattern = rf"^{t}\s*\?=\s*.*$"
			replacement = f"{t} ?= {getattr(self, t)}" # getattr retrieve the corresponding "self" value
			content = re.sub(pattern, replacement, content, flags=re.MULTILINE)

		# Bus targets
		bus_targets_suffixes = ["NUM_SI", "NUM_MI", "ID_WIDTH"]
		# MBUS has additional targets
		mbus_targets = [("MBUS_ADDR_WIDTH", "ADDR_WIDTH"), ("MBUS_DATA_WIDTH", "DATA_WIDTH")]

		for bus in self.buses:
			base = bus.FULL_NAME  # e.g. "MBUS", "PBUS", "HBUS"
			for suffix in bus_targets_suffixes:
				target = base + "_" + suffix
				# Example pattern: "MBUS_NUM_SI ?= 5"
				pattern = rf"^{target}\s*\?=\s*.*$"
				replacement = f"{target} ?= {getattr(bus, suffix)}" # getattr retrieve the corresponding "bus" value
				content = re.sub(pattern, replacement, content, flags=re.MULTILINE)

			if (base == "MBUS"):
				for target, name in mbus_targets:
					# Example pattern: "MBUS_ADDR_WIDTH ?= 32" where "32" is mbus.ADDR_WIDTH parameter
					# Example pattern: "MBUS_ADDR_WIDTH ?= 32" where "32" is mbus.DATA_WIDTH parameter
					pattern = rf"^{target}\s*\?=\s*.*$"
					replacement = f"{target} ?= {getattr(bus, name)}"
					content = re.sub(pattern, replacement, content, flags=re.MULTILINE)

		makefile_path.write_text(content)



	# Update the "hw" makefile with the "HAS_CLOCK_DOMAIN" values, used to conditionally istantiate
	# clock converters (at the rtl level) in order to adapt different clock domains
	def config_xilinx_clock_domains(self, file_name: str) -> None:
		children_nodes = self.mbus.get_nodes()
		prefix = "_HAS_CLOCK_DOMAIN"
		makefile_variable = ["MAIN_CLOCK_DOMAIN"]

		# construct clock domain list
		for n in children_nodes:
			if n.CLOCK_DOMAIN != self.mbus.CLOCK_DOMAIN:
				makefile_variable.append(n.FULL_NAME + prefix)

		makefile_variable_str = " ".join(makefile_variable)

		output_mk_file = Path(file_name)
		content = output_mk_file.read_text()

		# Replace RANGE_CLOCK_DOMAINS
		pattern_range = rf"^RANGE_CLOCK_DOMAINS\s*\?=\s*.*$"
		replacement_range = f"RANGE_CLOCK_DOMAINS ?= {makefile_variable_str}"
		content = re.sub(pattern_range, replacement_range, content, flags=re.MULTILINE)

		# Replace MAIN_CLOCK_FREQ_MHZ
		pattern_freq = rf"^MAIN_CLOCK_FREQ_MHZ\s*\?=\s*.*$"
		replacement_freq = f"MAIN_CLOCK_FREQ_MHZ ?= {self.mbus.CLOCK_FREQUENCY}"
		content = re.sub(pattern_freq, replacement_freq, content, flags=re.MULTILINE)

		output_mk_file.write_text(content)

	# Trigger specific peripherals IPs configurations
	# NOTE: this could be handled with a dictiorary of {peripheral, paths},
	#		rather than this unstructured list of paths
	def config_peripherals_ips(self, paths: list[str]) -> None:
		for p in self.peripherals:
			# DDR4CHx
			if isinstance(p, DDR4):
				p.config_ip(paths[0])
			# BRAM
			if isinstance(p, Bram):
				# divide for XLEN_bytes
				xlen_bytes = int(self.XLEN / 8)
				p.config_ip(paths[1], xlen_bytes=xlen_bytes)
			# UART
			if isinstance(p, Uart):
			 	p.config_ip(paths[2])

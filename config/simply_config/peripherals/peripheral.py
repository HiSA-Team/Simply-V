# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: This file defines the "Peripheral" base class, used from all the peripherals hierarchy

from general.error import Unsupported_Value_Error
from general.addr_range import Addr_Ranges
from general.node import Node

class Peripheral(Node):
	# Value to check erroneous configuration of the ADDR_WIDTH for a peripheral.
	# Since devices using MMIO need to have a certain address range associated to them
	# to map their registers, not giving them sufficient memory will make some registers
	# unadressable (children classes will redefine this value accordingly in order to enforce
	#               the right check in the Peripheral constructor)
	# measured in bytes
	min_addr_space: int = 0

	def __init__(self, base_name: str, assigned_addr_ranges: Addr_Ranges, clock_domain: str, clock_frequency: int,
				 spec=None, channel: int | None = None, father_bus_name: str | None = None,
				 configured_clock_domain: str | None = None):

		super().__init__(base_name, assigned_addr_ranges, clock_domain, clock_frequency)
		if spec is None:
			from catalog import PERIPHERAL_CATALOG
			spec = PERIPHERAL_CATALOG[base_name]
		self.spec = spec
		self.min_addr_space = spec.min_addr_space
		self.IS_A_MEMORY: bool = spec.is_memory
		self.IS_CLOCK_GENERATOR: bool = spec.is_clock_generator
		self.CHANNEL = channel
		if base_name == "DDR4CH" and father_bus_name == "MBUS" and configured_clock_domain != clock_domain:
			from general.error import Unsupported_Value_Error
			raise Unsupported_Value_Error("CLOCK_DOMAIN", configured_clock_domain, [clock_domain],
										f"DDR4CH_{channel} was configured by MBUS with erroneous clock domain")
		# Used by the configuration flow to enable conditional compilation
		# of C drivers in the HAL if the peripheral is included in the configuration
		self.HAL_DRIVER: bool = spec.hal_driver

		# Get address dimensions associated to this Node
		dimensions = self.assigned_addr_ranges.get_range_dimensions(explicit=False)
		ranges_length = 0

		for value in dimensions.values():
			# Second element is the range length
			ranges_length += value[2]

		if (ranges_length < self.min_addr_space):
			details = "Minimum space needed for MMIO isn't respected."
			raise Unsupported_Value_Error(self.FULL_NAME, ranges_length, [self.min_addr_space], details)
	
	#this is a concrete method for those peripherals that perform no configuration
	#since making it abstract would force them to implement it as empty anyway
	def config_ip(self, root_path: str, **kwargs) -> None:
		if self.spec.config_hook == "bram":
			import os, re
			from pathlib import Path
			bram_path = Path(os.path.join(root_path, "xlnx_" + self.FULL_NAME.lower(), "config.tcl"))
			length = 0
			for values in self.assigned_addr_ranges.get_range_dimensions(explicit=True).values():
				length += values[2]
			bram_depth = int(length / kwargs["xlen_bytes"])
			try:
				content = bram_path.read_text()
			except Exception:
				from general.error import Unsupported_Value_Error
				raise Unsupported_Value_Error("FULL_NAME", self.FULL_NAME, details="ID not supported (config.tcl of IP wasn't found)")
			updated = re.sub(r"(set\s+bram_depth)\s*\{[^}]+\}", rf"\1 {{{bram_depth}}}", content)
			bram_path.write_text(updated)
		elif self.spec.config_hook == "uart":
			import os, re
			from pathlib import Path
			config_path = Path(os.path.join(root_path, "xlnx_axi_uartlite", "config.tcl"))
			pattern = re.compile(r"CONFIG\.C_S_AXI_ACLK_FREQ_HZ ?\{[0-9]+\}")
			replacement = f"CONFIG.C_S_AXI_ACLK_FREQ_HZ {{{self.CLOCK_FREQUENCY}000000}}"
			content = config_path.read_text()
			config_path.write_text(pattern.sub(replacement, content))
		elif self.spec.config_hook == "ddr4":
			import os, re
			from pathlib import Path
			cache_path = Path(os.path.join(root_path, f"xlnx_system_cache_ddr4ch{self.CHANNEL}", "config.tcl"))
			try:
				text = cache_path.read_text()
			except Exception:
				return
			base_hex = f"0x{self.get_base_addr():x}"
			high_hex = f"0x{self.get_end_addr()-1:x}"
			text = re.sub(r"(set CACHE_BASEADDR)\s*\{[^}]+\}", rf"\1 {{{base_hex}}}", text)
			text = re.sub(r"(set CACHE_HIGHADDR)\s*\{[^}]+\}", rf"\1 {{{high_hex}}}", text)
			cache_path.write_text(text)

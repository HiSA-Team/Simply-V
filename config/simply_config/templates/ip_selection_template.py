# Author: Vincenzo Maisto <vincenzo.maisto2@unina.it>
# Description:
#   Template class for the generation of the IP selection list

import textwrap
import os

from general.error import Conflict_Error
from .template import Template
# Peripherals
from peripherals.Peripheral import Peripheral
from peripherals.Bram import Bram
from peripherals.Cdma import Cdma
from peripherals.Clint import Clint
from peripherals.Ddr4 import Ddr4
from peripherals.DebugModule import DebugModule
from peripherals.GpioIn import GpioIn
from peripherals.GpioOut import GpioOut
# from peripherals.Hbm import Hbm # TODO167
from peripherals.HlsConv2D import HlsConv2D
from peripherals.Peripheral import Peripheral
from peripherals.Plic import Plic
from peripherals.Timer import Timer
from peripherals.Uart import Uart
# Buses
from buses.bus import Bus
from buses.pbus import PBus
from buses.hbus import HBus


class ip_selection_template(Template):
	# using "dedent" to ignore leading spaces
	_str_template: str = textwrap.dedent("""\
	# Auto-generated with {this_file}

	{ip_list_lines}
	""")

	# Constructor
	def __init__ (
			self,
			simplyv_profile : str,
			xlen            : int,
			core_selector   : str,
			buses           : list[Bus],
			peripherals     : list[Peripheral],
		):
		self._create_ip_list (
				simplyv_profile = simplyv_profile,
				xlen            = xlen,
				core_selector   = core_selector,
				buses           = buses,
				peripherals     = peripherals,
			)

	# Checks if list elements contains element of type instance_type
	def _contains_instance (
				self,
				instance_type: type,
				items: list
			) -> bool:
		return any(isinstance(item, instance_type) for item in items)

	# Create the list of selected IPs
	def _create_ip_list (
			self,
			simplyv_profile : str,
			xlen            : int,
			core_selector   : str,
			buses           : list[Bus],
			peripherals     : list[Peripheral],
		):

		# Debug
		print("simplyv_profile :", simplyv_profile)
		print("xlen            :", xlen)
		print("core_selector   :", core_selector)
		print("buses           :", buses)
		print("peripherals     :", peripherals)

		# Init empty list
		self.ip_list: list[str] = []

		##############################
		# Add config-independent IPs #
		##############################
		self.ip_list.append("xlnx_mbus_crossbar") # Always used
		self.ip_list.append("xlnx_vio") # Always used by MBUS (TODO: migrate to synthesis wrapper)

		#############################
		# Add profile-dependent IPs #
		#############################

		if simplyv_profile == "embedded":
			self.ip_list.append("xlnx_clk_wiz")
			self.ip_list.append("xlnx_jtag_axi")

		if simplyv_profile == "hpc":
			self.ip_list.append("xlnx_xdma")
			self.ip_list.append("xlnx_clk_wiz_hpc")
			self.ip_list.append("xlnx_ddr4_mig")
			self.ip_list.append("xlnx_hbus_crossbar")
			self.ip_list.append("xlnx_hbus_crossbar")
			self.ip_list.append("xlnx_axi_d512_clock_converter")
			self.ip_list.append("xlnx_axi_dwidth_from512_converter")
			self.ip_list.append("xlnx_axi_dwidth_to512_converter")

		##########################
		# Add XLEN-dependent IPs #
		##########################

		if xlen == 64:
			self.ip_list.append("xlnx_axi_dwidth_32_to_64_converter")
			self.ip_list.append("xlnx_axi_dwidth_64_to_32_converter")
			self.ip_list.append("xlnx_axi_d64_clock_converter")

		###########
		# Add CPU #
		###########
		match core_selector:
			case "CORE_PICORV32":
				self.ip_list.append("custom_picorv32")
			case "CORE_CV32E40P":
				self.ip_list.append("custom_cv32e40p")
			case "CORE_IBEX":
				self.ip_list.append("custom_ibex")
			case "CORE_MICROBLAZEV_RV32":
				self.ip_list.append("xlnx_microblazev_rv32")
			case "CORE_MICROBLAZEV_RV64":
				self.ip_list.append("xlnx_microblazev_rv64")
				self.ip_list.append("xlnx_axilite_to_axi4_d32_converter")
			case "CORE_DUAL_MICROBLAZEV_RV32":
				self.ip_list.append("xlnx_dual_microblazev_rv32")
				self.ip_list.append("xlnx_dual_microblaze_debug_module_v")
			case "CORE_CV64A6":
				self.ip_list.append("custom_cv64a6")
			case "CORE_CV64A6_ARA":
				self.ip_list.append("custom_cv64a6_ara")

		#########################
		# Add CPU-dependent IPs #
		#########################

		# AXI-mem adapter
		if core_selector in {"CORE_PICORV32", "CORE_CV32E40P", "CORE_IBEX"}:
			self.ip_list.append("custom_axi_from_mem")
		# Microblaz-V debug modules
		if core_selector in {"CORE_MICROBLAZEV_RV32", "CORE_CV64A6_ARA"}:
			self.ip_list.append("xlnx_microblaze_debug_module_v")

		#########
		# Buses #
		#########

		if self._contains_instance(PBus, buses):
			self.ip_list.append("xlnx_axi4_to_axilite_d32_converter") # Always used by PBUS
			self.ip_list.append("xlnx_axi_d32_clock_converter") # Used if PBUS_HAS_CLOCK_DOMAIN
			self.ip_list.append("xlnx_pbus_crossbar") # Always used by MBUS

		if self._contains_instance(HBus, buses) and simplyv_profile == "HPC":
			self.ip_list.append("xlnx_hbus_crossbar")

		###########################
		# Add enabled peripherals #
		###########################

		# TODO: possibly import in a for loop, with the single peripheral name and required IPs hardcoded in the class
		if self._contains_instance(DebugModule, peripherals):
			# PULP debug module RV32
			if core_selector in {"CORE_CV32E40P", "CORE_IBEX"}:
				self.ip_list.append("custom_rv32_dbg_bscane")
			# PULP debug module RV64
			if core_selector in {"CORE_CV64A6", "CORE_CV64A6_ARA"}:
				self.ip_list.append("custom_rv64_dbg_bscane")
		if self._contains_instance(Clint, peripherals):
			self.ip_list.append("custom_clint")
		if self._contains_instance(Plic, peripherals):
			self.ip_list.append("custom_rv_plic")
		if self._contains_instance(Timer, peripherals):
			self.ip_list.append("xlnx_axilite_timer")
		if self._contains_instance(Bram, peripherals):
			# TODO: for now, import both for simplicity
			self.ip_list.append("xlnx_bram_0")
			self.ip_list.append("xlnx_bram_1")
		if self._contains_instance(Cdma, peripherals):
			self.ip_list.append("xlnx_axi_cdma")
		if self._contains_instance(GpioIn, peripherals):
			self.ip_list.append("xlnx_axi_gpio_in")
		if self._contains_instance(GpioOut, peripherals):
			self.ip_list.append("xlnx_axi_gpio_out")
		if self._contains_instance(Uart, peripherals) and simplyv_profile == "EMBEDDED": # HPC profile uses the virtual_uart
			self.ip_list.append("xlnx_axi_uartlite")
		if self._contains_instance(Ddr4, peripherals) and simplyv_profile == "HPC": # TODO215: update this
			self.ip_list.append("xlnx_ddr4_mig")
			self.ip_list.append("xlnx_system_cache_ddr4ch1") # Used only if ENABLE_CACHE
		if self._contains_instance(HlsConv2D, peripherals):
			if not self._contains_instance(HBus, buses):
				raise Conflict_Error("HLS CONV2D HBUS", "not HBus")
			else:
				self.ip_list.append("custom_hls_conv_hbus")

	#  Used by template.py in the write_to_file implementation
	def get_params(self) -> dict[str, str]:
		return {
				"this_file": os.path.basename(__file__),
				"ip_list_lines"  : "\n".join(self.ip_list)
				}

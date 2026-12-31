# Author: Vincenzo Maisto               <vincenzo.maisto2@unina.it>
# Description:
#   Template class for the generation of the IP selection list

import textwrap
import os
from .template import Template
from peripherals.peripheral import Peripheral
from peripherals.bram import bram
from peripherals.cdma import cdma
from peripherals.clint import clint
from peripherals.ddr4 import ddr4
from peripherals.debug_module import debug_module
from peripherals.gpioin import gpioin
from peripherals.gpioout import gpioout
from peripherals.hbm import hbm
from peripherals.hls import hls
from peripherals.peripheral import peripheral
from peripherals.plic import plic
from peripherals.tim import tim
from peripherals.uart import uart


class ip_selection_template(Template):
	# using "dedent" to ignore leading spaces
	_template_str : str = textwrap.dedent("""\
	# Auto-generated with {this_file} 

	{ip_list}
	""")

	# Constructor
	def __init__ ( 
			self, 
			simplyv_profile : str,
			xlen            : int,
			core_selector   : str,
			peripherals     : list[Peripheral],
		):
		self._create_ip_list (
				simplyv_profile = simplyv_profile,
				xlen            = xlen,
				core_selector   = core_selector,
				peripherals     = peripherals,
			)

	# Create the list of selected IPs
	def _create_ip_list (
			self, 
			simplyv_profile : str,
			xlen            : int,
			core_selector   : str,
			peripherals     : list[Peripheral],
		):

		# Init empty list
		self.ip_list = []

		#############################
		# Add profile-dependent IPs #
		#############################

		if simplyv_profile == "EMBEDDED":
			self.ip_list.append("xlnx_clk_wiz")
			self.ip_list.append("xlnx_jtag_axi")

		if simplyv_profile == "HPC":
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
			
		if simplyv_profile == 64:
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
				self.ip_list.append("custom_microblazev_rv32")
			case "CORE_MICROBLAZEV_RV64":
				self.ip_list.append("custom_microblazev_rv64")
			case "CORE_DUAL_MICROBLAZEV_RV32":
				self.ip_list.append("custom_dual_microblazev_rv32")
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
		# PULP debug module RV32
		if core_selector in {"CORE_CV32E40P", "CORE_IBEX"}:
			self.ip_list.append("custom_rv32_dbg_bscane")
		# PULP debug module RV64
		if core_selector in {"CORE_CV64A6", "CORE_CV64A6_ARA"}:
			self.ip_list.append("custom_rv64_dbg_bscane")
		# Microblaz-V debug modules
		if core_selector in {"CORE_MICROBLAZEV_RV32", "CORE_CV64A6_ARA"}:
			self.ip_list.append("xlnx_microblaze_debug_module_v")

		###########################
		# Add enabled peripherals # 
		###########################
 		
		# TODO: possibly import in a for loop, with the peripheral name hardcoded in the class
		if clint in peripherals:
			self.ip_list.append("custom_clint")
		if plic in peripherals:
			self.ip_list.append("custom_rv_plic")
		if tim in peripherals:
			self.ip_list.append("xlnx_axilite_timer")
		if bram in peripherals:
			self.ip_list.append("xlnx_bram_0")
			self.ip_list.append("xlnx_bram_1")
		if cdma in peripherals:
			self.ip_list.append("xlnx_axi_cdma") 
		if gpioin in peripherals:
			self.ip_list.append("xlnx_axi_gpio_in")
		if gpioout in peripherals:
			self.ip_list.append("xlnx_axi_gpio_out")
		if uart in peripherals and simplyv_profile == "EMBEDDED": # HPC profile uses the virtual_uart
			self.ip_list.append("xlnx_axi_uartlite")

		##############################
		# Add config-independent IPs #
		##############################
		self.ip_list.append("xlnx_mbus_crossbar")
		self.ip_list.append("xlnx_pbus_crossbar")
		self.ip_list.append("xlnx_vio")
		self.ip_list.append("xlnx_axi4_to_axilite_d32_converter") # Always used by PBUS 

	#  Used by template.py in the write_to_file implementation
	def get_params(self) -> dict[str, str]:
		return {
				"this_file": os.path.basename(__file__),
				"ip_list": self.ip_list
				}

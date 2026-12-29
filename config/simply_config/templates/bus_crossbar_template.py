# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description:
#   Class that can generate the crossbar svinc file of a bus (MBUS, PBUS): the address map
#   localparams of the in-tree crossbar (XBAR_IMPL = CUSTOM). The in-tree crossbars decode one
#   address range per slave, so a child with more ranges is a configuration error with
#   XBAR_IMPL = CUSTOM.

from buses.bus import Bus
from .template import Template
import os
import textwrap

class Bus_Crossbar_Template(Template):
	# using "dedent" to ignore leading spaces
	_str_template: str = textwrap.dedent("""\
	// This file is auto-generated with {this_file}

	/////////////////
	// Address map //
	/////////////////
	// Read by the crossbar with XBAR_IMPL = CUSTOM only
	localparam logic [{bus}_NUM_MI-1:0][{bus}_ADDR_WIDTH-1:0] {bus}_XBAR_BASE = {{{bases}}};
	localparam logic [{bus}_NUM_MI-1:0][7:0] {bus}_XBAR_BITS = {{{bits}}};
	""")

	def _get_map(self, bus: Bus, xbar_impl: str) -> tuple[str, str]:
		bases = []
		bits = []
		for addr_ranges in bus.get_ordered_children_ranges():
			ranges = list(addr_ranges)
			if xbar_impl == "CUSTOM" and len(ranges) != 1:
				raise ValueError(f"{bus.FULL_NAME}: XBAR_IMPL = CUSTOM supports one address range "
								 f"per slave, got {len(ranges)}")
			bases.insert(0, f"{bus.FULL_NAME}_ADDR_WIDTH'('h{ranges[0].RANGE_BASE_ADDR:x})")
			bits.insert(0, f"8'd{ranges[0].RANGE_ADDR_WIDTH}")
		# Concatenation: most significant first, i.e. master port NUM_MI-1 first
		return ", ".join(bases), ", ".join(bits)

	def __init__(self, bus: Bus, xbar_impl: str):
		self.bus = bus
		self.bases, self.bits = self._get_map(bus, xbar_impl)

	# Used by template.py in the write_to_file implementation
	def get_params(self) -> dict[str, str]:
		return {
				"this_file": os.path.basename(__file__),
				"bus": self.bus.FULL_NAME,
				"bases": self.bases,
				"bits": self.bits
				}

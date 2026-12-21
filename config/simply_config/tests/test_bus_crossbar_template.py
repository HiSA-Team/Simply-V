# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description: tests for the crossbar svinc generator (run from config/simply_config: python -m pytest tests/)
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import pytest

from templates.bus_crossbar_template import Bus_Crossbar_Template
from general.addr_range import Addr_Ranges


class FakeMbus:
	FULL_NAME = "MBUS"
	def get_ordered_children_ranges(self):
		return [Addr_Ranges("BRAM_0", [0x0], [16]), Addr_Ranges("PBUS", [0x20000], [16]),
				Addr_Ranges("PLIC", [0x4000000], [26])]


class FakePbus:
	FULL_NAME = "PBUS"
	def get_ordered_children_ranges(self):
		return [Addr_Ranges("UART", [0x20000], [4]), Addr_Ranges("GPIOOUT", [0x20200], [9])]


class FakeMultiRange(FakeMbus):
	def get_ordered_children_ranges(self):
		return [Addr_Ranges("BRAM_0", [0x0, 0x100], [4, 4]), Addr_Ranges("PLIC", [0x4000000], [26])]


def render(bus, xbar_impl="XILINX"):
	t = Bus_Crossbar_Template(bus, xbar_impl)
	# Whitespace-insensitive: column alignment is cosmetic
	return " ".join(t._str_template.format(**t.get_params()).split())


def test_mbus_map():
	out = render(FakeMbus())
	# Master port 0 is the least significant element
	assert "MBUS_XBAR_BASE = {MBUS_ADDR_WIDTH'('h4000000), MBUS_ADDR_WIDTH'('h20000), MBUS_ADDR_WIDTH'('h0)};" in out
	assert "MBUS_XBAR_BITS = {8'd26, 8'd16, 8'd16};" in out


def test_pbus_map():
	out = render(FakePbus())
	assert "PBUS_XBAR_BASE = {PBUS_ADDR_WIDTH'('h20200), PBUS_ADDR_WIDTH'('h20000)};" in out
	assert "PBUS_XBAR_BITS = {8'd9, 8'd4};" in out


def test_map_only():
	# The crossbar is instantiated in the RTL, not in the svinc
	for bus in (FakeMbus(), FakePbus()):
		out = render(bus)
		assert "endgenerate" not in out
		assert "_xbar_u" not in out
		assert "xlnx_" not in out


def test_multi_range_child():
	render(FakeMultiRange(), "XILINX")
	with pytest.raises(ValueError, match="one address range"):
		render(FakeMultiRange(), "CUSTOM")

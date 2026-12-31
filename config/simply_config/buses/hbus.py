# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: This is the class used to define "HBUS" objects
# it extends Bus with its supported peripherals and buses

from .bus import Bus
from general.addr_range import Addr_Ranges

class HBus(Bus):
	# Redefyning legals according to HBUS needs
	# These are checked by Bus.check_legals.
	LEGAL_PERIPHERALS = Bus.LEGAL_PERIPHERALS + ("DDR4CH",)
	LEGAL_BUSES = Bus.LEGAL_BUSES +  ("MBUS",)
	LEGAL_PROTOCOLS = Bus.LEGAL_PROTOCOLS + ("AXI4",)
	DDR4_LEGAL_CHANNELS = (0,)

	def __init__(self, base_name: str, data_dict: dict, assigned_addr_ranges: Addr_Ranges, clock_domain: str,
					clock_frequency: int, axi_addr_width: int, father: Bus):
		# Initialize the Bus node.
		axi_data_width = 512
		super().__init__(base_name, data_dict, assigned_addr_ranges, axi_addr_width, axi_data_width, clock_domain,
						clock_frequency, father)

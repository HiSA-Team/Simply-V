# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: This file defines the hls control peripheral


from general.addr_range import Addr_Ranges
from .Peripheral import Peripheral


class HlsConv2D(Peripheral):
	def __init__(self, base_name: str, addr_ranges_list: Addr_Ranges, clock_domain: str, clock_frequency: int):

		super().__init__(base_name, addr_ranges_list, clock_domain, clock_frequency)


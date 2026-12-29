# Author: Salvatore Santoro <sal.santoro@studenti.unina.it>
# Description: The class "MBUS_Parser" inherits from the "Bus_Parser" class, extending the checked
# properties with the "MBUS" specific ones (RANGE_CLOCK_DOMAINS)

from general.error import Conflict_Error
from .bus_parser import Bus_Parser

class MBUS_Parser(Bus_Parser):
	#extend the father defined data structs used for parsing/validation
	mandatory_properties = Bus_Parser.mandatory_properties + ("LOOPBACK", "RANGE_CLOCK_DOMAINS")

	type_parsers = Bus_Parser.type_parsers | {"RANGE_CLOCK_DOMAINS": lambda s: s.split()}

	intra_rules = Bus_Parser.intra_rules + [
			lambda d: (
				len(d["RANGE_NAMES"]) != len(d["RANGE_CLOCK_DOMAINS"]),
				Conflict_Error("RANGE_NAMES", "RANGE_CLOCK_DOMAINS", "len does not match")
				)
			]

	def __init__(self):
		super().__init__()

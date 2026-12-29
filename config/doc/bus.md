# Adding a New Bus to the System

This document describes the steps required to integrate a new bus into the system configuration.

---

## Overview

To add a new bus, you must:

1. Add a new configuration `.csv` file
2. Adapt the configuration Makefile and simply_config.py file with new INPUT and OUTPUT files related to the new bus
3. Implement a new Python bus class (for example ['pbus.py'](../simply_config/buses/pbus.py))
4. Register the new bus in the ['buses_factory'](../simply_config/factories/buses_factory.py)
5. (Optional) Extend the parser hierarchy for complex buses

### Naming Conventions

The {BUSNAME} name of the new bus must follow the `FULL_NAME` semantic, this applies to:
- configuration files (.csv and Makefile)

other informations must follow the `BASE_NAME` semantic

This applies to:
- Python class names
- Factory registration names
- Legal buses/peripherals supported by the bus

`FULL_NAME` and `BASE_NAME` semantic are specified in [Naming convention](./names.md)

---

## 1. Add the Bus Configuration File

Create a new CSV configuration file named:

config_{BUSNAME}.csv

### Location

The file must be placed in:

{CONFIG_ROOT}/configs/embedded

and/or

{CONFIG_ROOT}/configs/hpc

depending on which SoC profile is intended the use.

{CONFIG_ROOT} is the root configuration directory

---

## 2. Update the Makefile

The Makefile of the {CONFIG_ROOT} must be extended to:
- Declare the INPUT_{BUSNAME}\_CSV variable containing the path of the new bus .csv file
- Declare the OUTPUT_{BUSNAME}\_CROSSBAR, OUTPUT_{BUSNAME}\_INTERCONNECT and OUTPUT_{BUSNAME}\_CLK_ASSIGNMENTS (for buses with child buses) variables containing the paths of the new bus configuration files to generate
- Add the corresponding build target in the form "config_{BUSNAME}" with its specific CONFIG_{BUSNAME}_ARGS
used to propagate the new INPUT and OUPUT files to the configuration flow
- Also adapt ["simply_config.py"](../simply_config/simply_config.py) to accept the new args from the Makefile

All names must follow the `FULL_NAME` semantic.


---

## 3. Add a New Bus Python Class

Create a new Python file in:

{CONFIG_ROOT}/simply_config/buses/

### Class Inheritance

The bus class must inherit from `Bus`. A bus is a leaf when its `sub_buses` list is empty; it does not need a separate leaf class.



### Legal Attribute Extensions

#### Buses with child buses

If the bus can contain other buses, extend:

- LEGAL_PERIPHERALS
- LEGAL_BUSES
- LEGAL_PROTOCOLS

These must extend the corresponding attributes of the parent class.

#### Peripheral-only buses

If the bus only contains peripherals, extend:

- LEGAL_PERIPHERALS
- LEGAL_PROTOCOLS



### Example: HBUS Implementation

Example from the already implemented HBUS class:

LEGAL_PERIPHERALS = Bus.LEGAL_PERIPHERALS + ("DDR4CH",)
LEGAL_BUSES = Bus.LEGAL_BUSES + ("MBUS",)
LEGAL_PROTOCOLS = Bus.LEGAL_PROTOCOLS + ("AXI4",)





---

## 4. Register the Bus in the Bus Factory

Update the create_bus method in ['buses_factory'](../simply_config/factories/buses_factory.py) class.

Add a new case that:
- Matches the bus `BASE_NAME`
- Uses `Bus_Parser` for bus configuration fields, requiring `LOOPBACK` for buses that support it
- Uses `MBUS_Parser` for MBUS, which additionally validates `RANGE_CLOCK_DOMAINS`
- Instantiates and returns the new bus class

For example:
```python
    case "SBUS":
        data_dict = self.bus_parser.parse_csv(file_name, required_properties=("LOOPBACK",))
        bus =  SBus(base_name, data_dict, addr_ranges, clock_domain, clock_frequency, **kwargs)
```

This ensures the bus can be created correctly when requested.

The `LOOPBACK` field is parsed and validated when present. Pass it as a required property for bus types whose CSV schema requires it; peripheral-only buses can omit it.

---

## 5. More complex Buses and Parser Extensions

For buses that require new configuration parameters not supported by existing implementations:

- The parser hierarchy must be extended
- New parsing and validation logic must be added

Refer to the header documentation in parser.py for Parser hierarchy design, extension guidelines and intended input parameters validation flow

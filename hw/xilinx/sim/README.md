# SoC Simulation

`make sim` runs an example of `sw/SoC/examples/` on the embedded SoC, as it is configured, and
compares its UART output with a golden file.

    make sim TEST=hello_world                                   # Verilator, from the repo root
    BACKEND=xsim make sim TEST=hello_world                      # Vivado xsim
    CORE_SELECTOR=CORE_IBEX XBAR_IMPL=CUSTOM make sim TEST=echo # override for one run

The configuration is the one of `make config`: nothing is regenerated. As in the other flows, a
variable of `hw/xilinx/make/config.mk` can be overridden from the environment. A core of
another `XLEN` is another configuration (`config_system.csv`, then `make config`).

Only the embedded profile is simulated: `make sim` errors out with `SIMPLYV_PROFILE=hpc`
([TODO218](https://github.com/HiSA-Team/Simply-V/issues/218)).

Prerequisites: Vivado (both backends use the IP builds), Verilator 5, the
`riscv32-unknown-elf-*` and `riscv64-unknown-elf-*` toolchains, Python 3 (`PYTHON=...`) and the
`sw/SoC/lib/tinyio` submodule.

## Cores and tests

| Core | Verilator | xsim |
|-|-|-|
| `CORE_IBEX`, `CORE_CV32E40P`, `CORE_PICORV32` | yes | yes |
| `CORE_CV64A6` | yes | no: `xelab` crashes while elaborating CVA6 |
| `CORE_MICROBLAZEV_RV32`, `CORE_DUAL_MICROBLAZEV_RV32`, `CORE_MICROBLAZEV_RV64` | no: their netlists are encrypted | yes |
| `CORE_CV64A6_ARA` | no: its IP is of the HPC profile (TODO218) | no |

`make sim` errors out on a "no".

| Test | Limits |
|-|-|
| `hello_world`, `echo` | |
| `interrupts` | not on picorv32 (no standard interrupt CSRs); shorter timer periods than on the FPGA |
| `xlnx_cdma_examples` | RV32 only; one round |
| `Zalrsc_test` | not simulated: it works on the DDR4 of the HPC profile (TODO218) |

The UART runs at the baud rate of the uartlite `config.tcl` (9600 baud, about 1 ms per
character), which sets the length of a run. cv32e40p on Verilator: `hello_world` 90 s, `echo`
5 minutes, `interrupts` 1.5 hours, `xlnx_cdma_examples` 2.5 hours. `hello_world` on xsim: 12
minutes.

| Variable | Default | |
|-|-|-|
| `SIM_MAX_CYCLES` | 32000 UART bit periods | Cap of a run, in cycles of the main clock. A run ends as soon as the golden is matched |
| `VL_THREADS` | 1 | Evaluation threads of the Verilator model |

## How it works

The DUT is `simplyv` built with `VERIFICATION` (`simplyv_sim_wrapper.sv`). The testbench takes
the place of clk_wiz, the VIO and JTAG2AXI: it drives the four clocks, the PLL lock and the core
reset, and loads the program through the AXI port of `sys_master`.

| | Verilator | xsim |
|-|-|-|
| Testbench | `verilator/tb/simplyv/simplyv_tb.cpp` | `xsim/tb/simplyv/simplyv_tb.sv` |
| AXI master VIP | `verilator/vip/axi_master.cpp` | Xilinx AXI VIP |
| UART VIP | `verilator/vip/uart.cpp` | in the testbench |
| Xilinx primitives | copy of the Vivado unisims with the `=== 1'bz` checks folded | `unisims_ver` |

`make sim` runs three steps:

1. The units are fetched and the IPs of the DUT are built, as `make units` and `make ips` do.
   The first run is therefore slower.
2. `scripts/sim_flist.py` writes the filelist, `build/simplyv.f`.
3. The example is built. The testbench writes it to BRAM_0, releases the core and compares the
   UART output with `stimuli/golden/<TEST>.uart.golden` (`[EMB] PASS` or `[EMB] FAIL`).
   `stimuli/<TEST>.in`, if present, is sent on the UART.

## Filelist

`scripts/sim_flist.py` reads the IP builds (`hw/xilinx/ips/*/<ip>/build`) and lists:

- **Custom IPs**: the fileset Vivado packaged for each one. The units share names
  (`custom_top_wrapper`, two versions of `axi_pkg`), so each fileset is copied to `build/<ip>/`
  with the IP name in front of its modules, packages, interfaces, macros and files.
- **Xilinx IPs**: the funcsim netlist. Verilator does not read an encrypted netlist: it takes
  the Verilog behavioural sources of the same build.
- **SoC**: `hw/xilinx/rtl/` and `simplyv_sim_wrapper.sv`.

Every file comes after the packages it references.

To extend it:

- A new custom IP in the DUT: add it to `SIM_UNITS` in `hw/xilinx/make/sim.mk`.
- A new Xilinx IP: nothing, the IPs are the ones of `IP_LIST`. If its netlist is encrypted and
  its behavioural sources are VHDL, it does not run on Verilator.
- A new simulator: pass `--encrypted` if it reads the encrypted netlists.

## Crossbar benches

    make -C hw/xilinx sim_xsim_xbar [XBAR_IMPL=CUSTOM]

xsim benches of the MBUS and PBUS crossbars with the Xilinx AXI VIP, one directory per IP:
`xsim/tb/mbus_xbar/` and `xsim/tb/pbus_xbar/` (`sim_xsim_mbus_xbar` and `sim_xsim_pbus_xbar`
run one). Each crossbar IP is rebuilt first if its `config.tcl` changed.

## Local CI

    PYTHON=<python of the config flow env> bash hw/xilinx/sim/ci/run_ci.sh

The unit tests of the config flow, then `hello_world` and `echo` on Verilator: every core with
the Xilinx crossbar, ibex with the custom one too. `SIM_CI_FULL=1` adds `interrupts` and
`xlnx_cdma_examples`, which take hours. The script configures the SoC for the 32-bit cores,
then for the 64-bit ones, and ends with a plain `make config`. xsim is not in CI.

# SoC Simulation

The embedded SoC, as it is configured, runs on two backends, selected with `BACKEND`:

    make sim TEST=hello_world                  # Verilator (default), from the repo root
    BACKEND=xsim make sim TEST=hello_world     # Vivado xsim

Only the embedded profile is simulated: `make sim` errors out with `SIMPLYV_PROFILE=hpc`
([TODO218](https://github.com/HiSA-Team/Simply-V/issues/218): HPC flow).

The DUT is the Simply-V RTL with the `VERIFICATION` seam (`simplyv_sim_wrapper.sv`): the
testbench drives the clocks, the PLL lock and the core reset (in place of clk_wiz and the VIO),
and loads the program through the AXI port of `sys_master` (in place of JTAG2AXI).

The Xilinx IPs come from their `make ips` builds, so Vivado is needed on both backends. xsim
compiles the funcsim netlist of every IP. Verilator cannot read the encrypted netlists: an IP
with one (the BRAMs, the clock converters and `xlnx_axi_dwidth_64_to_32_converter`) is compiled
from the behavioural sources of the same build, with the Xilinx behavioural FIFO model in place
of the encrypted `fifo_generator` top. The versioned names of the Xilinx libraries, modules and
files are found by wildcard.

The custom IPs of the DUT (the core, `custom_axi_from_mem`, `custom_clint`, `custom_rv_plic` and
the debug module of `XLEN`) are compiled from the filesets Vivado packaged for them in their
`make ips` builds, never from `hw/units/`. Each custom IP is an isolated code base:
`scripts/sim_flist.py` copies its fileset to `build/<ip>/` with every module, package,
interface, macro and header file the unit defines prefixed with the IP name, so that two units
never share a name. The headers and the package of the SoC are compiled once, from the tree.

| | Verilator | xsim |
|-|-|-|
| Testbench | `verilator/tb/simplyv/simplyv_tb.cpp` | `xsim/tb/simplyv/simplyv_tb.sv` |
| AXI master VIP | `verilator/vip/axi_master.cpp` | Xilinx AXI VIP |
| UART VIP | `verilator/vip/uart.cpp` | in the testbench |
| Xilinx primitives | the unisims of Vivado, copied with the `=== 1'bz` checks folded | `unisims_ver` |

## Flow

`make sim` builds what is out of date and runs `TEST`:

1. The unit sources are fetched (`make units`) and the IPs of the DUT are built, as `make ips`
   does: the Xilinx ones of the profile and the custom ones of the selected core. The first run
   is therefore slower.
2. `scripts/sim_flist.py` writes the prefixed copies of the custom IPs and `build/simplyv.f`,
   the filelist of the backend.
3. The example is built, and the testbench holds the core in reset, writes the binary to BRAM_0
   with the word writes of `load_binary`, releases the core and compares the UART output with
   `stimuli/golden/<TEST>.uart.golden` (`[EMB] PASS`/`[EMB] FAIL`). `stimuli/<TEST>.in`, if
   present, is sent on the UART after the firmware prompt.

Nothing is regenerated: the configuration is the one of `make config`. As in the other flows,
a variable of `hw/xilinx/make/config.mk` can be overridden from the environment for one run:

    CORE_SELECTOR=CORE_IBEX XBAR_IMPL=CUSTOM make sim TEST=echo

The core must have the configured `XLEN`: another `XLEN` is another configuration
(`config/configs/common/config_system.csv`, then `make config`).

## Cores and tests

Tests: `hello_world`, `echo`, `interrupts` (shorter timer periods in simulation) and
`xlnx_cdma_examples` (one round; RV32 only). picorv32 has no standard interrupt CSRs, so
`interrupts` does not run on it. `Zalrsc_test` works on the DDR4 of the HPC profile
(TODO218).

| Core | Verilator | xsim |
|-|-|-|
| `CORE_IBEX`, `CORE_CV32E40P` | yes | yes |
| `CORE_PICORV32` | yes | [#219](https://github.com/HiSA-Team/Simply-V/issues/219) |
| `CORE_CV64A6` | yes | no: `xelab` crashes while elaborating CVA6 |
| `CORE_CV64A6_ARA` | no: its IP is of the HPC profile (TODO218) | no |
| `CORE_MICROBLAZEV_RV32`, `CORE_DUAL_MICROBLAZEV_RV32`, `CORE_MICROBLAZEV_RV64` | no: their netlists are encrypted | yes |

`make sim` errors out on a core and backend marked "no".

A MicroBlaze-V core takes its reset from its debug module, from the debugger on the FPGA: the
xsim testbench drives that reset with the core reset.

The testbench drives the four clocks of the SoC (10, 20, 50 and 100 MHz), so every clock
domain of the configuration runs at its frequency. The run length is set by the characters the
firmware prints, 10 UART bit periods each: the UART VIPs take the bit period from the uartlite
`config.tcl` (9600 baud, about 1 ms per character). With cv32e40p on Verilator `hello_world`
takes about 90 s, `echo` 5 minutes, `interrupts` 1.5 hours and `xlnx_cdma_examples` 2.5 hours;
`hello_world` on xsim takes 12 minutes.

| Variable | Default | |
|-|-|-|
| `SIM_MAX_CYCLES` | 32000 UART bit periods | Cap of a run, in cycles of the main clock from the core reset release. A run ends as soon as the golden is matched |
| `VL_THREADS` | 1 | Evaluation threads of the Verilator model |

Prerequisites: Vivado, Verilator 5, the `riscv32-unknown-elf-*` and `riscv64-unknown-elf-*`
toolchains and Python 3 (`PYTHON=...`) on `PATH`, and the `sw/SoC/lib/tinyio` submodule.

## Crossbar benches

    make -C hw/xilinx sim_xsim_xbar [XBAR_IMPL=CUSTOM]

xsim benches of the MBUS and PBUS crossbars with the Xilinx AXI VIP, one directory per IP:
`xsim/tb/mbus_xbar/` and `xsim/tb/pbus_xbar/` (`sim_xsim_mbus_xbar` and `sim_xsim_pbus_xbar`
run one). Each crossbar IP is rebuilt first if its `config.tcl` changed.

## Local CI

    PYTHON=<python of the config flow env> bash hw/xilinx/sim/ci/run_ci.sh

pytest, then Verilator: every core with the Xilinx crossbar and ibex with the custom one, on
`hello_world` and `echo`. `SIM_CI_FULL=1` adds the tests that take hours, `interrupts` and
`xlnx_cdma_examples`. The script configures the SoC for the
32-bit cores, then for the 64-bit ones, and ends with a plain `make config`. xsim is not in CI.

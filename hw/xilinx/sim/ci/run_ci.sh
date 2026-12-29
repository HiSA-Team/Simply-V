#!/usr/bin/env bash
# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description: local CI. Unit tests of the config flow and of the filelist script, then the
#              embedded SoC tests on Verilator: every core with the Xilinx crossbar, ibex
#              with the custom one too. The SoC is configured for the 32-bit cores, then
#              for the 64-bit ones, from copies of config_system.csv; a plain make config
#              ends the run.
#              hello_world and echo by default. SIM_CI_FULL=1 adds the tests that take
#              hours at the configured UART baud rate, interrupts and xlnx_cdma_examples.
#              The 64-bit cores skip xlnx_cdma_examples (RV32-only firmware) and
#              picorv32 skips interrupts (no standard interrupt CSRs).
set -euo pipefail

: "${SIMPLYV_ROOT_DIR:?source settings.sh first}"
cd "${SIMPLYV_ROOT_DIR}"
: "${PYTHON:?set PYTHON to the python of the config flow env}"
export PYTHON

echo "== [CI] config flow unit tests =="
(cd config/simply_config && "${PYTHON}" -m pytest -q tests)
echo "== [CI] filelist script unit tests =="
(cd hw/xilinx/sim/scripts && "${PYTHON}" -m pytest -q tests)

if [ "${SIM_CI_FULL:-0}" = 1 ]; then
  all="hello_world echo interrupts xlnx_cdma_examples"
  rv64="hello_world echo interrupts"
  pico="hello_world echo xlnx_cdma_examples"
else
  all="hello_world echo"
  rv64="${all}"
  pico="${all}"
fi
system_csv=config/configs/common/config_system.csv
ci_csv=hw/xilinx/sim/build/config_system.csv
mkdir -p hw/xilinx/sim/build

# make config for XLEN $1 and core $2
configure() {
  echo "== [CI] make config XLEN=$1 =="
  sed -e "s/^XLEN.*/XLEN,$1/" -e "s/^CORE_SELECTOR.*/CORE_SELECTOR,$2/" "${system_csv}" > "${ci_csv}"
  INPUT_SYSTEM_CSV="${SIMPLYV_ROOT_DIR}/${ci_csv}" make config
}
run() {
  echo "== [CI] CORE_SELECTOR=$1 XBAR_IMPL=$2 TEST=$3 =="
  CORE_SELECTOR="$1" XBAR_IMPL="$2" make sim TEST="$3"
}

configure 32 CORE_IBEX
for t in $all; do run CORE_IBEX XILINX "$t"; done
for t in $all; do run CORE_IBEX CUSTOM "$t"; done
for t in $all; do run CORE_CV32E40P XILINX "$t"; done
for t in $pico; do run CORE_PICORV32 XILINX "$t"; done

configure 64 CORE_CV64A6
for t in $rv64; do run CORE_CV64A6 XILINX "$t"; done

make config
echo "[CI] ALL PASS"

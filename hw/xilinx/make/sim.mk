# Description: Make target for simulation
# SoC simulation (make sim BACKEND=verilator|xsim TEST=<example>): see hw/xilinx/sim/README.md

XILINX_SIM_ROOT      := ${XILINX_ROOT}/sim
XILINX_SIM_BUILD_DIR := ${XILINX_SIM_ROOT}/build

sim_compile_simlib:
	${XILINX_VIVADO_BATCH} -source ${XILINX_SIM_TCL_ROOT}/compile_simlib.tcl

sim_export_%: ${XILINX_IPS_ROOT}/%/questa/compile.do
${XILINX_IPS_ROOT}/%/questa/compile.do: ${XILINX_SIM_IP_ROOT}
	cd ${XILINX_SIMLIB_PATH}; \
	VIVADO_PROJECT=${XILINX_IPS_ROOT}/$*/build/$*.xpr \
	${XILINX_VIVADO_BATCH} -source ${XILINX_SIM_TCL_ROOT}/export_simulation.tcl

${XILINX_SIM_IP_ROOT}/ips:
	mkdir -p $@

#######################
# Embedded SoC: setup #
#######################

BACKEND ?= verilator
TEST    ?= hello_world
# Core override for one run (e.g. CI): CORE=ibex|cv32e40p|picorv32|cv64a6|cv64a6_ara
CORE    ?=
CORE_SELECTOR_ibex       := CORE_IBEX
CORE_SELECTOR_cv32e40p   := CORE_CV32E40P
CORE_SELECTOR_picorv32   := CORE_PICORV32
CORE_SELECTOR_cv64a6     := CORE_CV64A6
CORE_SELECTOR_cv64a6_ara := CORE_CV64A6_ARA
PYTHON ?= python3

# Xilinx IPs of the DUT as netlists: the embedded xlnx_* without the ones the VERIFICATION seam
# removes (JTAG2AXI, VIO, clk_wiz), the clock converters (single clock in simulation), the
# 64-to-32 dwidth converter (64-bit SoCs only, from its plaintext sources: see sim_ips) and the
# IPs of the MicroBlaze-V cores, which are not simulated (the cores, their debug modules and
# the AXI-Lite to AXI4 converter in rv_socket). They are not built: never instantiated in the
# simulated design
SIM_IP_LIST := $(filter-out xlnx_jtag_axi xlnx_vio xlnx_clk_wiz xlnx_axi_d%_clock_converter \
	xlnx_axi_dwidth_64_to_32_converter xlnx_axilite_to_axi4_d32_converter xlnx_microblazev_rv% \
	xlnx_microblaze_debug_module_v xlnx_dual_microblaze_debug_module_v, \
	$(filter xlnx_%,${IP_LIST}))

# Custom IPs of the DUT, from the config: the core, the SoC units and the debug module, included
# for every core as in synthesis: rv_socket instantiates it where the core supports it. Only
# the one of XLEN: the other is never instantiated. Each one is simulated from the fileset
# Vivado packaged for it, with its names prefixed with the IP name (config_sim)
SIM_CORE_UNIT := $(strip $(foreach c,ibex cv32e40p picorv32 cv64a6 cv64a6_ara,$(if $(filter ${CORE_SELECTOR_$(c)},${CORE_SELECTOR}),custom_$(c))))
SIM_UNITS     := ${SIM_CORE_UNIT} custom_axi_from_mem custom_clint custom_rv_plic custom_rv${XLEN}_dbg_bscane

# Two makes: the first regenerates the config from the CSVs with the simulation overlay, the
# second re-reads config.mk. The tracked files the regen rewrites are saved before and
# restored at the end, also on INT/TERM/HUP; a backup left by a killed run is restored first.
# ips/<ip>.tcl holds the config.tcl the IP was built from: sim_ip_sync aligns the config.tcl
# mtime to the stamp, so an IP is rebuilt only if its config changed (also when switching
# sim/FPGA). The copy is trusted only if not older than the stamp, which a build that does
# not write it (e.g. an older branch) touches.
SIM_CFG_FILES  := hw/xilinx/make/config.mk sw/SoC/common/config.mk sw/SoC/lib/simplyv/inc/simplyv_conf.h \
	$(patsubst ${SIMPLYV_ROOT_DIR}/%,%,$(wildcard ${SIMPLYV_ROOT_DIR}/sw/SoC/common/ld/*.ld \
	${XILINX_ROOT}/rtl/generated/*/*.svinc ${XILINX_IPS_ROOT}/*/*/config.tcl))
SIM_CFG_BACKUP := ${XILINX_SIM_BUILD_DIR}/config_backup.tar
SIM_LOCK       := ${XILINX_SIM_BUILD_DIR}/sim.lock
MAX_VIVADO_INSTANCES ?= 4
sim_ip_sync = for c in ${XILINX_IPS_ROOT}/*/xlnx_*/config.tcl; do \
	s=${XILINX_ROOT}/ips/$$(basename $$(dirname $$c)).xci; t=$${s%.xci}.tcl; \
	[ -f $$s ] && [ -f $$t ] || continue; \
	if ! [ $$s -nt $$t ] && sed '1{/^. XILINX_PART_NUMBER /d}' $$t | cmp -s $$c -; then touch -r $$s $$c; else touch $$c; fi; done
sim:
	@[ "${SIMPLYV_PROFILE}" = embedded ] || { echo "[sim] SIMPLYV_PROFILE=${SIMPLYV_PROFILE}: only the embedded profile is simulated"; exit 1; }
	@[ -f ${TEST_GOLDEN} ] || { echo "[sim] unknown TEST=${TEST}: no ${TEST_GOLDEN}"; exit 1; }
	mkdir -p ${XILINX_SIM_BUILD_DIR}
	exec 9>${SIM_LOCK}; \
	flock -n 9 || { echo "[sim] another sim is running in this checkout"; exit 1; }; \
	restore() { tar -C ${SIMPLYV_ROOT_DIR} -xf ${SIM_CFG_BACKUP} && rm -f ${SIM_CFG_BACKUP} && ${sim_ip_sync}; }; \
	if [ -f ${SIM_CFG_BACKUP} ]; then \
		echo "[sim] restoring the config saved by an interrupted run"; restore || exit 1; fi; \
	tar -C ${SIMPLYV_ROOT_DIR} -cf ${SIM_CFG_BACKUP}.tmp ${SIM_CFG_FILES} || exit 1; \
	mv ${SIM_CFG_BACKUP}.tmp ${SIM_CFG_BACKUP}; \
	trap restore EXIT; \
	trap 'exit 130' INT; \
	trap 'exit 143' TERM; \
	trap 'exit 129' HUP; \
	${MAKE} sim_config_regen && ${sim_ip_sync} && ${MAKE} sim_units_check && \
	${MAKE} -j ${MAX_VIVADO_INSTANCES} sim_ips && ${MAKE} sim_config_flist && ${MAKE} sim_${BACKEND}

# The custom IPs of the regenerated config are packaged from the fetched sources of their units
sim_units_check:
	@[ -n "${SIM_CORE_UNIT}" ] || { echo "[sim] ${CORE_SELECTOR} has no simulation cone"; exit 1; }
	@for u in ${SIM_UNITS}; do \
		[ -d ${HW_UNITS_ROOT}/$$u/rtl ] || { echo "[sim] $$u has no rtl/: run make units first"; exit 1; }; done

# IPs of the regenerated config: the Xilinx netlists, the custom IPs and, on the 64-bit SoCs,
# the 64-to-32 dwidth converter
sim_ips: $(addprefix ips/,$(addsuffix .xci,${SIM_IP_LIST} ${SIM_UNITS} $(if $(filter 64,${XLEN}),xlnx_axi_dwidth_64_to_32_converter)))

# Simulation overlay on the user CSVs: every MBUS slave on the main clock (one clock in
# simulation, no PBUS clock converter), plus the CORE= and XBAR_IMPL= overrides. CORE= also
# sets what sys_parser requires: VIO_RESETN_DEFAULT=0 on picorv32, the XLEN of the core and
# PHYSICAL_ADDR_WIDTH=32 on the 32-bit cores
SIM_SYSTEM_CSV := ${XILINX_SIM_BUILD_DIR}/config_system.csv
comma := ,
SIM_MBUS_CSV   := ${XILINX_SIM_BUILD_DIR}/config_mbus.csv
# The uartlite runs at SIM_UART_BAUD, the highest baud rate within the 3% error the IP accepts
# at 20 MHz: the simulation length is bound by the characters the firmware prints
SIM_UART_TCL   := ${XILINX_IPS_ROOT}/embedded/xlnx_axi_uartlite/config.tcl
SIM_UART_BAUD  ?= 128000
sim_config_regen:
	sed -e '$(if ${CORE},s/^CORE_SELECTOR.*/CORE_SELECTOR$(comma)${CORE_SELECTOR_${CORE}}/)' \
		-e '$(if $(filter command line,$(origin XBAR_IMPL)),s/^XBAR_IMPL.*/XBAR_IMPL$(comma)${XBAR_IMPL}/)' \
		-e '$(if $(filter picorv32,${CORE}),s/^VIO_RESETN_DEFAULT.*/VIO_RESETN_DEFAULT$(comma)0/)' \
		-e '$(if $(filter cv64a6 cv64a6_ara,${CORE}),s/^XLEN.*/XLEN$(comma)64/)' \
		-e '$(if $(filter ibex cv32e40p picorv32,${CORE}),s/^XLEN.*/XLEN$(comma)32/)' \
		-e '$(if $(filter ibex cv32e40p picorv32,${CORE}),s/^PHYSICAL_ADDR_WIDTH.*/PHYSICAL_ADDR_WIDTH$(comma)32/)' \
		${CONFIG_ROOT}/configs/common/config_system.csv > ${SIM_SYSTEM_CSV}
	sed "/^RANGE_CLOCK_DOMAINS/s/MBUS_[0-9]*/$$(sed -n 's/^MAIN_CLOCK_DOMAIN, *//p' ${SIM_SYSTEM_CSV})/g" \
		${CONFIG_ROOT}/configs/${SIMPLYV_PROFILE}/config_mbus.csv > ${SIM_MBUS_CSV}
	${MAKE} -C ${CONFIG_ROOT} config_mbus config_pbus config_sw config_xilinx PYTHON=${PYTHON} \
		INPUT_SYSTEM_CSV=${SIM_SYSTEM_CSV} INPUT_MBUS_CSV=${SIM_MBUS_CSV}
	sed -i 's/C_BAUDRATE {[0-9]*}/C_BAUDRATE {${SIM_UART_BAUD}}/' ${SIM_UART_TCL}

# Filelist of the regenerated config, after the IP builds: config_sim reads the sources of the
# custom IPs and of the dwidth converter from their builds. SIM_MACROS: the macros the two
# backends define, which keep their name in the prefixed custom IPs
sim_config_flist:
	${MAKE} -C ${CONFIG_ROOT} config_sim PYTHON=${PYTHON} \
		INPUT_SYSTEM_CSV=${SIM_SYSTEM_CSV} INPUT_MBUS_CSV=${SIM_MBUS_CSV} SIM_IPS="${SIM_IP_LIST}" \
		SIM_UNITS="${SIM_UNITS}" \
		SIM_MACROS="$(foreach d,${SIM_DEFINES} VERILATOR SYNTHESIS,$(firstword $(subst =, ,$(d))))"

# Patched unisims for Verilator: the `=== 1'bz` input checks become constants
SIM_UNISIMS_DIR := ${XILINX_SIM_BUILD_DIR}/unisims
${SIM_UNISIMS_DIR}:
	mkdir -p $@
	for f in ${XSIM_ROOT}/data/verilog/src/unisims/*.v ${XSIM_ROOT}/data/verilog/src/retarget/*.v; do \
		sed -E -e "s/\b[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])? *=== *1'bz/1'b0/g" \
			-e "s/\b[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])? *!== *1'bz/1'b1/g" $$f > $@/$$(basename $$f); \
	done

# Program and golden of TEST: sw/SoC/examples/<TEST>, stimuli/golden/<TEST>.uart.golden and the
# optional UART input stimuli/<TEST>.in. Shorter timer periods and one CDMA round in simulation.
TEST_PROG_DIR := ${SIMPLYV_ROOT_DIR}/sw/SoC/examples/${TEST}
TEST_BIN      := ${TEST_PROG_DIR}/bin/${TEST}.bin
TEST_GOLDEN   := ${XILINX_SIM_ROOT}/stimuli/golden/${TEST}.uart.golden
TEST_STIM     := $(wildcard ${XILINX_SIM_ROOT}/stimuli/${TEST}.in)
TEST_EXTRA_MACROS_interrupts         := -DTIM0_COUNT_US=500u -DSLEEP_US=200u
TEST_EXTRA_MACROS_xlnx_cdma_examples := -DNUM_ROUNDS=1u
# Rebuilt on every run, libs included, for the core of this run: XLEN, and on picorv32 no
# RVC and no interrupt CSRs in startup.s
TEST_SW_FLAGS := XLEN=${XLEN} $(if $(filter CORE_PICORV32,${CORE_SELECTOR}),C_EXTENSION=N)
${TEST_BIN}: FORCE
	for d in ${TEST_PROG_DIR} ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/tinyio ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/simplyv; do \
		${MAKE} -C $$d clean; done
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/tinyio ${TEST_SW_FLAGS}
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/simplyv ${TEST_SW_FLAGS}
	${MAKE} -C ${TEST_PROG_DIR} bin/${TEST}.bin PROGRAM_NAME=${TEST} EXTRA_MACROS="${TEST_EXTRA_MACROS_${TEST}}" \
		${TEST_SW_FLAGS} $(if $(filter CORE_PICORV32,${CORE_SELECTOR}),EXTRA_ASFLAGS=-Wa$(comma)--defsym$(comma)CORE_PICORV32=1)

# Uartlite bit period in ticks of its clock, from its config.tcl: 16x oversampling with the
# divider rounded as the IP does (CALC_RATIO). Expanded only by the sim recipes
SIM_UART_CFG = $(shell sed -n 's/.*CONFIG.$(1) {\([0-9]*\)}.*/\1/p' ${SIM_UART_TCL})
SIM_UART_FREQ = $(call SIM_UART_CFG,C_S_AXI_ACLK_FREQ_HZ)
SIM_UART_RATE = $(call SIM_UART_CFG,C_BAUDRATE)
SIM_UART_CYCLES_PER_BIT = $(shell echo $$(( 16 * ((${SIM_UART_FREQ} + 8 * ${SIM_UART_RATE} - 1) / (16 * ${SIM_UART_RATE})) )))
# Cycle cap of a run after the load, which ends as soon as the golden is matched: 32000 bit
# periods, twice the longest test (xlnx_cdma_examples, UART bound: 10 bit periods per character)
SIM_MAX_CYCLES ?= $(shell echo $$(( 32000 * ${SIM_UART_CYCLES_PER_BIT} )))

SIM_FLIST   := ${XILINX_SIM_ROOT}/generated/simplyv.f
SIM_DEFINES := EMBEDDED=1 VERIFICATION ASSERTS_OFF XBAR_IMPL=XBAR_${XBAR_IMPL} PBUS_ID_WIDTH=${MBUS_ID_WIDTH} \
	$(foreach v,MBUS_DATA_WIDTH MBUS_ADDR_WIDTH MBUS_ID_WIDTH MBUS_NUM_SI MBUS_NUM_MI PBUS_NUM_SI PBUS_NUM_MI \
	HBUS_NUM_SI HBUS_NUM_MI HBUS_ID_WIDTH CORE_SELECTOR MAIN_CLOCK_FREQ_MHZ,$(v)=${$(v)}) \
	$(foreach d,${RANGE_CLOCK_DOMAINS},$(d)=$(d))
# BRAM behavioural models read their .mif from the working directory
SIM_MIFS    := $(foreach b,0 1,${XILINX_IPS_ROOT}/common/xlnx_bram_$(b)/build/xlnx_bram_$(b)_prj.gen/sources_1/ip/xlnx_bram_$(b)/xlnx_bram_$(b).mif)

###########################
# Embedded SoC: Verilator #
###########################

# One build per core and crossbar; the netlists need glbl and the patched unisims; Ara's
# tc_sram needs xpm_memory. The 0/1-only LUT/FF models of verilator/prims come first in the
# search path: not needed to compile, but the build is 5 times faster and the run 10 times
# faster than with the unisims LUT and FDRE/FDSE (measured in sim/README.md).
# A duplicate module is an error: the custom IPs share no name (config_sim)
VL_DIR     := ${XILINX_SIM_BUILD_DIR}/verilator/${CORE_SELECTOR}_${XBAR_IMPL}
# Evaluation threads: one is the fastest on the 32-bit cores
VL_THREADS ?= 1
# Ara's simd_mul hits an internal error of the DFG optimiser (Verilator 5.051)
VL_FLAGS   := $(if $(filter CORE_CV64A6_ARA,${CORE_SELECTOR}),-fno-dfg)
sim_verilator: ${TEST_BIN} ${SIM_UNISIMS_DIR}
	mkdir -p ${VL_DIR}
	verilator --cc --exe --build -j 0 -O3 --no-timing --threads ${VL_THREADS} ${VL_FLAGS} -Mdir ${VL_DIR} \
		-Wno-fatal -Werror-MODDUP -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-TIMESCALEMOD \
		-Wno-IEEEMAYDEPRECATE -Wno-SPECIFYIGN -Wno-STMTDLY -Wno-COMBDLY -Wno-UNOPTFLAT -Wno-ENUMVALUE \
		$(addprefix +define+,${SIM_DEFINES}) --top-module simplyv_sim_wrapper \
		${XILINX_SIM_ROOT}/verilator/xlnx_axi_dwidth_64_to_32_converter.vlt \
		${XILINX_SIM_ROOT}/verilator/custom_cv64a6.vlt -f ${SIM_FLIST} \
		${XSIM_ROOT}/data/verilog/src/glbl.v ${XSIM_ROOT}/data/ip/xpm/xpm_cdc/hdl/xpm_cdc.sv \
		$(if $(filter CORE_CV64A6_ARA,${CORE_SELECTOR}),${XSIM_ROOT}/data/ip/xpm/xpm_memory/hdl/xpm_memory.sv) \
		-y ${XILINX_SIM_ROOT}/verilator/prims -y ${SIM_UNISIMS_DIR} \
		${XILINX_SIM_ROOT}/verilator/tb/simplyv/simplyv_tb.cpp -CFLAGS "-I${XILINX_SIM_ROOT}/verilator/vip \
		-DSIM_UART_CYCLES_PER_BIT=${SIM_UART_CYCLES_PER_BIT} -DSIM_MAX_CYCLES=${SIM_MAX_CYCLES}L"
	cp ${SIM_MIFS} ${VL_DIR}
	cd ${VL_DIR} && ./Vsimplyv_sim_wrapper +BIN=${TEST_BIN} $(addprefix +STIMULUS=,${TEST_STIM}) ${TEST_GOLDEN}

######################
# Embedded SoC: xsim #
######################

# Same filelist (incdirs as xvlog options), the netlists' unisims precompiled with Vivado.
# The units hide the assertions xsim does not support behind VERILATOR/SYNTHESIS: with
# VERILATOR the wrapper also instantiates glbl, so the bench is the only top
XS_DIR := ${XILINX_SIM_BUILD_DIR}/xsim/simplyv
sim_xsim: ${TEST_BIN}
	mkdir -p ${XS_DIR}
	cp ${SIM_MIFS} ${XS_DIR}
	sed -e '/^#/d' -e 's/^+incdir+/-i /' ${SIM_FLIST} > ${XS_DIR}/simplyv.f
	cd ${XS_DIR} && ${XSIM_ENV} xvlog -sv ${XSIM_LIBS} $(addprefix -d ,${SIM_DEFINES} VERILATOR SYNTHESIS) \
		-d SIM_UART_CYCLES_PER_BIT=${SIM_UART_CYCLES_PER_BIT} -d SIM_MAX_CYCLES=${SIM_MAX_CYCLES} \
		-f simplyv.f ${XSIM_ROOT}/data/verilog/src/glbl.v ${XILINX_SIM_ROOT}/xsim/tb/simplyv/simplyv_tb.sv
	cd ${XS_DIR} && ${XSIM_ENV} xelab ${XSIM_LIBS} -L xpm -timescale 1ns/1ps -s simplyv simplyv_tb
	cd ${XS_DIR} && ${XSIM_ENV} xsim simplyv -R --log simplyv.log -testplusarg BIN=${TEST_BIN} \
		-testplusarg GOLDEN=${TEST_GOLDEN} $(addprefix -testplusarg STIMULUS=,${TEST_STIM})
	grep -q '\[EMB\] PASS' ${XS_DIR}/simplyv.log

# Crossbar benches on xsim with the Xilinx AXI VIP, one directory per crossbar IP:
# sim_xsim_<bus>_xbar runs xsim/tb/<bus>_xbar/ on the <bus> crossbar, for XBAR_IMPL
# (e.g. make sim_xsim_xbar XBAR_IMPL=CUSTOM).
# The crossbar IP is rebuilt first if its config changed.
# TODO152: environment.mk redefines XILINX_VIVADO (xelab aborts on it): restore it for the xsim commands only
XSIM_ROOT      := $(abspath $(dir $(shell which xsim 2>/dev/null))/..)
XSIM_ENV       := XILINX_VIVADO=${XSIM_ROOT}
# AXI VIP library of the Vivado in use (axi_vip_v<version>): the benches take the name of
# its top module from AXI_VIP_TOP
XSIM_AXI_VIP   := $(notdir $(wildcard ${XSIM_ROOT}/data/xsim/ip/axi_vip_v*))
XSIM_LIBS      := -L xilinx_vip -L ${XSIM_AXI_VIP} -L unisims_ver
XSIM_DEFINES   := -d AXI_VIP_TOP=${XSIM_AXI_VIP}_top -d XBAR_IMPL=XBAR_${XBAR_IMPL} -d PBUS_ID_WIDTH=${MBUS_ID_WIDTH} \
	$(foreach v,MBUS_DATA_WIDTH MBUS_ADDR_WIDTH MBUS_ID_WIDTH MBUS_NUM_SI MBUS_NUM_MI PBUS_NUM_SI \
	PBUS_NUM_MI HBUS_NUM_SI HBUS_NUM_MI HBUS_ID_WIDTH CORE_SELECTOR,-d $(v)=${$(v)})
XSIM_XBAR_SRCS := ${XILINX_ROOT}/rtl/simplyv_pkg.sv ${XILINX_ROOT}/rtl/simplyv_axi_err_slv.sv \
	${XILINX_ROOT}/rtl/simplyv_axi_xbar.sv ${XILINX_ROOT}/rtl/simplyv_axilite_xbar.sv \
	${XSIM_ROOT}/data/verilog/src/glbl.v

sim_xsim_xbar: sim_xsim_mbus_xbar sim_xsim_pbus_xbar
sim_xsim_%_xbar: ips/xlnx_%_crossbar.xci
	${XSIM_ENV} xvlog -sv ${XSIM_LIBS} ${XSIM_DEFINES} \
		-i ${XILINX_ROOT}/rtl -i ${XILINX_ROOT}/rtl/headers ${XSIM_XBAR_SRCS} \
		${XILINX_IPS_ROOT}/common/xlnx_$*_crossbar/build/xlnx_$*_crossbar_prj.gen/sources_1/ip/xlnx_$*_crossbar/xlnx_$*_crossbar_sim_netlist.v \
		${XILINX_ROOT}/sim/xsim/tb/$*_xbar/$*_xbar_tb.sv
	${XSIM_ENV} xelab ${XSIM_LIBS} -timescale 1ns/1ps -s $*_xbar $*_xbar_tb glbl
	${XSIM_ENV} xsim $*_xbar -R --log $*_xbar.log
	grep -q 'XBAR\] .* PASS' $*_xbar.log && ! grep -qE 'ERROR|Error|Fatal|FATAL' $*_xbar.log

# PHONIES
.PHONY: sim_compile_simlib sim_xsim_xbar sim sim_units_check sim_ips sim_config_regen sim_config_flist sim_verilator sim_xsim FORCE

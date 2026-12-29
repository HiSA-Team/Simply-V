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
PYTHON  ?= python3

# The DUT is the SoC as it is configured. Its custom IPs: the core, if it has a unit, the SoC
# units and the debug module of XLEN. Each one is simulated from the fileset Vivado packaged
# for it, with its names prefixed with the IP name (sim_flist.py)
SIM_CORE_UNIT := $(filter custom_$(shell echo $(patsubst CORE_%,%,${CORE_SELECTOR}) | tr A-Z a-z),${IP_LIST})
SIM_UNITS     := ${SIM_CORE_UNIT} custom_axi_from_mem custom_clint custom_rv_plic custom_rv${XLEN}_dbg_bscane

# Its Xilinx IPs: the ones of the profile, without the ones the VERIFICATION seam removes
# (JTAG2AXI, VIO, clk_wiz) and, unless a MicroBlaze-V core is selected, the IPs of those cores
SIM_MBV_IPS := xlnx_microblazev_rv% xlnx_microblaze_debug_module_v xlnx_dual_microblaze_debug_module_v \
	xlnx_axilite_to_axi4_d32_converter
SIM_IP_LIST := $(filter-out xlnx_jtag_axi xlnx_vio xlnx_clk_wiz \
	$(if $(findstring MICROBLAZEV,${CORE_SELECTOR}),,${SIM_MBV_IPS}),$(filter xlnx_%,${IP_LIST}))

sim: sim_${BACKEND}

# Cores a backend does not simulate: Verilator does not read the encrypted netlists of
# MicroBlaze-V, xelab crashes on CVA6
SIM_UNSUPPORTED_verilator := CORE_MICROBLAZEV_RV32 CORE_DUAL_MICROBLAZEV_RV32 CORE_MICROBLAZEV_RV64
SIM_UNSUPPORTED_xsim      := CORE_CV64A6

sim_check:
	@[ "${SIMPLYV_PROFILE}" = embedded ] || { echo "[sim] SIMPLYV_PROFILE=${SIMPLYV_PROFILE}: only the embedded profile is simulated"; exit 1; }
	@[ -f ${TEST_GOLDEN} ] || { echo "[sim] unknown TEST=${TEST}: no ${TEST_GOLDEN}"; exit 1; }
	@[ -n "${SIM_CORE_UNIT}$(findstring MICROBLAZEV,${CORE_SELECTOR})" ] || { echo "[sim] ${CORE_SELECTOR}: not a core of the ${SIMPLYV_PROFILE} profile"; exit 1; }
	@[ -z "$(filter ${CORE_SELECTOR},${SIM_UNSUPPORTED_${BACKEND}})" ] || { echo "[sim] ${CORE_SELECTOR} does not run on BACKEND=${BACKEND}: see hw/xilinx/sim/README.md"; exit 1; }

# Filelist of the backend, from the builds of the IPs: xsim reads the encrypted netlists,
# Verilator does not. SIM_MACROS: the macros the simulators define, which keep their name in
# the prefixed custom IPs
SIM_FLIST  := ${XILINX_SIM_BUILD_DIR}/simplyv.f
SIM_MACROS  = $(foreach d,${SIM_DEFINES} VERILATOR SYNTHESIS,$(firstword $(subst =, ,$(d))))
sim_flist: sim_check $(addprefix ips/,$(addsuffix .xci,${SIM_IP_LIST} ${SIM_UNITS}))
	${PYTHON} ${XILINX_SIM_ROOT}/scripts/sim_flist.py --flist ${SIM_FLIST} --units "${SIM_UNITS}" \
		--ips "${SIM_IP_LIST}" --macros "${SIM_MACROS}" $(if $(filter xsim,${BACKEND}),--encrypted)

# Program and golden of TEST: sw/SoC/examples/<TEST>, stimuli/golden/<TEST>.uart.golden and the
# optional UART input stimuli/<TEST>.in. Shorter timer periods and one CDMA round in simulation.
TEST_PROG_DIR := ${SIMPLYV_ROOT_DIR}/sw/SoC/examples/${TEST}
TEST_BIN      := ${TEST_PROG_DIR}/bin/${TEST}.bin
TEST_GOLDEN   := ${XILINX_SIM_ROOT}/stimuli/golden/${TEST}.uart.golden
TEST_STIM     := $(wildcard ${XILINX_SIM_ROOT}/stimuli/${TEST}.in)
TEST_EXTRA_MACROS_interrupts         := -DTIM0_COUNT_US=500u -DSLEEP_US=200u
TEST_EXTRA_MACROS_xlnx_cdma_examples := -DNUM_ROUNDS=1u
# Rebuilt on every run, libs included, for the core of this run: on picorv32 no RVC and no
# interrupt CSRs in startup.s. tinyio takes XLEN from the command line, as in sw/SoC/Makefile
comma := ,
TEST_SW_FLAGS := $(if $(filter CORE_PICORV32,${CORE_SELECTOR}),C_EXTENSION=N EXTRA_ASFLAGS=-Wa$(comma)--defsym$(comma)CORE_PICORV32=1)
sim_sw: sim_check
	${MAKE} -C ${TEST_PROG_DIR} clean
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/tinyio clean
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/simplyv clean
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/tinyio XLEN=${XLEN} ${TEST_SW_FLAGS}
	${MAKE} -C ${SIMPLYV_ROOT_DIR}/sw/SoC/lib/simplyv ${TEST_SW_FLAGS}
	${MAKE} -C ${TEST_PROG_DIR} bin/${TEST}.bin PROGRAM_NAME=${TEST} EXTRA_MACROS="${TEST_EXTRA_MACROS_${TEST}}" ${TEST_SW_FLAGS}

# Uartlite bit period in ns, from its config.tcl: 16x oversampling of its clock with the
# divider rounded as the IP does (CALC_RATIO). Expanded only by the sim recipes
SIM_UART_TCL    := ${XILINX_IPS_ROOT}/embedded/xlnx_axi_uartlite/config.tcl
SIM_UART_CFG     = $(shell sed -n 's/.*CONFIG.$(1) {\([0-9]*\)}.*/\1/p' ${SIM_UART_TCL})
SIM_UART_FREQ    = $(call SIM_UART_CFG,C_S_AXI_ACLK_FREQ_HZ)
SIM_UART_RATE    = $(call SIM_UART_CFG,C_BAUDRATE)
SIM_UART_BIT_NS  = $(shell echo $$(( 16 * ((${SIM_UART_FREQ} + 8 * ${SIM_UART_RATE} - 1) / (16 * ${SIM_UART_RATE})) * (1000000000 / ${SIM_UART_FREQ}) )))
# Cap of a run after the load, in cycles of the main clock: 32000 UART bit periods, twice the
# longest test (xlnx_cdma_examples, UART bound: 10 bit periods per character). A run ends as
# soon as the golden is matched
SIM_MAX_CYCLES  ?= $(shell echo $$(( 32 * ${SIM_UART_BIT_NS} * ${MAIN_CLOCK_FREQ_MHZ} )))

SIM_DEFINES := EMBEDDED=1 VERIFICATION ASSERTS_OFF XBAR_IMPL=XBAR_${XBAR_IMPL} PBUS_ID_WIDTH=${MBUS_ID_WIDTH} \
	$(foreach v,MBUS_DATA_WIDTH MBUS_ADDR_WIDTH MBUS_ID_WIDTH MBUS_NUM_SI MBUS_NUM_MI PBUS_NUM_SI PBUS_NUM_MI \
	HBUS_NUM_SI HBUS_NUM_MI HBUS_ID_WIDTH CORE_SELECTOR MAIN_CLOCK_FREQ_MHZ,$(v)=${$(v)}) \
	$(foreach d,${RANGE_CLOCK_DOMAINS},$(d)=$(d))
# BRAM behavioural models read their .mif from the working directory
SIM_MIFS    := $(foreach b,0 1,${XILINX_IPS_ROOT}/common/xlnx_bram_$(b)/build/xlnx_bram_$(b)_prj.gen/sources_1/ip/xlnx_bram_$(b)/xlnx_bram_$(b).mif)

###########################
# Embedded SoC: Verilator #
###########################

# One build per core and crossbar; the netlists need glbl and the Xilinx primitives (unisims).
# A duplicate module is an error: the custom IPs share no name (sim_flist.py)
VL_DIR     := ${XILINX_SIM_BUILD_DIR}/verilator/${CORE_SELECTOR}_${XBAR_IMPL}
# Evaluation threads
VL_THREADS ?= 1
# Internal error of Verilator 5.051 in the gate optimiser (unisims LUT6) with these cores
VL_FLAGS   := $(if $(filter CORE_PICORV32 CORE_CV64A6,${CORE_SELECTOR}),-fno-gate)
# Copy of the Vivado unisims with the `=== 1'bz` input checks folded to constants: Verilator
# takes a net compared with 1'bz as a tristate and rejects the netlists. --bbox-unsup accepts
# them but with the checks true: an FDRE then ignores its CE
SIM_UNISIMS_DIR := ${XILINX_SIM_BUILD_DIR}/unisims
${SIM_UNISIMS_DIR}:
	mkdir -p $@
	for f in ${XSIM_ROOT}/data/verilog/src/unisims/*.v ${XSIM_ROOT}/data/verilog/src/retarget/*.v; do \
		sed -E -e "s/\b[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])? *=== *1'bz/1'b0/g" \
			-e "s/\b[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])? *!== *1'bz/1'b1/g" $$f > $@/$$(basename $$f); \
	done
sim_verilator: sim_flist sim_sw ${SIM_UNISIMS_DIR}
	mkdir -p ${VL_DIR}
	verilator --cc --exe --build -j 0 -O3 --no-timing --threads ${VL_THREADS} ${VL_FLAGS} -Mdir ${VL_DIR} \
		-Wno-fatal -Werror-MODDUP -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-TIMESCALEMOD \
		-Wno-IEEEMAYDEPRECATE -Wno-SPECIFYIGN -Wno-STMTDLY -Wno-COMBDLY -Wno-UNOPTFLAT -Wno-ENUMVALUE \
		$(addprefix +define+,${SIM_DEFINES}) --top-module simplyv_sim_wrapper \
		${XILINX_SIM_ROOT}/verilator/xlnx_ips.vlt \
		${XILINX_SIM_ROOT}/verilator/custom_cv64a6.vlt -f ${SIM_FLIST} \
		${XSIM_ROOT}/data/verilog/src/glbl.v ${XSIM_ROOT}/data/ip/xpm/xpm_cdc/hdl/xpm_cdc.sv \
		-y ${SIM_UNISIMS_DIR} \
		${XILINX_SIM_ROOT}/verilator/tb/simplyv/simplyv_tb.cpp ${XILINX_SIM_ROOT}/verilator/vip/axi_master.cpp \
		${XILINX_SIM_ROOT}/verilator/vip/uart.cpp -CFLAGS "-I${XILINX_SIM_ROOT}/verilator/vip \
		-DSIM_MAIN_CLOCK_MHZ=${MAIN_CLOCK_FREQ_MHZ} -DSIM_UART_BIT_NS=${SIM_UART_BIT_NS}L -DSIM_MAX_CYCLES=${SIM_MAX_CYCLES}L"
	cp ${SIM_MIFS} .
	${VL_DIR}/Vsimplyv_sim_wrapper +BIN=${TEST_BIN} $(addprefix +STIMULUS=,${TEST_STIM}) ${TEST_GOLDEN}

######################
# Embedded SoC: xsim #
######################

# Filelist with the incdirs as xvlog options, the unisims precompiled with Vivado. The units
# hide the assertions xsim does not support behind SYNTHESIS, but for one: the pulp axi
# sources of clint, rv_plic and the debug modules (axi_to_detailed_mem.sv) hide a
# `default disable iff` behind VERILATOR only, which is therefore defined
sim_xsim: sim_flist sim_sw
	sed 's/^+incdir+/-i /' ${SIM_FLIST} > ${XILINX_SIM_BUILD_DIR}/simplyv_xsim.f
	${XSIM_ENV} xvlog -sv ${XSIM_LIBS} $(addprefix -d ,${SIM_DEFINES} SYNTHESIS VERILATOR AXI_VIP_TOP=${XSIM_AXI_VIP}_top) \
		-d SIM_UART_BIT_NS=${SIM_UART_BIT_NS} -d SIM_MAX_CYCLES=${SIM_MAX_CYCLES} \
		-f ${XILINX_SIM_BUILD_DIR}/simplyv_xsim.f ${XSIM_ROOT}/data/verilog/src/glbl.v \
		${XILINX_SIM_ROOT}/xsim/tb/simplyv/simplyv_tb.sv
	${XSIM_ENV} xelab ${XSIM_LIBS} -L xpm -timescale 1ns/1ps -s simplyv simplyv_tb
	${XSIM_ENV} xsim simplyv -R --log simplyv.log -testplusarg BIN=${TEST_BIN} \
		-testplusarg GOLDEN=${TEST_GOLDEN} $(addprefix -testplusarg STIMULUS=,${TEST_STIM})
	grep -q '\[EMB\] PASS' simplyv.log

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
.PHONY: sim_compile_simlib sim_xsim_xbar sim sim_check sim_flist sim_sw sim_verilator sim_xsim

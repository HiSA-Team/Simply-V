# Author: Vincenzo Maisto <vincenzo.maisto2@unina.it>
# Author: Stefano Mercogliano <stefano.mercogliano@unina.it>
# Description: Make target to build Xilinx IPs and bitstream

# Build bitstream from scratch
bitstream: ips
	mkdir -p ${XILINX_PROJECT_REPORTS_DIR}
	cd ${XILINX_PROJECT_BUILD_DIR}; \
	${XILINX_VIVADO} -source ${XILINX_SYNTH_TCL_ROOT}/build_bitstream.tcl

# Generate ips
IP_NAMES ?= $(addprefix ips/, $(addsuffix .xci, ${IP_LIST}))
ips: ${IP_NAMES}

# Common recipe for building IPs
# ips/<ip>.tcl, written before the ips/<ip>.xci stamp, holds the part the IP was built for
# and a copy of the config.tcl it was built from. Both are removed first, so an
# interrupted build is redone
define build_ip
	rm -f $@ $(@:.xci=.tcl);                                 \
	mkdir -p ${IP_DIR}/build;                                \
	cd	   ${IP_DIR}/build;                                  \
	export IP_DIR=${IP_DIR};                                 \
	export IP_NAME=$(patsubst ips/%.xci,%,$@);               \
	export IP_PRJ_NAME=$${IP_NAME}_prj;                      \
	${XILINX_VIVADO}                                         \
		-source ${XILINX_IPS_ROOT}/common/tcl/pre_config.tcl \
		-source ${IP_DIR}/config.tcl                         \
		-source ${XILINX_IPS_ROOT}/common/tcl/post_config.tcl
	echo "# XILINX_PART_NUMBER ${XILINX_PART_NUMBER}" > $(@:.xci=.tcl)
	cat ${IP_DIR}/config.tcl >> $(@:.xci=.tcl)
	touch $@
endef

# An IP built for another part is rebuilt
$(patsubst %.tcl,%.xci,$(shell awk 'FNR == 1 && $$2 == "XILINX_PART_NUMBER" && $$3 != "${XILINX_PART_NUMBER}" {print FILENAME}' ips/*.tcl 2>/dev/null)): FORCE
FORCE:

# For Xilinx IPs
ips/xlnx_%.xci: IP_DIR=$(firstword $(shell find ${XILINX_IPS_ROOT} -name 'xlnx_$*'))
ips/xlnx_%.xci: ${XILINX_IPS_ROOT}/*/xlnx_%/config.tcl
#	Call common recepie
	$(build_ip)

# For custom IPs, also depend on RTL wrapper, on the headers packaged by custom_config.tcl
# and on the unit sources (the directory for added and deleted files)
ips/custom_%.xci: IP_DIR=$(firstword $(shell find ${XILINX_IPS_ROOT} -name 'custom_$*'))
ips/custom_%.xci: ${XILINX_IPS_ROOT}/*/custom_%/config.tcl ${HW_UNITS_ROOT}/custom_%/custom_top_wrapper.sv ${XILINX_ROOT}/rtl/headers/simplyv_axi.svh ${XILINX_ROOT}/rtl/headers/simplyv_mem.svh ${HW_UNITS_ROOT}/custom_%/rtl ${HW_UNITS_ROOT}/custom_%/rtl/*
#	Call common recepie
	$(build_ip)

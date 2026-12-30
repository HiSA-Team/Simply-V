#!/bin/bash
# Author: Vincenzo Maisto <vincenzo.maisto2@unina.it>
# Description:
# This script uses bender to download riscv-dbg and axi sources, and flattens them into the rtl/ directory

RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color
IP_NAME=$( basename $(dirname $( realpath ${BASH_SOURCE[0]} ) ))


# Create rtl dir
RTL_DIR=$(pwd)/rtl
mkdir ${RTL_DIR}

##############
# Bender.yml #
##############

# Move into assets dir
cd assets/

# Download Bender
BENDER_VERSION=0.29.1
printf "${YELLOW}[FETCH_SOURCES $IP_NAME] Download Bender ${BENDER_VERSION}${NC}\n"
curl --proto '=https' --tlsv1.2 https://pulp-platform.github.io/bender/init -sSf | sh	-s -- ${BENDER_VERSION}

# Download dependencies (specify Target RTL and FPGA)
printf "${YELLOW}[FETCH_SOURCES $IP_NAME] Resolve dependencies with Bender${NC}\n"
./bender checkout
BENDER_TARGETS="-t xilinx -t bscane"
./bender script flist ${BENDER_TARGETS} > rtl.flist

# Copy all RTL files into rtl dir
printf "${YELLOW}[FETCH_SOURCES $IP_NAME] Copy all sources into ${RTL_DIR}/${NC}\n" s
for rtl_file in $(cat rtl.flist) ; do
    cp $rtl_file ${RTL_DIR}
done;

# Add header files, not listed by bender
CLONE_DIR=.bender
cp $(find ${CLONE_DIR} -name typedef.svh) ${RTL_DIR}/
cp $(find ${CLONE_DIR} -name assertions.svh) ${RTL_DIR}/
cp $(find ${CLONE_DIR} -name registers.svh) ${RTL_DIR}/
cp $(find ${CLONE_DIR} -name assign.svh) ${RTL_DIR}/

# Remove interface-based files, since Vivado does not like them
rm $(find ${RTL_DIR}/ -name axi_intf.sv)

# Patch files for flat includes
for rtl_file in ${RTL_DIR}/* ; do
    sed -i "s|\`include \"common_cells\/|\`include \"|g" $rtl_file
    sed -i "s|\`include \"axi\/|\`include \"|g" $rtl_file
done

# Patch axi_to_detailed_mem as pulp axi v0.39.10 does: its assertions are also off with XSIM,
# xsim does not support their default disable iff
sed -i '/`ifndef VERILATOR/,/`endif/ { s/`ifndef VERILATOR/&\n  `ifndef XSIM/; s/`endif/&\n  `endif/ }' ${RTL_DIR}/axi_to_detailed_mem.sv

# Info
printf "${GREEN}[FETCH_SOURCES $IP_NAME] Completed${NC}\n"

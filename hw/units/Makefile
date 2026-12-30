# Environment check
ifndef SIMPLYV_ROOT_DIR
$(error Setup script settings.sh has not been sourced, aborting)
endif

SHELL := /bin/bash

# All custom IPs directories
CUSTOM_IP_ALL := $(notdir $(wildcard ${HW_UNITS_ROOT}/custom_*))
# IP selection file
IP_SELECTION_FILE ?= ${HW_ROOT}/ip_selection_file.txt
# List of selected IPs
IP_SELECTION_LIST ?= $(shell sed '/^#/d' ${IP_SELECTION_FILE})
# Directories of only the selected custom IPs
CUSTOM_IP_SELECTED := $(filter ${IP_SELECTION_LIST}, ${CUSTOM_IP_ALL})

all: units

units: $(addsuffix /rtl, ${CUSTOM_IP_SELECTED})

# Fetch sources for all IPs without local rtl
custom_%/rtl:
	cd ${HW_UNITS_ROOT}/custom_$*; source fetch_sources.sh
# 	Check if sources are preset, error otherwise and clean stale dir
	if [ -z "$$(ls -A $@ 2>/dev/null)" ]; then \
		echo "[UNITS][ERROR] Failed to fetch sources for $@"  >&2; \
		rm -rf $@; \
		false; \
	fi

# Selectively remove a single RTL dir
clean_custom_%:
	rm -rf ${HW_UNITS_ROOT}/custom_$*/rtl

# Remove all RTL dirs
clean:
	rm -rf ${HW_UNITS_ROOT}/*/rtl


.PHONY: clean

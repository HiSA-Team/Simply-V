# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description: tests for sim_flist.py (run from hw/xilinx/sim/scripts: python -m pytest tests/)
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import pytest

from sim_flist import ip_sources
from sim_flist import order_sources
from sim_flist import prefix_unit


def test_order_lists_packages_before_modules(tmp_path):
	# two fake rtl files: a package and a module, written under tmp_path
	rtl = tmp_path / "rtl"
	rtl.mkdir()
	(rtl / "b_mod.sv").write_text("module b_mod; endmodule\n")
	(rtl / "a_pkg.sv").write_text("package a_pkg; endpackage\n")
	assert [os.path.basename(path) for path in order_sources([str(rtl)])] == ["a_pkg.sv", "b_mod.sv"]


def test_order_lists_packages_by_reference(tmp_path):
	# a package is listed after the packages it references, whatever the file names
	rtl = tmp_path / "rtl"
	rtl.mkdir()
	(rtl / "a_pkg.sv").write_text("package a_pkg;\n\tlocalparam int A = c_pkg::C;\nendpackage\n")
	(rtl / "b_pkg.sv").write_text("package b_pkg;\n\timport a_pkg::*;\nendpackage\n")
	(rtl / "c_pkg.sv").write_text("package c_pkg;\n\tlocalparam int C = 1;\nendpackage\n")
	assert [os.path.basename(path) for path in order_sources([str(rtl)])] == ["c_pkg.sv", "a_pkg.sv", "b_pkg.sv"]


def test_order_ignores_packages_named_in_comments(tmp_path):
	# a package named in a comment or in a string is not a reference
	rtl = tmp_path / "rtl"
	rtl.mkdir()
	(rtl / "a_pkg.sv").write_text('package a_pkg;\n\t// replaces b_pkg::B\n\tlocalparam string S = "b_pkg::B";\nendpackage\n')
	(rtl / "b_pkg.sv").write_text("package b_pkg;\n\tlocalparam int B = a_pkg::A;\nendpackage\n")
	assert [os.path.basename(path) for path in order_sources([str(rtl)])] == ["a_pkg.sv", "b_pkg.sv"]


def test_order_rejects_package_cycle(tmp_path):
	# two packages that reference each other have no order
	rtl = tmp_path / "rtl"
	rtl.mkdir()
	(rtl / "a_pkg.sv").write_text("package a_pkg;\n\tlocalparam int A = b_pkg::B;\nendpackage\n")
	(rtl / "b_pkg.sv").write_text("package b_pkg;\n\tlocalparam int B = a_pkg::A;\nendpackage\n")
	with pytest.raises(ValueError, match="package cycle: .*a_pkg.sv -> .*b_pkg.sv -> .*a_pkg.sv"):
		order_sources([str(rtl)])


def test_order_empty_without_sources(tmp_path):
	# a root with no .sv or .v file adds nothing to the filelist
	assert order_sources([str(tmp_path)]) == []


# Build of a fake Xilinx IP: a funcsim netlist, plaintext or encrypted
def fake_ip(tmp_path, ip, encrypted):
	gen_dir = tmp_path / "ips" / ip
	gen_dir.mkdir(parents=True)
	(gen_dir / f"{ip}_sim_netlist.v").write_text(
		("`pragma protect begin_protected\n" if encrypted else "") + f"module {ip}; endmodule\n")
	return gen_dir


def test_ip_takes_plaintext_netlist(tmp_path):
	gen_dir = fake_ip(tmp_path, "xlnx_a", False)
	assert ip_sources("xlnx_a", gen_dir, tmp_path) == [str(gen_dir / "xlnx_a_sim_netlist.v")]


# A simulator that reads the encrypted netlists takes them
def test_ip_takes_encrypted_netlist(tmp_path):
	gen_dir = fake_ip(tmp_path, "xlnx_a", True)
	assert ip_sources("xlnx_a", gen_dir, tmp_path, encrypted=True) == [str(gen_dir / "xlnx_a_sim_netlist.v")]


# An encrypted netlist with no Verilog wrapper has no other sources
def test_ip_rejects_encrypted_netlist_without_wrapper(tmp_path):
	gen_dir = fake_ip(tmp_path, "xlnx_a", True)
	with pytest.raises(ValueError, match="xlnx_a: encrypted netlist"):
		ip_sources("xlnx_a", gen_dir, tmp_path)


# Encrypted netlist with a Verilog wrapper: the behavioural sources, only the simulation
# library files and the FIFO model under the name they instantiate
def test_ip_takes_behavioural_sources(tmp_path):
	gen_dir = fake_ip(tmp_path, "xlnx_a", True)
	for d in ("sim", "hdl", "simulation"):
		(gen_dir / d).mkdir()
	(gen_dir / "sim" / "xlnx_a.v").write_text("module xlnx_a; conv_v2_1_30 inst (); endmodule\n")
	(gen_dir / "hdl" / "conv_v2_1_vl_rfs.v").write_text("module conv_v2_1_30; fifo_generator_v13_2_11 fifo (); endmodule\n")
	(gen_dir / "hdl" / "conv_v2_1_vlsyn_rfs.v").write_text("module conv_v2_1_30; endmodule\n")
	(gen_dir / "hdl" / "fifo_generator_v13_2_rfs.v").write_text("`pragma protect begin_protected\n")
	(gen_dir / "simulation" / "fifo_generator_vlog_beh.v").write_text("module fifo_generator_vlog_beh\n  #(\n    parameter A = 0\n  ) ();\nendmodule\n")
	assert ip_sources("xlnx_a", gen_dir, tmp_path) == [
		str(tmp_path / "fifo_generator.v"),
		str(gen_dir / "hdl" / "conv_v2_1_vl_rfs.v"),
		str(gen_dir / "sim" / "xlnx_a.v")]
	assert (tmp_path / "fifo_generator.v").read_text() == (
		"module fifo_generator_v13_2_11\n  #(parameter C_SELECT_XPM = 0,\n    parameter A = 0\n  ) ();\nendmodule\n")


def test_ip_rejects_unbuilt_ip(tmp_path):
	with pytest.raises(ValueError, match="xlnx_a is not built"):
		ip_sources("xlnx_a", tmp_path, tmp_path)


# Packaged fileset of a fake custom IP: the IP shell, the wrapper, a module, a package and a
# header, which also defines a macro of the shared header, plus its copy of the shared header.
# Two fake IPs differ only in value
def fake_unit(tmp_path, ip, value):
	gen_dir = tmp_path / "ips" / ip
	unit = gen_dir / "hw" / "units" / ip
	headers = gen_dir / "hw" / "xilinx" / "rtl" / "headers"
	(gen_dir / "sim").mkdir(parents=True)
	(unit / "rtl").mkdir(parents=True)
	headers.mkdir(parents=True)
	(gen_dir / "sim" / f"{ip}.sv").write_text(
		f"module {ip} (output int o);\n"
		"\tcustom_top_wrapper inst (.o(o));\n"
		"endmodule\n")
	(unit / "custom_top_wrapper.sv").write_text(
		'`include "simplyv_axi.svh"\n'
		"module custom_top_wrapper (output int o);\n"
		"\t`SHARED(leaf, cfg_pkg::Value)\n"
		"\tleaf leaf_u (.o(o));\n"
		"endmodule\n")
	(unit / "rtl" / "leaf.sv").write_text(
		'`include "common/defs.svh"\n'
		"module leaf (output int o);\n"
		"\tassign o = cfg_pkg::Value + `VALUE;\n"
		"endmodule\n")
	(unit / "rtl" / "cfg_pkg.sv").write_text(
		"package cfg_pkg;\n"
		f"\tlocalparam int Value = {value};\n"
		"endpackage\n")
	(unit / "rtl" / "defs.svh").write_text(
		"`ifndef DEFS_SVH\n"
		"`define DEFS_SVH\n"
		f"`define VALUE {value}\n"
		"`ifndef SHARED\n"
		"`define SHARED(name, value) int name``_q = value;\n"
		"`endif\n"
		"`endif\n")
	(headers / "simplyv_axi.svh").write_text("`define SHARED(name, value) int name``_q = value;\n")
	return gen_dir


# Two units with the same module, package and header names and incompatible contents: each
# one keeps its own copies, whatever the order of the units
@pytest.mark.parametrize("order", [("custom_a", "custom_b"), ("custom_b", "custom_a")])
def test_prefix_isolates_units(tmp_path, order):
	shared = tmp_path / "simplyv_axi.svh"
	shared.write_text("`define SHARED(name, value) int name``_q = value;\n")
	values = {"custom_a": 1, "custom_b": 20}
	out_dirs = []
	for ip in order:
		out_dirs.append(str(tmp_path / "generated" / ip))
		prefix_unit(ip, fake_unit(tmp_path, ip, values[ip]), [str(shared)], out_dirs[-1])

	for ip in order:
		out_dir = tmp_path / "generated" / ip
		assert sorted(f.name for f in out_dir.iterdir()) == [
			f"{ip}.sv", f"{ip}_cfg_pkg.sv", f"{ip}_custom_top_wrapper.sv", f"{ip}_defs.svh", f"{ip}_leaf.sv"]
		assert (out_dir / f"{ip}.sv").read_text() == (
			f"module {ip} (output int o);\n"
			f"\t{ip}_custom_top_wrapper inst (.o(o));\n"
			"endmodule\n")
		# Shared header and macro untouched, macro arguments renamed only as package scopes
		assert (out_dir / f"{ip}_custom_top_wrapper.sv").read_text() == (
			'`include "simplyv_axi.svh"\n'
			f"module {ip}_custom_top_wrapper (output int o);\n"
			f"\t`SHARED(leaf, {ip}_cfg_pkg::Value)\n"
			f"\t{ip}_leaf leaf_u (.o(o));\n"
			"endmodule\n")
		assert (out_dir / f"{ip}_leaf.sv").read_text() == (
			f'`include "{ip}_defs.svh"\n'
			f"module {ip}_leaf (output int o);\n"
			f"\tassign o = {ip}_cfg_pkg::Value + `{ip}_VALUE;\n"
			"endmodule\n")
		assert (out_dir / f"{ip}_cfg_pkg.sv").read_text() == (
			f"package {ip}_cfg_pkg;\n"
			f"\tlocalparam int Value = {values[ip]};\n"
			"endpackage\n")
		assert (out_dir / f"{ip}_defs.svh").read_text() == (
			f"`ifndef {ip}_DEFS_SVH\n"
			f"`define {ip}_DEFS_SVH\n"
			f"`define {ip}_VALUE {values[ip]}\n"
			"`ifndef SHARED\n"
			"`define SHARED(name, value) int name``_q = value;\n"
			"`endif\n"
			"`endif\n")

	# Every source of both units is in the filelist, the packages first
	sources = [os.path.basename(path) for path in order_sources(out_dirs)]
	assert sorted(sources[:2]) == ["custom_a_cfg_pkg.sv", "custom_b_cfg_pkg.sv"]
	assert sorted(sources[2:]) == sorted(f"{ip}{name}.sv" for ip in order for name in ("", "_custom_top_wrapper", "_leaf"))


# The output directory is not emptied: only the files of a previous copy of the unit go
def test_prefix_keeps_foreign_files(tmp_path):
	out_dir = tmp_path / "generated"
	out_dir.mkdir()
	(out_dir / "foreign.sv").write_text("module foreign; endmodule\n")
	(out_dir / "custom_a_stale.sv").write_text("module custom_a_stale; endmodule\n")
	prefix_unit("custom_a", fake_unit(tmp_path, "custom_a", 1), [], str(out_dir))
	assert (out_dir / "foreign.sv").read_text() == "module foreign; endmodule\n"
	assert not (out_dir / "custom_a_stale.sv").exists()
	assert (out_dir / "custom_a_leaf.sv").exists()


# Two packaged files of a unit with the same name in different directories: no copy wins
def test_prefix_rejects_duplicate_file_names(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	vendor = gen_dir / "hw" / "units" / "custom_a" / "rtl" / "vendor"
	vendor.mkdir()
	(vendor / "defs.svh").write_text("`define VALUE 2\n")
	with pytest.raises(ValueError, match="defs.svh"):
		prefix_unit("custom_a", gen_dir, [], str(tmp_path / "generated"))


# A macro the simulator defines keeps its name, also if the unit defines it too
def test_prefix_keeps_external_macros(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	(gen_dir / "hw" / "units" / "custom_a" / "rtl" / "leaf.sv").write_text(
		"`ifndef SYNTHESIS\n"
		"`define SYNTHESIS\n"
		"`define LOCAL\n"
		"`endif\n"
		"module leaf (output int o);\n"
		"endmodule\n")
	out_dir = tmp_path / "generated"
	prefix_unit("custom_a", gen_dir, [], str(out_dir), ["SYNTHESIS"])
	assert (out_dir / "custom_a_leaf.sv").read_text() == (
		"`ifndef SYNTHESIS\n"
		"`define SYNTHESIS\n"
		"`define custom_a_LOCAL\n"
		"`endif\n"
		"module custom_a_leaf (output int o);\n"
		"endmodule\n")


# A declaration after an attribute on its line is prefixed as the others
def test_prefix_renames_declarations_with_attributes(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	(gen_dir / "hw" / "units" / "custom_a" / "rtl" / "leaf.sv").write_text(
		'(* keep_hierarchy = "yes" *) module leaf (output int o);\n'
		"endmodule\n")
	out_dir = tmp_path / "generated"
	prefix_unit("custom_a", gen_dir, [], str(out_dir))
	assert (out_dir / "custom_a_leaf.sv").read_text() == (
		'(* keep_hierarchy = "yes" *) module custom_a_leaf (output int o);\n'
		"endmodule\n")


# Only the code is renamed: a string equal to a module name and the comments keep their text
def test_prefix_keeps_strings_and_comments(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	(gen_dir / "hw" / "units" / "custom_a" / "custom_top_wrapper.sv").write_text(
		'// `include "defs.svh" of leaf\n'
		"module custom_top_wrapper (output int o);\n"
		'\tlocalparam string Name = "leaf";\n'
		"\tleaf leaf_u (.o(o));\n"
		"endmodule\n")
	out_dir = tmp_path / "generated"
	prefix_unit("custom_a", gen_dir, [], str(out_dir))
	assert (out_dir / "custom_a_custom_top_wrapper.sv").read_text() == (
		'// `include "defs.svh" of leaf\n'
		"module custom_a_custom_top_wrapper (output int o);\n"
		'\tlocalparam string Name = "leaf";\n'
		"\tcustom_a_leaf leaf_u (.o(o));\n"
		"endmodule\n")


# A macro call in a comment opens no argument list: the code after it is renamed
def test_prefix_ignores_macro_calls_in_comments(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	(gen_dir / "hw" / "units" / "custom_a" / "custom_top_wrapper.sv").write_text(
		"// `SHARED(leaf, to be removed\n"
		"module custom_top_wrapper (output int o);\n"
		"\tleaf leaf_u (.o(o));\n"
		"endmodule\n")
	out_dir = tmp_path / "generated"
	prefix_unit("custom_a", gen_dir, [], str(out_dir))
	assert (out_dir / "custom_a_custom_top_wrapper.sv").read_text() == (
		"// `SHARED(leaf, to be removed\n"
		"module custom_a_custom_top_wrapper (output int o);\n"
		"\tcustom_a_leaf leaf_u (.o(o));\n"
		"endmodule\n")


# A module name is not renamed in a macro argument: a signal with that name, renamed
# everywhere else, would be left undriven without a message
def test_prefix_rejects_module_name_used_as_signal(tmp_path):
	gen_dir = fake_unit(tmp_path, "custom_a", 1)
	(gen_dir / "hw" / "units" / "custom_a" / "custom_top_wrapper.sv").write_text(
		"`define BUF(o, i) assign o = i;\n"
		"module custom_top_wrapper (output int o);\n"
		"\twire leaf;\n"
		"\t`BUF(leaf, 1'b1)\n"
		"\tleaf leaf_u (.o(o));\n"
		"endmodule\n")
	with pytest.raises(ValueError, match="custom_top_wrapper.sv:3"):
		prefix_unit("custom_a", gen_dir, [], str(tmp_path / "generated"))

# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description:
#   Filelist of the SoC simulation, called by make sim (hw/xilinx/make/sim.mk).
#   Inputs:  the builds of the IPs (hw/xilinx/ips/*/<ip>/build), the custom IPs (--units)
#            and the Xilinx IPs (--ips) of the DUT
#   Outputs: the filelist (--flist) and, next to it, <ip>/: the sources of each custom IP
#            with their names prefixed with the IP name
#   TODO152: QuestaSim might not share this filelist syntax

import argparse
import os
import re
from graphlib import TopologicalSorter
from pathlib import Path

_COMMENT = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', re.S)
_DECL = re.compile(r"^\s*(?:module|package|interface)\s+(?:automatic\s+)?(\w+)", re.M)
_DEFINE = re.compile(r"^\s*`define\s+(\w+)", re.M)
_TOKEN = re.compile(r'`include\s+"(?:[^"]*/)?([^"]+)"|(?<![\w$])(`(?:(?:define|ifdef|ifndef|elsif|undef)\s+)?)?([A-Za-z_]\w*)')
_PACKAGE = re.compile(r"^\s*package\s+(?:automatic\s+)?(\w+)", re.M)


# Text without comments and strings
def code(path):
	return _COMMENT.sub(" ", path.read_text(errors="ignore"))


# Custom IPs share names (custom_top_wrapper, two versions of axi_pkg): each one is copied to
# out_dir from the fileset Vivado packaged for it (gen_dir), with the IP name in front of the
# modules, packages, interfaces and macros it declares and of its file names.
# The IP module keeps its name. The SoC headers are left out: compiled once, from the tree
def prefix_unit(ip, gen_dir, out_dir):
	shell = gen_dir / "sim" / f"{ip}.sv"
	srcs = [shell] + sorted(p for p in (gen_dir / "hw").rglob("*") if p.is_file() and not p.name.startswith("simplyv_"))
	files = {p.name for p in srcs}
	names = {name for p in srcs for name in _DECL.findall(code(p))} - {ip}
	macros = {name for p in srcs for name in _DEFINE.findall(code(p))}

	# Groups of _TOKEN: an included file, or the directive (if any) and the name of a token
	def rename(m):
		if m.group(1) in files:
			return f'`include "{ip}_{m.group(1)}"'
		if m.group(3) in (macros if m.group(2) else names):
			return f"{m.group(2) or ''}{ip}_{m.group(3)}"
		return m.group()

	out_dir.mkdir(parents=True, exist_ok=True)
	for p in srcs:
		out = out_dir / (p.name if p == shell else f"{ip}_{p.name}")
		out.write_text(_TOKEN.sub(rename, p.read_text(errors="ignore")))


# The .sv and .v files of the directories, each one after the packages it references
def order_sources(dirs):
	codes = {p: code(p) for d in dirs for p in sorted(d.rglob("*")) if p.suffix in (".sv", ".v")}
	owner = {name: p for p, text in codes.items() for name in _PACKAGE.findall(text)}
	uses = {p: {owner[n] for n in re.findall(r"(\w+)\s*::", text) if n in owner} - {p} for p, text in codes.items()}
	return list(TopologicalSorter(uses).static_order())


# Sources of a Xilinx IP (gen_dir): its funcsim netlist. Verilator does not read an encrypted
# netlist (encrypted false): the Verilog behavioural sources of the IP then, where the
# encrypted fifo_generator top is replaced by a copy of the behavioural FIFO model with its
# name (the name follows the Vivado version) and its C_SELECT_XPM parameter
def ip_sources(ip, gen_dir, out_dir, encrypted):
	netlist = gen_dir / f"{ip}_sim_netlist.v"
	if encrypted or "pragma protect" not in netlist.read_text(errors="ignore"):
		return [netlist]
	srcs = sorted((gen_dir / "simulation").glob("*.v")) + sorted((gen_dir / "hdl").glob("*_vl_rfs.v"))
	model = gen_dir / "simulation" / "fifo_generator_vlog_beh.v"
	if model in srcs:
		top = re.search(r"\bfifo_generator_v\d+_\d+_\d+\b", "".join(p.read_text(errors="ignore") for p in srcs if p != model)).group()
		fifo = out_dir / "fifo_generator.v"
		fifo.write_text(re.sub(r"\bmodule fifo_generator_vlog_beh(\s*#\()", rf"module {top}\1parameter C_SELECT_XPM = 0,", model.read_text()))
		srcs[srcs.index(model)] = fifo
	return srcs + [gen_dir / "sim" / f"{ip}.v"]


def main():
	parser = argparse.ArgumentParser(description="Filelist of the SoC simulation")
	parser.add_argument("--flist", required=True, help="Output filelist (.f)")
	parser.add_argument("--units", default="", help="Custom IPs of the DUT (space-separated)")
	parser.add_argument("--ips", default="", help="Xilinx IPs of the DUT (space-separated)")
	parser.add_argument("--encrypted", action="store_true", help="The simulator reads the encrypted netlists")
	args = parser.parse_args()

	root = Path(os.environ["XILINX_ROOT"])
	rtl = root / "rtl"
	out_dir = Path(args.flist).parent

	def gen_dir(ip):
		return next((root / "ips").glob(f"*/{ip}/build/{ip}_prj.gen/sources_1/ip/{ip}"))

	unit_dirs = [out_dir / unit for unit in args.units.split()]
	for unit, unit_dir in zip(args.units.split(), unit_dirs):
		prefix_unit(unit, gen_dir(unit), unit_dir)

	# The library files that several Xilinx IPs share are listed once
	ip_srcs = {}
	ip_incdirs = []
	for ip in args.ips.split():
		srcs = ip_sources(ip, gen_dir(ip), out_dir, args.encrypted)
		if len(srcs) > 1:
			ip_incdirs.append(gen_dir(ip) / "hdl")
		for src in srcs:
			ip_srcs.setdefault(src.name, src)

	incdirs = [rtl, rtl / "headers"] + unit_dirs + ip_incdirs
	srcs = [rtl / "headers" / "simplyv_axi.svh", rtl / "headers" / "simplyv_mem.svh"]
	srcs += order_sources(unit_dirs + [rtl]) + list(ip_srcs.values()) + [root / "sim" / "simplyv_sim_wrapper.sv"]
	Path(args.flist).write_text("".join(f"+incdir+{d}\n" for d in incdirs) + "".join(f"{s}\n" for s in srcs))


if __name__ == "__main__":
	main()

# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description:
#   Filelist of the SoC simulation, for the Verilator and xsim backends, from the IP builds
#   of hw/xilinx/ips. Called by make sim (hw/xilinx/make/sim.mk).
#   TODO152: QuestaSim might not share this filelist syntax

import argparse
import os
import re
from pathlib import Path

_BLANK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', re.S)
_DECL = re.compile(r"^\s*(?:\(\*.*?\*\)\s*)*(?:module|macromodule|package|interface|program|primitive)\s+(?:automatic\s+|static\s+)?(\w+)", re.M)
_DECL_KEYWORD = re.compile(r"(?:\b(?:module|macromodule|package|interface|program|primitive)\s+(?:automatic\s+|static\s+)?|\bend\w+\s*:\s*)$")
_TYPE_USE = re.compile(r"\s*(?:::|#|(?!(?:or|iff|inside)\b)[A-Za-z_])")
_DEFINE = re.compile(r"^\s*`define\s+(\w+)", re.M)
_INCLUDE = re.compile(r'(`include\s+")(?:[^"]*/)?([^"/]+)"')
_INCLUDE_KEYWORD = re.compile(r"`include\b")
_IDENT = re.compile(r"(?<![\w`$\\])[A-Za-z_]\w*")
_SCOPE = re.compile(r"(?<![\w`$\\])[A-Za-z_]\w*(?=\s*::)")
_MACRO = re.compile(r"(`(?:(?:define|ifdef|ifndef|elsif|undef)\s+)?)(\w+)")
_CALL = re.compile(r"`\w+\s*\(")
_PACKAGE = re.compile(r"^\s*package\s+(?:automatic\s+|static\s+)?(\w+)", re.M)
_FIFO = re.compile(r"\bfifo_generator_v\d+_\d+_\d+\b")


# Comments and strings blanked, same offsets
def _mask(text):
	return _BLANK.sub(lambda m: re.sub(r"[^\n]", " ", m.group()), text)


# Split of text at its macro calls: (start, end, is_args) spans, is_args on the arguments
def _spans(text):
	pos = 0
	for call in _CALL.finditer(text):
		if call.start() < pos:
			continue
		end = call.end()
		depth = 1
		while end < len(text) and depth:
			depth += {"(": 1, ")": -1}.get(text[end], 0)
			end += 1
		yield pos, call.end(), False
		yield call.end(), end, True
		pos = end
	yield pos, len(text), False


# Prefixed copy in out_dir of the fileset Vivado packaged for a custom IP (sim/<ip>.sv and
# hw/** of gen_dir), so that the units share no name in a simulation: every module, package,
# interface and macro the unit defines becomes <ip>_<name>, and every file <ip>_<file>, with
# the includes rewritten. Only the IP shell, sim/<ip>.sv, keeps its module and file name.
# The shared files are left out, to be compiled once from the tree: the macros they define
# keep their name, and so do the macros set from outside the unit (defines).
# The arguments of a macro call may be name stems the macro pastes into identifiers: only
# the package scopes (<package>::) are renamed there. A unit name left as it is in a macro
# argument must then name only that unit elsewhere: it is an error if the unit also uses it
# as another name (e.g. a signal), which would be renamed out of the macro and not in it
def prefix_unit(ip, gen_dir, shared, out_dir, defines=()):
	shell = Path(gen_dir, "sim", f"{ip}.sv")
	shared_files = {os.path.basename(s) for s in shared}
	srcs = [shell]
	srcs += sorted(p for p in Path(gen_dir, "hw").rglob("*") if p.is_file() and p.name not in shared_files)
	files = {}
	for p in srcs:
		if p.name in files:
			raise ValueError(f"{ip}: {files[p.name]} and {p} have the same file name")
		files[p.name] = p
	texts = {p: p.read_text(errors="ignore") for p in srcs}
	codes = {p: _mask(text) for p, text in texts.items()}
	names = set()
	macros = set()
	for code in codes.values():
		names.update(_DECL.findall(code))
		macros.update(_DEFINE.findall(code))
	names.discard(ip)
	for s in shared:
		macros.difference_update(_DEFINE.findall(Path(s).read_text()))
	macros.difference_update(defines)

	stems = set()
	for code in codes.values():
		for start, end, is_args in _spans(code):
			if is_args:
				stems.update(names.intersection(_IDENT.findall(_SCOPE.sub("", code[start:end]))))
	for p, code in codes.items():
		for start, end, is_args in _spans(code):
			if is_args:
				continue
			for m in _IDENT.finditer(code, start, end):
				if m.group() not in stems:
					continue
				if _DECL_KEYWORD.search(code, max(0, m.start() - 80), m.start()) or _TYPE_USE.match(code, m.end()):
					continue
				line = code.count("\n", 0, m.start()) + 1
				raise ValueError(f"{ip}: {m.group()} is a macro argument and a design unit, and another name at {p}:{line}")

	# Only the files of a previous copy are removed: out_dir is not owned
	os.makedirs(out_dir, exist_ok=True)
	for old in Path(out_dir).glob(f"{ip}_*"):
		if old.is_file():
			old.unlink()
	# Names are looked up in the code, so comments and strings are copied as they are.
	# edits: offset of each prefix -> start of the text it replaces (the path of an include)
	for p, text in texts.items():
		code = codes[p]
		edits = {}
		for start, end, is_args in _spans(code):
			for m in (_SCOPE if is_args else _IDENT).finditer(code, start, end):
				if m.group() in names:
					edits[m.start()] = m.start()
		for m in _MACRO.finditer(code):
			if m.group(2) in macros:
				edits[m.start(2)] = m.start(2)
		for keyword in _INCLUDE_KEYWORD.finditer(code):
			m = _INCLUDE.match(text, keyword.start())
			if m and m.group(2) in files:
				edits[m.start(2)] = m.end(1)
		out = []
		pos = 0
		for at in sorted(edits):
			out.append(text[pos:edits[at]])
			out.append(f"{ip}_")
			pos = at
		out.append(text[pos:])
		Path(out_dir, p.name if p == shell else f"{ip}_{p.name}").write_text("".join(out))


# The .sv and .v files under the roots: the packages first, each one after the packages it
# references (the <package>:: scopes of its code), then the other files
def order_sources(roots):
	pkg_texts = {}
	pkg_paths = {}
	mods = []
	for root in roots:
		for dirpath, _, files in sorted(os.walk(root)):
			for f in sorted(files):
				if not f.endswith((".sv", ".v")):
					continue
				path = os.path.join(dirpath, f)
				text = _mask(Path(path).read_text(encoding="utf-8", errors="ignore"))
				names = _PACKAGE.findall(text)
				if names:
					pkg_texts[path] = text
					pkg_paths.update(dict.fromkeys(names, path))
				else:
					mods.append(path)

	pkgs = []
	visiting = []
	def visit(path):
		if path in visiting:
			raise ValueError("package cycle: " + " -> ".join(visiting[visiting.index(path):] + [path]))
		if path in pkgs:
			return
		visiting.append(path)
		for name in sorted(pkg_paths.keys() & set(re.findall(r"(\w+)\s*::", pkg_texts[path]))):
			if pkg_paths[name] != path:
				visit(pkg_paths[name])
		visiting.pop()
		pkgs.append(path)
	for path in pkg_texts:
		visit(path)
	return pkgs + mods


# Sources of a Xilinx IP, from its build (gen_dir): the funcsim netlist. If the netlist is
# encrypted and the simulator does not read it (encrypted false), the behavioural sources
# instead: the models of simulation/, the simulation library files of hdl/ (*_vl_rfs.v) and
# the wrapper, sim/<ip>.v. Their fifo_generator top is encrypted too: the behavioural model
# of the same build takes its name, in a copy written to out_dir, with the C_SELECT_XPM
# parameter that only the encrypted top has. The name follows the Vivado version: it is read
# from the sources that instantiate it
def ip_sources(ip, gen_dir, out_dir, encrypted=False):
	gen_dir = Path(gen_dir)
	netlist = gen_dir / f"{ip}_sim_netlist.v"
	wrapper = gen_dir / "sim" / f"{ip}.v"
	if not netlist.is_file():
		raise ValueError(f"{ip} is not built: {netlist} not found")
	if encrypted or "pragma protect" not in netlist.read_text(errors="ignore"):
		return [str(netlist)]
	if not wrapper.is_file():
		raise ValueError(f"{ip}: encrypted netlist and no Verilog behavioural sources")

	srcs = sorted((gen_dir / "simulation").glob("*.v"))
	fifo_names = set()
	for p in sorted((gen_dir / "hdl").glob("*_vl_rfs.v")):
		srcs.append(p)
		fifo_names.update(_FIFO.findall(p.read_text(errors="ignore")))
	fifo_model = gen_dir / "simulation" / "fifo_generator_vlog_beh.v"
	if fifo_names and fifo_model.is_file():
		if len(fifo_names) != 1:
			raise ValueError(f"{ip}: one fifo_generator expected, found {sorted(fifo_names)}")
		text = re.sub(r"\bmodule fifo_generator_vlog_beh(\s*#\()", rf"module {fifo_names.pop()}\1parameter C_SELECT_XPM = 0,", fifo_model.read_text())
		fifo_path = Path(out_dir, "fifo_generator.v")
		fifo_path.write_text(text)
		srcs = [fifo_path if p == fifo_model else p for p in srcs]
	return [str(p) for p in srcs] + [str(wrapper)]


def main():
	parser = argparse.ArgumentParser(description="Filelist of the SoC simulation")
	parser.add_argument("--flist", required=True, help="Output filelist (.f): the copies of the custom IPs are written next to it")
	parser.add_argument("--units", default="", help="Custom IPs of the simulated DUT (space-separated)")
	parser.add_argument("--ips", default="", help="Xilinx IPs of the simulated DUT (space-separated)")
	parser.add_argument("--macros", default="", help="Macros defined by the simulators (space-separated)")
	parser.add_argument("--encrypted", action="store_true", help="The simulator reads the encrypted netlists")
	args = parser.parse_args()

	xilinx_root = Path(os.environ["XILINX_ROOT"])
	rtl = xilinx_root / "rtl"
	headers = rtl / "headers"
	out_dir = Path(args.flist).parent
	os.makedirs(out_dir, exist_ok=True)

	def gen_dir(ip):
		ip_dir = next((xilinx_root / "ips").glob(f"*/{ip}"), None)
		if ip_dir is None:
			raise ValueError(f"{ip} not found in {xilinx_root / 'ips'}")
		path = ip_dir / "build" / f"{ip}_prj.gen" / "sources_1" / "ip" / ip
		if not path.is_dir():
			raise ValueError(f"{ip} is not built: {path} not found")
		return path

	# Prelude: puts the $unit-scope typedefs in front of every compilation
	prelude = out_dir / "prelude.sv"
	prelude.write_text('`include "simplyv_axi.svh"\n`include "simplyv_mem.svh"\n')

	# Custom IPs: each one is an isolated code base, so it takes a copy of its packaged
	# fileset with every name prefixed with the IP name. The headers and the package of the
	# SoC are not copied: they are compiled once, from the tree
	shared = [str(headers / "simplyv_axi.svh"), str(headers / "simplyv_mem.svh"), str(rtl / "simplyv_pkg.sv")]
	unit_dirs = [str(out_dir / unit) for unit in args.units.split()]
	for unit, unit_dir in zip(args.units.split(), unit_dirs):
		prefix_unit(unit, gen_dir(unit), shared, unit_dir, args.macros.split())

	# Xilinx IPs: the library files that several IPs share are listed once
	ip_files = []
	ip_incdirs = []
	names = set()
	for ip in args.ips.split():
		srcs = ip_sources(ip, gen_dir(ip), out_dir, args.encrypted)
		if len(srcs) > 1:
			ip_incdirs.append(str(gen_dir(ip) / "hdl"))
		for src in srcs:
			if os.path.basename(src) not in names:
				names.add(os.path.basename(src))
				ip_files.append(src)

	lines = [f"+incdir+{i}" for i in [str(rtl), str(headers)] + unit_dirs + ip_incdirs]
	lines += [str(prelude)]
	lines += order_sources(unit_dirs + [str(rtl)])
	lines += ip_files
	lines += [str(xilinx_root / "sim" / "simplyv_sim_wrapper.sv")]
	Path(args.flist).write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
	main()

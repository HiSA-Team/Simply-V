# Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
# Description:
#   Filelist of the simulation flow, shared by the Verilator and xsim backends.
#   TODO152: QuestaSim might not share this filelist syntax

import os
import re
import textwrap
from pathlib import Path
from .template import Template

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


class Sim_Flist_Template(Template):
	# Simulation filelist (.f): include dirs, then sources with all
	# SV packages listed before the modules that import them.

	_str_template: str = textwrap.dedent("""\
	# This file is auto-generated with {this_file}
	{body}
	""")

	def __init__(self, incdirs, prelude_files, rtl_roots, extra_files):
		self.incdirs = incdirs
		self.prelude_files = prelude_files
		self.rtl_roots = rtl_roots
		self.extra_files = extra_files

	# Walk the rtl roots collecting .sv and .v files, split into packages vs modules
	# (packages must be compiled first, each one after the packages it references).
	def _collect(self):
		pkg_re = re.compile(r"^\s*package\s+(?:automatic\s+|static\s+)?(\w+)", re.M)
		pkg_texts = {}
		pkg_paths = {}
		mods = []
		for root in self.rtl_roots:
			for dirpath, _, files in sorted(os.walk(root)):
				for f in sorted(files):
					if not f.endswith((".sv", ".v")):
						continue
					path = os.path.join(dirpath, f)
					with open(path, encoding="utf-8", errors="ignore") as fh:
						text = _mask(fh.read())
					names = pkg_re.findall(text)
					if names:
						pkg_texts[path] = text
						pkg_paths.update(dict.fromkeys(names, path))
					else:
						mods.append(path)

		# References are the scopes (<package>::) of the code, comments and strings blanked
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
		return pkgs, mods

	# Used by template.py in the write_to_file implementation
	def get_params(self) -> dict[str, str]:
		pkgs, mods = self._collect()
		lines  = [f"+incdir+{i}" for i in self.incdirs]
		lines += self.prelude_files + pkgs + mods + self.extra_files
		return {"this_file": os.path.basename(__file__), "body": "\n".join(lines)}

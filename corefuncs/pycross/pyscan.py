""" pyscan: static check of python diamonds for MACROSS' approval gate (config key 'apr').

 Python diamonds can't be Authenticode-signed, so MACROSS refuses to launch an
 unapproved python diamond if it *could* reach protected functions (kawamori keys),
 start processes, load native code, run dynamically built code, or change MACROSS'
 own state. This module reads the script's syntax tree (it never runs the script)
 and reports every such capability it finds. A script with any finding is
 "protected" and needs an admin's approval (its SHA256 in 'apr') before it can run.

 This checks capability, not intent: plenty of safe scripts get flagged and just
 need approving. It is not a sandbox; it can't see what imported third-party
 packages do, and it can't stop someone running python by hand outside MACROSS.

 Command line (MACROSS' pyScan_ runs it isolated: python -I -B pyscan.py FILE...):
     prints {"results":[{"protect":0|1,"why":[...]}, ...]} in the order given
 From python:
     protect,why = scan(path)

 Edit SAFE_MODULES to allow more imports. Every change here changes what unapproved
 code may do, so treat this file like the approval list itself.
"""

import ast
import json
import sys
import tokenize
from os import listdir, path


## Modules an unapproved diamond may import (top-level name). Anything else (subprocess,
## ctypes, importlib, inspect, pickle, multiprocessing, tkinter, local helper modules...)
## makes the diamond protected.
SAFE_MODULES = {
    ## MACROSS
    'macross', 'pycross',
    ## standard library
    'abc', 'argparse', 'array', 'asyncio', 'base64', 'binascii', 'bisect', 'bz2', 'calendar',
    'codecs', 'collections', 'concurrent', 'configparser', 'contextlib', 'copy', 'csv',
    'dataclasses', 'datetime', 'decimal', 'difflib', 'email', 'enum', 'fnmatch', 'fractions',
    'functools', 'getpass', 'glob', 'gzip', 'hashlib', 'heapq', 'hmac', 'html', 'http', 'io',
    'ipaddress', 'itertools', 'json', 'locale', 'logging', 'lzma', 'math', 'mimetypes',
    'numbers', 'operator', 'os', 'pathlib', 'platform', 'pprint', 'queue', 'random', 're',
    'secrets', 'select', 'selectors', 'shutil', 'socket', 'sqlite3', 'ssl', 'statistics',
    'string', 'struct', 'sys', 'tarfile', 'tempfile', 'textwrap', 'threading', 'time',
    'traceback', 'typing', 'unicodedata', 'urllib', 'uuid', 'warnings', 'xml', 'zipfile',
    'zlib', 'zoneinfo',
    ## third-party (network only)
    'requests', 'urllib3', 'certifi', 'idna', 'charset_normalizer', 'chardet',
}

## MACROSS helpers that reach keys or run commands
KEY_HELPERS = {'kawamori', 'psc', '_kawaPS', '_kawamoriShared', '_kawamoriOwn', '_psq', '_sp'}
## Starting processes
PROC = {
    'popen', 'startfile', 'fork', 'forkpty', 'posix_spawn', 'posix_spawnp',
    'spawnl', 'spawnle', 'spawnlp', 'spawnlpe', 'spawnv', 'spawnve', 'spawnvp', 'spawnvpe',
    'execl', 'execle', 'execlp', 'execlpe', 'execv', 'execve', 'execvp', 'execvpe',
    'create_subprocess_exec', 'create_subprocess_shell', 'subprocess_exec', 'subprocess_shell',
    'ProcessPoolExecutor', 'CGIHTTPRequestHandler',
}
## Native code (ctypes objects re-exported by macross.py, DLL loading, sqlite extensions, Tcl)
NATIVE = {
    'windll', 'cdll', 'oledll', 'pydll', 'WinDLL', 'CDLL', 'OleDLL', 'PyDLL', 'pythonapi',
    'LibraryLoader', 'CFUNCTYPE', 'WINFUNCTYPE', 'PYFUNCTYPE', 'memmove', 'memset',
    'string_at', 'wstring_at', 'LoadLibrary', 'add_dll_directory', 'CryptUnprotectData',
    'load_extension', 'enable_load_extension', 'Tk', 'Tcl',
}
## Reaching objects by computed names, or code hidden in strings
DYNAMIC = {
    'attrgetter', 'methodcaller', 'get_type_hints', 'get_annotations', 'ForwardRef',
    'fileConfig', 'dictConfig', 'putenv', 'unsetenv',
}
## Attributes that hop to modules, frames or the import system (attribute use only;
## a plain "import os" is fine)
REFLECT_ATTRS = {
    'os', 'sys', 'subprocess', 'ctypes', 'builtins', 'importlib', 'modules', 'meta_path',
    'path_hooks', 'path_importer_cache', '_getframe', 'settrace', 'setprofile', 'f_globals',
    'f_locals', 'f_builtins', 'f_back', 'gi_frame', 'cr_frame', 'ag_frame', 'tb_frame',
}
## Builtins that run or reach arbitrary code
BUILTINS = {
    'eval', 'exec', 'compile', '__import__', 'globals', 'locals', 'vars', 'breakpoint',
    'setattr', 'delattr', '__builtins__', '__loader__', '__spec__',
}
## Per-module extras (macross.py re-exports subprocess.run, os.system and ctypes)
MODULE_DENY = {
    'os': {'system'},
    'nt': {'system'},
    'posix': {'system'},
    'macross': {'run', 'system', 'cast', 'addressof', 'byref', 'pointer', 'POINTER'},
}
ATTR_DENY = KEY_HELPERS | PROC | NATIVE | DYNAMIC | REFLECT_ATTRS
NAME_DENY = BUILTINS | KEY_HELPERS | PROC | NATIVE | DYNAMIC
## Dunder attributes ordinary code uses; any other dunder is reflection
SAFE_DUNDERS = {
    '__name__', '__qualname__', '__doc__', '__file__', '__version__', '__init__', '__class__',
    '__module__', '__enter__', '__exit__', '__str__', '__repr__', '__len__', '__iter__',
    '__next__', '__eq__', '__ne__', '__lt__', '__le__', '__gt__', '__ge__', '__hash__',
    '__contains__', '__getitem__', '__post_init__', '__all__', '__author__', '__slots__',
    '__call__', '__bool__',
}
## MACROSS state a diamond must not change (it's what valkyrie's approval check reads)
STATE_NAMES = {'CONF', 'LATTS', 'environ', 'TEMPENV'}
STATE_MODULES = {'macross', 'pycross', 'os', 'nt', 'posix', 'sys'}
MUTATORS = {'update', 'pop', 'popitem', 'clear', 'setdefault', 'append', 'extend', 'insert', 'remove'}
## Files python could import in place of a real module
MOD_EXT = ('.py', '.pyc', '.pyd', '.pyw')
MAX_WHY = 12


def _dunder(a: str) -> bool:
    return len(a) > 4 and a.startswith('__') and a.endswith('__')


class _Scan(ast.NodeVisitor):
    def __init__(self, tree):
        self.why = []
        self.mods = {}          ## local name -> module ('ms' -> 'macross')
        self.imported = set()   ## every name bound by an import
        self.star = set()       ## modules imported with *
        self.local = set()      ## names the script binds itself (not by import)
        self.calls = set()      ## id() of Name nodes used as a call's function
        self.parent = {}        ## id(node) -> parent node
        for n in ast.walk(tree):
            for c in ast.iter_child_nodes(n):
                self.parent[id(c)] = n
            if isinstance(n, (ast.Import, ast.ImportFrom)):
                for a in n.names:
                    if a.name != '*':
                        self.imported.add(a.asname or a.name.split('.')[0])
            if isinstance(n, ast.Name) and isinstance(n.ctx, (ast.Store, ast.Del)):
                self.local.add(n.id)
            elif isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                self.local.add(n.name)
            elif isinstance(n, ast.arg):
                self.local.add(n.arg)
            elif isinstance(n, ast.ExceptHandler) and n.name:
                self.local.add(n.name)
            elif isinstance(n, ast.Call) and isinstance(n.func, ast.Name):
                self.calls.add(id(n.func))
        for n in ast.walk(tree):    ## module aliases first, so use before import is still seen
            if isinstance(n, ast.Import):
                for a in n.names:
                    m = 'macross' if a.name == 'pycross.macross' and a.asname else a.name
                    self.mods[a.asname or a.name.split('.')[0]] = m if a.asname else a.name.split('.')[0]
            elif isinstance(n, ast.ImportFrom) and n.module and not n.level:
                for a in n.names:
                    if n.module == 'pycross' and a.name == 'macross':
                        self.mods[a.asname or a.name] = 'macross'

    def flag(self, node, msg):
        if len(self.why) < MAX_WHY:
            self.why.append(f"line {getattr(node, 'lineno', '?')}: {msg}")

    ## 'ms' -> 'macross', 'pycross.macross' -> 'macross', 'os.path' -> 'os.path'
    def module(self, node):
        if isinstance(node, ast.Name) and node.id not in self.local:
            return self.mods.get(node.id)
        if isinstance(node, ast.Attribute):
            m = self.module(node.value)
            if m == 'pycross' and node.attr == 'macross':
                return 'macross'
            if m:
                return f"{m}.{node.attr}"
        return None

    ## The name or module at the root of a.b[c].d
    def base(self, node):
        while isinstance(node, (ast.Attribute, ast.Subscript)):
            node = node.value
        return node if isinstance(node, ast.Name) else None

    ## Changing anything reached through an import (monkeypatching hashlib, json, macross...)
    ## or MACROSS' settings
    def state(self, target) -> bool:
        b = self.base(target)
        if not b or b.id in self.local:
            return False
        return b.id in self.imported or b.id in STATE_NAMES or b.id in self.star_names()

    def star_names(self) -> set:
        return STATE_NAMES if 'macross' in self.star else set()

    ## A module or MACROSS' settings used as a value (m = ms; f(os.environ)) instead of being
    ## read directly (ms.w(), os.environ.get()): later changes through the copy can't be seen
    def escapes(self, node) -> bool:
        p = self.parent.get(id(node))
        if isinstance(p, (ast.Attribute, ast.Subscript)) and p.value is node:
            return False
        ## getattr(ms, 'w') is ms.w (visit_Call checks the name)
        if (isinstance(p, ast.Call) and isinstance(p.func, ast.Name) and p.func.id in ('getattr', 'hasattr')
                and p.args and p.args[0] is node and len(p.args) > 1
                and isinstance(p.args[1], ast.Constant) and isinstance(p.args[1].value, str)):
            return False
        ## "'hrn' in ms.CONF" only reads it
        if isinstance(p, ast.Compare) and node is not p.left and all(isinstance(o, (ast.In, ast.NotIn)) for o in p.ops):
            return False
        return True

    ## imports
    def visit_Import(self, node):
        for a in node.names:
            top = a.name.split('.')[0]
            if top not in SAFE_MODULES:
                self.flag(node, f"imports '{a.name}' (not on pyscan's safe list)")
        self.generic_visit(node)

    def visit_ImportFrom(self, node):
        if node.level:
            self.flag(node, 'relative import (local code that has not been reviewed)')
            return
        mod = node.module or ''
        top = mod.split('.')[0]
        if top not in SAFE_MODULES:
            self.flag(node, f"imports from '{mod}' (not on pyscan's safe list)")
            return
        key = 'macross' if mod in ('macross', 'pycross.macross') else mod
        for a in node.names:
            if a.name == '*':
                self.star.add(key)
            elif (a.name in NAME_DENY or a.name in ATTR_DENY or a.name in MODULE_DENY.get(key, ())
                  or (key == 'macross' and a.name.startswith('_'))):
                self.flag(node, f"imports '{a.name}' from '{mod}'")
        self.generic_visit(node)

    ## names and attributes
    def visit_Name(self, node):
        n = node.id
        if isinstance(node.ctx, ast.Load) and n not in self.local:
            if n == 'getattr':
                if id(node) not in self.calls:
                    self.flag(node, "passes 'getattr' around (computed attribute names)")
            elif n in NAME_DENY:
                self.flag(node, f"uses '{n}'")
            elif (n in self.mods or (n in STATE_NAMES and n in self.imported | self.star_names())) and self.escapes(node):
                self.flag(node, f"passes '{n}' around (changes through a copy can't be checked)")
            else:
                for m in self.star:
                    if n in MODULE_DENY.get(m, ()):
                        self.flag(node, f"uses '{n}' (from 'from {m} import *')")
        self.generic_visit(node)

    def visit_Attribute(self, node):
        a = node.attr
        m = self.module(node.value)
        if a in ATTR_DENY:
            self.flag(node, f"uses '.{a}'")
        elif _dunder(a) and a not in SAFE_DUNDERS:
            self.flag(node, f"uses '.{a}' (reflection)")
        elif m and a.startswith('_') and not _dunder(a):
            self.flag(node, f"uses private '{m}.{a}'")
        elif m in MODULE_DENY and a in MODULE_DENY[m]:
            self.flag(node, f"uses '{m}.{a}'")
        elif ((a in STATE_NAMES and m) or self.module(node) == 'macross') and self.escapes(node):
            self.flag(node, f"passes '{m}.{a}' around (changes through a copy can't be checked)")
        self.generic_visit(node)

    def visit_Call(self, node):
        f = node.func
        if isinstance(f, ast.Name) and f.id == 'getattr' and f.id not in self.local:
            nm = node.args[1] if len(node.args) > 1 else None
            if not (isinstance(nm, ast.Constant) and isinstance(nm.value, str)):
                self.flag(node, 'getattr with a computed attribute name')
            elif (nm.value in ATTR_DENY or nm.value in NAME_DENY or nm.value.startswith('_')
                  or any(nm.value in s for s in MODULE_DENY.values())):
                self.flag(node, f"getattr(..., '{nm.value}')")
        elif isinstance(f, ast.Attribute) and f.attr in MUTATORS and self.state(f.value):
            self.flag(node, f"changes MACROSS/python state (.{f.attr})")
        self.generic_visit(node)

    ## writes
    def _targets(self, node, targets):
        for t in targets:
            for e in (t.elts if isinstance(t, (ast.Tuple, ast.List)) else [t]):
                if isinstance(e, (ast.Attribute, ast.Subscript)) and self.state(e):
                    self.flag(node, 'changes MACROSS/python state (assignment)')

    def visit_Assign(self, node):
        self._targets(node, node.targets)
        self.generic_visit(node)

    def visit_AnnAssign(self, node):
        self._targets(node, [node.target])
        self.generic_visit(node)

    def visit_AugAssign(self, node):
        t = node.target
        if isinstance(t, ast.Name) and t.id in STATE_NAMES:
            self.flag(node, f"changes '{t.id}' in place")
        else:
            self._targets(node, [t])
        self.generic_visit(node)

    def visit_Delete(self, node):
        self._targets(node, node.targets)
        self.generic_visit(node)


def _stdlib() -> set:
    names = set(getattr(sys, 'stdlib_module_names', ())) | set(sys.builtin_module_names)
    return names | SAFE_MODULES | {'macross', 'pycross', 'pyscan'}


## Files in the diamond's folder (python's first import location) or in corefuncs\pycross
## (on PYTHONPATH) that would be imported instead of python's or MACROSS' own module
def _shadows(script: str) -> list:
    found = []
    names = _stdlib()
    here = path.dirname(path.abspath(__file__))
    mine = {'macross.py', 'pyscan.py', '__init__.py'}
    for d in {path.dirname(path.abspath(script)), here}:
        try:
            entries = listdir(d)
        except OSError:
            continue
        for e in entries:
            full = path.join(d, e)
            stem, ext = path.splitext(e)
            if path.isdir(full):
                if not (path.isfile(path.join(full, '__init__.py')) or path.isfile(path.join(full, '__init__.pyc'))):
                    continue
                stem = e
            elif ext.lower() not in MOD_EXT:
                continue
            if d == here and e in mine:
                continue
            if stem in names:      ## (python matches module names case-sensitively)
                found.append(f"'{full}' would be imported in place of python's '{stem}' module")
    return found


def scan(script: str):
    """ Returns (protect, why): protect is 1 if the script needs approval to run. """
    try:
        with tokenize.open(script) as f:
            src = f.read()
    except (OSError, SyntaxError, UnicodeDecodeError, LookupError) as e:
        return 1, [f"could not be read: {e}"]
    try:
        tree = ast.parse(src, filename=script)
    except (SyntaxError, ValueError) as e:
        return 1, [f"could not be parsed: {e}"]
    s = _Scan(tree)
    s.visit(tree)
    why = list(dict.fromkeys(_shadows(script) + s.why))    ## (de-duplicated, in order)
    return (1 if why else 0), why


def gate(script: str) -> dict:
    """ Launch check for python's valkyrie() (macross._aprGate): hash the file, compare it to
 the 'apr' list in the MACROSS environment (MACONF), and scan it if it isn't approved. Run
 from the command line (--gate) so the calling diamond can't interfere with it. """
    from base64 import b64decode
    from hashlib import sha256
    from os import environ
    try:
        with open(script, 'rb') as f:
            sha = sha256(f.read()).hexdigest().upper()
    except OSError as e:
        return {'run': False, 'approved': False, 'sha256': None, 'why': [f"could not be read: {e}"]}
    ok = set()
    for d in environ.get('MACONF', '').split(';'):
        k, _, v = d.partition('::')
        if k == 'apr' and v:
            try:
                txt = b64decode(v).decode('utf-8')
            except (ValueError, UnicodeDecodeError):
                txt = ''
            for pair in txt.split(','):
                ok.add(pair.partition(':')[2].strip().upper())
    if sha in ok:
        return {'run': True, 'approved': True, 'sha256': sha, 'why': []}
    pr, why = scan(script)
    return {'run': not pr, 'approved': False, 'sha256': sha, 'why': why}


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--gate':
        try:
            sys.stdout.write(json.dumps(gate(sys.argv[2])))
        except Exception as e:      ## fail closed
            sys.stdout.write(json.dumps({'run': False, 'approved': False, 'sha256': None, 'why': [f"pyscan error: {e}"]}))
        sys.exit(0)
    out = []
    for p in sys.argv[1:]:
        try:
            pr, why = scan(p)
        except Exception as e:      ## never crash the menu; fail closed
            pr, why = 1, [f"pyscan error: {e}"]
        out.append({'protect': pr, 'why': why})
    sys.stdout.write(json.dumps({'results': out}))

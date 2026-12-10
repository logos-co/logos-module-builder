"""Refuses native code in a UI package's resources (the Basecamp per-app plan §2.5, §3).

The same rule logosd applies when it reads an installed UI package (logosd `logos_daemon/ui_views/
uiresource.nim`, `isNativeCode` and `hasPluginLine`), applied when the package is built:
- a shared library by its first bytes: ELF, Mach-O (thin or fat, either byte order), PE (`MZ`);
- or by its name (case ignored): ending in `.so`, `.dylib`, `.dll` or `.bundle`, or `.so.` followed by
  dot-separated numbers only (`libfoo.so.1.2`), so `app.bundle.js` is not one;
- a `qmldir` with a `plugin` or `optional plugin` line. A file is a `qmldir` as logosd's `isQmldir` finds
  one (7aa967e, Fable's basecamp-apps recheck): its name without trailing dots and spaces, which Windows
  drops from a name, compared with "qmldir" without ASCII case, since a file system that ignores case opens
  `QMLDIR` for `qmldir`. `qmldir.txt`, `myqmldir` and a folder named `qmldir` are not one.

Usage: ui_resource_check.py DIR...   (exit 1, naming each refused file)
"""
import os
import string
import sys

ASCII_LOWER = str.maketrans(string.ascii_uppercase, string.ascii_lowercase)

MAGIC = {
    b"\x7fELF",
    b"\xfe\xed\xfa\xce", b"\xfe\xed\xfa\xcf", b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",
}


def native_by_name(name):
    lower = name.lower()
    if lower.endswith((".so", ".dylib", ".dll", ".bundle")):
        return True
    at = lower.rfind(".so.")
    if at >= 0:
        tail = lower[at + 4:]
        if tail and tail[0] != "." and tail[-1] != "." and set(tail) <= set("0123456789.") and ".." not in tail:
            return True
    return False


def native_by_bytes(head):
    return head[:4] in MAGIC or head[:2] == b"MZ"


def plugin_line(data):
    for raw in data.decode("utf-8", "replace").splitlines():
        words = raw.split()
        if words and (words[0] == "plugin" or (words[0] == "optional" and len(words) > 1 and words[1] == "plugin")):
            return True
    return False


def is_qmldir(name):
    return name.rstrip(". ").translate(ASCII_LOWER) == "qmldir"


refused = []
for top in sys.argv[1:]:
    for dirpath, _, files in os.walk(top):
        for f in sorted(files):
            path = os.path.join(dirpath, f)
            with open(path, "rb") as fh:
                data = fh.read()
            if native_by_name(f):
                refused.append(f"{path}: named like a shared library")
            elif native_by_bytes(data[:4]):
                refused.append(f"{path}: a shared library by its first bytes")
            elif is_qmldir(f) and plugin_line(data):
                refused.append(f"{path}: a qmldir that loads a native plugin")
for r in refused:
    print(f"refused, native code in a UI resource: {r}", file=sys.stderr)
sys.exit(1 if refused else 0)

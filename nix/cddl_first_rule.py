"""The configuration root of a schema file: the name of its first rule.

RFC 8610 makes the first rule a CDDL document's root. LOGOS-CDCDDLE (l.180-184) drops that implicit choice
and asks a consumer that needs a root to name it by its bound rule name: `mkLogosUiLgxPackage` names it in
the declaration's `root`, computed here from the file and never typed by a caller.

So moving another rule to the top of the file changes the root, and nothing else says so (Fable's fix-round
review). The build's `lcn-conform` run catches it: the configuration value is decoded as the new root, and
init fails unless the value fits that rule too.

Usage: cddl_first_rule.py CONFIG.cddl  (prints the name)
"""
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
# Comments run from `;` to the end of the line. Only the first rule's name is read, before any string.
src = "\n".join(line.split(";", 1)[0] for line in text.splitlines())
m = re.search(r"^\s*([A-Za-z@_$](?:[A-Za-z0-9@_$.-]*[A-Za-z0-9@_$])?)\s*(?:<[^>]*>)?\s*/{0,2}=", src, re.M)
if not m:
    sys.exit(f"{sys.argv[1]}: no rule, so no configuration root")
name = m.group(1)
if name.startswith("$"):
    sys.exit(f"{sys.argv[1]}: the first rule {name} is a socket, not a configuration root")
print(name)

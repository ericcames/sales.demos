#!/usr/bin/env python3
"""Tidy or compare Palo Alto configuration files (#984).

    panos_config.py tidy FILE        rewrite FILE with one setting per line
    panos_config.py diff OLD NEW     say what changed, one line per change

The firewall exports its configuration as one long line, which git cannot show
usefully. diff names each change the way the admin page does, and never prints a
password hash or key: this ends up in a job log.
"""
import sys
import xml.etree.ElementTree as ET

HIDDEN = {"phash", "password", "public-key", "private-key", "secret", "key"}
KINDS = {
    "rulebase/security/rules": "Security rule",
    "rulebase/nat/rules": "Address translation rule",
    "zone": "Zone",
    "service": "Service",
    "address": "Address",
    "interface/ethernet": "Network card",
    "static-route": "Route",
    "mgt-config/users": "Administrator",
}


def text(node):
    """A setting's value. Members of a list are joined."""
    if node.tag in HIDDEN:
        return "(hidden)"
    if len(node) and all(c.tag == "member" for c in node):
        return ", ".join((c.text or "").strip() for c in node)
    return (node.text or "").strip()


def leaves(node, path=()):
    """Every setting below node: {path: (shown value, real value)}."""
    if not len(node) or all(c.tag == "member" for c in node):
        real = (node.text or "").strip() if node.tag in HIDDEN else text(node)
        return {path: (text(node), real)}
    found = {}
    for child in node:
        step = child.get("name") or child.tag
        found.update(leaves(child, path + (step,)))
    return found


def things(node, path=()):
    """Every named thing: {(kind, name): node}, and the order of each list."""
    found, order = {}, {}
    for child in node:
        here = path + (child.tag,)
        joined = "/".join(path)
        kind = next((v for k, v in KINDS.items() if joined.endswith(k)), None)
        if child.tag == "entry" and kind:
            found[(kind, child.get("name"))] = child
            order.setdefault(kind, []).append(child.get("name"))
            continue
        below, below_order = things(child, path if child.tag == "entry" else here)
        found.update(below)
        for k, v in below_order.items():
            order.setdefault(k, []).extend(v)
    return found, order


def compare(old, new, label):
    a, b = leaves(old), leaves(new)
    for path in sorted(set(a) | set(b)):
        was, now = a.get(path), b.get(path)
        if was and now and was[1] == now[1]:
            continue
        name = " ".join(path)
        if (was or now)[0] == "(hidden)":
            yield f"{label}: {name} changed (value hidden)"
        else:
            yield f"{label}: {name} changed from {was[0] or 'empty' if was else 'not set'} to {now[0] or 'empty' if now else 'not set'}"


def without(root, nodes):
    """Remove the named things, so what is left can be compared as a whole."""
    drop = {id(n) for n in nodes}
    for parent in list(root.iter()):
        for child in list(parent):
            if id(child) in drop:
                parent.remove(child)
    return root


def diff(old, new):
    a, a_order = things(old)
    b, b_order = things(new)
    out = []
    for key in sorted(set(a) | set(b)):
        label = f'{key[0]} "{key[1]}"'
        if key not in b:
            out.append(f"{label} was removed")
        elif key not in a:
            shown = [f"{p[-1]} {v[0]}" for p, v in leaves(b[key]).items()
                     if p and p[-1] in ("from", "to", "source", "destination", "service", "action", "port")]
            out.append(f"{label} was added" + (f": {', '.join(shown)}" if shown else ""))
        else:
            out += compare(a[key], b[key], label)
    for kind in a_order:
        both = set(a_order[kind]) & set(b_order.get(kind, []))
        if [n for n in a_order[kind] if n in both] != [n for n in b_order.get(kind, []) if n in both]:
            out.append(f"{kind}s are in a different order")
    out += compare(without(old, a.values()), without(new, b.values()), "Other setting")
    return out


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "tidy":
        root = ET.parse(sys.argv[2]).getroot()
        # An API answer wraps the configuration in <response><result>.
        tree = ET.ElementTree(root if root.tag == "config" else root.find("./result/config"))
        ET.indent(tree)
        tree.write(sys.argv[2], encoding="unicode")
        with open(sys.argv[2], "a", encoding="utf-8") as f:
            f.write("\n")
        return 0
    if len(sys.argv) == 4 and sys.argv[1] == "diff":
        print("\n".join(diff(ET.parse(sys.argv[2]).getroot(), ET.parse(sys.argv[3]).getroot())))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())

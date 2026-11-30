#!/usr/bin/env python3
"""Regenerates apps/flutter/rust/src/api/models.rs from crates/arr-core/src/model.rs. Run from the repo root."""
import re
src = open('crates/arr-core/src/model.rs').read()
out = ["//! Mirrors of `arr_core` model types so flutter_rust_bridge can generate Dart classes.",
       "//! Generated from crates/arr-core/src/model.rs by tool/gen_mirrors.py; do not edit by hand.", "",
       "#![allow(unused_imports)]", "use flutter_rust_bridge::frb;", ""]
names, body = [], []
for m in re.finditer(r'(?:#\[[^\n]*\]\n|///[^\n]*\n)*pub (struct|enum) (\w+) \{(.*?)\n\}\n', src, re.S):
    kind, name, inner = m.groups()
    names.append(name)
    lines = [l for l in inner.split('\n') if not l.strip().startswith(('///', '#['))]
    body.append(f"#[frb(mirror({name}))]\npub {kind} _{name} {{" + "\n".join(lines) + "\n}\n")
out.append("pub use arr_core::{" + ", ".join(names) + "};\n")
out += body
open('apps/flutter/rust/src/api/models.rs', 'w').write("\n".join(out))

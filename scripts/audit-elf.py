#!/usr/bin/env python3
"""Audit ELF binaries and shared libraries for architecture, DT_NEEDED, and max GLIBC version."""

import os
import re
import subprocess
import sys
from collections import defaultdict


def parse_ver(v: str):
    return tuple(int(x) for x in v.split("."))


def is_elf(path: str) -> bool:
    try:
        with open(path, "rb") as f:
            return f.read(4) == b"\x7fELF"
    except OSError:
        return False


def audit_file(path: str):
    env = dict(os.environ)
    env["LC_ALL"] = "C"
    out = subprocess.check_output(
        ["readelf", "-W", "-h", "-d", "-V", path],
        stderr=subprocess.DEVNULL,
        text=True,
        errors="replace",
        env=env,
    )
    machine = ""
    for line in out.splitlines():
        if "Machine:" in line:
            machine = line.split("Machine:", 1)[1].strip()
            break

    needed = re.findall(r"Shared library:\s+\[([^\]]+)\]", out)
    glibc_vers = re.findall(r"Name:\s+GLIBC_([0-9]+(?:\.[0-9]+)+)", out)
    glibcxx_vers = re.findall(r"Name:\s+GLIBCXX_([0-9]+(?:\.[0-9]+)+)", out)
    gcc_vers = re.findall(r"Name:\s+GCC_([0-9]+(?:\.[0-9]+)+)", out)
    return machine, needed, glibc_vers, glibcxx_vers, gcc_vers


def main():
    if len(sys.argv) < 2:
        print("Usage: audit-elf.py <max_glibc_ver> <path1> [path2 ...]", file=sys.stderr)
        sys.exit(2)

    max_allowed = parse_ver(sys.argv[1])
    targets = sys.argv[2:]

    elf_files = []
    for t in targets:
        if os.path.isfile(t):
            if is_elf(t):
                elf_files.append(t)
        elif os.path.isdir(t):
            for root, _, files in os.walk(t):
                for fn in sorted(files):
                    p = os.path.join(root, fn)
                    if not os.path.islink(p) and os.path.isfile(p) and is_elf(p):
                        elf_files.append(p)

    all_needed = set()
    max_glibc = (0, 0)
    max_glibc_file = ""
    max_glibcxx = (0, 0)
    max_gcc = (0, 0)
    machines = set()
    violations = []
    per_lib_versions = defaultdict(set)

    for p in elf_files:
        machine, needed, glibc_vers, glibcxx_vers, gcc_vers = audit_file(p)
        if machine:
            machines.add(machine)
        for lib in needed:
            all_needed.add(lib)
        for v in glibc_vers:
            pv = parse_ver(v)
            per_lib_versions["GLIBC"].add(v)
            if pv > max_glibc:
                max_glibc = pv
                max_glibc_file = p
            if pv > max_allowed:
                violations.append((p, f"GLIBC_{v}"))
        for v in glibcxx_vers:
            per_lib_versions["GLIBCXX"].add(v)
            pv = parse_ver(v)
            if pv > max_glibcxx:
                max_glibcxx = pv
        for v in gcc_vers:
            per_lib_versions["GCC"].add(v)
            pv = parse_ver(v)
            if pv > max_gcc:
                max_gcc = pv

    def fmt_ver(t):
        return ".".join(str(x) for x in t) if t != (0, 0) else "none"

    print(f"Audited ELF files : {len(elf_files)}")
    print(f"ELF Architectures : {', '.join(sorted(machines))}")
    print(f"Max GLIBC symbol  : {fmt_ver(max_glibc)} (limit: {sys.argv[1]}) [{os.path.basename(max_glibc_file)}]")
    print(f"Max GLIBCXX symbol: {fmt_ver(max_glibcxx)}")
    print(f"Max GCC symbol    : {fmt_ver(max_gcc)}")
    print(f"External DT_NEEDED ({len(all_needed)}):")
    for lib in sorted(all_needed):
        print(f"  - {lib}")

    if violations:
        print("\nVIOLATIONS (exceeds target glibc):", file=sys.stderr)
        for p, sym in violations:
            print(f"  {p}: {sym}", file=sys.stderr)
        sys.exit(1)

    if any("X86-64" not in m and "x86-64" not in m for m in machines):
        print(f"\nUnexpected non-x86_64 ELF machine detected: {machines}", file=sys.stderr)
        sys.exit(1)

    print(f"\nCOMPATIBILITY RESULT: PASS (all binaries <= GLIBC_{sys.argv[1]} for SLES 15 SP7 x86_64)")


if __name__ == "__main__":
    main()

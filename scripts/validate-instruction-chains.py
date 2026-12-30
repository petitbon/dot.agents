#!/usr/bin/env python3
"""Check the project instruction files selected by the Agentis launcher."""

import os
from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[2]
ROOT_LIMIT = 3072
CHAIN_LIMIT = 7168
DEFAULT = "AGENTS.md"
OVERRIDE = "AGENTS.override.md"
GROUPS = ("mobile", "sdks", "services", "trends", "web")
SKIP = {
    ".git", ".build", ".cache", ".codex", ".codex-worktrees", ".next", ".worktrees",
    ".yarn", "build", "coverage", "dist", "node_modules", "output", "outputs", "vendor",
}


def owners():
    yield ROOT / ".agents"
    yield ROOT / "docs"
    yield from ROOT.glob("agentis-*")
    for group in GROUPS:
        yield from (ROOT / group).glob("*")


def instruction_dirs(owner):
    """Include deeper working directories where the effective chain changes."""
    for path, dirs, files in os.walk(owner):
        dirs[:] = [name for name in dirs if name not in SKIP]
        if DEFAULT in files or OVERRIDE in files:
            yield Path(path)


def active_chain(directory):
    chain = []
    while True:
        override = directory / OVERRIDE
        selected = override if override.is_file() else directory / DEFAULT
        if selected.is_file():
            chain.append(selected)
        if directory in (ROOT, ROOT / "agentis-journeys") or (directory / "WORKSPACE_CONTEXT.md").is_file():
            return list(reversed(chain))
        directory = directory.parent


def main():
    errors = set()
    # Keep the shared root map bounded even when a local override replaces it.
    for name in (DEFAULT, OVERRIDE):
        guide = ROOT / name
        if guide.is_file() and guide.stat().st_size > ROOT_LIMIT:
            errors.add(f"{guide} is {guide.stat().st_size} bytes; exceeds {ROOT_LIMIT}")

    targets = {ROOT}
    targets.update(ROOT / group for group in GROUPS if (ROOT / group).is_dir())
    for owner in owners():
        if not owner.is_dir() or owner.name in SKIP:
            continue
        guide = owner / DEFAULT
        if (owner / ".git").exists() and (not guide.is_file() or not guide.read_bytes().strip()):
            errors.add(f"{owner} needs a regular AGENTS.md with non-whitespace content describing local ownership and checks")
        targets.update(instruction_dirs(owner))

    for target in targets:
        chain = active_chain(target)
        for guide in chain:
            if guide.name == OVERRIDE and not guide.read_bytes().strip():
                errors.add(f"{guide} is blank and hides AGENTS.md; remove the override or add instructions")
        size = sum(guide.stat().st_size for guide in chain)
        if size > CHAIN_LIMIT:
            sources = " + ".join(str(guide.relative_to(ROOT)) for guide in chain)
            errors.add(f"{sources} produces a {size} byte Agentis instruction chain; exceeds {CHAIN_LIMIT}")

    for message in sorted(errors):
        print(f"FAIL: {message}", file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())

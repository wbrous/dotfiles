#!/usr/bin/env python3
"""Resolve every conflict hunk of one file with an explicit choice per hunk.

Usage: resolve-conflicts.py FILE CHOICE...
CHOICE: ours | theirs | both (ours then theirs) | reverse (theirs then ours) | @PATH (that file's text).
Handles merge and diff3/zdiff3 markers (the base section is dropped).

Exit status 0 and FILE rewritten only when the number of choices equals the number of hunks and every
hunk is well formed; otherwise 1 and FILE is untouched.
"""
import sys


def parse(text):
    """Split text into plain strings and (ours, theirs) tuples. Raises ValueError on a broken hunk."""
    parts, plain, ours, theirs, state = [], [], [], [], None
    for line in text.splitlines(keepends=True):
        if state is None and line.startswith("<<<<<<< "):
            parts.append("".join(plain))
            plain, ours, theirs, state = [], [], [], "ours"
        elif state == "ours" and line.startswith("||||||| "):
            state = "base"
        elif state in ("ours", "base") and line.rstrip("\r\n") == "=======":
            state = "theirs"
        elif state == "theirs" and line.startswith(">>>>>>> "):
            parts.append(("".join(ours), "".join(theirs)))
            state = None
        elif state == "ours":
            ours.append(line)
        elif state == "theirs":
            theirs.append(line)
        elif state is None:
            plain.append(line)
    if state is not None:
        raise ValueError("unterminated conflict hunk")
    parts.append("".join(plain))
    return parts


def pick(choice, ours, theirs):
    """The text a choice stands for. Raises ValueError for an unknown choice."""
    if choice.startswith("@"):
        with open(choice[1:], encoding="utf-8", newline="") as source:
            return source.read()
    table = {"ours": ours, "theirs": theirs, "both": ours + theirs, "reverse": theirs + ours}
    if choice not in table:
        raise ValueError(f"unknown choice {choice!r}")
    return table[choice]


def main(argv):
    if len(argv) < 2:
        sys.exit(__doc__)
    path, choices = argv[0], argv[1:]
    with open(path, encoding="utf-8", newline="") as source:
        text = source.read()
    try:
        parts = parse(text)
        hunks = sum(isinstance(p, tuple) for p in parts)
        if hunks != len(choices):
            sys.exit(f"{path}: {hunks} hunks, {len(choices)} choices")
        remaining = iter(choices)
        out = "".join(pick(next(remaining), *p) if isinstance(p, tuple) else p for p in parts)
    except ValueError as error:
        sys.exit(f"{path}: {error}")
    with open(path, "w", encoding="utf-8", newline="") as target:
        target.write(out)


if __name__ == "__main__":
    main(sys.argv[1:])

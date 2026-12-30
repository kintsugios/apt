#!/usr/bin/env python3
"""Replaces texts in a whole history: git fast-export | this | git fast-import

The rules are in the environment variable MIRROR_RULES, a line for each:
old==>new, applied in order. They reach file contents, commit messages, authors
and committers. The same history and rules always give the same commits, so a
later run only adds to what an earlier one pushed. Changed rules give a
different history, which the push then refuses.
"""
import os
import sys

rules = [tuple(part.encode() for part in line.split("==>", 1))
         for line in os.environ["MIRROR_RULES"].splitlines() if line.strip()]
if not rules or any(len(rule) != 2 or not rule[0] for rule in rules):
    sys.exit("MIRROR_RULES: each line must be old==>new")


def replace(text):
    for old, new in rules:
        text = text.replace(old, new)
    return text


source, target = sys.stdin.buffer, sys.stdout.buffer
while line := source.readline():
    if line.startswith(b"data "):
        data = replace(source.read(int(line[5:])))
        target.write(b"data %d\n" % len(data) + data)
    elif line.startswith((b"author ", b"committer ", b"tagger ")):
        target.write(replace(line))
    else:
        target.write(line)

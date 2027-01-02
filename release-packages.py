#!/usr/bin/python3 -I
"""What a release of KintsugiOS means for the pool, for update-repository.sh

release-packages.py needed <pool>             the files in <pool> that its releases name
release-packages.py copy <pool> <version>     the files of that release, checked: every package
                                              is there in its version, and so is what they depend on

A release is the package kintsugios-release. Its "Breaks: name (<< version)" name each package
with its version. Those of Ubuntu, Mint and T2 Linux are not in the pool and not our matter.
"""
import re
import subprocess
import sys
from pathlib import Path

NAME = "kintsugios-release"
OWN = re.compile(r"(kintsugios-|cutefish-|xdg-desktop-portal-cutefish$)")
# Only for the ISO, or the release itself
NOT_LISTED = (NAME, "cutefish-installer")
HOLDS = {"<<": "lt", "<=": "le", "=": "eq", ">=": "ge", ">>": "gt"}


def compare(left, operator, right):
    return subprocess.run(["dpkg", "--compare-versions", left, operator, right]).returncode == 0


def read(pool):
    """{package: {version: (file, fields)}}"""
    result = {}
    for file in sorted(Path(pool).glob("*.deb")):
        text = subprocess.run(["dpkg-deb", "-f", file], check=True, capture_output=True, text=True).stdout
        fields = dict(re.findall(r"^([A-Za-z0-9-]+): *(.*(?:\n[ \t].*)*)$", text, re.M))
        result.setdefault(fields["Package"], {})[fields["Version"]] = (file, fields)
    return result


def relations(field):
    """[[(name, operator, version), ...alternatives], ...]"""
    result = []
    for group in filter(None, (part.strip() for part in field.replace("\n", " ").split(","))):
        alternatives = []
        for one in group.split("|"):
            name, operator, version = re.fullmatch(
                r"\s*([a-z0-9][a-z0-9.+-]*)(?::\w+)?\s*(?:\(\s*(<<|<=|=|>=|>>)\s*(\S+?)\s*\))?\s*", one).groups()
            alternatives.append((name, operator, version))
        result.append(alternatives)
    return result


def listed(fields):
    return {name: version for [(name, operator, version)] in relations(fields.get("Breaks", "")) if operator == "<<"}


def needed(pool):
    packages = read(pool)
    for _, fields in packages.get(NAME, {}).values():
        for name, version in listed(fields).items():
            if version in packages.get(name, {}):
                print(packages[name][version][0])


def copy(pool, version):
    packages = read(pool)
    if version not in packages.get(NAME, {}):
        sys.exit(f"{NAME} {version} is not in {pool}: publish it there first, and test it")
    release, fields = packages[NAME][version]
    wanted = listed(fields)
    chosen, problems = {NAME: (version, fields)}, []
    files = [release]
    for name, minimum in wanted.items():
        if minimum in packages.get(name, {}):
            file, its_fields = packages[name][minimum]
            files.append(file)
            chosen[name] = (minimum, its_fields)
        elif name in packages or OWN.match(name):
            there = ", ".join(packages.get(name, {})) or "nothing"
            problems.append(f"{name} {minimum} is missing, there is {there}")
    # Who has a package that only testing has would never get an update
    for name in sorted(set(packages) - set(wanted)):
        if name not in NOT_LISTED:
            print(f"only in testing, as the release does not name it: {name}", file=sys.stderr)

    provided = {alternative[0] for _, its_fields in chosen.values()
                for group in relations(its_fields.get("Provides", "")) for alternative in group}
    for name, (_, its_fields) in sorted(chosen.items()):
        for kind in ("Pre-Depends", "Depends"):
            for group in relations(its_fields.get(kind, "")):
                def holds(one):
                    other, operator, wants = one
                    if other in chosen:
                        return operator is None or compare(chosen[other][0], HOLDS[operator], wants)
                    return other in provided or not (OWN.match(other) or other in packages)
                if not any(map(holds, group)):
                    text = " | ".join(f"{n} ({o} {v})" if o else n for n, o, v in group)
                    problems.append(f"{name} needs {text}, which is not in the release")
    if problems:
        sys.exit(f"{version} can't go to stable:\n  " + "\n  ".join(problems))
    print("\n".join(map(str, files)))


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["needed", pool]:
            needed(pool)
        case ["copy", pool, version]:
            copy(pool, version)
        case _:
            sys.exit(__doc__)

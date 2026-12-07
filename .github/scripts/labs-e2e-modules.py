"""Which course modules labs-e2e tests, as a JSON matrix for the job (decision D23).

    labs-e2e-modules.py all                     every module that has labs
    labs-e2e-modules.py changed <files>         modules touched by a PR (git diff -z output)
    labs-e2e-modules.py only <module> [<lab>]   a manual run: one module, or the module of one lab
    labs-e2e-modules.py self-test

Prints {"include": [{"module": "1", "dir": "01-foundation"}, ...]}. A module without labs yet is
left out, so it gets no job. Only the Python standard library: course.yaml is read line by line.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# Changes here can break any lab, so every module runs.
SHARED = ("vms/", "vm-lib/", "devlab-core/src/main/", "labs/course.yaml",
          ".github/workflows/labs-e2e.yml", ".github/scripts/vm-test-summary.py",
          ".github/scripts/labs-e2e-modules.py",
          "devlab-core/src/test/java/dev/devlab/core/LabCycleVmTest.java",
          "devlab-core/src/test/java/dev/devlab/core/LabSelection.java")


def course_modules(root=ROOT):
    """[(module id, dir)] from labs/course.yaml, in course order."""
    modules, current = [], None
    with open(os.path.join(root, "labs", "course.yaml"), encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s*-\s*id:\s*(\d+)\s*$", line)
            if m:
                current = m.group(1)
                continue
            m = re.match(r"\s*dir:\s*([\w.-]+)\s*$", line)
            if m and current is not None:
                modules.append((current, m.group(1)))
                current = None
    return modules


def has_labs(root, folder):
    path = os.path.join(root, "labs", folder)
    return os.path.isdir(path) and any(
        os.path.isfile(os.path.join(path, lab, "lab.yaml")) for lab in os.listdir(path))


def select(modules, changed):
    """Modules a PR touches: its lab folders, or all of them for shared files."""
    if any(p.startswith(SHARED) for p in changed):
        return [m for m, _ in modules]
    dirs = {d: m for m, d in modules}
    picked = set()
    for p in changed:
        parts = p.split("/")
        if len(parts) > 2 and parts[0] == "labs" and parts[1] in dirs:
            picked.add(dirs[parts[1]])
        elif parts[0] == "labs":
            return [m for m, _ in modules]  # something under labs/ outside a module: be safe
    return [m for m, _ in modules if m in picked]


def matrix(modules, ids, root=ROOT):
    rows = [{"module": m, "dir": d} for m, d in modules if m in ids and has_labs(root, d)]
    return {"include": rows}


def only(modules, module, lab, root=ROOT):
    """A manual run: one module, or the module of one lab. A typo fails instead of a green run."""
    if lab:
        if not re.fullmatch(r"\d+\.\d+-[a-z0-9-]+", lab):
            raise ValueError(f"not a lab id: {lab!r}")
        of_lab = lab.split(".", 1)[0]
        if module and module != of_lab:
            raise ValueError(f"lab {lab} is not in module {module}")
        module = of_lab
    if not re.fullmatch(r"\d+", module or ""):
        raise ValueError(f"not a module number: {module!r}")
    result = matrix(modules, [module], root)
    if not result["include"]:
        raise ValueError(f"module {module} is not in course.yaml or has no labs yet")
    if lab and not os.path.isfile(
            os.path.join(root, "labs", result["include"][0]["dir"], lab, "lab.yaml")):
        raise ValueError(f"no lab {lab} in module {module}")
    return result


def self_test():
    mods = [("1", "01-foundation"), ("2", "02-vms"), ("12", "12-x")]
    assert select(mods, ["labs/02-vms/2.1-a/check.sh"]) == ["2"]
    assert select(mods, ["labs/01-foundation/1.1-a/README.md", "docs/x.md"]) == ["1"]
    assert select(mods, ["labs/12-x/12.1-a/lab.yaml"]) == ["12"]
    assert select(mods, ["vm-lib/check.sh"]) == ["1", "2", "12"]
    assert select(mods, ["labs/course.yaml"]) == ["1", "2", "12"]
    assert select(mods, ["devlab-core/src/main/java/X.java"]) == ["1", "2", "12"]
    assert select(mods, ["labs/README.md"]) == ["1", "2", "12"]
    assert select(mods, ["devlab-app/src/main/x.html"]) == []
    real = course_modules()
    assert real and real[0] == ("1", "01-foundation"), real
    # Every module folder with labs must be in course.yaml as this parser reads it; otherwise it
    # would silently drop out of every run (e.g. if course.yaml switched to quoted values).
    folders = sorted(d for d in os.listdir(os.path.join(ROOT, "labs"))
                     if re.match(r"\d\d-", d) and has_labs(ROOT, d))
    assert sorted(d for _, d in real if has_labs(ROOT, d)) == folders, (real, folders)
    assert matrix(real, ["1"])["include"] == [{"module": "1", "dir": "01-foundation"}]
    assert only(real, "", "1.1-shell-basics")["include"][0]["module"] == "1"
    for bad in [("02", ""), ("99", ""), ("", "9.1-x"), ("2", "1.1-shell-basics"), ("", "1.1; rm"),
                ("", "1.99-nope")]:
        try:
            only(real, *bad)
        except ValueError:
            continue
        raise AssertionError(f"only{bad} should fail")
    print("self-test ok")


def main(argv):
    mode = argv[1] if len(argv) > 1 else "all"
    modules = course_modules()
    if mode == "self-test":
        self_test()
        return
    if mode == "all":
        ids = [m for m, _ in modules]
    elif mode == "changed":
        with open(argv[2], encoding="utf-8", errors="surrogateescape") as f:
            ids = select(modules, [p for p in f.read().split("\0") if p])
    elif mode == "only":
        try:
            result = only(modules, argv[2] if len(argv) > 2 else "",
                          argv[3] if len(argv) > 3 else "")
        except ValueError as e:
            sys.exit(str(e))
        print(json.dumps(result))
        return
    else:
        sys.exit(__doc__)
    print(json.dumps(matrix(modules, ids)))


if __name__ == "__main__":
    main(sys.argv)

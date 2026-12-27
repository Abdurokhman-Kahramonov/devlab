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
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# Changes here can break any lab, so every module runs.
SHARED = ("vms/", "vm-lib/", "devlab-core/src/main/", "labs/course.yaml",
          ".github/workflows/labs-e2e.yml", ".github/scripts/vm-test-summary.py",
          ".github/scripts/labs-e2e-modules.py",
          "devlab-core/src/test/java/dev/devlab/core/LabCycleVmTest.java",
          "devlab-core/src/test/java/dev/devlab/core/LabSelection.java")

# Exceptions: helpers and VMs that only these modules use. The self-test checks that no lab of another
# module names them. The nightly run tests everything anyway.
OWNED = {
    "vm-lib/k8s.sh": ("4", "5", "7", "8", "9"),
    "vm-lib/guard.sh": ("5", "7", "8", "9"),
    "vm-lib/gitea.sh": ("5", "8", "9"),
    "vm-lib/hello-repo.sh": ("5", "8", "9"),
    "vm-lib/jenkins.sh": ("5", "8"),
    "vm-lib/gitlab.sh": ("5",),
    "vm-lib/mon.sh": ("7", "9"),
    "vm-lib/sec.sh": ("8", "9"),
    # Module 8: refuses to send attack traffic to a stale /etc/hosts address (D63).
    "vm-lib/peer.sh": ("8",),
    # Module 8's tools on ci (Module 2's VMs get their packages straight from apt, D60).
    "vm-lib/sectools.sh": ("5", "6", "8", "9"),
    # The cloud (module 6).
    "vm-lib/cloud.sh": ("6",),
    "vms/cloud.yaml": ("6",),
    "vms/cloud-cloud-init.yaml": ("6",),
    # OpenTofu: the Capstone, and Module 6's providers.
    "vm-lib/tofu.sh": ("6", "9"),
    # The Capstone (module 9).
    "vm-lib/capstone.sh": ("9",),
    "vms/cap.yaml": ("9",),
    "vms/cap-cloud-init.yaml": ("9",),
    "vms/k8s.yaml": ("4", "7"),
    "vms/k8s-cloud-init.yaml": ("4", "7"),
    "vms/ci.yaml": ("5", "8"),
    "vms/ci-cloud-init.yaml": ("5", "8"),
    "vms/gitlab.yaml": ("5",),
    "vms/gitlab-cloud-init.yaml": ("5",),
    "vms/mon.yaml": ("7",),
    "vms/mon-cloud-init.yaml": ("7",),
    "vms/sec.yaml": ("8",),
    "vms/sec-cloud-init.yaml": ("8",),
    # Module 2's VMs, which 8.1, 8.2 and 8.8 use too (web2 only Module 2).
    "vms/lb.yaml": ("2", "8"),
    "vms/web1.yaml": ("2", "8"),
    "vms/web2.yaml": ("2",),
    "vms/db.yaml": ("2", "8"),
    "vms/lb-cache-cloud-init.yaml": ("2", "8"),
    "vms/web-cache-cloud-init.yaml": ("2", "8"),
    "vms/db-cache-cloud-init.yaml": ("2", "8"),
}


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
    if any(p.startswith(SHARED) and p not in OWNED for p in changed):
        return [m for m, _ in modules]
    dirs = {d: m for m, d in modules}
    picked = {m for p in changed for m in OWNED.get(p, ())}
    for p in changed:
        parts = p.split("/")
        if len(parts) > 2 and parts[0] == "labs" and parts[1] in dirs:
            picked.add(dirs[parts[1]])
        elif parts[0] == "labs":
            return [m for m, _ in modules]  # something under labs/ outside a module: be safe
    return [m for m, _ in modules if m in picked]


def foreign_uses(modules, root=ROOT):
    """Files of labs that use something OWNED by other modules."""
    found = []
    for path, owners in OWNED.items():
        name = os.path.basename(path)
        if path.startswith("vm-lib/"):
            use = re.compile(r"/lib/" + re.escape(name))
        else:  # a VM: vms: [a, b] in lab.yaml
            vm = name.removesuffix(".yaml").removesuffix("-cloud-init")
            use = re.compile(r"^vms:.*\b" + re.escape(vm) + r"\b", re.M)
        for module, folder in modules:
            if module in owners:
                continue
            for base, _, files in os.walk(os.path.join(root, "labs", folder)):
                for f in files:
                    if f.endswith((".sh", ".yaml")):
                        with open(os.path.join(base, f), encoding="utf-8") as text:
                            if use.search(text.read()):
                                found.append((os.path.join(base, f), path))
    # Shared helpers and VMs too: what runs in other modules must not use it either.
    everyone = {module for module, _ in modules}
    for folder in ("vm-lib", "vms"):
        for f in sorted(os.listdir(os.path.join(root, folder))):
            user = f"{folder}/{f}"
            if not f.endswith((".sh", ".yaml")):
                continue
            with open(os.path.join(root, folder, f), encoding="utf-8") as text:
                # Comments may name any file.
                code = "\n".join(l for l in text.read().splitlines() if not l.lstrip().startswith("#"))
            for path, owners in OWNED.items():
                if path != user and re.search(r"(?<![\w-])" + re.escape(os.path.basename(path)), code) \
                        and not set(OWNED.get(user, everyone)) <= set(owners):
                    found.append((os.path.join(root, user), path))
    return found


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
    five = [("1", "01-foundation"), ("4", "04-kubernetes"), ("5", "05-cicd")]
    assert select(five, ["vm-lib/gitea.sh", "labs/05-cicd/5.1-a/check.sh"]) == ["5"]
    assert select(five, ["vm-lib/k8s.sh"]) == ["4", "5"]
    assert select(five, ["vm-lib/gitea.sh", "vm-lib/check.sh"]) == ["1", "4", "5"]
    eight = [("1", "01-foundation"), ("2", "02-vms"), ("5", "05-cicd"), ("8", "08-security")]
    assert select(eight, ["vm-lib/sectools.sh"]) == ["5", "8"]
    assert select(eight, ["vms/web-cache-cloud-init.yaml"]) == ["2", "8"]
    real = course_modules()
    assert select(real, ["vm-lib/tofu.sh"]) == ["6", "9"]
    with tempfile.TemporaryDirectory() as fake:  # a shared helper that starts to use an owned one
        for d in ("labs", "vm-lib", "vms"):
            os.mkdir(os.path.join(fake, d))
        with open(os.path.join(fake, "vm-lib", "docker.sh"), "w", encoding="utf-8") as f:
            f.write("# k8s.sh\nsource /opt/devlab/lib/k8s.sh\n")
        assert [p for _, p in foreign_uses(five, fake)] == ["vm-lib/k8s.sh"]
    assert not foreign_uses(real), foreign_uses(real)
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

"""Writes the real-VM lab results to the GitHub job summary: one line per lab, and for a failing lab
the step that failed (start, check before/after solve, reset) with the check items (M5)."""
import glob
import os
import re
import sys
import xml.etree.ElementTree as ET

rows, failed = [], 0
for path in sorted(glob.glob("devlab-core/target/surefire-reports/TEST-*LabCycleVmTest*.xml")):
    for case in ET.parse(path).getroot().iter("testcase"):
        name = case.get("name", "?")
        # Surefire names look like 'fullCycle(String) "1.1-shell-basics"' or
        # 'fullCycle(String)[1] 1.1-shell-basics' depending on the version: keep just the lab id.
        quoted = re.search(r'"([^"]+)"', name)
        lab = quoted.group(1) if quoted else (name.split("]", 1)[-1].strip() or name)
        problem = case.find("failure")
        if problem is None:
            problem = case.find("error")
        secs = float(case.get("time", "0"))
        if problem is None:
            rows.append(f"| {lab} | PASS | {secs:.0f} s | |")
        else:
            failed += 1
            msg = (problem.get("message") or problem.text or "").strip().splitlines()
            detail = " ".join(msg[:3]).replace("|", r"\|")[:600]
            rows.append(f"| {lab} | **FAIL** | {secs:.0f} s | {detail} |")

module = os.environ.get("MODULE")
title = f"## Labs on real VMs: module {module}" if module else "## Labs on real VMs"
out = [title, "", "| Lab | Result | Time | What failed |", "|---|---|---|---|"]
out += rows or ["| (no results: the test did not run, see the log) | | | |"]
summary = os.environ.get("GITHUB_STEP_SUMMARY")
text = "\n".join(out) + "\n"
if summary:
    with open(summary, "a", encoding="utf-8") as f:
        f.write(text)
print(text)
sys.exit(0)

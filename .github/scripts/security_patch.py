"""Audit the Python 3.12 constraints and change only vulnerable patch versions."""
import json
import re
import subprocess
import sys
from pathlib import Path

from packaging.utils import canonicalize_name
from packaging.version import Version


def pins():
    lines = Path("requirements.lock").read_text().splitlines()
    versions = {}
    for line in lines:
        name, version = line.split("==")
        if not re.fullmatch(r"[a-z0-9.-]+", name) or name in versions:
            raise ValueError(f"Bad or duplicate pin: {name}")
        versions[name] = str(Version(version))
    if not versions:
        raise ValueError("Empty lock file")
    return versions


def patch(current, vulnerabilities):
    old = Version(current)
    fixes = []
    for advisory in vulnerabilities:
        candidates = [Version(v) for v in advisory["fix_versions"]]
        safe = [v for v in candidates if v > old and v.release[:2] == old.release[:2]
                and len(v.release) == 3 and not v.is_prerelease and not v.is_postrelease
                and not v.local and v.epoch == old.epoch]
        if not safe:
            raise ValueError(f'{advisory["id"]} needs manual review, no forward patch available')
        fixes.append(min(safe))
    return str(max(fixes))


def audit():
    locked = pins()
    result = subprocess.run(
        ["python", "-m", "pip_audit", "--strict", "--disable-pip", "--no-deps",
         "--format=json", "-r", "requirements.lock"], capture_output=True, text=True)
    if result.returncode not in (0, 1) or not result.stdout:
        raise RuntimeError("pip-audit could not complete")
    records = json.loads(result.stdout)["dependencies"]
    if {canonicalize_name(p["name"]): p["version"] for p in records} != locked:
        raise ValueError("Audit did not cover every locked package")
    affected = {canonicalize_name(p["name"]): p["vulns"] for p in records if p["vulns"]}
    if result.returncode != int(bool(affected)):
        raise ValueError("Incomplete pip-audit result")
    return locked, affected


if __name__ == "__main__":
    locked, affected = audit()
    if affected:
        for name, findings in affected.items():
            print(name, locked[name], [v["id"] for v in findings], flush=True)
        if "--check" in sys.argv:
            raise SystemExit("Vulnerable dependencies in requirements.lock")
        for name, findings in affected.items():
            locked[name] = patch(locked[name], findings)
            print("Proposed version", locked[name])
        Path("requirements.lock").write_text("".join(f"{k}=={v}\n" for k, v in locked.items()))
        if audit()[1]:
            raise SystemExit("The proposed patch still has known advisories")

    # Check the complete graph, including runtime extras and the test client.
    report = subprocess.check_output([
        "python", "-m", "pip", "install", "--dry-run", "--ignore-installed",
        "--only-binary=:all:", "--quiet", "--report", "-", "-r", "requirements-dev.txt"])
    packages = [entry["metadata"] for entry in json.loads(report)["install"]]
    if {canonicalize_name(p["name"]): p["version"] for p in packages} != locked:
        raise SystemExit("Resolution changed the package set or versions. Review the lock manually.")

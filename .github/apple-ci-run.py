"""Run all configured Apple destinations in one GitHub-hosted macOS job."""
import json
import os
from pathlib import Path
import subprocess
import sys


def destination_ids():
    inventory = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"], text=True
    ))
    result = {}
    for runtime, sims in inventory["devices"].items():
        platform, _, version = runtime.rsplit(".", 1)[-1].partition("-")
        sort_version = tuple(map(int, version.split("-"))) if version else ()
        for sim in sims:
            if sim["isAvailable"]:
                result.setdefault((platform, sim["name"]), []).append((sort_version, sim["udid"]))
    return {key: max(value)[1] for key, value in result.items()}


def run(argv):
    return subprocess.run(argv, check=False).returncode


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_OS") != "macOS":
        raise SystemExit("Apple app tests require the GitHub-hosted macOS lane.")
    mode = os.environ["APPLE_CI_MODE"]
    devices = json.loads(os.environ["APPLE_CI_DEVICES"])
    package = os.environ.get("APPLE_CI_UNIT_PACKAGE")
    output = Path(os.environ["RUNNER_TEMP"]) / "apple-results"
    output.mkdir()
    failures = []
    builds = {}
    if mode in {"apple-unit", "apple-ui"} and package and run(["swift", "test", "--package-path", package]):
        failures.append("Swift package unit tests")
    sims = destination_ids()
    for device in devices:
        name, scheme, dest = (device[key] for key in ("name", "scheme", "destination"))
        platform = dest.split(",")[0]
        key = (scheme, platform)
        target = device.get("unit" if mode == "apple-unit" else "ui")
        if (mode == "apple-ui" and not target) or (key in builds and (mode == "apple-build" or not target)):
            continue
        if platform.endswith(" Simulator"):
            model = dest.split("name=", 1)[1]
            udid = sims.get((platform.removeprefix("platform=").removesuffix(" Simulator"), model))
            if not udid:
                failures.append(f"{name}: required simulator unavailable ({model})")
                continue
            dest = f"{platform},id={udid}"
        common = ["xcodebuild", "-scheme", scheme, "-destination", dest]
        if device.get("project"):
            common.extend(("-project", device["project"]))
        settings = device.get("settings", ["CODE_SIGNING_ALLOWED=NO"])
        if key not in builds:
            derived = str(output / f"{name}-products")
            if run([*common, "-derivedDataPath", derived, "build-for-testing", *settings]):
                failures.append(f"{name}: build")
                builds[key] = None
                continue
            builds[key] = derived
        derived = builds[key]
        if target and derived and mode != "apple-build":
            if run([*common, "-derivedDataPath", derived, "test-without-building", f"-only-testing:{target}",
                    "-resultBundlePath", str(output / f"{name}.xcresult"),
                    "-parallel-testing-enabled", "NO", "-test-timeouts-enabled", "YES",
                    "-maximum-test-execution-time-allowance", "300", *settings]):
                failures.append(f"{name}: {target}")
    if not builds:
        failures.append("No Apple app build ran")
    if failures:
        print("\n".join(failures), file=sys.stderr)
    return bool(failures)


if __name__ == "__main__":
    raise SystemExit(main())

"""Daily Apple test run: plan shards, run one shard on a macOS runner, merge the results.

    apple-daily.py plan    [--tests-per-shard N] [--rotation I/N]   print the shard matrix (JSON)
    apple-daily.py kit     --out DIR                      SocialHubKit unit tests (swift test)
    apple-daily.py run     --device D --shard I/N --out DIR   one UI shard (build, run, retry failures once)
    apple-daily.py summary --results DIR --out FILE       merge every shard result into one JSON file

A rotation run (--rotation I/N, the six-hourly full run) tests one N-th of the UI classes, chosen by a
stable hash, plus every core flow (tests/core-flows.json) on iPhone. iPad runs only the classes that
check iPad layout. Screenshot-only tests are skipped there. Each class therefore runs once per N runs.

Used only by .github/workflows/apple-daily.yml. Every command writes plain JSON; a failed test is
never dropped: a test that fails and then passes on the single retry is reported as `flaky`.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import subprocess
import sys
import time
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APPLE = ROOT / "apple"

# name -> scheme, destination, test target and the sources that define its test classes.
DEVICES = {
    "iphone": {"scheme": "SocialHub_iOS", "destination": "platform=iOS Simulator,name=iPhone 17",
               "target": "SocialHubUITests", "dirs": ["SocialHubUITests"]},
    "ipad": {"scheme": "SocialHub_iOS", "destination": "platform=iOS Simulator,name=iPad Air 11-inch (M4)",
             "target": "SocialHubUITests", "dirs": ["SocialHubUITests"]},
    "macos": {"scheme": "SocialHub_macOS", "destination": "platform=macOS", "target": "SocialHubMacUITests",
              "dirs": ["SocialHubMacUITests"],
              "files": ["LiveCallPairUITests", "CommunityReviewUITests", "ChatMessageMenuUITests",
                        "ComposerSurfaceUITests", "ImageCropGestureUITests", "ContactInviteUITests",
                        "RefinedPicturesUITests"]},
    "watch": {"scheme": "SocialHubWatch", "destination": "platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)",
              "target": "SocialHubWatchUITests", "dirs": ["SocialHubWatchUITests"]},
}
# Extra phone models that the Billing screen is checked on (same tests as apple-ci-run.py).
EXTRA_PHONES = {
    "iphone-mini": ("iPhone 13 mini", ["PlansUITests/testTheBillingPageShowsUsageTiersAndPurchases",
                                       "UpgradeSheetUITests/testTheWelcomeNoteShowsOnce"]),
    "iphone-promax": ("iPhone 17 Pro Max", ["PlansUITests/testTheBillingPageShowsUsageTiersAndPurchases",
                                            "UpgradeSheetUITests/testTheWelcomeNoteShowsOnce"]),
}
# Classes that take several times longer than the others count more when shards are balanced.
HEAVY = {"LongChatUITests": 6}
CLASS_RE = re.compile(r"^\s*(?:final\s+)?class\s+(\w+)\s*:", re.M)
TEST_RE = re.compile(r"func\s+(test\w+)\s*\(")
CHUNK_TESTS = 12           # tests per xcodebuild call (own result bundle, so a hang loses one chunk)
BUDGET_SECONDS = 95 * 60   # a shard stops starting new chunks after this; the rest is reported as not run


def classes_of(device: str) -> dict[str, list[str]]:
    """Test class -> its test method names, for one device's UI test target."""
    cfg = DEVICES[device]
    paths = []
    for directory in cfg["dirs"]:
        paths += sorted((APPLE / directory).glob("*.swift"))
    for stem in cfg.get("files", []):
        paths.append(APPLE / "SocialHubUITests" / f"{stem}.swift")
    found: dict[str, list[str]] = {}
    for path in paths:
        text = path.read_text(encoding="utf-8")
        marks = [(m.start(), m.group(1)) for m in CLASS_RE.finditer(text)]
        for i, (start, name) in enumerate(marks):
            end = marks[i + 1][0] if i + 1 < len(marks) else len(text)
            tests = TEST_RE.findall(text[start:end])
            if tests and name.endswith("Tests"):
                found[name] = tests
    return found


IPAD_RE = re.compile(r"ipad|isPad|userInterfaceIdiom", re.I)
SCREENSHOT_RE = re.compile(r"Screenshot")


def core_flows() -> list[str]:
    path = ROOT / "tests" / "core-flows.json"
    return [entry["id"] for entry in json.loads(path.read_text())["apple"]] if path.is_file() else []


def ipad_classes() -> set[str]:
    """UI test classes whose source checks iPad layout (the only ones the rotation runs on iPad)."""
    found = set()
    for path in sorted((APPLE / "SocialHubUITests").glob("*.swift")):
        text = path.read_text(encoding="utf-8")
        if IPAD_RE.search(text):
            found.update(name for _, name in ((m.start(), m.group(1)) for m in CLASS_RE.finditer(text)))
    return found


def rotation_items(device: str, rotation: str) -> dict[str, int]:
    """Items (Class or Class/test) of one rotation run with their weights."""
    index, count = (int(x) for x in rotation.split("/"))
    classes = classes_of(device)
    if device == "ipad":
        allowed = ipad_classes()
        classes = {n: t for n, t in classes.items() if n in allowed}
    weight = {name: len(tests) * HEAVY.get(name, 1) for name, tests in classes.items()}
    # Balanced, deterministic groups: heaviest class first into the lightest group; ties by name hash
    # so that adding one class moves few others.
    groups, load = [[] for _ in range(count)], [0] * count
    for name in sorted(weight, key=lambda n: (-weight[n], zlib.crc32(n.encode()))):
        g = min(range(count), key=lambda k: (load[k], k))
        groups[g].append(name)
        load[g] += weight[name]
    items = {name: weight[name] for name in groups[index - 1]}
    if device == "iphone":
        for test in core_flows():
            if test.split("/")[0] not in items:
                items[test] = 1
    return items


def shard_classes(device: str, index: int, count: int, rotation: str = "") -> list[str]:
    """Greedy balance: heaviest classes first, each to the currently lightest shard (deterministic)."""
    if rotation:
        weight = rotation_items(device, rotation)
        classes = weight
    else:
        classes = classes_of(device)
        weight = {name: len(tests) * HEAVY.get(name, 1) for name, tests in classes.items()}
    bins: list[list[str]] = [[] for _ in range(count)]
    load = [0] * count
    for name in sorted(classes, key=lambda n: (-weight[n], n)):
        i = min(range(count), key=lambda k: (load[k], k))
        bins[i].append(name)
        load[i] += weight[name]
    return sorted(bins[index])


def plan(per_shard: int, only: str = "", rotation: str = "") -> dict:
    """The shard matrix. `only` ("kit,iphone:ChatsUITests,macos:LongChatUITests/testX") limits it to a rerun."""
    if only:
        wanted: dict[str, list[str]] = {}
        for item in (i.strip() for i in only.split(",") if i.strip()):
            if item == "kit":
                continue
            device, _, test = item.partition(":")
            if device not in DEVICES or not test:
                raise SystemExit(f"bad --only item {item!r}: use kit or <iphone|ipad|macos|watch>:<Class[/test]>")
            wanted.setdefault(device, []).append(test)
        include = [{"device": d, "shard": "1/1", "key": f"{d}-rerun", "runner": "macos-26", "only": ",".join(t)}
                   for d, t in wanted.items()]
        return {"include": include, "ui": "true" if include else "false"}
    include = []
    for device in DEVICES:
        if rotation:
            total = sum(rotation_items(device, rotation).values())
            if not total:
                continue
        else:
            total = sum(len(t) * HEAVY.get(n, 1) for n, t in classes_of(device).items())
        count = max(1, math.ceil(total / per_shard))
        include += [{"device": device, "shard": f"{i + 1}/{count}", "key": f"{device}-{i + 1}-of-{count}",
                     "runner": "macos-26", "only": "", "rotation": rotation} for i in range(count)]
    if not rotation or rotation.startswith("1/"):
        include += [{"device": name, "shard": "1/1", "key": f"{name}-1-of-1", "runner": "macos-26", "only": "",
                     "rotation": rotation} for name in EXTRA_PHONES]
    return {"include": include, "ui": "true"}


# ---------------------------------------------------------------- running tests


def sh(argv: list[str], **kw) -> subprocess.CompletedProcess:
    print("+ " + " ".join(argv), flush=True)
    return subprocess.run(argv, check=False, **kw)


def simulator_id(kind: str, model: str) -> str | None:
    inventory = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True))
    best = None
    for runtime, sims in inventory["devices"].items():
        platform, _, version = runtime.rsplit(".", 1)[-1].partition("-")
        if platform != kind:
            continue
        key = tuple(int(p) for p in version.split("-") if p.isdigit())
        for sim in sims:
            if sim["isAvailable"] and sim["name"] == model and (best is None or key > best[0]):
                best = (key, sim["udid"])
    return best[1] if best else None


def destination(spec: str) -> str | None:
    if not spec.startswith("platform="):
        return spec
    platform = spec.split(",")[0].removeprefix("platform=")
    if platform == "macOS":
        return spec
    kind = platform.removesuffix(" Simulator")
    model = spec.split("name=", 1)[1]
    udid = simulator_id(kind, model)
    if not udid and kind == "iOS":
        created = subprocess.run(["xcrun", "simctl", "create", model, model], capture_output=True, text=True)
        udid = created.stdout.strip() if created.returncode == 0 else None
    return f"platform={platform},id={udid}" if udid else None


def parse_xcresult(bundle: Path) -> list[dict]:
    """Every test case of one result bundle: id (Class/test), status, seconds, first failure message."""
    out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)],
                         capture_output=True, text=True)
    if out.returncode:
        return []
    cases: list[dict] = []

    def walk(node: dict, trail: list[str]):
        kind, name = node.get("nodeType", ""), node.get("name", "")
        if kind == "Test Case":
            messages = []

            def collect(n):
                if n.get("nodeType") == "Failure Message":
                    messages.append(n.get("name", ""))
                for c in n.get("children", []):
                    collect(c)
            collect(node)
            suite = trail[-1] if trail else ""
            status = {"Passed": "passed", "Failed": "failed", "Skipped": "skipped"}.get(node.get("result", ""), "failed")
            cases.append({"id": f"{suite}/{re.sub(r'[(][)]$', '', name)}", "status": status,
                          "seconds": _seconds(node.get("duration")), "message": (messages[0] if messages else "")[:400]})
            return
        for child in node.get("children", []):
            walk(child, trail + ([name] if kind == "Test Suite" else []))

    for root in json.loads(out.stdout).get("testNodes", []):
        walk(root, [])
    return cases


def _seconds(text) -> float:
    m = re.search(r"([\d.]+)", str(text or ""))
    return float(m.group(1)) if m else 0.0


def xcodebuild(common: list[str], derived: str, action: str, selection: list[str], bundle: Path | None, settings: list[str]) -> int:
    argv = [*common, "-derivedDataPath", derived, action, *selection, *settings]
    if bundle:
        argv += ["-resultBundlePath", str(bundle), "-parallel-testing-enabled", "NO",
                 "-test-timeouts-enabled", "YES", "-maximum-test-execution-time-allowance", "120"]
    return sh(argv).returncode


def run_shard(device: str, shard: str, out: Path, only: str = "", rotation: str = "") -> int:
    index, count = (int(x) for x in shard.split("/"))
    index -= 1
    temp = Path(os.environ.get("RUNNER_TEMP", "/tmp"))
    result = {"device": device, "shard": shard, "tests": [], "build": "ok", "not_run": []}
    out.mkdir(parents=True, exist_ok=True)
    if device in EXTRA_PHONES:
        model, wanted = EXTRA_PHONES[device]
        cfg = {**DEVICES["iphone"], "destination": f"platform=iOS Simulator,name={model}"}
        selection_ids = wanted
    else:
        cfg = DEVICES[device]
        selection_ids = [i for i in only.split(",") if i] if only else shard_classes(device, index, count, rotation)
    dest = destination(cfg["destination"])
    if not dest:
        result.update(build="failed", error=f"required simulator unavailable ({cfg['destination']})")
        (out / "result.json").write_text(json.dumps(result, indent=1))
        return 1
    target = cfg["target"]
    common = ["xcodebuild", "-project", str(APPLE / "SocialHub.xcodeproj"), "-scheme", cfg["scheme"], "-destination", dest]
    settings = ["CODE_SIGNING_ALLOWED=NO"]
    derived = str(temp / f"products-{device}")
    if xcodebuild(common, derived, "build-for-testing", [], None, settings):
        result.update(build="failed", error="build-for-testing failed")
        (out / "result.json").write_text(json.dumps(result, indent=1))
        return 1
    journal = temp / "long-chat-journal.json"
    if journal.exists():
        os.environ["SOCIALHUB_CHAT_BENCH_JOURNAL"] = str(journal)
    # Chunks of about CHUNK_TESTS tests, each with its own result bundle.
    sizes = {n: len(t) for n, t in classes_of(device).items()} if device not in EXTRA_PHONES else {}
    # Screenshot-only tests document the UI; the rotation run skips them (core flows never are).
    skips = [] if not rotation else [f"-skip-testing:{target}/{n}/{t}" for n, tests in classes_of(device).items()
                                     for t in tests if SCREENSHOT_RE.search(t) and f"{n}/{t}" not in core_flows()]
    chunks, current, size = [], [], 0
    for item in selection_ids:
        current.append(item)
        size += sizes.get(item, 1)
        if size >= CHUNK_TESTS:
            chunks.append(current)
            current, size = [], 0
    if current:
        chunks.append(current)
    started = time.time()
    seen: dict[str, dict] = {}
    for n, chunk in enumerate(chunks):
        if time.time() - started > BUDGET_SECONDS:
            result["not_run"] += [c for rest in chunks[n:] for c in rest]
            break
        bundle = out / f"chunk-{n}.xcresult"
        xcodebuild(common, derived, "test-without-building",
                   [f"-only-testing:{target}/{c}" for c in chunk] + [k for k in skips if k.split("/")[1] in {c.split("/")[0] for c in chunk}],
                   bundle, settings)
        cases = parse_xcresult(bundle)
        if not cases:  # the bundle is missing or unreadable: the chunk crashed before reporting
            result["not_run"] += chunk
        for case in cases:
            seen[case["id"]] = case
        if not any(c["status"] == "failed" for c in cases):
            sh(["rm", "-rf", str(bundle)])  # keep only the bundles that have a failure
    failed = [c for c in seen.values() if c["status"] == "failed"]
    if only and failed and time.time() - started < BUDGET_SECONDS + 15 * 60:
        # A focused diagnostic can distinguish a repeatable failure from a flaky case.
        bundle = out / "retry.xcresult"
        ids = [c["id"] for c in failed]
        xcodebuild(common, derived, "test-without-building", [f"-only-testing:{target}/{i}" for i in ids], bundle, settings)
        for case in parse_xcresult(bundle):
            before = seen.get(case["id"])
            if before and before["status"] == "failed":
                if case["status"] == "passed":
                    before.update(status="flaky", first_failure=before["message"], message="failed once, passed on the retry")
                else:
                    before["retried"] = True
    result["tests"] = sorted(seen.values(), key=lambda c: c["id"])
    result["seconds"] = round(time.time() - started)
    (out / "result.json").write_text(json.dumps(result, indent=1))
    hard = [c for c in result["tests"] if c["status"] == "failed"]
    print(f"{device} {shard}: {len(result['tests'])} tests, {len(hard)} failed, "
          f"{sum(c['status'] == 'flaky' for c in result['tests'])} flaky, {len(result['not_run'])} not run", flush=True)
    return 1 if hard or result["not_run"] else 0


# ---------------------------------------------------------------- kit


KIT_CASE = re.compile(r"Test Case '-\[(?:\w+\.)?(\w+) (\w+)\]' (passed|failed|skipped) \(([\d.]+) seconds\)")
KIT_ERROR = re.compile(r"error: -\[(?:\w+\.)?(\w+) (\w+)\] : (.*)")


def run_kit(out: Path, package: str) -> int:
    area = "core-smoke" if package == "CoreSmoke" else "kit"
    if package == "CoreSmoke" and sys.platform == "darwin":
        core = APPLE / "build" / "core"
        library = "libsocialhub_apple_core.a"
        # The slice folder is named after its architectures (macos-arm64, macos-arm64_x86_64).
        bundled = next(iter(sorted((core / "SocialHubCore.xcframework").glob(f"macos-*/{library}"))), None)
        link = core / "macos" / library
        if bundled and not link.exists():
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(bundled)
    out.mkdir(parents=True, exist_ok=True)
    log = out / f"{area}.log"
    with log.open("w") as handle:
        proc = subprocess.run(["swift", "test", "--package-path", str(APPLE / package)],
                              stdout=handle, stderr=subprocess.STDOUT, text=True)
    text = log.read_text(errors="replace")
    messages: dict[str, str] = {}
    for m in KIT_ERROR.finditer(text):
        messages.setdefault(f"{m.group(1)}/{m.group(2)}", m.group(3)[:400])
    tests = [{"id": f"{m.group(1)}/{m.group(2)}", "status": m.group(3), "seconds": float(m.group(4)),
              "message": messages.get(f"{m.group(1)}/{m.group(2)}", "")} for m in KIT_CASE.finditer(text)]
    result = {"device": area, "shard": "1/1", "tests": tests, "build": "ok" if tests else "failed", "not_run": []}
    if not tests:
        result["error"] = "no test result in the swift test output (build failure?): " + " | ".join(text.strip().splitlines()[-5:])[:600]
    (out / "result.json").write_text(json.dumps(result, indent=1))
    failed = [t for t in tests if t["status"] == "failed"]
    print(f"{area}: {len(tests)} tests, {len(failed)} failed (exit {proc.returncode})", flush=True)
    return 1 if failed or not tests or proc.returncode else 0


# ---------------------------------------------------------------- summary


def summarize(results: Path) -> dict:
    areas: dict[str, dict] = {}
    failed: list[dict] = []
    flaky: list[dict] = []
    problems: list[str] = []
    for path in sorted(results.rglob("result.json")):
        data = json.loads(path.read_text())
        area = "apple-" + re.sub(r"-\d+-of-\d+$", "", data["device"])
        a = areas.setdefault(area, {"passed": 0, "failed": 0, "flaky": 0, "skipped": 0, "not_run": 0, "collected": 0})
        for t in data["tests"]:
            a["collected"] += 1
            a[{"passed": "passed", "failed": "failed", "flaky": "flaky", "skipped": "skipped"}[t["status"]]] += 1
            row = {"area": area, "id": t["id"], "message": t.get("message", "")}
            (failed if t["status"] == "failed" else flaky if t["status"] == "flaky" else []).append(row)
        a["not_run"] += len(data.get("not_run", []))
        if data.get("build") != "ok":
            problems.append(f"{area} {data['shard']}: {data.get('error', 'build failed')}")
        if data.get("not_run"):
            problems.append(f"{area} {data['shard']}: {len(data['not_run'])} test classes not run (time budget or crash)")
    return {"areas": areas, "failed_tests": failed, "flaky_tests": flaky, "problems": problems}


def verify_summary(results: Path, output: Path) -> int:
    summary = json.loads(output.read_text())
    problems = summary["problems"]
    matrix = json.loads(os.environ.get("MATRIX") or "{}")
    expected = [entry["key"] for entry in matrix.get("include", [])]
    only = os.environ.get("ONLY", "")
    required = ["PLAN_RESULT"]
    if expected:
        required.append("PREPARE_RESULT")
        # A complete matrix can fail for named UI assertions. The release controller compares
        # those with historical main. Missing, cancelled and broken shards still block.
        ui_result = os.environ.get("UI_RESULT")
        if ui_result not in ("success", "failure"):
            problems.append(f"UI_RESULT: {ui_result}")
        elif ui_result == "failure" and not any(
            row["area"] not in ("apple-kit", "apple-core-smoke") for row in summary["failed_tests"]
        ):
            problems.append("UI_RESULT failed without named UI test failures")
    if not only or "kit" in only.split(","):
        expected.append("kit")
        required.append("KIT_RESULT")
    if not only:
        expected.append("core-smoke")
        required.append("CORE_SMOKE_RESULT")
    for key in expected:
        if not (results / f"result-{key}" / "result.json").is_file():
            problems.append(f"Missing Apple result: {key}")
    for job in required:
        if os.environ.get(job) != "success":
            problems.append(f"{job}: {os.environ.get(job, 'missing')}")
    if not expected:
        problems.append("No Apple jobs were planned")
    summary["source_sha"] = os.environ.get("SOURCE_COMMIT")
    output.write_text(json.dumps(summary, indent=1))
    return int(bool(problems or summary["failed_tests"] or summary["flaky_tests"]))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan"); p.add_argument("--tests-per-shard", type=int, default=45); p.add_argument("--only", default="")
    p.add_argument("--rotation", default="", help="I/N: one N-th of the UI classes plus the core flows")
    k = sub.add_parser("kit"); k.add_argument("--out", type=Path, required=True)
    k.add_argument("--package", choices=("SocialHubKit", "CoreSmoke"), default="SocialHubKit")
    r = sub.add_parser("run"); r.add_argument("--device", required=True); r.add_argument("--shard", required=True)
    r.add_argument("--out", type=Path, required=True); r.add_argument("--only", default="")
    r.add_argument("--rotation", default="")
    s = sub.add_parser("summary"); s.add_argument("--results", type=Path, required=True); s.add_argument("--out", type=Path, required=True)
    v = sub.add_parser("verify-summary"); v.add_argument("--results", type=Path, required=True); v.add_argument("--out", type=Path, required=True)
    d = sub.add_parser("destination"); d.add_argument("device", choices=DEVICES)
    x = sub.add_parser("xcresult-failures"); x.add_argument("bundle", type=Path)
    args = parser.parse_args()
    if args.cmd == "xcresult-failures":
        for case in parse_xcresult(args.bundle):
            if case["status"] == "failed":
                print(f"Failed XCTest: {case['id']}")
        return 0
    if args.cmd == "destination":
        resolved = destination(DEVICES[args.device]["destination"])
        if not resolved:
            raise SystemExit(f"No available simulator for {args.device}")
        print(resolved)
        return 0
    if args.cmd == "verify-summary":
        return verify_summary(args.results, args.out)
    if args.cmd == "plan":
        if args.rotation and not re.fullmatch(r"[1-9]\d*/[1-9]\d*", args.rotation):
            raise SystemExit("--rotation must be I/N")
        print(json.dumps(plan(args.tests_per_shard, args.only, args.rotation), separators=(",", ":")))
        return 0
    if args.cmd == "kit":
        return run_kit(args.out, args.package)
    if args.cmd == "run":
        return run_shard(args.device, args.shard, args.out, args.only, args.rotation)
    summary = summarize(args.results)
    args.out.write_text(json.dumps(summary, indent=1))
    for area, c in summary["areas"].items():
        print(f"{area}: {c['passed']} passed, {c['failed']} failed, {c['flaky']} flaky, {c['skipped']} skipped, {c['not_run']} not run")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Run a command on one committed revision in an E2B sandbox and download files it made.

Like the shared `e2b_repo_run.py` (same template, slot queue and daily budget, used through the
dev server's E2B runner modules from the outside), plus `--fetch REMOTE=LOCAL`: after the command
succeeds each REMOTE file is downloaded to LOCAL before the sandbox is killed. SocialHub uses it
for heavy builds whose output the dev server only installs (`scripts/staging-deploy.sh`).

    fetch_run.py --repo PATH --revision SHA --sandbox-root DIR [--timeout S]
                 [--fetch /remote/file=/local/file]... [--env NAME]... -- command...

`--env NAME` passes the dev-server value of NAME into the command's environment (build
arguments, never secrets). Exit status: the command's, 124 on timeout, 75 when E2B is
unavailable (no slot, budget used up, no key) so callers can retry later.
"""

from __future__ import annotations

import argparse
import os
import shlex
import subprocess
import sys
import time
from pathlib import Path

EXIT_UNAVAILABLE = 75
ARCHIVE_PATH = "/home/user/repo-source.tar.gz"


def runner_modules() -> None:
    """Put the dev server's shared E2B runner modules on the import path."""
    runner = os.environ.get("SOCIALHUB_E2B_RUNNER") or str(Path.home() / "projects/OpenMates/scripts/e2b_repo_run.py")
    sys.path.insert(0, str(Path(runner).resolve().parent))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", type=Path, required=True)
    parser.add_argument("--revision", default="HEAD")
    parser.add_argument("--timeout", type=int, default=3600)
    parser.add_argument("--sandbox-root", required=True)
    parser.add_argument("--fetch", action="append", default=[], metavar="REMOTE=LOCAL")
    parser.add_argument("--env", action="append", default=[], metavar="NAME")
    parser.add_argument("--label", default="socialhub-build")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command or not args.sandbox_root.startswith("/"):
        parser.error("supply an absolute --sandbox-root and a command after --")
    fetches = []
    for item in args.fetch:
        remote, sep, local = item.partition("=")
        if not sep or not remote.startswith("/") or not local:
            parser.error(f"--fetch needs /remote/path=local/path, got {item!r}")
        fetches.append((remote, Path(local)))

    runner_modules()
    import e2b_dev_capacity
    import heavy_remote
    from e2b import CommandExitException, Sandbox, SandboxException, TimeoutException

    commit = subprocess.check_output(
        ["git", "-C", str(args.repo), "rev-parse", "--verify", "--end-of-options", f"{args.revision}^{{commit}}"],
        text=True,
    ).strip()
    archive = subprocess.check_output(["git", "-C", str(args.repo), "archive", "--format=tar.gz", commit])
    env = heavy_remote.sandbox_env("node")
    for name in args.env:
        if name in os.environ:
            env[name] = os.environ[name]

    try:
        slot = e2b_dev_capacity.acquire(f"{args.label}: {commit[:12]}", 1800, announce=heavy_remote.say)
        if slot is None:
            print("e2b: no E2B capacity available", file=sys.stderr)
            return EXIT_UNAVAILABLE
        with slot:
            if exhausted := e2b_dev_capacity.budget_exhausted():
                print(f"e2b: {exhausted}", file=sys.stderr)
                return EXIT_UNAVAILABLE
            sandbox = Sandbox.create(template=heavy_remote.TEMPLATE_ALIAS, timeout=args.timeout + 600,
                                     api_key=heavy_remote.e2b_api_key(), metadata={"purpose": args.label})
            started = time.monotonic()
            try:
                sandbox.files.write(ARCHIVE_PATH, archive)
                root = shlex.quote(args.sandbox_root)
                heavy_remote.checked(sandbox, f"mkdir -p {root} && tar -xzf {ARCHIVE_PATH} -C {root}", 120,
                                     "extracting the repository source")
                print(f"Revision {commit} in Linux E2B sandbox {sandbox.sandbox_id}", flush=True)
                try:
                    result = sandbox.commands.run(
                        shlex.join(command), cwd=args.sandbox_root, timeout=args.timeout, envs=env,
                        on_stdout=lambda data: print(data, end="", flush=True),
                        on_stderr=lambda data: print(data, end="", file=sys.stderr, flush=True),
                        retain_output=False,
                    )
                    status = result.exit_code
                except CommandExitException as error:
                    status = error.exit_code
                if status == 0:
                    for remote, local in fetches:
                        local.parent.mkdir(parents=True, exist_ok=True)
                        partial = local.with_name(local.name + ".part")
                        with partial.open("wb") as out:
                            for chunk in sandbox.files.read(remote, format="stream"):
                                out.write(chunk)
                        partial.replace(local)
                        print(f"Downloaded {remote} ({local.stat().st_size / 1048576:.1f} MiB) to {local}", flush=True)
                return status
            except TimeoutException:
                print("E2B run timed out", file=sys.stderr)
                return 124
            finally:
                try:
                    sandbox.kill()
                except SandboxException as error:
                    print(f"E2B sandbox cleanup failed and will expire automatically: {error}", file=sys.stderr)
                e2b_dev_capacity.record_spend(time.monotonic() - started, heavy_remote.SANDBOX_CPUS,
                                              heavy_remote.SANDBOX_MEMORY_MB)
    except heavy_remote.RemoteUnavailable as error:
        print(f"e2b: {error}", file=sys.stderr)
        return EXIT_UNAVAILABLE


if __name__ == "__main__":
    sys.exit(main())

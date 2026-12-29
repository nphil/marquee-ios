#!/usr/bin/env python3
"""Runs a CI command with a time limit and tells a stall apart from a failure.

usage: stall_guard.py SECONDS [--stdout-only] -- COMMAND...

The command's output passes through; test starts are also written to stderr at once, so the log names the
last one. It exits with the command's own code. A command still running after SECONDS is killed, with the
simulators and processes written to the log first, and the exit code is 124 (worth another attempt), or 1
if a test had failed and not passed since (a failure, never retried). One that ends by itself meanwhile
counts as if it had been in time.
"""

import collections
import os
import re
import signal
import subprocess
import sys
import threading

EVENT = re.compile(
    r"Test [Cc]ase '(?P<xc>.+?)' (?P<xcstate>started|passed|failed)"
    r"|[◇✔✘] (?:Test|Suite) (?P<st>.+?) (?P<ststate>started|passed|failed|recorded an issue)"
)


def say(text):
    print(f"stall_guard: {text}", file=sys.stderr, flush=True)


def show(command, lines=80):
    say("$ " + " ".join(command))
    try:
        out = subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=60).stdout
    except (OSError, subprocess.TimeoutExpired) as error:
        out = str(error)
    print("\n".join(out.splitlines()[:lines]), file=sys.stderr, flush=True)


def diagnose():
    show(["xcrun", "simctl", "list", "devices"])
    processes = subprocess.run(
        ["ps", "-Ao", "pid=,etime=,%cpu=,command="], capture_output=True, text=True, errors="replace"
    ).stdout.splitlines()
    wanted = [line for line in processes if re.search(r"xcodebuild|xctest|SWBBuildService|testmanagerd", line)]
    print("\n".join(line[:240] for line in wanted), file=sys.stderr, flush=True)
    for line in wanted[:4]:
        show(["sample", line.split()[0], "3"], lines=120)


def main():
    limit = float(sys.argv[1])
    split = sys.argv.index("--")
    command = sys.argv[split + 1:]
    merge = "--stdout-only" not in sys.argv[2:split]

    child = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT if merge else None,
        start_new_session=True,
    )
    tail = collections.deque(maxlen=40)
    failed = set()
    last = [None]

    def pump():
        for raw in child.stdout:
            sys.stdout.buffer.write(raw)
            sys.stdout.buffer.flush()
            line = raw.decode(errors="replace").rstrip()
            tail.append(line)
            event = EVENT.search(line)
            if not event:
                continue
            name = event["xc"] or event["st"]
            state = event["xcstate"] or event["ststate"]
            if state == "started":
                last[0] = name
                say(f"started {name}")
            elif state == "passed":
                failed.discard(name)
            else:
                failed.add(name)

    reader = threading.Thread(target=pump, daemon=True)
    reader.start()
    try:
        code = child.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        say(f"still running after {limit:.0f} s: {' '.join(command)}")
        say(f"last test started: {last[0] or 'none'}")
        say("last output:")
        print("\n".join(tail), file=sys.stderr, flush=True)
        diagnose()
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except (PermissionError, ProcessLookupError):
            pass  # It has ended: macOS answers a signal to such a group with "not permitted".
        code = child.wait()
        reader.join(timeout=10)
        if code == -signal.SIGKILL:
            if failed:
                say("failed before the stall: " + ", ".join(sorted(failed)))
                os._exit(1)
            os._exit(124)
        say("it ended by itself after all")
    reader.join(timeout=10)
    os._exit(code if code >= 0 else 128 - code)


if __name__ == "__main__":
    main()

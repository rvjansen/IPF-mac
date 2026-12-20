"""Warm-cache, end-to-end rxipfc benchmark on macOS. Run from repo root."""
import argparse
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time

BUILD = Path("macos/build")


def document(topics, repeats=1, unique=False, reverse=False):
    lines = [":userdoc.", ":title.Benchmark"]
    for topic in range(topics):
        lines.append(f":h1.Topic {topic}")
        start = 100 * topic if unique else 0
        ids = range(start, start + 100)
        if reverse:
            ids = (100 * topics - 1 - i for i in ids)
        lines.extend([":p." + " ".join(f"w{i:05}" for i in ids)] * repeats)
    return "\n".join(lines + [":euserdoc.", ""])


def measure(command):
    start = time.perf_counter_ns()
    with subprocess.Popen(command) as child:
        _, status, usage = os.wait4(child.pid, 0)
        elapsed = (time.perf_counter_ns() - start) / 1e6
        child.returncode = os.waitstatus_to_exitcode(status)
        if child.returncode:
            raise subprocess.CalledProcessError(child.returncode, command)
    cpu = 1000 * (usage.ru_utime + usage.ru_stime)
    return elapsed, cpu, usage.ru_maxrss / 1048576


def compare(folder, label, source, runs):
    ipf = folder / "book.ipf"
    ipf.write_text(source, encoding="ascii")
    target = folder / "rxipfc.inf"
    samples = []
    for iteration in range(runs + 1):
        target.unlink(missing_ok=True)
        result = measure([BUILD / "bin/rxipfc", ipf, target])
        output = target.read_bytes()
        if not iteration:
            expected = output
        elif not output or output != expected:
            raise ValueError(f"{label} produced different files")
        else:
            samples.append(result)
    wall, cpu, rss = map(statistics.median, zip(*samples))
    print(f"{label:23} {len(source):7} {wall:8.2f} {cpu:8.2f} {rss:6.1f}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=7)
    args = parser.parse_args()
    if sys.platform != "darwin" or args.runs < 1:
        parser.error("Use macOS and a positive run count (RSS units are platform-specific)")
    print(f"Median of {args.runs} runs after one warm-up. Times in ms, RSS in MiB.")
    print("Workload                  bytes    rxipfc: wall/CPU/RSS")
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
        folder = Path(tmp)
        compare(folder, "hello", Path(__file__).with_name("hello.ipf").read_text(), args.runs)
        for topics, repeats in [(10, 1), (100, 1), (100, 5)]:
            compare(folder, f"{100*topics*repeats} shared", document(topics, repeats), args.runs)
        for topics in [10, 50, 100]:
            compare(folder, f"{100*topics} unique", document(topics, unique=True), args.runs)
        compare(folder, "5000 unique descending", document(50, unique=True, reverse=True), args.runs)


if __name__ == "__main__":
    main()

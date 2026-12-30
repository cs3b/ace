#!/usr/bin/env python3
"""Wall time of N runs of a command: min, median and p95 in milliseconds.

/usr/bin/time prints "real" with two decimals, so it cannot resolve a
native run of a few milliseconds; perf_counter around each spawn can.
The spawn overhead (fork + exec) is the same for every variant compared.
"""
import statistics
import subprocess
import sys
import time


def main():
    runs = int(sys.argv[1])
    cmd = sys.argv[2:]
    times = []
    for _ in range(runs):
        started = time.perf_counter()
        subprocess.run(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        times.append((time.perf_counter() - started) * 1000.0)
    times.sort()

    def at(fraction):
        index = round(fraction * (len(times) - 1))
        return times[index]

    print(f"{times[0]:.2f} {statistics.median(times):.2f} {at(0.95):.2f}")


if __name__ == "__main__":
    main()

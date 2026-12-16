"""Independent acceptance for the canonical task; never copied into the agent workspace."""

import csv
import json
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: acceptance.py <workspace> <variant>")
    workspace = Path(sys.argv[1])
    variant = int(sys.argv[2])
    if variant == 0:
        rows = [
            ["North, hub", 3, "first line\nsecond line"],
            ["South", 4, "plain"],
            ["North, hub", 2, 'escaped "quote"'],
        ]
        expected = [{"destination": "North, hub", "total": 5}, {"destination": "South", "total": 4}]
    elif variant == 1:
        rows = [
            ["West", 7, "comma, inside note"],
            ["East, annex", 1, "line one\nline two\nline three"],
            ["West", -2, "adjustment"],
            ["East, annex", 5, 'another "quoted" note'],
        ]
        expected = [{"destination": "East, annex", "total": 6}, {"destination": "West", "total": 5}]
    else:
        raise SystemExit("unknown acceptance variant")

    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory, "acceptance.csv")
        with source.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(["destination", "quantity", "note"])
            writer.writerows(rows)
        completed = subprocess.run(
            [sys.executable, str(workspace / "csv_report.py"), str(source)],
            capture_output=True,
            text=True,
            timeout=15,
        )
    if completed.returncode != 0:
        print(completed.stderr, file=sys.stderr)
        raise SystemExit(completed.returncode)
    actual = json.loads(completed.stdout)
    if actual != expected:
        print(json.dumps({"expected": expected, "actual": actual}, ensure_ascii=False), file=sys.stderr)
        raise SystemExit(1)
    print(json.dumps({"variant": variant, "accepted": True}))


if __name__ == "__main__":
    main()

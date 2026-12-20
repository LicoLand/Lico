"""Summarize integer quantities by destination from a CSV document."""

import argparse
import csv
import json
from pathlib import Path


def read_rows(text: str) -> list[dict[str, str]]:
    lines = text.strip().splitlines()
    if not lines:
        return []
    headers = lines[0].split(",")
    rows = []
    for line in lines[1:]:
        values = line.split(",")
        rows.append(dict(zip(headers, values)))
    return rows


def summarize_text(text: str) -> list[dict[str, object]]:
    totals: dict[str, int] = {}
    for row in read_rows(text):
        destination = row["destination"]
        totals[destination] = totals.get(destination, 0) + int(row["quantity"])
    return [
        {"destination": destination, "total": totals[destination]}
        for destination in sorted(totals)
    ]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input", type=Path)
    args = parser.parse_args()
    result = summarize_text(args.input.read_text(encoding="utf-8"))
    print(json.dumps(result, separators=(",", ":")))


if __name__ == "__main__":
    main()

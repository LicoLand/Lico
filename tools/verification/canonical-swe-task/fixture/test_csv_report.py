import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from csv_report import summarize_text


class CsvReportTests(unittest.TestCase):
    def test_summarizes_plain_rows_in_destination_order(self):
        document = "destination,quantity,note\nNorth,2,first\nSouth,3,second\nNorth,1,third\n"
        self.assertEqual(
            summarize_text(document),
            [{"destination": "North", "total": 3}, {"destination": "South", "total": 3}],
        )

    def test_cli_preserves_the_json_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory, "input.csv")
            source.write_text("destination,quantity,note\nWest,4,plain\n", encoding="utf-8")
            completed = subprocess.run(
                [sys.executable, str(Path(__file__).with_name("csv_report.py")), str(source)],
                check=True,
                capture_output=True,
                text=True,
            )
        self.assertEqual(json.loads(completed.stdout), [{"destination": "West", "total": 4}])


if __name__ == "__main__":
    unittest.main()

# CSV summaries are wrong for valid quoted fields

Users report that the CSV summary CLI returns incorrect totals or rejects valid
exports when a note contains a comma, a newline, or escaped quotation marks.

Please locate the cause and repair it. Preserve the existing command-line
arguments and the JSON output contract. Add focused regression coverage and run
the test suite. Treat the repository tests and normal CSV semantics as the
acceptance criteria; no particular explanation format is required.

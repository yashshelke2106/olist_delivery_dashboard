"""Run a check SQL file (default sql/02_check_totals.sql) and print every SELECT result.

Usage (from the project root):
    uv run python src/check_totals.py
    uv run python src/check_totals.py sql/03_check_routes.sql
"""
import pathlib
import sys

import duckdb

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_SQL = ROOT / "sql" / "02_check_totals.sql"


def main() -> None:
    import os
    os.chdir(ROOT)
    sql_file = ROOT / sys.argv[1] if len(sys.argv) > 1 else DEFAULT_SQL
    con = duckdb.connect()
    for stmt in sql_file.read_text(encoding="utf-8").split(";"):
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        result = con.execute(body)
        if body.upper().startswith(("SELECT", "WITH")):
            print(result.df().to_string(index=False), "\n")


if __name__ == "__main__":
    main()

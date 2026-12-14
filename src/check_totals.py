"""Run sql/02_check_totals.sql and print every SELECT result.

Usage (from the project root): uv run python src/check_totals.py
"""
import pathlib

import duckdb

ROOT = pathlib.Path(__file__).resolve().parents[1]
SQL = ROOT / "sql" / "02_check_totals.sql"


def main() -> None:
    import os
    os.chdir(ROOT)
    con = duckdb.connect()
    for stmt in SQL.read_text(encoding="utf-8").split(";"):
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        result = con.execute(body)
        if body.upper().startswith(("SELECT", "WITH")):
            print(result.df().to_string(index=False), "\n")


if __name__ == "__main__":
    main()

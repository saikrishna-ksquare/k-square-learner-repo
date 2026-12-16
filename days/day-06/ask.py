"""Runs one SQL question against the claims activity log and prints the answer as a table.

Usage:
  python3 ask.py queries/1_look.sql          run a saved question
  python3 ask.py "SELECT COUNT(*) FROM log"  run a question typed inline

The log is the client's export, data/claims_activity_log.csv. In every question
it is called simply `log`. DuckDB reads the file directly: there is no database
server to start, and nothing is changed in the file.
"""
import sys
from pathlib import Path

import duckdb

HERE = Path(__file__).parent
CSV = HERE / "data" / "claims_activity_log.csv"

if len(sys.argv) != 2:
    sys.exit('Give one question: a .sql file, or SQL in quotes. Example: python3 ask.py queries/1_look.sql')

arg = sys.argv[1]
if arg.endswith(".sql"):
    path = Path(arg) if Path(arg).exists() else HERE / arg
    if not path.exists():
        sys.exit(f"File not found: {arg}. Are you in ~/fde/days/day-06? Run: cd ~/fde/days/day-06")
    sql = path.read_text()
else:
    sql = arg

con = duckdb.connect()  # an in-memory database: it disappears when the script ends
con.execute(f"CREATE VIEW log AS SELECT * FROM read_csv('{CSV}', timestampformat='%Y-%m-%d %H:%M')")
try:
    con.sql(sql).show(max_rows=40, max_width=160)
except duckdb.Error as e:
    sys.exit(f"DuckDB could not run this question:\n{e}")

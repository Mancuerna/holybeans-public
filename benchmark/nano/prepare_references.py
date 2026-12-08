"""Convert the independent Spanish audit columns to benchmark comparison values."""
import csv
import json
import sys
from pathlib import Path

columns = {"process": "Proceso de referencia", "variety": "Variedad de referencia",
           "tastingNotes": "Notas de referencia"}
with Path(sys.argv[1]).open(encoding="utf-8-sig", newline="") as src:
    refs = {row["URL"]: {key: row[col].strip() for key, col in columns.items()
                         if row[col].strip()} for row in csv.DictReader(src, delimiter=";")}
refs.update(json.loads(Path(__file__).with_name("international_references.json").read_text()))
Path(sys.argv[2]).write_text(json.dumps(refs, ensure_ascii=False), encoding="utf-8")

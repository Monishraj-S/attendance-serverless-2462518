"""Cloud-independent attendance CSV validation and summarisation."""
import csv
import io
from datetime import datetime, timezone, timedelta
from pathlib import PurePosixPath
from threading import Lock

REQUIRED = {"student_id", "name", "classes_held", "classes_attended"}
_lock = Lock()
_last = None

class InvalidFile(ValueError):
    pass

def is_csv(name):
    return name.lower().endswith(".csv")

def summarise(raw):
    try:
        reader = csv.DictReader(io.StringIO(raw.decode("utf-8-sig"), newline=""), strict=True)
        fields = reader.fieldnames or []
        if not REQUIRED.issubset(fields):
            raise InvalidFile("Missing columns: " + ", ".join(sorted(REQUIRED - set(fields))))
        if len(fields) != len(set(fields)):
            raise InvalidFile("Duplicate column names")
        percentages, below, seen = [], [], set()
        for row in reader:
            line = reader.line_num
            if None in row or any(row.get(k) is None for k in REQUIRED):
                raise InvalidFile(f"Malformed row at line {line}")
            student_id, name = row["student_id"].strip(), row["name"].strip()
            if not student_id or not name or student_id in seen:
                raise InvalidFile(f"Empty or duplicate student identity at line {line}")
            seen.add(student_id)
            try:
                held, attended = int(row["classes_held"]), int(row["classes_attended"])
            except ValueError as exc:
                raise InvalidFile(f"Invalid class count at line {line}") from exc
            if held <= 0 or not 0 <= attended <= held:
                raise InvalidFile(f"Invalid attendance range at line {line}")
            pct = 100 * attended / held
            percentages.append(pct)
            if pct < 75:
                below.append({"student_id": student_id, "name": name, "attendance_percentage": round(pct, 2)})
        if not percentages:
            raise InvalidFile("CSV contains no student rows")
        return {"number_of_students": len(percentages), "average_attendance_percentage": round(sum(percentages)/len(percentages), 2), "students_below_75": below}
    except (UnicodeDecodeError, csv.Error) as exc:
        raise InvalidFile("Invalid UTF-8 or CSV format") from exc

def summary_name(name):
    global _last
    with _lock:
        now = datetime.now(timezone.utc)
        if _last is not None and now <= _last:
            now = _last + timedelta(microseconds=1)
        _last = now
    stamp = now.strftime("%Y%m%dT%H%M%S%fZ")
    return f"{PurePosixPath(name).name}-{stamp}.json"

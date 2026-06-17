from __future__ import annotations

import re
import sys
from pathlib import Path
from typing import Any

from workload_sheet_utils import read_sheet_payload, rows_as_dicts


BASE = Path("HYA/Workload/2026")
MONTH_RE = re.compile(r"^\d{4}-\d{2}$")
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
TIME_RE = re.compile(r"^\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?$")
STATUSES = {"Not Started", "In Progress", "On Hold", "Done", "Cancelled"}


def main() -> None:
    tasks = rows_as_dicts(read_sheet_payload(BASE / "tasks-database.sheet"))
    subtasks = rows_as_dicts(read_sheet_payload(BASE / "subtasks-database.sheet"))
    logs = rows_as_dicts(read_sheet_payload(BASE / "logs-database.sheet"))

    errors: list[str] = []
    errors.extend(check_unique(tasks, "task_id", "tasks"))
    errors.extend(check_unique(subtasks, "subtask_id", "subtasks"))
    errors.extend(check_unique(logs, "log_id", "logs"))

    task_ids = {str(row.get("task_id", "")) for row in tasks}
    subtask_ids = {str(row.get("subtask_id", "")) for row in subtasks}

    for row in tasks:
        require(row, "task_id", "task", errors)
        require(row, "month", "task", errors)
        require(row, "title", "task", errors)
        check_month(row, "month", "task", errors)
        check_month(row, "start_month", "task", errors, allow_empty=True)
        check_month(row, "end_month", "task", errors, allow_empty=True)
        check_date(row, "start_date", "task", errors, allow_empty=True)
        check_date(row, "due_date", "task", errors, allow_empty=True)

    for row in subtasks:
        require(row, "subtask_id", "subtask", errors)
        require(row, "task_id", "subtask", errors)
        require(row, "month", "subtask", errors)
        require(row, "title", "subtask", errors)
        require(row, "status", "subtask", errors)
        if row.get("task_id") not in task_ids:
            errors.append(f"subtask {row.get('subtask_id')} references missing task {row.get('task_id')}")
        if row.get("status") and row.get("status") not in STATUSES:
            errors.append(f"subtask {row.get('subtask_id')} has invalid status {row.get('status')}")
        check_month(row, "month", "subtask", errors)
        check_month(row, "start_month", "subtask", errors, allow_empty=True)
        check_month(row, "end_month", "subtask", errors, allow_empty=True)
        check_date(row, "start_date", "subtask", errors, allow_empty=True)
        check_date(row, "due_date", "subtask", errors, allow_empty=True)
        check_date(row, "completed_date", "subtask", errors, allow_empty=True)

    for row in logs:
        require(row, "log_id", "log", errors)
        require(row, "subtask_id", "log", errors)
        require(row, "time", "log", errors)
        require(row, "summary", "log", errors)
        if row.get("subtask_id") not in subtask_ids:
            errors.append(f"log {row.get('log_id')} references missing subtask {row.get('subtask_id')}")
        if row.get("time") and not TIME_RE.match(str(row.get("time"))):
            errors.append(f"log {row.get('log_id')} has invalid time {row.get('time')}")

    tasks_with_subtasks = {str(row.get("task_id", "")) for row in subtasks}
    draft_tasks = sorted(task_ids - tasks_with_subtasks)

    print(f"tasks={len(tasks)} subtasks={len(subtasks)} logs={len(logs)} draft_tasks={len(draft_tasks)}")
    if draft_tasks:
        print("draft_tasks=" + ", ".join(draft_tasks))

    if errors:
        for error in errors:
            print("ERROR: " + error)
        sys.exit(1)


def check_unique(rows: list[dict[str, Any]], key: str, label: str) -> list[str]:
    seen: set[str] = set()
    errors: list[str] = []
    for row in rows:
        value = str(row.get(key, ""))
        if not value:
            continue
        if value in seen:
            errors.append(f"duplicate {key} in {label}: {value}")
        seen.add(value)
    return errors


def require(row: dict[str, Any], key: str, label: str, errors: list[str]) -> None:
    if row.get(key) in ("", None):
        errors.append(f"{label} row {row.get('_row')} missing {key}")


def check_month(
    row: dict[str, Any],
    key: str,
    label: str,
    errors: list[str],
    allow_empty: bool = False,
) -> None:
    value = str(row.get(key, "") or "")
    if allow_empty and not value:
        return
    if value and not MONTH_RE.match(value):
        errors.append(f"{label} row {row.get('_row')} invalid {key}: {value}")


def check_date(
    row: dict[str, Any],
    key: str,
    label: str,
    errors: list[str],
    allow_empty: bool = False,
) -> None:
    value = str(row.get(key, "") or "")
    if allow_empty and not value:
        return
    if value and not DATE_RE.match(value):
        errors.append(f"{label} row {row.get('_row')} invalid {key}: {value}")


if __name__ == "__main__":
    main()

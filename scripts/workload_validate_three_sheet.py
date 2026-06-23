from __future__ import annotations

import argparse
import re
import sys
from typing import Any

from workload_intake_common import (
    IntakeError,
    STATUS_VALUES,
    collect_ids_across_years,
    load_sheet,
)
from workload_sheet_utils import normalize_date_value


DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Validate a workload three-sheet year directory.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", default="2026")
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        _, _, tasks = load_sheet(args.base_dir, args.year, "tasks-database.sheet")
        _, _, subtasks = load_sheet(args.base_dir, args.year, "subtasks-database.sheet")
        _, _, logs = load_sheet(args.base_dir, args.year, "logs-database.sheet")
    except IntakeError as exc:
        print(str(exc))
        sys.exit(1)

    errors: list[str] = []
    errors.extend(check_unique(tasks, "task_id", "tasks"))
    errors.extend(check_unique(subtasks, "subtask_id", "subtasks"))
    errors.extend(check_unique(logs, "log_id", "logs"))

    task_ids = {str(row.get("task_id", "")) for row in tasks}
    subtask_ids = {str(row.get("subtask_id", "")) for row in subtasks}
    all_task_ids = collect_ids_across_years(args.base_dir, "tasks-database.sheet", "task_id")
    all_subtask_ids = collect_ids_across_years(args.base_dir, "subtasks-database.sheet", "subtask_id")

    for row in tasks:
        require(row, "task_id", "task", errors)
        require(row, "title", "task", errors)
        require(row, "priority", "task", errors)
        require(row, "status", "task", errors)
        require(row, "estimated_start_date", "task", errors)
        require(row, "estimated_end_date", "task", errors)
        require(row, "project", "task", errors)
        check_status(row, "task", errors)
        check_date(row, "estimated_start_date", "task", errors)
        check_date(row, "estimated_end_date", "task", errors)
        check_date(row, "actual_start_date", "task", errors, allow_empty=True)
        check_date(row, "actual_end_date", "task", errors, allow_empty=True)

    for row in subtasks:
        require(row, "subtask_id", "subtask", errors)
        require(row, "task_id", "subtask", errors)
        require(row, "title", "subtask", errors)
        require(row, "category", "subtask", errors)
        require(row, "priority", "subtask", errors)
        require(row, "status", "subtask", errors)
        require(row, "estimated_start_date", "subtask", errors)
        require(row, "estimated_end_date", "subtask", errors)
        require(row, "estimated_hours", "subtask", errors)
        require(row, "related_party", "subtask", errors)
        require(row, "progress_percent", "subtask", errors)
        if str(row.get("task_id", "")) not in all_task_ids:
            errors.append(f"subtask {row.get('subtask_id')} references missing task {row.get('task_id')}")
        check_status(row, "subtask", errors)
        check_date(row, "estimated_start_date", "subtask", errors)
        check_date(row, "estimated_end_date", "subtask", errors)
        check_date(row, "actual_start_date", "subtask", errors, allow_empty=True)
        check_date(row, "actual_end_date", "subtask", errors, allow_empty=True)
        check_numeric(row, "estimated_hours", "subtask", errors)
        check_numeric(row, "actual_hours", "subtask", errors, allow_empty=True)
        check_numeric(row, "progress_percent", "subtask", errors)
        progress_value = row.get("progress_percent")
        if progress_value not in ("", None):
            progress = float(progress_value)
            if progress < 0 or progress > 100:
                errors.append(f"subtask {row.get('subtask_id')} progress_percent out of range: {progress_value}")

    for row in logs:
        require(row, "log_id", "log", errors)
        require(row, "subtask_id", "log", errors)
        require(row, "date", "log", errors)
        require(row, "worktime", "log", errors)
        require(row, "summary", "log", errors)
        if str(row.get("subtask_id", "")) not in all_subtask_ids:
            errors.append(f"log {row.get('log_id')} references missing subtask {row.get('subtask_id')}")
        check_date(row, "date", "log", errors)
        check_numeric(row, "worktime", "log", errors)

    tasks_with_subtasks = {str(row.get("task_id", "")) for row in subtasks}
    draft_tasks = sorted(task_ids - tasks_with_subtasks)

    print(
        f"year={args.year} tasks={len(tasks)} subtasks={len(subtasks)} logs={len(logs)} draft_tasks={len(draft_tasks)}"
    )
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


def check_status(row: dict[str, Any], label: str, errors: list[str]) -> None:
    value = str(row.get("status", "") or "")
    if value and value not in STATUS_VALUES:
        errors.append(f"{label} row {row.get('_row')} invalid status: {value}")


def check_date(
    row: dict[str, Any],
    key: str,
    label: str,
    errors: list[str],
    allow_empty: bool = False,
) -> None:
    value = row.get(key, "")
    if allow_empty and value in ("", None):
        return
    if value in ("", None):
        return
    try:
        normalized = normalize_date_value(value)
    except ValueError:
        errors.append(f"{label} row {row.get('_row')} invalid {key}: {value}")
        return
    if normalized and not DATE_RE.match(normalized):
        errors.append(f"{label} row {row.get('_row')} invalid {key}: {value}")


def check_numeric(
    row: dict[str, Any],
    key: str,
    label: str,
    errors: list[str],
    allow_empty: bool = False,
) -> None:
    value = row.get(key, "")
    if allow_empty and value in ("", None):
        return
    if value in ("", None):
        return
    try:
        float(value)
    except (TypeError, ValueError):
        errors.append(f"{label} row {row.get('_row')} invalid {key}: {value}")


if __name__ == "__main__":
    main()

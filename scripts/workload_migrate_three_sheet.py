from __future__ import annotations

import argparse
import re
from pathlib import Path
from typing import Any

from workload_sheet_utils import (
    build_sheet_from_rows,
    read_sheet_payload,
    rows_as_dicts,
    write_sheet_payload,
)


TASK_HEADERS = [
    "task_id",
    "month",
    "title",
    "category",
    "priority",
    "start_date",
    "due_date",
    "estimated_hours",
    "assignee",
    "project",
    "tags",
    "notes",
    "scope",
    "start_month",
    "end_month",
]

SUBTASK_HEADERS = [
    "subtask_id",
    "task_id",
    "month",
    "title",
    "category",
    "priority",
    "status",
    "start_date",
    "due_date",
    "completed_date",
    "estimated_hours",
    "actual_hours",
    "assignee",
    "notes",
    "next_action",
    "progress_percent",
    "start_month",
    "end_month",
]

LOG_HEADERS = ["log_id", "subtask_id", "time", "summary"]

WORKLOG_RE = re.compile(r"^\s*(\d{4}-\d{2}-\d{2})(?:\s*\|\s*[^|]+)?\s*\|\s*(.+?)\s*$")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default="HYA/Workload/2026/tasks-database.sheet")
    parser.add_argument("--out-dir", default="HYA/Workload/2026")
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()

    source = Path(args.source)
    out_dir = Path(args.out_dir)
    payload = read_sheet_payload(source)
    rows = rows_as_dicts(payload)

    tasks, subtasks, logs = migrate(rows)
    print(f"tasks={len(tasks)} subtasks={len(subtasks)} logs={len(logs)}")

    if not args.write:
        print("dry_run=true")
        return

    write_sheet_payload(
        out_dir / "tasks-database.sheet",
        build_sheet_from_rows(
            payload,
            "HYA/Workload/2026/tasks-database.sheet",
            TASK_HEADERS,
            tasks,
        ),
    )
    write_sheet_payload(
        out_dir / "subtasks-database.sheet",
        build_sheet_from_rows(
            payload,
            "HYA/Workload/2026/subtasks-database.sheet",
            SUBTASK_HEADERS,
            subtasks,
        ),
    )
    write_sheet_payload(
        out_dir / "logs-database.sheet",
        build_sheet_from_rows(
            payload,
            "HYA/Workload/2026/logs-database.sheet",
            LOG_HEADERS,
            logs,
        ),
    )


def migrate(rows: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
    task_rows = [row for row in rows if row_type(row) == "Task"]
    subtask_rows = [row for row in rows if row_type(row) == "Subtask"]

    tasks = [to_task(row) for row in task_rows]
    subtasks = [to_subtask(row) for row in subtask_rows]

    existing_task_ids = {task["task_id"] for task in tasks if task["task_id"]}
    for subtask in subtasks:
        if subtask["task_id"] and subtask["task_id"] not in existing_task_ids:
            tasks.append(make_placeholder_task(subtask))
            existing_task_ids.add(subtask["task_id"])

    logs: list[dict[str, Any]] = []
    for subtask in subtasks:
        logs.extend(parse_worklog(subtask["subtask_id"], source_worklog_by_id(rows, subtask["subtask_id"])))

    return tasks, subtasks, logs


def row_type(row: dict[str, Any]) -> str:
    return str(row.get("task_type") or "Task")


def to_task(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "task_id": row.get("task_id", ""),
        "month": row.get("month", ""),
        "title": row.get("title", ""),
        "category": row.get("category", ""),
        "priority": row.get("priority", ""),
        "start_date": row.get("start_date", ""),
        "due_date": row.get("due_date", ""),
        "estimated_hours": row.get("estimated_hours", ""),
        "assignee": row.get("assignee", ""),
        "project": row.get("project", ""),
        "tags": row.get("tags", ""),
        "notes": row.get("notes", ""),
        "scope": row.get("scope", ""),
        "start_month": row.get("start_month", ""),
        "end_month": row.get("end_month", ""),
    }


def to_subtask(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "subtask_id": row.get("task_id", ""),
        "task_id": row.get("parent_task_id", ""),
        "month": row.get("month", ""),
        "title": row.get("title", ""),
        "category": row.get("category", ""),
        "priority": row.get("priority", ""),
        "status": row.get("status", ""),
        "start_date": row.get("start_date", ""),
        "due_date": row.get("due_date", ""),
        "completed_date": row.get("completed_date", ""),
        "estimated_hours": row.get("estimated_hours", ""),
        "actual_hours": row.get("actual_hours", ""),
        "assignee": row.get("assignee", ""),
        "notes": row.get("notes", ""),
        "next_action": row.get("next_action", ""),
        "progress_percent": row.get("progress_percent", ""),
        "start_month": row.get("start_month", ""),
        "end_month": row.get("end_month", ""),
    }


def make_placeholder_task(subtask: dict[str, Any]) -> dict[str, Any]:
    return {
        "task_id": subtask["task_id"],
        "month": subtask["month"],
        "title": f"Recovered parent for {subtask['task_id']}",
        "category": subtask["category"],
        "priority": subtask["priority"],
        "start_date": "",
        "due_date": subtask["due_date"],
        "estimated_hours": "",
        "assignee": subtask["assignee"],
        "project": "",
        "tags": "recovered-parent",
        "notes": "Generated because a subtask referenced a missing task during migration.",
        "scope": "",
        "start_month": subtask["start_month"],
        "end_month": subtask["end_month"],
    }


def source_worklog_by_id(rows: list[dict[str, Any]], subtask_id: str) -> str:
    for row in rows:
        if row.get("task_id") == subtask_id:
            return str(row.get("worklog") or "")
    return ""


def parse_worklog(subtask_id: str, worklog: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    for index, line in enumerate(worklog.splitlines(), start=1):
        line = line.strip()
        if not line:
            continue
        match = WORKLOG_RE.match(line)
        if match:
            time = match.group(1)
            summary = match.group(2)
        else:
            time = ""
            summary = line
        records.append(
            {
                "log_id": f"{subtask_id}-{index:03d}",
                "subtask_id": subtask_id,
                "time": time,
                "summary": summary,
            }
        )
    return records


if __name__ == "__main__":
    main()

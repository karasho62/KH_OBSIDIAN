from __future__ import annotations

import argparse
import json
import sys

from workload_intake_common import (
    IntakeError,
    load_sheet_optional,
)
from workload_sheet_utils import excel_serial_to_date_string


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="List workload entities for pickers.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", required=True)
    parser.add_argument("--type", choices=["tasks", "subtasks", "logs"], required=True)
    parser.add_argument("--task-id")
    parser.add_argument("--subtask-id")
    parser.add_argument("--json", action="store_true")
    return parser


def list_tasks(base_dir: str, year: str) -> list[dict]:
    _, _, rows = load_sheet_optional(base_dir, year, "tasks-database.sheet")
    return [
        {
            "id": row.get("task_id", ""),
            "title": row.get("title", ""),
            "project": row.get("project", ""),
        }
        for row in rows
    ]


def list_subtasks(base_dir: str, year: str, task_id: str | None) -> list[dict]:
    _, _, rows = load_sheet_optional(base_dir, year, "subtasks-database.sheet")
    result = []
    for row in rows:
        if task_id and row.get("task_id", "") != task_id:
            continue
        result.append({
            "id": row.get("subtask_id", ""),
            "title": row.get("title", ""),
            "task_id": row.get("task_id", ""),
            "category": row.get("category", ""),
        })
    return result


def list_logs(base_dir: str, year: str, subtask_id: str | None) -> list[dict]:
    _, _, rows = load_sheet_optional(base_dir, year, "logs-database.sheet")
    result = []
    for row in rows:
        if subtask_id and row.get("subtask_id", "") != subtask_id:
            continue
        date_raw = row.get("date", "")
        date_str = excel_serial_to_date_string(date_raw) if isinstance(date_raw, (int, float)) else str(date_raw or "")
        result.append({
            "id": row.get("log_id", ""),
            "date": date_str,
            "summary": row.get("summary", ""),
            "subtask_id": row.get("subtask_id", ""),
            "worktime": row.get("worktime", ""),
        })
    return result


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        if args.type == "tasks":
            items = list_tasks(args.base_dir, args.year)
        elif args.type == "subtasks":
            items = list_subtasks(args.base_dir, args.year, args.task_id)
        elif args.type == "logs":
            items = list_logs(args.base_dir, args.year, args.subtask_id)
        else:
            raise IntakeError(f"unknown type: {args.type}")

        if args.json:
            print(json.dumps(items, ensure_ascii=False))
        else:
            for item in items:
                print(json.dumps(item, ensure_ascii=False))
    except IntakeError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

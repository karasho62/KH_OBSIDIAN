from __future__ import annotations

import argparse
import sys

from workload_intake_common import (
    IntakeError,
    TASK_HEADERS,
    TASK_REQUIRED,
    find_row,
    format_cli_result,
    load_or_create_sheet,
    merge_record,
    normalize_patch,
    response_payload,
    sort_rows,
    upsert_rows,
    validate_task_record,
    write_rows,
)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Create or update workload task rows.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", required=True)
    parser.add_argument("--mode", choices=["create", "update"], required=True)
    parser.add_argument("--id", required=True)
    parser.add_argument("--title")
    parser.add_argument("--priority")
    parser.add_argument("--status")
    parser.add_argument("--estimated-start-date")
    parser.add_argument("--estimated-end-date")
    parser.add_argument("--actual-start-date")
    parser.add_argument("--actual-end-date")
    parser.add_argument("--project")
    parser.add_argument("--json", action="store_true")
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        path, payload, rows = load_or_create_sheet(args.base_dir, args.year, "tasks-database.sheet")
        existing = find_row(rows, "task_id", args.id)
        patch = normalize_patch(
            {
                "task_id": args.id,
                "title": args.title,
                "priority": args.priority,
                "status": args.status,
                "estimated_start_date": args.estimated_start_date,
                "estimated_end_date": args.estimated_end_date,
                "actual_start_date": args.actual_start_date,
                "actual_end_date": args.actual_end_date,
                "project": args.project,
            },
            TASK_HEADERS,
        )
        if args.mode == "update":
            patch = {key: value for key, value in patch.items() if key == "task_id" or value != ""}
        record = merge_record(existing, patch, TASK_REQUIRED)
        validate_task_record(record)
        next_rows, saved, created = upsert_rows(rows, "task_id", args.id, record, args.mode)
        write_rows(path, payload, TASK_HEADERS, sort_rows(next_rows, "task_id"))
        print(
            format_cli_result(
                response_payload(
                    entity="task",
                    year=args.year,
                    mode=args.mode,
                    identifier=args.id,
                    created=created,
                    record=saved,
                ),
                args.json,
            )
        )
    except IntakeError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

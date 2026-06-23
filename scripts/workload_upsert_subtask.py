from __future__ import annotations

import argparse
import sys

from workload_intake_common import (
    IntakeError,
    SUBTASK_HEADERS,
    SUBTASK_REQUIRED,
    collect_ids_across_years,
    ensure_parent_id_exists,
    find_row,
    format_cli_result,
    load_or_create_sheet,
    merge_record,
    normalize_patch,
    response_payload,
    sort_rows,
    upsert_rows,
    validate_subtask_record,
    write_rows,
)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Create or update workload subtask rows.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", required=True)
    parser.add_argument("--mode", choices=["create", "update"], required=True)
    parser.add_argument("--id", required=True)
    parser.add_argument("--task-id")
    parser.add_argument("--title")
    parser.add_argument("--category")
    parser.add_argument("--priority")
    parser.add_argument("--status")
    parser.add_argument("--estimated-start-date")
    parser.add_argument("--estimated-end-date")
    parser.add_argument("--actual-start-date")
    parser.add_argument("--actual-end-date")
    parser.add_argument("--estimated-hours")
    parser.add_argument("--actual-hours")
    parser.add_argument("--related-party")
    parser.add_argument("--progress-percent")
    parser.add_argument("--json", action="store_true")
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        subtask_path, subtask_payload, subtask_rows = load_or_create_sheet(args.base_dir, args.year, "subtasks-database.sheet")
        existing = find_row(subtask_rows, "subtask_id", args.id)
        patch = normalize_patch(
            {
                "subtask_id": args.id,
                "task_id": args.task_id,
                "title": args.title,
                "category": args.category,
                "priority": args.priority,
                "status": args.status,
                "estimated_start_date": args.estimated_start_date,
                "estimated_end_date": args.estimated_end_date,
                "actual_start_date": args.actual_start_date,
                "actual_end_date": args.actual_end_date,
                "estimated_hours": args.estimated_hours,
                "actual_hours": args.actual_hours,
                "related_party": args.related_party,
                "progress_percent": args.progress_percent,
            },
            SUBTASK_HEADERS,
        )
        if args.mode == "update":
            patch = {key: value for key, value in patch.items() if key == "subtask_id" or value != ""}
        record = merge_record(existing, patch, SUBTASK_REQUIRED)
        task_ids = collect_ids_across_years(args.base_dir, "tasks-database.sheet", "task_id")
        ensure_parent_id_exists(task_ids, str(record["task_id"]), "task")
        validate_subtask_record(record)
        next_rows, saved, created = upsert_rows(subtask_rows, "subtask_id", args.id, record, args.mode)
        write_rows(subtask_path, subtask_payload, SUBTASK_HEADERS, sort_rows(next_rows, "subtask_id"))
        print(
            format_cli_result(
                response_payload(
                    entity="subtask",
                    year=args.year,
                    mode=args.mode,
                    identifier=args.id,
                    created=created,
                    record=saved,
                    message=f"subtask {args.id} {'created' if created else 'updated'} in {args.year}",
                ),
                args.json,
            )
        )
    except IntakeError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

from __future__ import annotations

import argparse
import sys

from workload_intake_common import (
    IntakeError,
    LOG_HEADERS,
    LOG_REQUIRED,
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
    validate_log_record,
    write_rows,
)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Create or update workload log rows.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", required=True)
    parser.add_argument("--mode", choices=["create", "update"], required=True)
    parser.add_argument("--id", required=True)
    parser.add_argument("--subtask-id")
    parser.add_argument("--date")
    parser.add_argument("--worktime")
    parser.add_argument("--summary")
    parser.add_argument("--json", action="store_true")
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        log_path, log_payload, log_rows = load_or_create_sheet(args.base_dir, args.year, "logs-database.sheet")
        existing = find_row(log_rows, "log_id", args.id)
        patch = normalize_patch(
            {
                "log_id": args.id,
                "subtask_id": args.subtask_id,
                "date": args.date,
                "worktime": args.worktime,
                "summary": args.summary,
            },
            LOG_HEADERS,
        )
        if args.mode == "update":
            patch = {key: value for key, value in patch.items() if key == "log_id" or value != ""}
        record = merge_record(existing, patch, LOG_REQUIRED)
        subtask_ids = collect_ids_across_years(args.base_dir, "subtasks-database.sheet", "subtask_id")
        ensure_parent_id_exists(subtask_ids, str(record["subtask_id"]), "subtask")
        validate_log_record(record)
        next_rows, saved, created = upsert_rows(log_rows, "log_id", args.id, record, args.mode)
        write_rows(log_path, log_payload, LOG_HEADERS, sort_rows(next_rows, "log_id"))
        print(
            format_cli_result(
                response_payload(
                    entity="log",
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

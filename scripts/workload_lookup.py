from __future__ import annotations

import argparse
import json
import sys

from workload_intake_common import IntakeError, lookup_entities


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Lookup workload rows by ID.")
    parser.add_argument("--base-dir", default="HYA/Workload")
    parser.add_argument("--year", required=True)
    parser.add_argument("--task-id")
    parser.add_argument("--subtask-id")
    parser.add_argument("--log-id")
    parser.add_argument("--json", action="store_true")
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()

    try:
        data = lookup_entities(args.base_dir, args.year)
        result = {
            "year": str(args.year),
            "task": next((row for row in data["tasks"] if row.get("task_id") == args.task_id), None) if args.task_id else None,
            "subtask": next((row for row in data["subtasks"] if row.get("subtask_id") == args.subtask_id), None) if args.subtask_id else None,
            "log": next((row for row in data["logs"] if row.get("log_id") == args.log_id), None) if args.log_id else None,
        }
        if args.json:
            print(json.dumps(result, ensure_ascii=False))
        else:
            for key in ["task", "subtask", "log"]:
                value = result[key]
                if value:
                    print(f"{key}: " + json.dumps(value, ensure_ascii=False))
        if not any(result[key] for key in ["task", "subtask", "log"]):
            sys.exit(1)
    except IntakeError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

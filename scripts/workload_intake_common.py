from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

from workload_sheet_utils import (
    build_sheet_from_rows,
    date_string_to_excel_serial,
    header_map,
    is_date_header,
    normalize_date_value,
    read_sheet_payload,
    rows_as_dicts,
    write_sheet_payload,
)


YEAR_RE = re.compile(r"^\d{4}$")
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
STATUS_VALUES = {"Planning", "In Progress", "Completed"}
PRIORITY_VALUES = {"High", "Medium", "Low"}

TASK_HEADERS = [
    "task_id",
    "title",
    "priority",
    "status",
    "estimated_start_date",
    "estimated_end_date",
    "actual_start_date",
    "actual_end_date",
    "project",
]

SUBTASK_HEADERS = [
    "subtask_id",
    "task_id",
    "title",
    "category",
    "priority",
    "status",
    "estimated_start_date",
    "estimated_end_date",
    "actual_start_date",
    "actual_end_date",
    "estimated_hours",
    "actual_hours",
    "related_party",
    "progress_percent",
]

LOG_HEADERS = [
    "log_id",
    "subtask_id",
    "date",
    "worktime",
    "summary",
]

TASK_REQUIRED = {"task_id", "title", "priority", "status", "estimated_start_date", "estimated_end_date", "project"}
SUBTASK_REQUIRED = {
    "subtask_id",
    "task_id",
    "title",
    "category",
    "priority",
    "status",
    "estimated_start_date",
    "estimated_end_date",
    "estimated_hours",
    "related_party",
    "progress_percent",
}
LOG_REQUIRED = {"log_id", "subtask_id", "date", "worktime", "summary"}

SHEET_HEADERS_BY_NAME = {
    "tasks-database.sheet": TASK_HEADERS,
    "subtasks-database.sheet": SUBTASK_HEADERS,
    "logs-database.sheet": LOG_HEADERS,
}

NUMERIC_FLOAT_FIELDS = {"actual_hours", "worktime"}
NUMERIC_INT_FIELDS = {"estimated_hours", "progress_percent"}


class IntakeError(ValueError):
    pass


def resolve_year_dir(base_dir: str | Path, year: str, *, create: bool = False) -> Path:
    if not YEAR_RE.fullmatch(str(year).strip()):
        raise IntakeError(f"invalid year: {year}")
    year_dir = Path(base_dir) / str(year)
    if create:
        year_dir.mkdir(parents=True, exist_ok=True)
    if not year_dir.exists():
        raise IntakeError(f"missing workload year directory: {year_dir}")
    return year_dir


def list_year_dirs(base_dir: str | Path) -> list[Path]:
    root = Path(base_dir)
    if not root.exists():
        raise IntakeError(f"missing workload root: {root}")
    return sorted(
        [path for path in root.iterdir() if path.is_dir() and YEAR_RE.fullmatch(path.name)],
        key=lambda item: item.name,
    )


def sheet_path(base_dir: str | Path, year: str, sheet_name: str) -> Path:
    return resolve_year_dir(base_dir, year) / sheet_name


def writable_sheet_path(base_dir: str | Path, year: str, sheet_name: str) -> Path:
    return resolve_year_dir(base_dir, year, create=True) / sheet_name


def load_sheet(base_dir: str | Path, year: str, sheet_name: str) -> tuple[Path, dict[str, Any], list[dict[str, Any]]]:
    path = sheet_path(base_dir, year, sheet_name)
    payload = read_sheet_payload(path)
    return path, payload, rows_as_dicts(payload)


def empty_sheet_payload(sheet_name: str, headers: list[str]) -> dict[str, Any]:
    return build_sheet_from_rows(
        {
            "id": "S-1o7Y",
            "sheetOrder": ["sheet"],
            "name": sheet_name,
            "appVersion": "0.24.0",
            "locale": "enUS",
            "styles": {},
            "sheets": {
                "sheet": {
                    "id": "sheet",
                    "name": "Sheet1",
                    "tabColor": "",
                    "hidden": 0,
                    "rowCount": 1000,
                    "columnCount": len(headers),
                    "zoomRatio": 1,
                    "freeze": {"startRow": -1, "startColumn": -1, "ySplit": 0, "xSplit": 0},
                    "scrollTop": 0,
                    "scrollLeft": 0,
                    "defaultColumnWidth": 88,
                    "defaultRowHeight": 24,
                    "mergeData": [],
                    "cellData": {},
                    "rowData": {},
                    "columnData": {},
                    "showGridlines": 1,
                    "rowHeader": {"width": 46, "hidden": 0},
                    "columnHeader": {"height": 20, "hidden": 0},
                    "rightToLeft": 0,
                }
            },
            "resources": [],
        },
        sheet_name,
        headers,
        [],
    )


def load_or_create_sheet(base_dir: str | Path, year: str, sheet_name: str) -> tuple[Path, dict[str, Any], list[dict[str, Any]]]:
    path = writable_sheet_path(base_dir, year, sheet_name)
    if path.exists():
        return load_sheet(base_dir, year, sheet_name)
    headers = SHEET_HEADERS_BY_NAME.get(sheet_name)
    if headers is None:
        raise IntakeError(f"unknown workload sheet: {sheet_name}")
    payload = empty_sheet_payload(path.as_posix(), headers)
    write_sheet_payload(path, payload)
    return path, payload, []


def load_sheet_optional(base_dir: str | Path, year: str, sheet_name: str) -> tuple[Path, dict[str, Any] | None, list[dict[str, Any]]]:
    path = sheet_path(base_dir, year, sheet_name)
    if not path.exists():
        return path, None, []
    return load_sheet(base_dir, year, sheet_name)


def collect_ids_across_years(base_dir: str | Path, sheet_name: str, id_field: str) -> set[str]:
    identifiers: set[str] = set()
    for year_dir in list_year_dirs(base_dir):
        try:
            payload = read_sheet_payload(year_dir / sheet_name)
        except Exception:
            continue
        for row in rows_as_dicts(payload):
            value = str(row.get(id_field, ""))
            if value:
                identifiers.add(value)
    return identifiers


def load_sheet_headers(base_dir: str | Path, year: str, sheet_name: str) -> list[str]:
    path = sheet_path(base_dir, year, sheet_name)
    payload = read_sheet_payload(path)
    return list(header_map(payload["sheets"][payload["sheetOrder"][0]]).keys())


def normalize_scalar(value: Any, field: str) -> Any:
    if value in (None, ""):
        return ""
    if field in NUMERIC_INT_FIELDS:
        try:
            number = float(str(value).strip())
        except ValueError as exc:
            raise IntakeError(f"invalid numeric value for {field}: {value}") from exc
        if not number.is_integer():
            raise IntakeError(f"{field} must be an integer")
        return int(number)
    if field in NUMERIC_FLOAT_FIELDS:
        try:
            number = float(str(value).strip())
        except ValueError as exc:
            raise IntakeError(f"invalid numeric value for {field}: {value}") from exc
        return int(number) if number.is_integer() else number
    if is_date_header(field):
        date_text = normalize_date_value(value)
        return date_string_to_excel_serial(date_text) if date_text else ""
    return str(value).strip()


def normalize_patch(fields: dict[str, Any], allowed_headers: list[str]) -> dict[str, Any]:
    patch: dict[str, Any] = {}
    allowed = set(allowed_headers)
    for field, value in fields.items():
        if field not in allowed:
            continue
        patch[field] = normalize_scalar(value, field)
    return patch


def validate_status(value: str) -> None:
    if value and value not in STATUS_VALUES:
        raise IntakeError(f"invalid status: {value}")


def validate_priority(value: str) -> None:
    if value and value not in PRIORITY_VALUES:
        raise IntakeError(f"invalid priority: {value}")


def validate_date_order(start_value: Any, end_value: Any, start_field: str, end_field: str) -> None:
    if start_value in ("", None) or end_value in ("", None):
        return
    start_date = normalize_date_value(start_value)
    end_date = normalize_date_value(end_value)
    if start_date and end_date and start_date > end_date:
        raise IntakeError(f"{start_field} cannot be after {end_field}")


def require_fields(record: dict[str, Any], required_fields: set[str]) -> None:
    missing = [field for field in required_fields if record.get(field) in ("", None)]
    if missing:
        raise IntakeError("missing required fields: " + ", ".join(sorted(missing)))


def merge_record(existing: dict[str, Any] | None, patch: dict[str, Any], required_fields: set[str]) -> dict[str, Any]:
    merged = {**(existing or {}), **patch}
    require_fields(merged, required_fields)
    return merged


def find_row(rows: list[dict[str, Any]], id_field: str, identifier: str) -> dict[str, Any] | None:
    for row in rows:
        if str(row.get(id_field, "")) == identifier:
            return row
    return None


def sort_rows(rows: list[dict[str, Any]], id_field: str) -> list[dict[str, Any]]:
    def sort_key(record: dict[str, Any]) -> tuple[str, str]:
        primary = str(record.get(id_field, ""))
        return (primary, str(record.get("_row", "")))

    return sorted(rows, key=sort_key)


def write_rows(path: Path, template_payload: dict[str, Any], headers: list[str], rows: list[dict[str, Any]]) -> None:
    clean_rows = [{header: row.get(header, "") for header in headers} for row in rows]
    relative_name = path.as_posix()
    payload = build_sheet_from_rows(template_payload, relative_name, headers, clean_rows)
    write_sheet_payload(path, payload)


def upsert_rows(
    rows: list[dict[str, Any]],
    id_field: str,
    identifier: str,
    record: dict[str, Any],
    mode: str,
) -> tuple[list[dict[str, Any]], dict[str, Any], bool]:
    existing = find_row(rows, id_field, identifier)
    if mode == "create":
        if existing is not None:
            raise IntakeError(f"{id_field} already exists: {identifier}")
        updated_rows = [*rows, record]
        return updated_rows, record, True
    if existing is None:
        raise IntakeError(f"{id_field} not found: {identifier}")
    updated_rows = []
    for row in rows:
        if str(row.get(id_field, "")) == identifier:
            updated_rows.append(record)
        else:
            updated_rows.append(row)
    return updated_rows, record, False


def validate_task_record(record: dict[str, Any]) -> None:
    validate_priority(str(record.get("priority", "")))
    validate_status(str(record.get("status", "")))
    validate_date_order(record.get("estimated_start_date"), record.get("estimated_end_date"), "estimated_start_date", "estimated_end_date")
    validate_date_order(record.get("actual_start_date"), record.get("actual_end_date"), "actual_start_date", "actual_end_date")


def validate_subtask_record(record: dict[str, Any]) -> None:
    validate_priority(str(record.get("priority", "")))
    validate_status(str(record.get("status", "")))
    progress = record.get("progress_percent", "")
    if progress not in ("", None):
        progress_value = int(progress)
        if progress_value < 0 or progress_value > 100:
            raise IntakeError("progress_percent must be between 0 and 100")
    validate_date_order(record.get("estimated_start_date"), record.get("estimated_end_date"), "estimated_start_date", "estimated_end_date")
    validate_date_order(record.get("actual_start_date"), record.get("actual_end_date"), "actual_start_date", "actual_end_date")


def validate_log_record(record: dict[str, Any]) -> None:
    if record.get("worktime", "") not in ("", None) and float(record["worktime"]) < 0:
        raise IntakeError("worktime cannot be negative")


def ensure_parent_exists(rows: list[dict[str, Any]], id_field: str, identifier: str, label: str) -> None:
    if not find_row(rows, id_field, identifier):
        raise IntakeError(f"missing parent {label}: {identifier}")


def ensure_parent_id_exists(identifiers: set[str], identifier: str, label: str) -> None:
    if identifier not in identifiers:
        raise IntakeError(f"missing parent {label}: {identifier}")


def response_payload(
    *,
    entity: str,
    year: str,
    mode: str,
    identifier: str,
    created: bool,
    record: dict[str, Any],
    message: str | None = None,
) -> dict[str, Any]:
    return {
        "ok": True,
        "entity": entity,
        "year": str(year),
        "mode": mode,
        "id": identifier,
        "created": created,
        "message": message or f"{entity} {identifier} {'created' if created else 'updated'} in {year}",
        "record": record,
    }


def lookup_entities(base_dir: str | Path, year: str) -> dict[str, list[dict[str, Any]]]:
    _, _, tasks = load_sheet(base_dir, year, "tasks-database.sheet")
    _, _, subtasks = load_sheet(base_dir, year, "subtasks-database.sheet")
    _, _, logs = load_sheet(base_dir, year, "logs-database.sheet")
    return {"tasks": tasks, "subtasks": subtasks, "logs": logs}


def format_cli_result(payload: dict[str, Any], as_json: bool) -> str:
    if as_json:
        return json.dumps(payload, ensure_ascii=False)
    return payload["message"]

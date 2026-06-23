from __future__ import annotations

import json
import re
from copy import deepcopy
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any


SHEET_FENCE_RE = re.compile(r"```sheet\s*\n([\s\S]*?)\n```")
DEFAULT_STYLE = "1HsoCq"
NUMBER_STYLE = "dxukNi"
DATE_STYLE = "nodh_T"
EXCEL_EPOCH = datetime(1899, 12, 30, tzinfo=timezone.utc)
NUMBER_HEADERS = {"estimated_hours", "actual_hours", "progress_percent", "worktime"}


def read_sheet_payload(path: Path) -> dict[str, Any]:
    text = path.read_text(encoding="utf-8")
    match = SHEET_FENCE_RE.search(text)
    if not match:
        raise ValueError(f"{path} does not contain a sheet code block")
    return json.loads(match.group(1))


def write_sheet_payload(path: Path, payload: dict[str, Any]) -> None:
    encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    path.write_text(
        "---\n\nexcel-pro-plugin: parsed\n\n---\n"
        "```sheet\n"
        f"{encoded}\n"
        "```\n\n"
        "```multiSheet\n"
        '{"tabs":[{"key":"sheet","type":"sheet","label":"Sheet"}],"defaultActiveKey":"sheet"}\n'
        "```\n",
        encoding="utf-8",
    )


def get_first_sheet(payload: dict[str, Any]) -> dict[str, Any]:
    sheet_id = payload["sheetOrder"][0]
    return payload["sheets"][sheet_id]


def header_map(sheet: dict[str, Any]) -> dict[str, int]:
    header_row = sheet["cellData"].get("0", {})
    result: dict[str, int] = {}
    for col_key, cell in header_row.items():
        value = str(cell.get("v", "")).strip()
        if value:
            result[value] = int(col_key)
    return result


def rows_as_dicts(payload: dict[str, Any]) -> list[dict[str, Any]]:
    sheet = get_first_sheet(payload)
    headers = header_map(sheet)
    cell_data = sheet.get("cellData", {})
    rows: list[dict[str, Any]] = []
    for row_key in sorted((key for key in cell_data.keys() if key != "0"), key=int):
        row = cell_data[row_key]
        if not row:
            continue
        record: dict[str, Any] = {"_row": row_key}
        for name, col in headers.items():
            record[name] = row.get(str(col), {}).get("v", "")
        if any(value not in ("", None) for key, value in record.items() if key != "_row"):
            rows.append(record)
    return rows


def is_date_header(header: str) -> bool:
    return header == "date" or header.endswith("_date")


def excel_serial_to_date_string(value: int | float) -> str:
    if isinstance(value, bool):
        raise TypeError("boolean values are not valid Excel serial dates")
    return (EXCEL_EPOCH + timedelta(days=float(value))).strftime("%Y-%m-%d")


def date_string_to_excel_serial(value: str) -> int:
    text = value.strip()
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", text):
        raise ValueError(f"invalid ISO date: {value}")
    parsed = datetime.strptime(text, "%Y-%m-%d").replace(tzinfo=timezone.utc)
    return (parsed - EXCEL_EPOCH).days


def normalize_date_value(value: Any) -> str:
    if value in ("", None):
        return ""
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return excel_serial_to_date_string(value)
    text = str(value).strip()
    if not text:
        return ""
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", text):
        return text
    if re.fullmatch(r"\d+(?:\.\d+)?", text):
        return excel_serial_to_date_string(float(text))
    raise ValueError(f"invalid date value: {value}")


def make_cell(value: Any, header: str = "") -> dict[str, Any]:
    if is_date_header(header) and isinstance(value, (int, float)) and not isinstance(value, bool):
        return {"s": DATE_STYLE, "v": value, "t": 2}
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return {"s": NUMBER_STYLE, "v": value, "t": 2}
    return {"s": DEFAULT_STYLE, "v": "" if value is None else value, "t": 1}


def build_sheet_from_rows(
    template_payload: dict[str, Any],
    name: str,
    headers: list[str],
    rows: list[dict[str, Any]],
) -> dict[str, Any]:
    payload = deepcopy(template_payload)
    payload["name"] = name
    sheet = get_first_sheet(payload)
    sheet["name"] = "Sheet1"
    sheet["rowCount"] = max(1000, len(rows) + 20)
    sheet["columnCount"] = len(headers)
    sheet["cellData"] = {
        "0": {str(index): make_cell(header) for index, header in enumerate(headers)}
    }
    for row_index, record in enumerate(rows, start=1):
        sheet["cellData"][str(row_index)] = {
            str(col_index): make_cell(record.get(header, ""), header)
            for col_index, header in enumerate(headers)
        }
    sheet["columnData"] = {
        str(index): {"w": suggested_width(header)} for index, header in enumerate(headers)
    }
    return payload


def suggested_width(header: str) -> int:
    widths = {
        "title": 300,
        "notes": 260,
        "scope": 360,
        "summary": 520,
        "next_action": 260,
        "tags": 240,
        "project": 180,
        "summary": 480,
        "date": 140,
        "estimated_start_date": 140,
        "estimated_end_date": 140,
        "actual_start_date": 140,
        "actual_end_date": 140,
        "related_party": 220,
    }
    return widths.get(header, 130)

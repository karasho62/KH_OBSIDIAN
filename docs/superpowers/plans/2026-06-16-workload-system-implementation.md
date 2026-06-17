# Workload System Task-Subtask Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Refactor the 2026 workload system from `Epic -> Task -> Subtask` into a single-database `Task -> Subtask` model where only Subtasks own execution updates and detail notes.

**Architecture:** Keep [[HYA/Workload/2026/tasks-database.sheet]] as the canonical store, migrate every row into the two-level model, normalize Subtask IDs, move execution data down into Subtasks, then refactor the June dashboard and supporting notes to render Task roll-ups over Subtask execution rows. Update the spec and operating docs so data, UI, and documentation all use the same model.

**Tech Stack:** Obsidian Flavored Markdown, DataviewJS, Sheet Plus JSON inside `.sheet` files, PowerShell, inline Python, Obsidian CLI

---

## File Structure

**Primary files to modify**
- `HYA/Workload/2026/tasks-database.sheet` — canonical workload database; remove Epics, drop `epic_id`, normalize hierarchy, and rewrite row semantics.
- `HYA/Workload/2026/June 2026 Workload.md` — monthly dashboard; replace three-level hierarchy with Task -> Subtask roll-up logic and Subtask-centered operational views.
- `HYA/Workload/2026/2026.md` — year hub and operating guide for the new two-level workflow.
- `docs/superpowers/specs/2026-06-16-workload-system-design.md` — design spec already rewritten to the new model; verify references stay aligned.
- `docs/superpowers/plans/2026-06-16-workload-system-implementation.md` — this plan.
- `docs/superpowers/plans/2026-06-16-june-workload-layout-refactor.md` — companion layout refactor plan; update to match Task/Subtask rendering.

**New files and folders to create**
- `HYA/Workload/2026/items/_subtask-template.md` — reusable Subtask note template.
- `HYA/Workload/2026/items/<subtask_id>.md` — Subtask-only drill-down notes after ID normalization.

**Files to delete during migration**
- old Epic notes under `HYA/Workload/2026/items/*.md`
- old Task notes under `HYA/Workload/2026/items/*.md`
- obsolete `HYA/Workload/2026/items/_item-template.md` once `_subtask-template.md` exists and links are updated

**Verification surfaces**
- `obsidian open path="HYA/Workload/2026/tasks-database.sheet"`
- `obsidian open path="HYA/Workload/2026/June 2026 Workload.md"`
- `obsidian read path="HYA/Workload/2026/2026.md"`
- `obsidian dev:errors`
- `obsidian unresolved format=tsv`

---

### Task 1: Backup the sheet and inspect the current hierarchy before migration

**Files:**
- Modify: `HYA/Workload/2026/tasks-database.sheet` (backup only in this task)
- Test: backup file exists and hierarchy summary prints current row counts

- [ ] **Step 1: Create a safety backup of the sheet**

Run:

```powershell
Copy-Item -LiteralPath 'HYA/Workload/2026/tasks-database.sheet' -Destination 'HYA/Workload/2026/tasks-database.sheet.pre-task-subtask-refactor-2026-06-17.bak' -Force
```

Expected: a backup file exists next to the original sheet.

- [ ] **Step 2: Print the current row-type summary before migration**

Run:

```powershell
@'
from pathlib import Path
import json

path = Path(r"HYA/Workload/2026/tasks-database.sheet")
text = path.read_text(encoding="utf-8")
json_str = text.split("```sheet\n", 1)[1].split("\n```", 1)[0]
data = json.loads(json_str)
sheet = data["sheets"][data["sheetOrder"][0]]
cells = sheet["cellData"]

counts = {}
for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    row_type = row.get("16", {}).get("v", "Task")
    counts[row_type] = counts.get(row_type, 0) + 1

print(counts)
'@ | python -
```

Expected output includes counts for the current `Epic`, `Task`, and `Subtask` rows.

- [ ] **Step 3: Verify the backup file exists**

Run:

```powershell
Test-Path 'HYA/Workload/2026/tasks-database.sheet.pre-task-subtask-refactor-2026-06-17.bak'
```

Expected output: `True`

---

### Task 2: Migrate the sheet from Epic/Task/Subtask into Task/Subtask

**Files:**
- Modify: `HYA/Workload/2026/tasks-database.sheet`
- Test: row-type summary, removed `epic_id`, normalized Subtask IDs, and Task/Subtask invariants

- [ ] **Step 1: Run one migration script that removes Epics, drops `epic_id`, normalizes Subtasks, and pushes execution data down**

Run:

```powershell
@'
from pathlib import Path
import json
from copy import deepcopy

path = Path(r"HYA/Workload/2026/tasks-database.sheet")
text = path.read_text(encoding="utf-8")
prefix, rest = text.split("```sheet\n", 1)
json_str, suffix = rest.split("\n```", 1)
data = json.loads(json_str)

sheet_id = data["sheetOrder"][0]
sheet = data["sheets"][sheet_id]
cells = sheet["cellData"]
header = cells["0"]

def cell_value(row, col):
    return row.get(str(col), {}).get("v", "")

def clone_cell(row, col):
    return deepcopy(row.get(str(col), {"s": "1HsoCq", "v": "", "t": 1}))

records = []
for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    records.append({
        "row_key": row_key,
        "row": deepcopy(row),
        "task_id": cell_value(row, 0),
        "month": cell_value(row, 1),
        "title": cell_value(row, 2),
        "task_type": cell_value(row, 16) or "Task",
        "parent_task_id": cell_value(row, 17),
        "epic_id": cell_value(row, 18),
    })

epic_ids = {record["task_id"] for record in records if record["task_type"] == "Epic"}
task_records = [record for record in records if record["task_type"] == "Task"]
subtask_records = [record for record in records if record["task_type"] == "Subtask"]

task_by_id = {record["task_id"]: record for record in task_records}

subtasks_by_parent = {}
for record in subtask_records:
    subtasks_by_parent.setdefault(record["parent_task_id"], []).append(record)

new_task_records = []
new_subtask_records = []

def clear_execution_fields(row):
    for col in ["10", "22", "23", "24", "25", "21"]:
        if col in row:
            row[col]["v"] = ""
            row[col]["t"] = 1
    return row

def move_execution_into_subtask(source_row, target_row):
    for col in ["10", "22", "23", "24", "25", "21"]:
        if col in source_row:
            target_row[col] = deepcopy(source_row[col])
    return target_row

def subtask_sort_key(record):
    row = record["row"]
    due_date = cell_value(row, 7) or "9999-99-99"
    return (due_date, int(record["row_key"]), record["task_id"])

for task in task_records:
    row = deepcopy(task["row"])
    if task["parent_task_id"] in epic_ids:
        row["17"]["v"] = ""
    existing_children = sorted(subtasks_by_parent.get(task["task_id"], []), key=subtask_sort_key)

    carry_needed = any(cell_value(row, col) not in ("", None) for col in [10, 21, 22, 23, 24, 25])

    child_rows = [deepcopy(child["row"]) for child in existing_children]

    if not child_rows:
        generated = deepcopy(row)
        generated["16"]["v"] = "Subtask"
        generated["17"]["v"] = task["task_id"]
        generated["2"]["v"] = task["title"]
        generated["21"]["v"] = ""
        child_rows = [move_execution_into_subtask(row, generated)]
        row = clear_execution_fields(row)
    elif carry_needed:
        carry = deepcopy(row)
        carry["16"]["v"] = "Subtask"
        carry["17"]["v"] = task["task_id"]
        carry["2"]["v"] = f"{task['title']} Execution"
        carry["21"]["v"] = ""
        child_rows.append(move_execution_into_subtask(row, carry))
        row = clear_execution_fields(row)

    normalized_children = []
    for idx, child_row in enumerate(child_rows, start=1):
        new_id = f"{task['task_id']}-{idx:02d}"
        child_row["0"]["v"] = new_id
        child_row["16"]["v"] = "Subtask"
        child_row["17"]["v"] = task["task_id"]
        child_row["18"]["v"] = ""
        child_row["21"] = {"s": "1HsoCq", "v": f"[[HYA/Workload/2026/items/{new_id}]]", "t": 1}
        normalized_children.append(child_row)

    row["16"]["v"] = "Task"
    row["18"]["v"] = ""
    row["21"] = {"s": "1HsoCq", "v": "", "t": 1}
    row["22"] = {"s": "1HsoCq", "v": "", "t": 1}

    new_task_records.append(row)
    new_subtask_records.extend(normalized_children)

del header["18"]
for row in [header] + new_task_records + new_subtask_records:
    for col in range(19, 26):
        if str(col) in row:
            row[str(col - 1)] = row.pop(str(col))

new_cells = {"0": header}
row_num = 1
for row in new_task_records + new_subtask_records:
    new_cells[str(row_num)] = row
    row_num += 1

sheet["cellData"] = new_cells
sheet["columnCount"] = 25

column_data = sheet.get("columnData", {})
if "18" in column_data:
    del column_data["18"]
for col in range(19, 26):
    if str(col) in column_data:
        column_data[str(col - 1)] = column_data.pop(str(col))

new_json = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
path.write_text(prefix + "```sheet\n" + new_json + "\n```" + suffix, encoding="utf-8")
print("migrated sheet to task-subtask model")
'@ | python -
```

Expected output: `migrated sheet to task-subtask model`

- [ ] **Step 2: Verify row types, column removal, and normalized Subtask IDs**

Run:

```powershell
@'
from pathlib import Path
import json
import re

path = Path(r"HYA/Workload/2026/tasks-database.sheet")
text = path.read_text(encoding="utf-8")
json_str = text.split("```sheet\n", 1)[1].split("\n```", 1)[0]
data = json.loads(json_str)
sheet = data["sheets"][data["sheetOrder"][0]]
cells = sheet["cellData"]

headers = [cells["0"][str(i)]["v"] for i in range(sheet["columnCount"])]
types = {}
invalid_subtasks = []
tasks_without_children = set()
task_ids = set()
child_parent_ids = []

for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    task_id = row["0"]["v"]
    row_type = row.get("16", {}).get("v", "Task")
    types[row_type] = types.get(row_type, 0) + 1
    if row_type == "Task":
        task_ids.add(task_id)
        tasks_without_children.add(task_id)
    elif row_type == "Subtask":
        parent_id = row.get("17", {}).get("v", "")
        child_parent_ids.append(parent_id)
        if not re.fullmatch(re.escape(parent_id) + r"-\d{2}", task_id):
            invalid_subtasks.append(task_id)

for parent_id in child_parent_ids:
    tasks_without_children.discard(parent_id)

print("headers", headers)
print("types", types)
print("invalid_subtasks", invalid_subtasks)
print("tasks_without_children", sorted(tasks_without_children))
'@ | python -
```

Expected output includes:
- no `Epic` in `types`
- no `epic_id` in `headers`
- `invalid_subtasks []`
- `tasks_without_children []`

- [ ] **Step 3: Commit the migrated sheet**

Run:

```powershell
git add -- 'HYA/Workload/2026/tasks-database.sheet' 'HYA/Workload/2026/tasks-database.sheet.pre-task-subtask-refactor-2026-06-17.bak'
git commit -m "feat: migrate workload sheet to task-subtask model"
```

Expected: one commit containing only the sheet migration plus the safety backup.

---

### Task 3: Rebuild the item notes as Subtask-only notes and remove Task/Epic notes

**Files:**
- Create: `HYA/Workload/2026/items/_subtask-template.md`
- Modify: `HYA/Workload/2026/items/*.md`
- Delete: old Task and Epic notes in `HYA/Workload/2026/items/`
- Test: note set contains only normalized Subtask IDs plus the new template

- [ ] **Step 1: Create the Subtask-only template**

Run:

```powershell
@'
---
title: Workload Subtask Template
tags:
  - workload
  - subtask
  - template
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---

# Workload Subtask

## Summary
- Status:
- Estimated:
- Actual:
- Progress:
- Last update:
- Due date:
- Parent task:

## Scope

## Notes

## Next action

## Worklog
'@ | Set-Content -LiteralPath 'HYA/Workload/2026/items/_subtask-template.md'
```

Expected: `HYA/Workload/2026/items/_subtask-template.md` exists.

- [ ] **Step 2: Regenerate Subtask notes from the migrated sheet and remove old Task/Epic notes**

Run:

```powershell
@'
from pathlib import Path
import json

sheet_path = Path(r"HYA/Workload/2026/tasks-database.sheet")
items_dir = Path(r"HYA/Workload/2026/items")
items_dir.mkdir(parents=True, exist_ok=True)

text = sheet_path.read_text(encoding="utf-8")
json_str = text.split("```sheet\n", 1)[1].split("\n```", 1)[0]
data = json.loads(json_str)
sheet = data["sheets"][data["sheetOrder"][0]]
cells = sheet["cellData"]

subtasks = []
task_titles = {}
for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    if row.get("16", {}).get("v", "Task") == "Task":
        task_titles[row["0"]["v"]] = row.get("2", {}).get("v", "")

for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    if row.get("16", {}).get("v", "Task") != "Subtask":
        continue
    subtasks.append({
        "task_id": row.get("0", {}).get("v", ""),
        "title": row.get("2", {}).get("v", ""),
        "status": row.get("5", {}).get("v", ""),
        "due_date": row.get("7", {}).get("v", ""),
        "estimated_hours": row.get("9", {}).get("v", 0) or 0,
        "actual_hours": row.get("10", {}).get("v", 0) or 0,
        "notes": row.get("14", {}).get("v", ""),
        "scope": row.get("15", {}).get("v", ""),
        "parent_task_id": row.get("17", {}).get("v", ""),
        "last_update": row.get("22", {}).get("v", ""),
        "next_action": row.get("23", {}).get("v", ""),
        "progress_percent": row.get("24", {}).get("v", ""),
        "worklog": row.get("21", {}).get("v", ""),
    })

allowed = {"_subtask-template.md"}
for subtask in subtasks:
    parent_id = subtask["parent_task_id"]
    parent_title = task_titles.get(parent_id, parent_id)
    note_path = items_dir / f"{subtask['task_id']}.md"
    allowed.add(note_path.name)
    worklog_lines = "\n".join(f"- {line}" for line in str(subtask["worklog"]).splitlines() if line.strip()) or "- No updates yet"
    progress = f"{subtask['progress_percent']}%" if subtask["progress_percent"] not in ("", None) else "-"
    content = f'''---
task_id: "{subtask['task_id']}"
title: "{str(subtask['title']).replace('"', '\\"')}"
task_type: "Subtask"
status: "{subtask['status']}"
parent_task_id: "{parent_id}"
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---

# {subtask['title']}

## Summary
- Status: {subtask['status'] or '-'}
- Estimated: {subtask['estimated_hours']}h
- Actual: {subtask['actual_hours']}h
- Progress: {progress}
- Last update: {subtask['last_update'] or '-'}
- Due date: {subtask['due_date'] or '-'}
- Parent task: [[HYA/Workload/2026/items/{parent_id}|{parent_title}]]

## Scope
{subtask['scope'] or '-'}

## Notes
{subtask['notes'] or '-'}

## Next action
{subtask['next_action'] or '-'}

## Worklog
{worklog_lines}
'''
    note_path.write_text(content, encoding="utf-8")

for path in items_dir.glob("*.md"):
    if path.name not in allowed:
        path.unlink()

print(f"subtask_notes={len(subtasks)}")
'@ | python -
```

Expected output: `subtask_notes=<n>` where `<n>` equals the Subtask row count.

- [ ] **Step 3: Verify that only Subtask notes remain**

Run:

```powershell
Get-ChildItem -LiteralPath 'HYA/Workload/2026/items' -Filter '*.md' | Select-Object -ExpandProperty Name
```

Expected:
- `_subtask-template.md`
- normalized Subtask note filenames only
- no old Epic note files
- no old Task note files

- [ ] **Step 4: Commit the note migration**

Run:

```powershell
git add -- 'HYA/Workload/2026/items'
git commit -m "feat: migrate workload notes to subtask-only"
```

Expected: one commit containing only the Subtask template, Subtask notes, and deletions of old Task/Epic notes.

---

### Task 4: Update the 2026 hub and top-level note indexes to the new model

**Files:**
- Modify: `HYA/Workload/2026/2026.md`
- Modify: `HYA/Workload/2026.md`
- Modify: `HYA/Workload/2026/items.md`
- Test: hub text reflects Task/Subtask rules and item-note scope

- [ ] **Step 1: Rewrite the year hub to describe the Task/Subtask model**

Set `HYA/Workload/2026/2026.md` to:

```md
---
title: 2026 Workload Hub
tags:
  - workload
  - 2026
status: active
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
spec: "[[docs/superpowers/specs/2026-06-16-workload-system-design]]"
plan: "[[docs/superpowers/plans/2026-06-16-workload-system-implementation]]"
---

# 2026 Workload Hub

## Key files
- Database: [[HYA/Workload/2026/tasks-database.sheet]]
- Monthly dashboard: [[HYA/Workload/2026/June 2026 Workload]]
- Subtask notes: [[HYA/Workload/2026/items]]
- Design spec: [[docs/superpowers/specs/2026-06-16-workload-system-design]]
- Implementation plan: [[docs/superpowers/plans/2026-06-16-workload-system-implementation]]

## Operating model
- The hierarchy is `Task -> Subtask`.
- Task is a planning and roll-up layer.
- Subtask is the execution layer.
- Only Subtasks keep `detail_note` and `worklog`.

## Daily update workflow
1. Open [[HYA/Workload/2026/June 2026 Workload]].
2. Locate the parent Task.
3. Choose the target Subtask.
4. Update the matching Subtask row in [[HYA/Workload/2026/tasks-database.sheet]].
5. Update these fields together:
   - `actual_hours`
   - `worklog`
   - `last_update`
   - `status`
   - `next_action`
   - `progress_percent`
6. Return to the monthly dashboard and confirm Task roll-ups are correct.

## Notes
- The sheet is canonical.
- Task rows are not the default place for detailed execution updates.
- Subtask notes are context pages, not the source of truth.
```

- [ ] **Step 2: Update the top-level index notes to point at Subtask-only notes**

Set `HYA/Workload/2026.md` to:

```md
---
title: 2026 Workload
tags:
  - workload
  - 2026
status: active
hub: "[[HYA/Workload/2026/2026]]"
---

# 2026 Workload

- Hub: [[HYA/Workload/2026/2026]]
- Dashboard: [[HYA/Workload/2026/June 2026 Workload]]
- Database: [[HYA/Workload/2026/tasks-database.sheet]]
- Subtask notes: [[HYA/Workload/2026/items]]
```

Set `HYA/Workload/2026/items.md` to:

```md
---
title: 2026 Workload Subtask Notes
tags:
  - workload
  - 2026
  - index
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
template: "[[HYA/Workload/2026/items/_subtask-template]]"
---

# 2026 Workload Subtask Notes

- Template: [[HYA/Workload/2026/items/_subtask-template]]
- Dashboard: [[HYA/Workload/2026/June 2026 Workload]]
- Hub: [[HYA/Workload/2026/2026]]

Only Subtasks keep drill-down notes in this system.
```

- [ ] **Step 3: Verify the updated hub notes render and resolve**

Run:

```powershell
obsidian read path="HYA/Workload/2026/2026.md"
obsidian read path="HYA/Workload/2026.md"
obsidian read path="HYA/Workload/2026/items.md"
```

Expected: all three notes describe the Task/Subtask model and point at the Subtask template.

- [ ] **Step 4: Commit the hub updates**

Run:

```powershell
git add -- 'HYA/Workload/2026/2026.md' 'HYA/Workload/2026.md' 'HYA/Workload/2026/items.md'
git commit -m "docs: update workload hub for task-subtask model"
```

Expected: one commit containing only the hub/index note changes.

---

### Task 5: Rewrite the June dashboard to Task -> Subtask with effective roll-up values

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: dashboard renders Task cards, Subtask rows, and Subtask-centered analytics

- [ ] **Step 1: Replace the existing Progress section helpers with Task/Subtask effective-value helpers**

In the Progress block, define helper functions for:

- `effectiveStatus(task, subtasks)`
- `effectiveActualHours(task, subtasks)`
- `effectiveNextAction(task, subtasks)`
- `effectiveProgress(task, subtasks)`
- `effectiveLastUpdate(task, subtasks)`

Use the exact rules from [[docs/superpowers/specs/2026-06-16-workload-system-design]].

- [ ] **Step 2: Rebuild the hierarchy rendering as Task cards with nested Subtask entries**

Render:

- Task card header:
  - title
  - effective status
  - effective actual / estimated hours
  - effective progress
  - effective last update
  - effective next action
- nested Subtask cards:
  - title
  - status
  - actual / estimated
  - progress
  - last update
  - next action
  - recent worklog
  - detail note

Do not render Epic cards or Epic groupings anywhere.

- [ ] **Step 3: Update Standalone and Analytics sections to use Subtask-centered execution views**

Use:

- `tasks = periodTasks.filter(task => task.task_type === "Task")`
- `subtasks = periodTasks.filter(task => task.task_type === "Subtask")`

Make `Recently updated`, `Needs attention`, `Overrun`, `Stale items`, and `This week focus` read from Subtasks or effective Task roll-ups according to the spec.

- [ ] **Step 4: Add visible indicators when a Task value is manually overridden**

When a Task card is displaying a non-empty Task value instead of a roll-up value, add a small marker such as `(manual)` to the displayed field.

- [ ] **Step 5: Verify the dashboard in Obsidian**

Run:

```powershell
obsidian dev:errors clear
obsidian open path="HYA/Workload/2026/June 2026 Workload.md"
obsidian reload
obsidian dev:errors
obsidian dev:screenshot path=".superpowers/workload-task-subtask-dashboard.png"
```

Expected:
- no new DataviewJS runtime errors
- screenshot shows Task cards with nested Subtask execution entries
- no Epic-based rendering remains

- [ ] **Step 6: Commit the dashboard refactor**

Run:

```powershell
git add -- 'HYA/Workload/2026/June 2026 Workload.md'
git commit -m "feat: refactor workload dashboard to task-subtask"
```

Expected: one commit containing only the June dashboard refactor.

---

### Task 6: Rewrite the layout refactor plan to match the new hierarchy

**Files:**
- Modify: `docs/superpowers/plans/2026-06-16-june-workload-layout-refactor.md`
- Test: plan text mentions Task/Subtask only and no Epic logic remains

- [ ] **Step 1: Rewrite the layout refactor plan around Task/Subtask sections**

Update the plan so it describes:

- four vertical collapsible sections
- Dashboard, Progress, Standalone Tasks, Analytics
- Task cards instead of Epic cards
- nested Subtask rendering instead of Task/Subtask under Epic

- [ ] **Step 2: Verify no old Epic-specific language remains**

Run:

```powershell
Select-String -Path 'docs/superpowers/plans/2026-06-16-june-workload-layout-refactor.md' -Pattern 'Epic|epic' -CaseSensitive:$false
```

Expected: no results that describe the workload hierarchy.

- [ ] **Step 3: Commit the rewritten layout plan**

Run:

```powershell
git add -- 'docs/superpowers/plans/2026-06-16-june-workload-layout-refactor.md'
git commit -m "docs: rewrite workload layout refactor plan"
```

Expected: one commit containing only the plan rewrite.

---

### Task 7: Run end-to-end verification and close the rollout

**Files:**
- Verify: `HYA/Workload/2026/tasks-database.sheet`
- Verify: `HYA/Workload/2026/June 2026 Workload.md`
- Verify: `HYA/Workload/2026/2026.md`
- Verify: `HYA/Workload/2026/items/*.md`
- Verify: `docs/superpowers/specs/2026-06-16-workload-system-design.md`
- Verify: `docs/superpowers/plans/2026-06-16-june-workload-layout-refactor.md`

- [ ] **Step 1: Open the primary workload surfaces**

Run:

```powershell
obsidian open path="HYA/Workload/2026/tasks-database.sheet"
obsidian open path="HYA/Workload/2026/June 2026 Workload.md"
obsidian open path="HYA/Workload/2026/2026.md"
obsidian open path="HYA/Workload/2026/items/2026-06-014-01.md"
```

Expected: each surface opens without creating new files or errors.

- [ ] **Step 2: Check for unresolved links and runtime errors**

Run:

```powershell
obsidian dev:errors clear
obsidian reload
obsidian dev:errors
obsidian unresolved format=tsv
```

Expected:
- `dev:errors` reports no new dashboard or rendering errors
- `obsidian unresolved` reports no workload-related unresolved links

- [ ] **Step 3: Verify the new data invariants directly from the sheet**

Run:

```powershell
@'
from pathlib import Path
import json

path = Path(r"HYA/Workload/2026/tasks-database.sheet")
text = path.read_text(encoding="utf-8")
json_str = text.split("```sheet\n", 1)[1].split("\n```", 1)[0]
data = json.loads(json_str)
sheet = data["sheets"][data["sheetOrder"][0]]
cells = sheet["cellData"]

headers = [cells["0"][str(i)]["v"] for i in range(sheet["columnCount"])]
types = set()
task_ids = set()
parent_ids = set()
task_detail_values = []
task_worklog_values = []

for row_key, row in cells.items():
    if row_key == "0" or "0" not in row:
        continue
    row_type = row.get("16", {}).get("v", "Task")
    types.add(row_type)
    task_id = row.get("0", {}).get("v", "")
    if row_type == "Task":
        task_ids.add(task_id)
        task_detail_values.append(row.get("20", {}).get("v", ""))
        task_worklog_values.append(row.get("21", {}).get("v", ""))
    else:
        parent_ids.add(row.get("17", {}).get("v", ""))

print("headers", headers)
print("types", sorted(types))
print("missing_parents", sorted(parent_ids - task_ids))
print("task_detail_values", task_detail_values[:5])
print("task_worklog_values", task_worklog_values[:5])
'@ | python -
```

Expected:
- `types` is only `Task` and `Subtask`
- no `epic_id` in headers
- `missing_parents []`
- Task `detail_note` and `worklog` values are empty

- [ ] **Step 4: Capture final git state**

Run:

```powershell
git status --short
git log --oneline -7
```

Expected:
- working tree is clean or contains only intentionally deferred files
- recent commits document the sheet migration, note migration, hub update, dashboard refactor, and plan rewrite

---

## Coverage Check

This plan covers every requirement in [[docs/superpowers/specs/2026-06-16-workload-system-design]]:

- single-database Task/Subtask model — Tasks 1-2
- Subtask-only execution and detail notes — Tasks 2-5
- ID normalization and link rewrite — Tasks 2-3
- updated hub and operating workflow — Task 4
- Task roll-up and Subtask-centered dashboard — Task 5
- updated companion plans — Task 6
- end-to-end verification — Task 7

## Sequencing Notes

- Do not refactor the dashboard before the sheet migration is complete.
- Do not delete old Task/Epic notes before their content has been moved into Subtasks.
- Keep the sheet canonical throughout; do not move ownership of execution data into note files.
- Do not leave `epic_id` or Epic references half-removed; finish the migration in one consistent pass.

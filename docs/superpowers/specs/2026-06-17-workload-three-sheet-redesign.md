---
title: Workload Three-Sheet Redesign
date: 2026-06-17
tags:
  - workload
  - obsidian
  - dashboard
  - design-spec
status: draft
scope: three-sheet-task-subtask-log-redesign
source_note: "[[HYA/Workload/2026/June 2026 Workload]]"
task_database: "[[HYA/Workload/2026/tasks-database.sheet]]"
subtask_database: "[[HYA/Workload/2026/subtasks-database.sheet]]"
log_database: "[[HYA/Workload/2026/logs-database.sheet]]"
---

# Workload Three-Sheet Redesign

## Summary

This spec replaces the current single-sheet workload model with three independent Sheet Plus databases:

- `tasks-database.sheet` for planning
- `subtasks-database.sheet` for execution
- `logs-database.sheet` for history

The dashboard remains the main operating surface. It reads all three sheets, joins them into a `Task -> Subtask -> Log` hierarchy, and renders nested collapsible sections in the monthly workload note.

## Confirmed Decisions

- Use three independent `.sheet` files, not one workbook with three tabs.
- `Log` records can only belong to a `Subtask`.
- `Log` records only store time and summary.
- `Task` no longer stores execution fields such as status or actual hours.
- Dashboard task status is computed from child subtasks.
- `detail_note` is removed from the workload system.
- Dashboard layout follows the balanced hierarchy option:
  - Task row shows planning fields plus roll-up summary.
  - Subtask row shows execution fields.
  - Logs are nested under subtasks and expanded only when needed.

## Goals

1. Separate planning, execution, and history into different data stores.
2. Make `Task -> Subtask -> Log` the canonical hierarchy.
3. Remove conflicting task-level execution fields.
4. Preserve dashboard-based monthly review and daily operation.
5. Make logs lightweight enough for frequent updates.
6. Remove item-note maintenance from the core workflow.

## Non-Goals

- Keeping the old single-sheet schema as the canonical model.
- Maintaining `detail_note` or `items/` notes as part of the core workflow.
- Allowing logs to attach directly to tasks.
- Using logs as the source of actual-hour totals.
- Building inline sheet editing inside the dashboard.
- Preserving `task_type` as a column.

## Current Context

Relevant files:

- `HYA/Workload/2026/tasks-database.sheet`
- `HYA/Workload/2026/June 2026 Workload.md`
- `HYA/Workload/2026/2026.md`
- `HYA/Workload/design.md`

The current implementation reads a single `tasks-database.sheet` and distinguishes rows by `task_type`. The new model removes that mixed-row schema and splits data by responsibility.

## Architecture

### File Structure

```text
HYA/Workload/
|-- design.md
`-- 2026/
    |-- 2026.md
    |-- June 2026 Workload.md
    |-- tasks-database.sheet
    |-- subtasks-database.sheet
    `-- logs-database.sheet
```

### Data Responsibilities

| File | Layer | Responsibility |
|---|---|---|
| `tasks-database.sheet` | Planning | Task identity, scope, priority, dates, estimated hours |
| `subtasks-database.sheet` | Execution | Subtask status, actual hours, progress, next action |
| `logs-database.sheet` | History | Timestamped update summaries for subtasks |
| Monthly dashboard note | View | Joins the three sheets and renders reports |

### Relationship Model

```text
Task
`-- Subtask
    `-- Log
```

Rules:

- A task has zero or more subtasks.
- A subtask belongs to exactly one task.
- A log belongs to exactly one subtask.
- A log never points directly to a task.
- A task with zero subtasks is allowed as a planning draft, but the dashboard should flag it in Data Quality until execution is broken down.

## Sheet Schemas

### `tasks-database.sheet`

The task sheet stores planning data only.

| Column | Required | Purpose |
|---|---:|---|
| `task_id` | Yes | Stable task primary key |
| `month` | Yes | Main reporting month in `YYYY-MM` format |
| `title` | Yes | Task title |
| `category` | No | Task category |
| `priority` | No | Priority such as `High`, `Medium`, `Low` |
| `start_date` | No | Planned or actual start date |
| `due_date` | No | Due date |
| `estimated_hours` | No | Task-level planned hours |
| `assignee` | No | Owner |
| `project` | No | Project or initiative name |
| `tags` | No | Comma-separated tags |
| `notes` | No | Planning notes |
| `scope` | No | Scope breakdown |
| `start_month` | No | Cross-month start month |
| `end_month` | No | Cross-month end month |

Removed from task rows:

- `status`
- `completed_date`
- `actual_hours`
- `task_type`
- `parent_task_id`
- `detail_note`
- `worklog`
- `last_update`
- `next_action`
- `progress_percent`

### `subtasks-database.sheet`

The subtask sheet stores execution data.

| Column | Required | Purpose |
|---|---:|---|
| `subtask_id` | Yes | Stable subtask primary key |
| `task_id` | Yes | Parent task ID |
| `month` | Yes | Main reporting month in `YYYY-MM` format |
| `title` | Yes | Subtask title |
| `category` | No | Execution category; may override task category |
| `priority` | No | Execution priority; may override task priority |
| `status` | Yes | Execution status |
| `start_date` | No | Start date |
| `due_date` | No | Due date |
| `completed_date` | No | Completion date |
| `estimated_hours` | No | Subtask-level planned hours |
| `actual_hours` | No | Subtask-level actual hours |
| `assignee` | No | Owner |
| `notes` | No | Subtask notes |
| `next_action` | No | Next action |
| `progress_percent` | No | Numeric progress percentage |
| `start_month` | No | Cross-month start month |
| `end_month` | No | Cross-month end month |

### `logs-database.sheet`

The log sheet stores simple history records.

| Column | Required | Purpose |
|---|---:|---|
| `log_id` | Yes | Stable log primary key |
| `subtask_id` | Yes | Parent subtask ID |
| `time` | Yes | `YYYY-MM-DD` or `YYYY-MM-DD HH:mm` |
| `summary` | Yes | Short update summary |

Log records do not store:

- status
- hours
- priority
- task ID
- detail note links

## Field Rules

### IDs

Recommended ID formats:

```text
TASK-A
TASK-A-B
TASK-A-B-20260617-001
```

The ID format may stay human-readable, but each sheet must treat its ID column as stable after creation.

### Dates and Months

| Field | Format |
|---|---|
| `month` | `YYYY-MM` |
| `start_month` | `YYYY-MM` |
| `end_month` | `YYYY-MM` |
| `start_date` | `YYYY-MM-DD` |
| `due_date` | `YYYY-MM-DD` |
| `completed_date` | `YYYY-MM-DD` |
| `time` | `YYYY-MM-DD` or `YYYY-MM-DD HH:mm` |

### Status Values

Allowed subtask statuses:

- `Not Started`
- `In Progress`
- `On Hold`
- `Done`
- `Cancelled`

Task status is not stored. It is computed in the dashboard.

## Dashboard Data Flow

The monthly dashboard loads all three sheet files from the dashboard folder:

```text
tasks-database.sheet
subtasks-database.sheet
logs-database.sheet
```

Then it:

1. Parses each `.sheet` code block.
2. Maps each row into structured objects using header names.
3. Filters records for the dashboard period.
4. Joins tasks to subtasks by `task_id`.
5. Joins subtasks to logs by `subtask_id`.
6. Computes task roll-ups.
7. Renders the dashboard and nested hierarchy.

The dashboard should map columns by header name instead of fixed column index. This reduces breakage when columns are added later.

## Period Filtering

### Task Filtering

A task belongs to a dashboard period when:

- `task.month === period`, or
- `task.start_month <= period <= task.end_month`

### Subtask Filtering

A subtask belongs to a dashboard period when:

- `subtask.month === period`, or
- `subtask.start_month <= period <= subtask.end_month`

### Log Filtering

A log belongs to a dashboard period when:

- the `YYYY-MM` part of `log.time` equals the dashboard `period`

### Parent Visibility Rule

If a task does not match the period directly but has at least one child subtask or log in the period, the dashboard still shows that task. This prevents current work from appearing without its planning context.

## Dashboard Roll-Ups

### Task Status

Task status is computed from child subtasks:

| Condition | Computed task status |
|---|---|
| No child subtasks | `No Subtasks` |
| All child subtasks are `Done` | `Done` |
| Any child subtask is `In Progress` | `In Progress` |
| Any child subtask is `On Hold` and none are `In Progress` | `On Hold` |
| All child subtasks are `Not Started` | `Not Started` |
| Some child subtasks are `Done` but not all | `In Progress` |
| All child subtasks are `Cancelled` | `Cancelled` |
| Any other mixed case | `In Progress` |

### Task Hours

Task hours are shown as:

```text
sum(subtask.actual_hours) / task.estimated_hours
```

The denominator uses `task.estimated_hours` because the task sheet is the planning layer. The numerator uses child subtasks because actual work belongs to the execution layer.

### Latest Log Date

The task latest-log date is the newest `log.time` among all logs under all child subtasks.

The subtask latest-log date is the newest `log.time` among that subtask's logs.

### Subtask Count

The task row displays the number of child subtasks.

## Dashboard Layout

The monthly dashboard uses the balanced hierarchy layout.

### Task Summary Row

Each task row shows:

- `title`
- computed status
- `priority`
- `due_date`
- subtask count
- `sum(subtask.actual_hours) / task.estimated_hours`
- latest log date

### Subtask Summary Row

Each subtask row shows:

- `title`
- `status`
- `actual_hours / estimated_hours`
- log count
- latest log date
- `next_action`

### Log Row

Each log row shows:

- `time`
- `summary`

### Fold Behavior

- Tasks render as collapsible `<details>` sections.
- Subtasks render as nested collapsible `<details>` sections.
- Active tasks may default open.
- Done tasks may default closed.
- `In Progress` and `On Hold` subtasks may default open.
- Done subtasks may default closed.
- Logs remain nested under their parent subtask.

## Dashboard Sections

The monthly dashboard should keep these report areas:

| Section | Data Source | Purpose |
|---|---|---|
| Dashboard | tasks, subtasks, logs | Monthly summary cards and counts |
| Progress | tasks, subtasks, logs | `Task -> Subtask -> Log` hierarchy |
| Analytics | subtasks, logs | Execution summaries |
| Data Quality | tasks, subtasks, logs | Orphans, missing parents, invalid dates |

Analytics should not depend on task execution fields because those fields no longer exist.

## Data Quality Rules

The dashboard should report these issues:

- Subtask references a missing `task_id`.
- Log references a missing `subtask_id`.
- Required ID fields are empty.
- Duplicate `task_id`, `subtask_id`, or `log_id`.
- Date or month field has an invalid format.
- Task has no subtasks and is therefore still only a planning draft.

Orphan logs should appear only in the Data Quality section and not in the main hierarchy.

## Migration Design

### From Current Single Sheet to Three Sheets

Current row types map as follows:

| Current row | New destination |
|---|---|
| `Task` | `tasks-database.sheet` |
| `Subtask` | `subtasks-database.sheet` |
| `worklog` lines | `logs-database.sheet` |

Migration rules:

1. Copy current task rows into `tasks-database.sheet`.
2. Remove task execution fields from task rows.
3. Copy current subtask rows into `subtasks-database.sheet`.
4. Convert each existing subtask `worklog` line into one log row.
5. Remove `detail_note` from the canonical schema.
6. Keep existing item notes only as legacy files unless separately deleted by a cleanup task.

### Worklog Conversion

Current worklog lines use:

```text
YYYY-MM-DD | Xh | Summary
```

The new log schema keeps:

- `time`: the date portion
- `summary`: the summary portion

The hours segment is not stored in logs. Existing hour totals should remain in `subtask.actual_hours`.

## Operating Workflow

### Add a Task

1. Add one row to `tasks-database.sheet`.
2. Fill required planning fields.
3. Add at least one child row to `subtasks-database.sheet` when execution begins.

### Add a Subtask

1. Add one row to `subtasks-database.sheet`.
2. Fill `subtask_id`, `task_id`, `month`, `title`, and `status`.
3. Update execution fields as work progresses.

### Add a Log

1. Add one row to `logs-database.sheet`.
2. Fill `log_id`, `subtask_id`, `time`, and `summary`.
3. Update the parent subtask's `actual_hours`, `status`, `next_action`, and `progress_percent` if needed.

## Success Criteria

The redesign is successful when:

1. The workload model uses three independent `.sheet` files.
2. The canonical hierarchy is `Task -> Subtask -> Log`.
3. `Task` rows contain planning fields only.
4. `Subtask` rows contain execution fields.
5. `Log` rows contain only time and summary.
6. Dashboard task status is computed from subtasks.
7. Dashboard renders nested collapsible task and subtask sections.
8. No core dashboard behavior depends on `detail_note` or item notes.
9. Data quality issues are visible in the dashboard.

## Implementation Notes

- Prefer parsing `.sheet` rows by header name instead of fixed column index.
- Keep the three loader functions small and reusable across dashboard sections.
- Keep the monthly dashboard path behavior consistent with the current system: assume the three sheet files live beside the monthly note.
- Preserve the `period` frontmatter contract.
- Keep styling inside DataviewJS output minimal enough to remain readable in Obsidian.

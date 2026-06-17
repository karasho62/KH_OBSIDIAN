---
title: Workload System Design
date: 2026-06-17
tags:
  - workload
  - obsidian
  - dashboard
  - design-spec
status: draft
scope: task-subtask-refactor
source_note: "[[HYA/Workload/2026/June 2026 Workload]]"
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---

# Workload System Design

## Summary

This spec defines the revised workload management system for Obsidian with these principles:

- [[HYA/Workload/2026/tasks-database.sheet]] remains the single source of truth.
- Monthly workload notes such as [[HYA/Workload/2026/June 2026 Workload]] act as dashboards and navigation surfaces.
- The canonical hierarchy is now **Task -> Subtask** only.
- **Subtask** is the only execution unit for day-to-day updates.
- **Task** is a planning and roll-up layer with optional manual overrides.
- Only **Subtask** owns `detail_note` and `worklog`.

## Goals

1. Simplify the workload model from three levels to two.
2. Preserve one canonical database instead of splitting into multiple stores.
3. Make Task rows easier to understand as planning groups rather than mixed execution records.
4. Make Subtask rows the only place where daily work updates happen.
5. Keep dashboard, notes, and documentation aligned with the same mental model.

## Non-goals

- Keeping backward compatibility with the old Epic layer.
- Maintaining Task detail notes as a first-class concept.
- Allowing Task rows to remain primary execution records.
- Introducing a second daily-log database.
- Implementing true inline editing in dashboard views.

## Current Context

Current relevant files:

- [[HYA/Workload/2026/June 2026 Workload]]
- [[HYA/Workload/2026/tasks-database.sheet]]
- [[HYA/Workload/2026/2026]]

The current database already contains:

- `task_id`
- `task_type`
- `parent_task_id`
- `estimated_hours`
- `actual_hours`
- `worklog`
- `last_update`
- `next_action`
- `progress_percent`
- `detail_note`

The main change in this redesign is not adding a second system. It is redefining how these fields behave in a stricter two-level model.

## Core Design Principles

### 1. Single source of truth

[[HYA/Workload/2026/tasks-database.sheet]] remains authoritative for:

- Task and Subtask hierarchy
- planning metadata
- execution status
- hours
- worklog history
- next actions
- detail note mapping

### 2. Task is planning, Subtask is execution

The system distinguishes clearly between two row types:

#### Task

Task is used for:

- grouping work
- planning
- roll-up summaries
- optional manual override of roll-up values

Task is **not** the normal place for detailed daily execution updates.

#### Subtask

Subtask is used for:

- actual day-to-day execution
- worklog updates
- progress tracking
- detail notes
- concrete next actions

### 3. Dashboard for navigation, sheet for persistence

Monthly dashboard notes provide:

- summary metrics
- Task -> Subtask hierarchy views
- recent update views
- attention and focus views
- links into Subtask detail notes

The sheet provides the persisted data.

### 4. Detail notes only where they help

Only Subtask rows keep `detail_note`.

Task rows do not need standalone detail notes because:

- they are no longer execution records
- they mainly summarize or group Subtasks
- reducing Task notes lowers maintenance overhead

## Canonical Data Model

### Allowed row types

The canonical row types are:

- `Task`
- `Subtask`

The old `Epic` row type is removed entirely.

### Hierarchy rules

- A `Task` row must have an empty `parent_task_id`
- A `Subtask` row must have `parent_task_id` pointing to a valid `Task`
- Every `Task` must have at least one `Subtask`

### Field rules by row type

#### Fields retained in the canonical schema

- `task_id`
- `month`
- `title`
- `category`
- `priority`
- `status`
- `start_date`
- `due_date`
- `completed_date`
- `estimated_hours`
- `actual_hours`
- `assignee`
- `project`
- `tags`
- `notes`
- `scope`
- `task_type`
- `parent_task_id`
- `start_month`
- `end_month`
- `detail_note`
- `worklog`
- `last_update`
- `next_action`
- `progress_percent`

#### Removed field

- `epic_id`

## Row semantics

### Task semantics

Task keeps planning-oriented fields such as:

- `title`
- `priority`
- `due_date`
- `estimated_hours`
- `category`
- `status`

Task also keeps these fields as **optional manual override fields**:

- `status`
- `actual_hours`
- `next_action`
- `progress_percent`
- `last_update`

If a Task field is empty, the dashboard computes an effective value from child Subtasks.

Task does **not** normally use:

- `worklog`
- `detail_note`

These should be empty after migration.

### Subtask semantics

Subtask is the execution record and directly owns:

- `status`
- `actual_hours`
- `worklog`
- `last_update`
- `next_action`
- `progress_percent`
- `detail_note`

## Roll-up and override rules

### General rule

For these Task-level fields:

- `status`
- `actual_hours`
- `next_action`
- `progress_percent`
- `last_update`

the rule is:

1. If the Task field has a value, treat it as a manual override.
2. Otherwise compute the effective value from Subtasks.

### `effective_status`

Task `status` works like this:

1. Use Task `status` if present.
2. Otherwise roll up from Subtasks:

- all `Done` -> `Done`
- all `Cancelled` -> `Cancelled`
- any `In Progress` -> `In Progress`
- some `Done` but not all -> `In Progress`
- any `On Hold` -> `On Hold`
- all `Not Started` -> `Not Started`
- any other mixed case -> `In Progress`

### `effective_actual_hours`

1. Use Task `actual_hours` if present.
2. Otherwise sum child Subtask `actual_hours`.

### `effective_next_action`

1. Use Task `next_action` if present.
2. Otherwise pick one child Subtask next action from non-done, non-cancelled Subtasks with non-empty `next_action`.

Recommended selection order:

1. `In Progress`
2. `Not Started`
3. `On Hold`

Then prioritize by:

1. earlier `due_date`
2. higher `priority`
3. newer `last_update`

### `effective_progress_percent`

1. Use Task `progress_percent` if present.
2. Otherwise calculate from Subtasks using weighted progress based on `estimated_hours`.

For each Subtask:

- use `progress_percent` if present
- else if `status = Done`, use `100`
- else if `status = Not Started`, use `0`
- else if `estimated_hours > 0`, use `min(round(actual_hours / estimated_hours * 100), 99)`
- else if `status = In Progress`, use `25`
- else if `status = On Hold`, use `0`
- else use `0`

### `effective_last_update`

1. Use Task `last_update` if present.
2. Otherwise use the newest child Subtask date from:
   - `last_update`
   - otherwise `completed_date`

## Worklog rules

### Task

Task does not keep `worklog`.

The field should be empty after migration.

### Subtask

Subtask owns worklog history in this format:

```text
YYYY-MM-DD | Xh | Short update summary
```

Examples:

- `2026-06-16 | 2h | Fixed API validation and added test data`
- `2026-06-17 | 1.5h | Followed up UAT issues`

## Detail note rules

### Task

Task does not keep a detail note.

`detail_note` should be empty.

### Subtask

Subtask keeps the detail note link, for example:

- `[[HYA/Workload/2026/items/2026-06-014-01]]`
- `[[HYA/Workload/2026/items/2026-06-014-02]]`

## ID rules

### Task IDs

Task IDs should remain stable where possible.

### Subtask IDs

All Subtask IDs should be normalized to:

```text
<parent_task_id>-01
<parent_task_id>-02
<parent_task_id>-03
```

This applies both to existing Subtasks and to auto-generated Subtasks created during migration.

## Migration rules

### Hierarchy migration

1. Delete all Epic rows.
2. Remove the `epic_id` column.
3. Promote Tasks that previously sat under an Epic into top-level Tasks.
4. Clear `parent_task_id` for any Task that previously pointed to an Epic.

### Ensure every Task has at least one Subtask

For each Task:

- if it already has Subtasks, normalize and keep them
- if it has no Subtasks, generate one with ID `<task_id>-01`

### Execution data migration

If a Task previously behaved like an execution record, move these fields down into a Subtask:

- `actual_hours`
- `worklog`
- `next_action`
- `progress_percent`
- `last_update`
- `detail_note`

Then clear the Task copies so they do not accidentally become overrides after migration.

### Existing Task notes

If a Task has an existing note with meaningful user-authored content:

- if the Task has no Subtask, move that content into the generated `<task_id>-01` Subtask note
- if the Task already has Subtasks, create a dedicated carry-over Subtask and move the Task note content there

This avoids forcing Task-level historical content into an unrelated existing Subtask.

## File structure

### Canonical database

- [[HYA/Workload/2026/tasks-database.sheet]]

### Dashboard

- [[HYA/Workload/2026/June 2026 Workload]]

### Hub

- [[HYA/Workload/2026/2026]]

### Detail notes

The items folder becomes Subtask-only:

- [[HYA/Workload/2026/items]]
- [[HYA/Workload/2026/items/_subtask-template]]

Task and Epic notes are removed after migration.

## Monthly dashboard design

### Dashboard summary

Keep the summary section, but compute execution metrics from Subtasks as the operational units.

### Progress hierarchy

The hierarchy becomes:

- Task
  - Subtask

Each Task card should show:

- title
- effective status
- effective actual / estimated hours
- effective progress percent
- effective last update
- effective next action
- optional marker if a displayed value is manually overridden

Each Subtask entry should show:

- title
- status
- actual / estimated hours
- progress percent
- last update
- next action
- recent worklog snippet
- detail note link

### Analytics views

Analytics should become Subtask-centered:

- Recently updated
- Needs attention
- Overrun items
- Stale items
- This week focus

Task appears as a roll-up grouping layer, not the primary worklog layer.

## Daily update workflow

### Normal workflow

1. Open [[HYA/Workload/2026/June 2026 Workload]].
2. Navigate to the parent Task.
3. Choose the target Subtask.
4. Update the matching Subtask row in [[HYA/Workload/2026/tasks-database.sheet]].
5. Update these Subtask fields together:
   - `actual_hours`
   - `worklog`
   - `last_update`
   - `status`
   - `next_action`
   - `progress_percent`
6. Return to the dashboard and confirm Task roll-up values look correct.

### Task updates

Task is not the normal place for detailed execution updates.

Task rows should only be edited directly when:

- adjusting planning metadata
- deliberately applying a manual override to one of the roll-up fields

## Link migration rules

The vault should be updated to the new IDs directly.

Rules:

- update all old Subtask IDs to normalized `<task_id>-NN` IDs
- update all workload note links accordingly
- do not keep legacy redirect note stubs
- do not leave old workload references behind intentionally

## Success criteria

The redesign is successful when:

1. The workload system uses only Task and Subtask.
2. Every Task has at least one Subtask.
3. Subtask is the only execution unit for daily updates.
4. Task no longer needs a detail note or worklog.
5. Dashboard, notes, and documentation all reflect the same two-level model.
6. The vault contains no unresolved references to the removed Epic model.

## Final recommendation

Adopt this architecture:

- [[HYA/Workload/2026/tasks-database.sheet]] as the canonical store
- Task -> Subtask as the only hierarchy
- Task as planning plus roll-up with optional manual override
- Subtask as the only execution layer
- Subtask-only detail notes under [[HYA/Workload/2026/items]]

This removes the unnecessary middle complexity of the previous three-level structure and creates a cleaner daily operating model.

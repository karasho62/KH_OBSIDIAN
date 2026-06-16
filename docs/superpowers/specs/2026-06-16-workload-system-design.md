---
title: Workload System Design
date: 2026-06-16
tags:
  - workload
  - obsidian
  - dashboard
  - design-spec
status: draft
scope: phase-1-and-phase-2
source_note: "[[HYA/Workload/2026/June 2026 Workload]]"
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---

# Workload System Design

## Summary

This spec defines a workload management system for Obsidian with these principles:

- [[HYA/Workload/2026/tasks-database.sheet]] is the single source of truth.
- Monthly workload notes such as [[HYA/Workload/2026/June 2026 Workload]] act as dashboards and navigation surfaces.
- Each epic, task, and subtask can have its own detail note under [[HYA/Workload/2026/items]].
- Daily updates remain on the same database row through cumulative fields plus appended worklog history.
- Delivery is staged: Phase 1 creates a stable usable system; Phase 2 upgrades it toward a more interactive workspace.

## Goals

1. Allow daily updates for epic, task, and subtask items, including hours spent, short descriptions, status changes, and next actions.
2. Make hierarchy visible from the monthly dashboard: Epic -> Task -> Subtask.
3. Support drill-down from the dashboard into per-item detail notes.
4. Preserve a single primary data store to avoid divergence.
5. Keep the system simple enough for daily use inside Obsidian.

## Non-goals

- Full bidirectional sync between notes and the sheet database.
- A second standalone daily-log database.
- Heavy automation that depends on fragile inline editing behavior.
- Replacing the sheet database as the canonical store.

## Current Context

Current relevant files:

- [[HYA/Workload/2026/June 2026 Workload]]
- [[HYA/Workload/2026/tasks-database.sheet]]
- [[HYA/Workload/2026/2026]]

Current database already includes core hierarchy and workload fields such as:

- `task_id`
- `task_type`
- `parent_task_id`
- `epic_id`
- `estimated_hours`
- `actual_hours`
- `notes`
- `scope`
- `status`
- `month`
- `start_month`
- `end_month`

This is enough to build on without changing the core model.

## Core Design Principles

### 1. Single source of truth

[[HYA/Workload/2026/tasks-database.sheet]] remains the authoritative source for:

- hierarchy
- status
- hours
- summary notes
- worklog history
- next action
- detail note mapping

### 2. Dashboard for navigation, sheet for persistence

Monthly notes provide:

- summary metrics
- hierarchy views
- recent updates
- attention views
- links into details

The sheet provides the actual persisted values.

### 3. Detail notes for context, not ownership

Item notes are for:

- richer context
- longer-form notes
- drill-down reading
- related links and supporting detail

They do not replace the database row.

### 4. Worklog stored on the same item row

Daily updates are preserved in the same row through a `worklog` field while cumulative progress remains in `actual_hours`, `status`, and related summary fields.

## Data Model

### Existing fields retained

The following existing fields remain part of the canonical schema:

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
- `epic_id`
- `start_month`
- `end_month`

### New fields for Phase 1

The following fields should be added to the sheet schema:

- `detail_note`
- `worklog`
- `last_update`
- `next_action`
- `progress_percent`

### Field definitions

#### `detail_note`
Stores the internal note link for the item detail page.

Examples:

- `[[HYA/Workload/2026/items/2026-Q2-003]]`
- `[[HYA/Workload/2026/items/2026-06-014]]`

#### `worklog`
Stores appended daily update history for the same item row.

Recommended format:

```text
2026-06-16 | 2h | Fixed API validation and added test data
2026-06-17 | 1.5h | Followed up UAT issues and improved error handling
2026-06-18 | 0.5h | Organized next actions and open questions
```

#### `last_update`
Stores the most recent update date. Used for recency views and stale-item detection.

#### `next_action`
Stores the immediate next step for the item. Used for focus and action views.

#### `progress_percent`
Stores a manual progress value for items in progress. Most useful for tasks and subtasks.

### Field responsibility split

- `notes`: stable summary, context, or longer-lived explanation
- `worklog`: day-by-day update history
- `actual_hours`: cumulative spent time
- `progress_percent`: current completion estimate
- `next_action`: what should happen next

## Worklog Update Rules

Each daily update for a row should apply these actions together:

1. Add today's hours into `actual_hours`.
2. Append one new line into `worklog`.
3. Set `last_update` to today's date.
4. Update `status` if needed.
5. Update `next_action` if needed.
6. Update `progress_percent` if needed.

Recommended entry format:

```text
YYYY-MM-DD | Xh | Short update summary
```

This preserves history without creating a second log database.

## File Structure

### Existing structure

- [[HYA/Workload/2026/June 2026 Workload]]
- [[HYA/Workload/2026/tasks-database.sheet]]

### New structure introduced in Phase 1

Create item notes in:

- [[HYA/Workload/2026/items]]

Recommended note naming:

- [[HYA/Workload/2026/items/2026-Q2-003]]
- [[HYA/Workload/2026/items/2026-06-014]]
- [[HYA/Workload/2026/items/2026-06-016]]

## Item Detail Note Design

Each item note should follow a lightweight template with frontmatter plus structured sections.

### Recommended frontmatter

```yaml
---
task_id: 2026-06-014
title: Core API Build
task_type: Task
status: In Progress
month: 2026-06
epic_id: 2026-Q2-003
parent_task_id: 2026-Q2-003
database: [[HYA/Workload/2026/tasks-database.sheet]]
---
```

### Recommended body structure

```md
# Core API Build

## Summary
- Status: In Progress
- Estimated: 24h
- Actual: 9h
- Progress: 40%
- Last update: 2026-06-16

## Hierarchy
- Epic: [[HYA/Workload/2026/items/2026-Q2-003]]
- Parent: [[HYA/Workload/2026/items/2026-Q2-003]]

## Scope
...

## Notes
...

## Next action
...

## Worklog
- 2026-06-16 | 2h | ...
- 2026-06-17 | 1.5h | ...

## Child items
...
```

### Detail note role in Phase 1

Detail notes are drill-down context pages. They are not expected to perform automatic write-back into the sheet in Phase 1.

## Monthly Dashboard Design

Monthly dashboard notes such as [[HYA/Workload/2026/June 2026 Workload]] should be structured into the following sections.

### A. Dashboard Summary

Purpose:

- provide monthly snapshot
- show work item counts
- show completion
- show hours used
- show time context

This section can build on the existing DataviewJS dashboard.

### B. Epic Tree View

For each epic, display:

- title
- status
- estimated versus actual hours
- progress summary based on child tasks
- child task count
- detail note link

### C. Task Tree View

For each task under an epic, display:

- title
- status
- priority
- actual versus estimated hours
- due date
- next action
- detail note link

### D. Subtask Tree View

For each subtask under a task, display:

- title
- status
- progress percent
- actual versus estimated hours
- last update
- recent worklog snippet
- detail note link

### E. Recently Updated

Show items sorted by `last_update` descending to highlight recent work.

### F. Needs Attention

Show items that match one or more of these conditions:

- `status = On Hold`
- overdue or near due date
- `next_action` is empty
- item has not been updated recently
- item is over estimated hours

## Daily Update Workflow

### Phase 1 workflow

1. Open the monthly workload dashboard note.
2. Locate the target epic, task, or subtask from the hierarchy.
3. Choose one of two paths:
   - quick update: edit the row in the sheet
   - deeper context: open the detail note first, then update the row in the sheet
4. Update the row fields:
   - `actual_hours`
   - `worklog`
   - `last_update`
   - `status`
   - `next_action`
   - `progress_percent`
5. Return to the monthly dashboard and verify the updated summary and hierarchy views.

### Why this workflow is preferred

It is stable, easy to reason about, and avoids depending on fragile inline write-back behavior.

## Phase 1 Scope

Phase 1 delivers a stable, usable baseline.

### Includes

- schema expansion in the sheet
- item detail note location and template
- monthly dashboard hierarchy improvements
- recent update and attention views
- documented daily update workflow

### Excludes

- full inline editing from dashboard blocks
- automated note-to-sheet synchronization
- separate daily log database
- advanced automation for update entry

## Phase 2 Scope

Phase 2 upgrades the experience without changing the core architecture.

### Goal

Transform the monthly dashboard from a dashboard into a lightweight operational workspace.

### Phase 2 enhancements

#### 1. Better drill-down UX

Make epic, task, and subtask presentation feel more tree-like and easier to scan.

Expected improvements:

- epic cards
- clearer nested task lists
- expandable subtask sections
- stronger visual separation between levels

#### 2. Quick update entry

Add lightweight update helpers to the monthly dashboard, such as:

- `Open Sheet`
- `Open Detail`
- `Update Today`
- copyable daily update format

Phase 2 should begin with helper-style entry points rather than full inline editing.

#### 3. Recent worklog preview

For tasks and subtasks, display the latest one to three worklog entries directly in the dashboard.

#### 4. Roll-up indicators

Add aggregated indicators to epic and task levels, such as:

- done count versus total count
- child hours roll-up
- latest child update date

#### 5. Operational analytics blocks

Add blocks such as:

- Recently Updated
- Stale Items
- Overrun Items
- This Week Focus

## Why Phase 2 does not start with true inline editing

True inline editing inside an Obsidian dashboard view can be fragile depending on plugin behavior and rendering context. The system should first become useful and trustworthy, then grow interaction layers carefully.

## Risks and Constraints

1. Sheet plugin structure is JSON-like and may be cumbersome to edit manually at scale.
2. DataviewJS is strong for rendering but not ideal as a primary write surface.
3. Long `worklog` fields may become visually dense; dashboard views should display only recent snippets.
4. Dual maintenance risk exists if notes are treated as canonical. The sheet must remain authoritative.

## Recommended Rollout

### Phase 1 first

Build the reliable baseline:

- add fields
- add detail notes
- improve the monthly dashboard
- document the update routine

### Phase 2 second

After Phase 1 is in regular use, layer on:

- better drill-down visuals
- quick update entry points
- worklog previews
- attention and action dashboards

## Success Criteria

The design is successful when:

1. A daily update can be completed quickly from the monthly dashboard flow.
2. Each item can be understood at both summary and detail levels.
3. Epic, task, and subtask relationships are visually clear.
4. Worklog history is preserved without requiring a second database.
5. The system remains maintainable inside the current Obsidian vault structure.

## Final Recommendation

Adopt this architecture:

- [[HYA/Workload/2026/tasks-database.sheet]] as canonical data store
- monthly workload notes as dashboard surfaces
- per-item notes under [[HYA/Workload/2026/items]] for drill-down context
- Phase 1 for stable usability
- Phase 2 for interactive workflow upgrades

This preserves simplicity while giving a clear path from a practical dashboard to a richer workload workspace.

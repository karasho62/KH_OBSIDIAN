# June Workload Task-Subtask Layout Refactor Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Refactor [[HYA/Workload/2026/June 2026 Workload]] into four clear vertical sections while rendering the new `Task -> Subtask` workload model instead of the old Epic-based hierarchy.

**Architecture:** Keep the existing frontmatter and the single-database loading approach, but split the page into four independently rendered collapsible sections: Dashboard, Progress, Standalone Tasks, and Analytics. Each section owns its own `dataviewjs` block, but all hierarchy logic must assume only `Task` and `Subtask` rows exist.

**Tech Stack:** Obsidian Flavored Markdown, DataviewJS, HTML `details/summary`, Obsidian CLI

---

### Task 1: Rewrite the note structure around four collapsible sections

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: Obsidian rendering of `HYA/Workload/2026/June 2026 Workload.md`

- [ ] **Step 1: Keep the frontmatter and title, but rewrite the body structure**

Change the note body so it contains:

- a short intro note
- one collapsible Dashboard section
- one collapsible Progress section
- one collapsible Standalone Tasks section
- one collapsible Analytics section

Use these defaults:

- Dashboard: expanded
- Progress: expanded
- Standalone Tasks: collapsed
- Analytics: collapsed

- [ ] **Step 2: Make the wording match the Task/Subtask model**

Ensure the note text refers to:

- `Task`
- `Subtask`
- `Task -> Subtask`
- Subtask execution notes

Do not refer to:

- `Epic`
- Epic progress
- the removed three-level workload model

---

### Task 2: Split rendering logic into four independent DataviewJS blocks

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: each block loads and filters the sheet independently

- [ ] **Step 1: Give each section its own local loader helpers**

Each `dataviewjs` block should:

- normalize `period`
- load `tasks-database.sheet`
- parse the Sheet Plus JSON
- filter `periodTasks`
- build only the data needed for that section

- [ ] **Step 2: Define the section data sets using only Task and Subtask rows**

Use:

```javascript
const tasks = periodTasks.filter(task => task.task_type === "Task");
const subtasks = periodTasks.filter(task => task.task_type === "Subtask");
```

Do not build or reference:

```javascript
const epics = ...
const tasksByEpic = ...
```

---

### Task 3: Keep the Dashboard section aligned with the new execution model

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: summary metrics use Subtasks as execution units

- [ ] **Step 1: Compute execution metrics from Subtasks**

Ensure summary metrics such as:

- completed count
- in-progress count
- on-hold count
- total actual hours
- total estimated hours

use Subtasks as the execution layer.

- [ ] **Step 2: Avoid double counting**

When showing totals, use Subtasks as the source of execution hours. Task rows may still display planning totals, but page-level execution summaries should not double count Task and Subtask effort together.

---

### Task 4: Render the Progress section as Task cards with nested Subtasks

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: Progress visually shows Task -> Subtask only

- [ ] **Step 1: Render one card per Task**

Each Task card should show:

- title
- effective status
- effective actual / estimated hours
- effective progress percent
- effective last update
- effective next action

- [ ] **Step 2: Nest Subtask entries under each Task**

Each Subtask entry should show:

- title
- status
- actual / estimated hours
- progress percent
- last update
- next action
- recent worklog snippet
- detail note

- [ ] **Step 3: Do not render Epic containers or intermediate groupings**

There should be no:

- Epic headers
- Epic cards
- Epic roll-up percentages
- Task lists grouped under Epic IDs

---

### Task 5: Keep Standalone Tasks and Analytics aligned to the two-level model

**Files:**
- Modify: `HYA/Workload/2026/June 2026 Workload.md`
- Test: views use Task/Subtask semantics consistently

- [ ] **Step 1: Define Standalone Tasks in the new model**

A standalone Task is a Task with no parent Task because Tasks are top-level by definition. The section should list Tasks that are not filtered out by other workload criteria, and any operational detail beneath them should come from their Subtasks rather than from Task worklog fields.

- [ ] **Step 2: Make Analytics Subtask-centered**

Analytics views such as:

- Recently updated
- Needs attention
- Overrun
- Stale items
- This week focus

should read primarily from Subtasks or effective Task roll-up values, not from old Epic-era structures.

---

### Task 6: Verify in Obsidian

**Files:**
- Verify: `HYA/Workload/2026/June 2026 Workload.md`

- [ ] **Step 1: Open and reload the workload note**

Run:

- `obsidian open path="HYA/Workload/2026/June 2026 Workload.md"`
- `obsidian reload`

Expected:
- the note opens
- the note reloads successfully

- [ ] **Step 2: Check for runtime errors**

Run:

- `obsidian dev:errors`

Expected:
- no new DataviewJS runtime errors are reported

- [ ] **Step 3: Capture a screenshot**

Run:

- `obsidian dev:screenshot path=".superpowers/brainstorm/june-workload-task-subtask-refactor.png"`

Expected:
- screenshot shows four clearly separated vertical sections
- Progress shows Task cards with nested Subtasks
- no Epic-based hierarchy remains

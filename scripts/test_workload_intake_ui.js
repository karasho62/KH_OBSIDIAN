const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const workloadIntake = require("../HYA/Workload/templater/scripts/workload_intake.js");

test("templater user script exports only functions", () => {
  for (const [name, value] of Object.entries(workloadIntake)) {
    assert.equal(typeof value, "function", `expected export ${name} to be a function`);
  }
});

test("modal close handler does not reference onOpen scoped contentEl", () => {
  const source = fs.readFileSync(
    path.join(__dirname, "../HYA/Workload/templater/scripts/workload_intake.js"),
    "utf8"
  );
  const onCloseBody = source.match(/modal\.onClose = \(\) => \{([\s\S]*?)\n    \};/);

  assert.ok(onCloseBody, "expected modal.onClose handler in workload intake script");
  assert.equal(/(?<!\.)\bcontentEl\.empty\(\)/.test(onCloseBody[1]), false);
});

test("create subtask config uses a task selector for parent task", () => {
  const config = workloadIntake.create_subtask.__test__.buildRuntimeFormConfig("subtask", "create", {
    years: ["2025", "2026"],
    defaultYear: "2026",
    tasksByYear: {
      "2025": [{ id: "2025-09-001", title: "Security", project: "Security" }],
      "2026": [{ id: "2026-06-001", title: "Ship intake modal", project: "Workload" }],
    },
  });

  const yearField = config.fields.find((field) => field.key === "year");
  const parentField = config.fields.find((field) => field.key === "parent");

  assert.ok(yearField, "expected year field in create subtask form");
  assert.equal(yearField.default, "2026");
  assert.ok(parentField, "expected parent field in create subtask form");
  assert.equal(parentField.type, "select");
  assert.equal(parentField.dependsOn, "year");
  assert.deepEqual(parentField.options, ["2026-06-001"]);
  assert.deepEqual(parentField.optionGroups["2025"], ["2025-09-001"]);
  assert.deepEqual(parentField.optionGroups["2026"], ["2026-06-001"]);
  assert.deepEqual(parentField.optionLabels, {
    "2025-09-001": "2025-09-001  Security  [Security]",
    "2026-06-001": "2026-06-001  Ship intake modal  [Workload]",
  });
});

test("create forms do not ask users to type generated ids", () => {
  const helpers = workloadIntake.create_subtask.__test__;
  const context = {
    years: ["2026"],
    defaultYear: "2026",
    tasksByYear: {
      "2026": [{ id: "2026-06-001", title: "Parent task", project: "Ops" }],
    },
    subtasksByYear: {
      "2026": [{ id: "2026-06-001-A", task_id: "2026-06-001", title: "Parent subtask", category: "Ops" }],
    },
  };
  const taskConfig = helpers.buildRuntimeFormConfig("task", "create", context);
  const subtaskConfig = helpers.buildRuntimeFormConfig("subtask", "create", {
    ...context,
  });
  const logConfig = helpers.buildRuntimeFormConfig("log", "create", context);

  assert.equal(taskConfig.fields.some((field) => field.key === "id"), false);
  assert.equal(subtaskConfig.fields.some((field) => field.key === "id"), false);
  assert.equal(logConfig.fields.some((field) => field.key === "id"), false);
  assert.equal(logConfig.fields.some((field) => field.key === "year"), true);
  assert.equal(logConfig.fields.some((field) => field.key === "task"), true);
  assert.equal(logConfig.fields.some((field) => field.key === "parent"), true);
});

test("create log config cascades year to task to subtask", () => {
  const config = workloadIntake.create_subtask.__test__.buildRuntimeFormConfig("log", "create", {
    years: ["2025", "2026"],
    defaultYear: "2026",
    tasksByYear: {
      "2025": [{ id: "2025-09-001", title: "Security", project: "Security" }],
      "2026": [{ id: "2026-06-001", title: "Daily Support", project: "Ops" }],
    },
    subtasksByYear: {
      "2025": [{ id: "2025-09-001-A", task_id: "2025-09-001", title: "Hardening", category: "Security" }],
      "2026": [{ id: "2026-06-001-A", task_id: "2026-06-001", title: "Support log", category: "Ops" }],
    },
  });

  const taskField = config.fields.find((field) => field.key === "task");
  const parentField = config.fields.find((field) => field.key === "parent");

  assert.equal(taskField.dependsOn, "year");
  assert.deepEqual(taskField.options, ["2026-06-001"]);
  assert.deepEqual(taskField.optionGroups["2025"], ["2025-09-001"]);
  assert.deepEqual(taskField.optionGroups["2026"], ["2026-06-001"]);
  assert.equal(parentField.dependsOn, "task");
  assert.deepEqual(parentField.options, ["2026-06-001-A"]);
  assert.deepEqual(parentField.optionGroups["2025-09-001"], ["2025-09-001-A"]);
  assert.deepEqual(parentField.optionGroups["2026-06-001"], ["2026-06-001-A"]);
});

test("generated ids follow hierarchical workload ids", () => {
  const helpers = workloadIntake.create_subtask.__test__;

  assert.equal(
    helpers.nextTaskId("2026", "2026-06-23", [
      { id: "2026-06-001" },
      { id: "2026-06-003" },
      { id: "20260601_001" },
    ]),
    "2026-06-004"
  );
  assert.equal(
    helpers.nextSubtaskId("2026-06-004", [
      { id: "2026-06-004-A" },
      { id: "2026-06-004-C" },
    ]),
    "2026-06-004-D"
  );
  assert.equal(
    helpers.nextLogId("2026-06-004-D", [
      { id: "2026-06-004-D-001" },
      { id: "2026-06-004-D-002" },
    ]),
    "2026-06-004-D-003"
  );
});

test("create context includes years inferred from existing task ids", () => {
  const helpers = workloadIntake.create_subtask.__test__;
  const context = helpers.buildCreateContextFromRows({
    folderYears: ["2026"],
    defaultYear: "2026",
    rowsByFolderYear: {
      "2026": {
        tasks: [
          { id: "2025-09-001", title: "Security", project: "Security" },
          { id: "2026-06-001", title: "Daily Support", project: "Ops" },
        ],
        subtasks: [
          { id: "2025-09-001-A", task_id: "2025-09-001", title: "Hardening", category: "Security" },
          { id: "2026-06-001-A", task_id: "2026-06-001", title: "Support", category: "Ops" },
        ],
      },
    },
  });

  assert.deepEqual(context.years, ["2025", "2026"]);
  assert.deepEqual(context.tasksByYear["2025"].map((task) => task.id), ["2025-09-001"]);
  assert.deepEqual(context.tasksByYear["2026"].map((task) => task.id), ["2026-06-001"]);
  assert.deepEqual(context.subtasksByYear["2025"].map((subtask) => subtask.id), ["2025-09-001-A"]);
  assert.deepEqual(context.subtasksByYear["2026"].map((subtask) => subtask.id), ["2026-06-001-A"]);
});

test("create context tolerates empty year folders without sheet rows", () => {
  const helpers = workloadIntake.create_subtask.__test__;
  const context = helpers.buildCreateContextFromRows({
    folderYears: ["2026", "2027"],
    defaultYear: "2027",
    rowsByFolderYear: {
      "2026": {
        tasks: [{ id: "2026-06-001", title: "Daily Support", project: "Ops" }],
        subtasks: [{ id: "2026-06-001-A", task_id: "2026-06-001", title: "Support", category: "Ops" }],
      },
      "2027": {},
    },
  });

  assert.deepEqual(context.years, ["2026", "2027"]);
  assert.equal(context.defaultYear, "2027");
  assert.deepEqual(context.tasksByYear["2027"], []);
  assert.deepEqual(context.subtasksByYear["2027"], []);
});

test("cancelled modal does not trigger legacy fallback prompts", () => {
  const helpers = workloadIntake.create_subtask.__test__;

  assert.equal(helpers.wasFormCancelled(null), true);
  assert.equal(helpers.shouldUseLegacyFallback(null), false);
  assert.equal(helpers.shouldUseLegacyFallback(helpers.FORM_UNAVAILABLE), true);
});

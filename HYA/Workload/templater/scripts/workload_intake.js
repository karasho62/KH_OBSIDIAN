const fs = require("fs");
const path = require("path");
const { spawnSync } = require("child_process");

// ===== Templater-safe deferred obsidian imports =====

let _Notice = null;
let _Setting = null;
let _Modal = null;

function getNotice() {
  if (_Notice) return _Notice;
  try { _Notice = (require("obsidian") || {}).Notice || null; } catch { _Notice = null; }
  return _Notice;
}

function notify(message, duration = 8000) {
  const Notice = getNotice();
  if (Notice) { new Notice(message, duration); } else { console.log(`[workload_intake] ${message}`); }
}

// Grab obsidian APIs from tp.obsidian (most reliable in Templater eval context) or fallback to require.
function getObsidianApi(tp) {
  if (_Modal && _Setting) return { Modal: _Modal, Setting: _Setting };
  if (tp?.obsidian?.Modal && tp?.obsidian?.Setting) {
    _Modal = tp.obsidian.Modal;
    _Setting = tp.obsidian.Setting;
    return { Modal: _Modal, Setting: _Setting };
  }
  try {
    const obs = require("obsidian") || {};
    _Modal = obs.Modal;
    _Setting = obs.Setting;
    return { Modal: _Modal, Setting: _Setting };
  } catch {
    return null;
  }
}

const ROOT_RELATIVE = path.join("HYA", "Workload");
const FORM_UNAVAILABLE = Symbol("FORM_UNAVAILABLE");

// ===== Helpers =====

function basePaths() {
  const vaultBase =
    app?.vault?.adapter?.getBasePath?.() ??
    app?.vault?.adapter?.basePath;
  if (!vaultBase) {
    throw new Error("Cannot resolve vault base path.");
  }
  return {
    vaultBase,
    workloadRoot: path.join(vaultBase, ROOT_RELATIVE),
    scriptsRoot: path.join(vaultBase, "scripts"),
  };
}

function excelSerialToIso(value) {
  const serial = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(serial)) return String(value ?? "");
  const epoch = new Date(Date.UTC(1899, 11, 30));
  epoch.setUTCDate(epoch.getUTCDate() + serial);
  return epoch.toISOString().slice(0, 10);
}

function displayValue(field, value) {
  if (value === undefined || value === null || value === "") return "";
  if ((field === "date" || field.endsWith("_date")) && typeof value === "number") {
    return excelSerialToIso(value);
  }
  return String(value);
}

function availableYears() {
  const { workloadRoot } = basePaths();
  return fs
    .readdirSync(workloadRoot, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && /^\d{4}$/.test(entry.name))
    .map((entry) => entry.name)
    .sort();
}

function inferDefaultYear(tp, years) {
  const relativePath = tp.file.path(true);
  const matched = String(relativePath).match(/HYA\/Workload\/(\d{4})\//);
  if (matched && years.includes(matched[1])) return matched[1];
  const currentYear = tp.date.now("YYYY");
  if (years.includes(currentYear)) return currentYear;
  return years[years.length - 1];
}

function runPython(scriptName, args) {
  const { vaultBase, scriptsRoot } = basePaths();
  const result = spawnSync(
    "python",
    [path.join(scriptsRoot, scriptName), ...args],
    {
      cwd: vaultBase,
      encoding: "utf8",
      windowsHide: true,
    }
  );
  if (result.error) throw result.error;
  if (result.status !== 0) {
    throw new Error((result.stderr || result.stdout || "").trim() || `${scriptName} failed`);
  }
  return (result.stdout || "").trim();
}

async function pickYear(tp) {
  const years = availableYears();
  if (!years.length) throw new Error("No workload year folders found under HYA/Workload.");
  const fallback = inferDefaultYear(tp, years);
  return await tp.system.suggester(
    (item) => (item === fallback ? `${item} (default)` : item),
    years,
    true,
    "Select workload year",
    undefined,
    fallback
  );
}

// ===== Cascade picker helpers (update only — pick by attributes, not ID) =====

function runListPython(type, year, parentId) {
  const args = ["--base-dir", ROOT_RELATIVE, "--year", year, "--type", type, "--json"];
  if (type === "subtasks" && parentId) args.push("--task-id", parentId);
  if (type === "logs" && parentId) args.push("--subtask-id", parentId);
  const stdout = runPython("workload_list.py", args);
  return JSON.parse(stdout);
}

function formatItem(item) {
  if (item.project) return `${item.id}  ${item.title}  [${item.project}]`;
  if (item.category) return `${item.id}  ${item.title}  (${item.category})`;
  if (item.summary) {
    const s = item.summary.length > 60 ? item.summary.slice(0, 57) + "..." : item.summary;
    return `${item.id}  ${item.date}  ${s}`;
  }
  return item.id + "  " + (item.title || "");
}

function cloneConfig(config) {
  return {
    ...config,
    fields: (config.fields || []).map((field) => ({ ...field })),
  };
}

function groupedIdsBy(items, groupKey) {
  return (items || []).reduce((groups, item) => {
    const groupValue = item[groupKey];
    if (!groupValue) return groups;
    return {
      ...groups,
      [groupValue]: [...(groups[groupValue] || []), item.id],
    };
  }, {});
}

function createYearField(context) {
  const years = Array.isArray(context.years) ? context.years : [];
  return {
    key: "year",
    label: "Year",
    type: "select",
    required: true,
    options: years,
    default: context.defaultYear || years[0] || "",
  };
}

function allItemsByYear(itemsByYear) {
  return Object.values(itemsByYear || {}).flat();
}

function labelsForItems(items) {
  return Object.fromEntries((items || []).map((item) => [item.id, formatItem(item)]));
}

function defaultOptions(optionGroups, defaultKey) {
  return optionGroups?.[defaultKey] || [];
}

function optionsForField(field, values = {}) {
  if (!field.dependsOn) return field.options || [];
  return field.optionGroups?.[values[field.dependsOn]] || [];
}

function selectedValues(inputs) {
  return Object.fromEntries(
    Object.entries(inputs).map(([key, input]) => [key, typeof input.getValue === "function" ? input.getValue() : ""])
  );
}

function fillDropdown(field, dropdown, values = {}, preferredValue = "") {
  const options = optionsForField(field, values);
  if (typeof dropdown.selectEl.replaceChildren === "function") {
    dropdown.selectEl.replaceChildren();
  } else {
    dropdown.selectEl.innerHTML = "";
  }
  for (const opt of options) {
    const value = typeof opt === "string" ? opt : String(opt?.value || "");
    const label = typeof opt === "string"
      ? (field.optionLabels?.[opt] || opt || "(empty)")
      : String(opt?.label || opt?.value || "(empty)");
    dropdown.addOption(value, label);
  }
  const nextValue = options.includes(preferredValue) ? preferredValue : (options[0] || "");
  dropdown.setValue(nextValue);
  return nextValue;
}

function refreshDependentSelects(fields, inputs, changedKey) {
  const values = selectedValues(inputs);
  for (const field of fields) {
    if (field.type !== "select" || field.dependsOn !== changedKey) continue;
    const input = inputs[field.key];
    if (!input) continue;
    values[field.key] = fillDropdown(field, input, values, input.getValue());
    refreshDependentSelects(fields, inputs, field.key);
  }
}

function yearFromId(id, fallbackYear) {
  const matched = String(id || "").match(/^(\d{4})/);
  return matched ? matched[1] : fallbackYear;
}

function buildCreateContextFromRows({ folderYears, defaultYear, rowsByFolderYear }) {
  const tasksByYear = {};
  const subtasksByYear = {};

  for (const folderYear of folderYears || []) {
    tasksByYear[folderYear] = tasksByYear[folderYear] || [];
    subtasksByYear[folderYear] = subtasksByYear[folderYear] || [];
    const rows = rowsByFolderYear?.[folderYear] || {};
    for (const task of rows.tasks || []) {
      const year = yearFromId(task.id, folderYear);
      tasksByYear[year] = [...(tasksByYear[year] || []), task];
    }
    for (const subtask of rows.subtasks || []) {
      const year = yearFromId(subtask.task_id || subtask.id, folderYear);
      subtasksByYear[year] = [...(subtasksByYear[year] || []), subtask];
    }
  }

  const years = [...new Set([...(folderYears || []), ...Object.keys(tasksByYear), ...Object.keys(subtasksByYear)])]
    .filter(Boolean)
    .sort();

  return {
    years,
    defaultYear: years.includes(defaultYear) ? defaultYear : years[years.length - 1],
    tasksByYear,
    subtasksByYear,
  };
}

function buildCreateContext(tp) {
  const folderYears = availableYears();
  const defaultYear = inferDefaultYear(tp, folderYears);
  const rowsByFolderYear = Object.fromEntries(folderYears.map((year) => [
    year,
    {
      tasks: runListPython("tasks", year),
      subtasks: runListPython("subtasks", year),
    },
  ]));
  return buildCreateContextFromRows({ folderYears, defaultYear, rowsByFolderYear });
}

function createTaskField(context, key = "task", label = "Task") {
  const tasksByYear = context.tasksByYear || {};
  const optionGroups = Object.fromEntries(
    Object.entries(tasksByYear).map(([year, tasks]) => [year, (tasks || []).map((task) => task.id)])
  );
  return {
    key,
    label,
    type: "select",
    required: true,
    dependsOn: "year",
    options: defaultOptions(optionGroups, context.defaultYear),
    optionGroups,
    optionLabels: labelsForItems(allItemsByYear(tasksByYear)),
  };
}

function createSubtaskField(context, key = "parent", label = "Subtask") {
  const subtasksByYear = context.subtasksByYear || {};
  const subtasks = allItemsByYear(subtasksByYear);
  const subtasksByTask = groupedIdsBy(subtasks, "task_id");
  const defaultTaskId = defaultOptions(createTaskField(context).optionGroups, context.defaultYear)[0] || "";
  return {
    key,
    label,
    type: "select",
    required: true,
    dependsOn: "task",
    options: defaultOptions(subtasksByTask, defaultTaskId),
    optionGroups: subtasksByTask,
    optionLabels: labelsForItems(subtasks),
  };
}

function buildRuntimeFormConfig(entityName, mode, context = {}) {
  const baseConfig = FORM_CONFIGS[entityName]?.[mode];
  if (!baseConfig) throw new Error(`No form config for ${mode}_${entityName}`);

  const config = cloneConfig(baseConfig);

  if (mode !== "create") return config;

  config.fields = [createYearField(context), ...config.fields];

  if (entityName === "subtask") {
    const tasksByYear = context.tasksByYear || {};
    if (!allItemsByYear(tasksByYear).length) {
      throw new Error("No tasks found for workload years.");
    }

    const taskField = createTaskField(context, "parent", "Parent task");
    config.fields = config.fields.map((field) => {
      if (field.key !== "parent") return field;
      return { ...field, ...taskField };
    });
  } else if (entityName === "log") {
    const tasksByYear = context.tasksByYear || {};
    const subtasksByYear = context.subtasksByYear || {};
    if (!allItemsByYear(tasksByYear).length) {
      throw new Error("No tasks found for workload years.");
    }
    if (!allItemsByYear(subtasksByYear).length) {
      throw new Error("No subtasks found for workload years.");
    }

    config.fields = [
      config.fields[0],
      createTaskField(context, "task", "Task"),
      createSubtaskField(context, "parent", "Subtask"),
      ...config.fields.slice(1),
    ];
  }

  return config;
}

function escapeRegex(value) {
  return String(value).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function yearMonthFromDate(year, value) {
  const matched = String(value || "").match(/^(\d{4})-(\d{1,2})/);
  if (!matched) return `${year}-01`;
  return `${matched[1]}-${matched[2].padStart(2, "0")}`;
}

function nextTaskId(year, estimatedStartDate, tasks = []) {
  const prefix = yearMonthFromDate(year, estimatedStartDate);
  const re = new RegExp(`^${escapeRegex(prefix)}-(\\d{3})$`);
  const max = tasks.reduce((highest, task) => {
    const matched = String(task.id || "").match(re);
    return matched ? Math.max(highest, Number(matched[1])) : highest;
  }, 0);
  return `${prefix}-${String(max + 1).padStart(3, "0")}`;
}

function lettersToNumber(value) {
  return String(value || "").split("").reduce((total, char) => {
    const code = char.charCodeAt(0);
    if (code < 65 || code > 90) return total;
    return total * 26 + (code - 64);
  }, 0);
}

function numberToLetters(value) {
  let n = Number(value);
  let result = "";
  while (n > 0) {
    n -= 1;
    result = String.fromCharCode(65 + (n % 26)) + result;
    n = Math.floor(n / 26);
  }
  return result || "A";
}

function nextSubtaskId(taskId, subtasks = []) {
  const re = new RegExp(`^${escapeRegex(taskId)}-([A-Z]+)$`);
  const max = subtasks.reduce((highest, subtask) => {
    const matched = String(subtask.id || "").match(re);
    return matched ? Math.max(highest, lettersToNumber(matched[1])) : highest;
  }, 0);
  return `${taskId}-${numberToLetters(max + 1)}`;
}

function nextLogId(subtaskId, logs = []) {
  const re = new RegExp(`^${escapeRegex(subtaskId)}-(\\d{3})$`);
  const max = logs.reduce((highest, log) => {
    const matched = String(log.id || "").match(re);
    return matched ? Math.max(highest, Number(matched[1])) : highest;
  }, 0);
  return `${subtaskId}-${String(max + 1).padStart(3, "0")}`;
}

function withGeneratedCreateId(entityName, record, year, context = {}) {
  if (entityName === "task") {
    const tasks = context.tasksByYear?.[year] || context.tasks || runListPython("tasks", year);
    return {
      ...record,
      task_id: nextTaskId(year, record.estimated_start_date, tasks),
    };
  }

  if (entityName === "subtask") {
    const subtasks = runListPython("subtasks", year, record.task_id);
    return {
      ...record,
      subtask_id: nextSubtaskId(record.task_id, subtasks),
    };
  }

  if (entityName === "log") {
    const subtaskId = context.subtask?.id || record.subtask_id;
    const logs = runListPython("logs", year, subtaskId);
    return {
      ...record,
      subtask_id: subtaskId,
      log_id: nextLogId(subtaskId, logs),
    };
  }

  return record;
}

function shouldUseLegacyFallback(values) {
  return values === FORM_UNAVAILABLE;
}

function wasFormCancelled(values) {
  return values === null;
}

async function pickTask(tp, year) {
  const tasks = runListPython("tasks", year);
  if (!tasks.length) throw new Error("No tasks found for " + year);
  const picked = await tp.system.suggester(
    (item) => formatItem(item),
    tasks,
    true,
    "Select task to update",
    undefined,
    tasks[0]
  );
  if (!picked) throw new Error("Task selection cancelled.");
  return picked;
}

async function pickSubtask(tp, year, taskId) {
  const subtasks = runListPython("subtasks", year, taskId);
  if (!subtasks.length) throw new Error("No subtasks found for task " + taskId);
  const picked = await tp.system.suggester(
    (item) => formatItem(item),
    subtasks,
    true,
    "Select subtask to update",
    undefined,
    subtasks[0]
  );
  if (!picked) throw new Error("Subtask selection cancelled.");
  return picked;
}

async function pickLog(tp, year, subtaskId) {
  const logs = runListPython("logs", year, subtaskId);
  if (!logs.length) throw new Error("No logs found for subtask " + subtaskId);
  const picked = await tp.system.suggester(
    (item) => formatItem(item),
    logs,
    true,
    "Select log to update",
    undefined,
    logs[0]
  );
  if (!picked) throw new Error("Log selection cancelled.");
  return picked;
}

// --- Legacy individual prompts (fallback) ---

async function promptRequired(tp, label, defaultValue = "") {
  while (true) {
    const value = await tp.system.prompt(label, defaultValue || "", true);
    const trimmed = String(value ?? "").trim();
    if (trimmed) return trimmed;
    notify(`${label} is required.`, 4000);
  }
}
async function promptOptional(tp, label, currentValue = "") {
  const suffix = currentValue ? `\nCurrent: ${currentValue}\nLeave blank to keep current.` : "\nLeave blank to skip.";
  const value = await tp.system.prompt(label + suffix, "", true);
  return String(value ?? "").trim();
}
async function promptChoice(tp, label, options, defaultValue, allowKeep = false) {
  const items = allowKeep ? ["Keep current", ...options] : options;
  const defaultItem = allowKeep ? "Keep current" : (defaultValue && options.includes(defaultValue) ? defaultValue : options[0]);
  const picked = await tp.system.suggester((item) => item, items, true, label, undefined, defaultItem);
  if (allowKeep && picked === "Keep current") return "";
  return picked;
}

function lookupById(year, key, identifier) {
  if (!identifier) return null;
  const stdout = runPython("workload_lookup.py", ["--base-dir", ROOT_RELATIVE, "--year", year, `--${key}`, identifier, "--json"]);
  const payload = JSON.parse(stdout);
  return payload.task || payload.subtask || payload.log || null;
}

function compactPatch(values) {
  return Object.fromEntries(Object.entries(values).filter(([, value]) => value !== undefined && value !== null && value !== ""));
}

function showResult(message) {
  notify(message, 8000);
}

// ===== HTML Form Modal — native Obsidian form =====

/**
 * Field definition: { key, label, type, options?, required?, placeholder?, current? }
 *   type: "text" | "select" | "date" | "number"
 */
const FORM_CONFIGS = {
  task: {
    create: {
      title: "Create Task",
      script: "workload_upsert_task.py",
      fields: [
        { key: "title", label: "Title", type: "text", required: true, placeholder: "e.g. Build login page" },
        { key: "priority", label: "Priority", type: "select", required: true, options: ["High", "Medium", "Low"] },
        { key: "status", label: "Status", type: "select", required: true, options: ["Planning", "In Progress", "Completed"] },
        { key: "start", label: "Est. start date", type: "date", required: true },
        { key: "end", label: "Est. end date", type: "date", required: true },
        { key: "actual_start", label: "Actual start date", type: "date" },
        { key: "actual_end", label: "Actual end date", type: "date" },
        { key: "project", label: "Project", type: "text", required: true, placeholder: "e.g. KH App" },
      ],
      required: ["title", "priority", "status", "start", "end", "project"],
      map(kv) {
        return {
          title: kv.title, priority: kv.priority, status: kv.status,
          estimated_start_date: kv.start, estimated_end_date: kv.end,
          actual_start_date: kv.actual_start || "", actual_end_date: kv.actual_end || "",
          project: kv.project,
        };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create",
          "--id", record.task_id, "--title", record.title,
          "--priority", record.priority, "--status", record.status,
          "--estimated-start-date", record.estimated_start_date,
          "--estimated-end-date", record.estimated_end_date,
          "--project", record.project,
          ...(record.actual_start_date ? ["--actual-start-date", record.actual_start_date] : []),
          ...(record.actual_end_date ? ["--actual-end-date", record.actual_end_date] : []),
          "--json",
        ];
      },
    },
    update: {
      title: "Update Task",
      script: "workload_upsert_task.py",
      fields: [
        { key: "title", label: "Title", type: "text", placeholder: "Leave blank to keep current" },
        { key: "priority", label: "Priority", type: "select", options: ["", "High", "Medium", "Low"] },
        { key: "status", label: "Status", type: "select", options: ["", "Planning", "In Progress", "Completed"] },
        { key: "start", label: "Est. start date", type: "date", placeholder: "Leave blank to keep current" },
        { key: "end", label: "Est. end date", type: "date", placeholder: "Leave blank to keep current" },
        { key: "actual_start", label: "Actual start date", type: "date" },
        { key: "actual_end", label: "Actual end date", type: "date" },
        { key: "project", label: "Project", type: "text", placeholder: "Leave blank to keep current" },
      ],
      required: [],
      map(kv) {
        const r = {};
        if (kv.title) r.title = kv.title;
        if (kv.priority) r.priority = kv.priority;
        if (kv.status) r.status = kv.status;
        if (kv.start) r.estimated_start_date = kv.start;
        if (kv.end) r.estimated_end_date = kv.end;
        if (kv.actual_start) r.actual_start_date = kv.actual_start;
        if (kv.actual_end) r.actual_end_date = kv.actual_end;
        if (kv.project) r.project = kv.project;
        return r;
      },
      buildArgs(record, year) {
        const a = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update"];
        if (record.title) a.push("--title", record.title);
        if (record.priority) a.push("--priority", record.priority);
        if (record.status) a.push("--status", record.status);
        if (record.estimated_start_date) a.push("--estimated-start-date", record.estimated_start_date);
        if (record.estimated_end_date) a.push("--estimated-end-date", record.estimated_end_date);
        if (record.actual_start_date) a.push("--actual-start-date", record.actual_start_date);
        if (record.actual_end_date) a.push("--actual-end-date", record.actual_end_date);
        if (record.project) a.push("--project", record.project);
        a.push("--json");
        return a;
      },
    },
  },
  subtask: {
    create: {
      title: "Create Subtask",
      script: "workload_upsert_subtask.py",
      fields: [
        { key: "parent", label: "Parent task ID", type: "text", required: true, placeholder: "e.g. TASK-123" },
        { key: "title", label: "Title", type: "text", required: true, placeholder: "e.g. Design login page UI" },
        { key: "category", label: "Category", type: "text", required: true, placeholder: "e.g. Design" },
        { key: "priority", label: "Priority", type: "select", required: true, options: ["High", "Medium", "Low"] },
        { key: "status", label: "Status", type: "select", required: true, options: ["Planning", "In Progress", "Completed"] },
        { key: "start", label: "Est. start date", type: "date", required: true },
        { key: "end", label: "Est. end date", type: "date", required: true },
        { key: "actual_start", label: "Actual start date", type: "date" },
        { key: "actual_end", label: "Actual end date", type: "date" },
        { key: "hours", label: "Est. hours", type: "number", required: true, placeholder: "e.g. 16" },
        { key: "actual_hours", label: "Actual hours", type: "number", placeholder: "e.g. 14.5" },
        { key: "related", label: "Related party", type: "text", required: true, placeholder: "e.g. [Ops,QA]" },
        { key: "progress", label: "Progress %", type: "number", required: true, placeholder: "0" },
      ],
      required: ["parent", "title", "category", "priority", "status", "start", "end", "hours", "related", "progress"],
      map(kv) {
        return {
          task_id: kv.parent, title: kv.title, category: kv.category,
          priority: kv.priority, status: kv.status,
          estimated_start_date: kv.start, estimated_end_date: kv.end,
          actual_start_date: kv.actual_start || "", actual_end_date: kv.actual_end || "",
          estimated_hours: kv.hours, actual_hours: kv.actual_hours || "",
          related_party: kv.related, progress_percent: kv.progress,
        };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create",
          "--id", record.subtask_id, "--task-id", record.task_id,
          "--title", record.title, "--category", record.category,
          "--priority", record.priority, "--status", record.status,
          "--estimated-start-date", record.estimated_start_date,
          "--estimated-end-date", record.estimated_end_date,
          "--estimated-hours", record.estimated_hours,
          "--related-party", record.related_party,
          "--progress-percent", record.progress_percent,
          ...(record.actual_start_date ? ["--actual-start-date", record.actual_start_date] : []),
          ...(record.actual_end_date ? ["--actual-end-date", record.actual_end_date] : []),
          ...(record.actual_hours ? ["--actual-hours", record.actual_hours] : []),
          "--json",
        ];
      },
    },
    update: {
      title: "Update Subtask",
      script: "workload_upsert_subtask.py",
      fields: [
        { key: "parent", label: "Parent task ID", type: "text", placeholder: "Leave blank to keep current" },
        { key: "title", label: "Title", type: "text", placeholder: "Leave blank to keep current" },
        { key: "category", label: "Category", type: "text", placeholder: "Leave blank to keep current" },
        { key: "priority", label: "Priority", type: "select", options: ["", "High", "Medium", "Low"] },
        { key: "status", label: "Status", type: "select", options: ["", "Planning", "In Progress", "Completed"] },
        { key: "start", label: "Est. start date", type: "date" },
        { key: "end", label: "Est. end date", type: "date" },
        { key: "actual_start", label: "Actual start date", type: "date" },
        { key: "actual_end", label: "Actual end date", type: "date" },
        { key: "hours", label: "Est. hours", type: "number", placeholder: "Leave blank to keep current" },
        { key: "actual_hours", label: "Actual hours", type: "number", placeholder: "Leave blank to keep current" },
        { key: "related", label: "Related party", type: "text", placeholder: "e.g. [Ops,QA]" },
        { key: "progress", label: "Progress %", type: "number", placeholder: "Leave blank to keep current" },
      ],
      required: [],
      map(kv) {
        const r = {};
        if (kv.parent) r.task_id = kv.parent;
        if (kv.title) r.title = kv.title;
        if (kv.category) r.category = kv.category;
        if (kv.priority) r.priority = kv.priority;
        if (kv.status) r.status = kv.status;
        if (kv.start) r.estimated_start_date = kv.start;
        if (kv.end) r.estimated_end_date = kv.end;
        if (kv.actual_start) r.actual_start_date = kv.actual_start;
        if (kv.actual_end) r.actual_end_date = kv.actual_end;
        if (kv.hours) r.estimated_hours = kv.hours;
        if (kv.actual_hours) r.actual_hours = kv.actual_hours;
        if (kv.related) r.related_party = kv.related;
        if (kv.progress) r.progress_percent = kv.progress;
        return r;
      },
      buildArgs(record, year) {
        const a = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update"];
        if (record.task_id) a.push("--task-id", record.task_id);
        if (record.title) a.push("--title", record.title);
        if (record.category) a.push("--category", record.category);
        if (record.priority) a.push("--priority", record.priority);
        if (record.status) a.push("--status", record.status);
        if (record.estimated_start_date) a.push("--estimated-start-date", record.estimated_start_date);
        if (record.estimated_end_date) a.push("--estimated-end-date", record.estimated_end_date);
        if (record.actual_start_date) a.push("--actual-start-date", record.actual_start_date);
        if (record.actual_end_date) a.push("--actual-end-date", record.actual_end_date);
        if (record.estimated_hours) a.push("--estimated-hours", record.estimated_hours);
        if (record.actual_hours) a.push("--actual-hours", record.actual_hours);
        if (record.related_party) a.push("--related-party", record.related_party);
        if (record.progress_percent) a.push("--progress-percent", record.progress_percent);
        a.push("--json");
        return a;
      },
    },
  },
  log: {
    create: {
      title: "Create Log",
      script: "workload_upsert_log.py",
      fields: [
        { key: "date", label: "Date", type: "date", required: true },
        { key: "hours", label: "Worktime (hours)", type: "number", required: true, placeholder: "e.g. 4" },
        { key: "summary", label: "Summary", type: "text", required: true, placeholder: "e.g. Designed mockups in Figma" },
      ],
      required: ["date", "hours", "summary"],
      map(kv) {
        return { date: kv.date, worktime: kv.hours, summary: kv.summary };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create",
          "--id", record.log_id, "--subtask-id", record.subtask_id,
          "--date", record.date, "--worktime", record.worktime,
          "--summary", record.summary, "--json",
        ];
      },
    },
    update: {
      title: "Update Log",
      script: "workload_upsert_log.py",
      fields: [
        { key: "date", label: "Date", type: "date" },
        { key: "hours", label: "Worktime (hours)", type: "number", placeholder: "Leave blank to keep current" },
        { key: "summary", label: "Summary", type: "text", placeholder: "Leave blank to keep current" },
      ],
      required: [],
      map(kv) {
        const r = {};
        if (kv.date) r.date = kv.date;
        if (kv.hours) r.worktime = kv.hours;
        if (kv.summary) r.summary = kv.summary;
        return r;
      },
      buildArgs(record, year) {
        const a = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update"];
        if (record.date) a.push("--date", record.date);
        if (record.worktime) a.push("--worktime", record.worktime);
        if (record.summary) a.push("--summary", record.summary);
        a.push("--json");
        return a;
      },
    },
  },
};

/**
 * Show an Obsidian modal with HTML form controls (text, select, date, number).
 * Returns { key: value } object, or null if cancelled.
 * Falls back to legacy individual prompts if obsidian APIs are unavailable.
 */
async function showFormModal(tp, config, current) {
  const api = getObsidianApi(tp);
  if (!api || !api.Setting) return FORM_UNAVAILABLE;

  const isUpdate = !!current;
  const title = config.title;

  return new Promise((resolve) => {
    const modal = new _Modal(app);
    const inputs = {};   // { key: TextComponent | DropdownComponent }
    let errorEl = null;

    modal.onOpen = () => {
      const { contentEl } = modal;
      contentEl.empty();

      // Title
      contentEl.createEl("h3", { text: title, attr: { style: "margin:0 0 16px 0" } });

      // Error area (hidden initially)
      errorEl = contentEl.createEl("div", { attr: { style: "color:var(--text-error);font-size:13px;margin-bottom:8px;display:none" } });

      // Form fields
      for (const field of config.fields) {
        const defaultValue = isUpdate && current ? displayValue(field.key, current[field.key]) : "";

        const setting = new _Setting(contentEl)
          .setName(field.label);

        if (field.required) {
          setting.setDesc("*");
        }

        if (field.type === "select") {
          setting.addDropdown((cb) => {
            fillDropdown(field, cb, selectedValues(inputs), defaultValue || field.default || "");
            inputs[field.key] = cb;
            cb.onChange(() => refreshDependentSelects(config.fields, inputs, field.key));
          });
        } else if (field.type === "date") {
          setting.addText((cb) => {
            cb.setPlaceholder("YYYY-MM-DD");
            if (defaultValue) cb.setValue(defaultValue);
            inputs[field.key] = cb;
          });
        } else if (field.type === "number") {
          setting.addText((cb) => {
            cb.setPlaceholder(field.placeholder || "0");
            if (defaultValue) cb.setValue(defaultValue);
            cb.inputEl.type = "number";
            inputs[field.key] = cb;
          });
        } else {
          // text
          setting.addText((cb) => {
            cb.setPlaceholder(field.placeholder || "");
            if (defaultValue) cb.setValue(defaultValue);
            inputs[field.key] = cb;
          });
        }
      }

      // Button row
      const btnRow = contentEl.createDiv({ attr: { style: "display:flex;justify-content:flex-end;gap:8px;margin-top:16px" } });

      const cancelBtn = btnRow.createEl("button", { text: "Cancel", attr: { style: "" } });
      cancelBtn.addEventListener("click", () => {
        modal.result = null;
        modal.close();
      });

      const submitBtn = btnRow.createEl("button", {
        text: "Submit",
        cls: "mod-cta",
      });
      submitBtn.addEventListener("click", () => {
        // Collect values
        const values = {};
        let hasError = false;
        const missingFields = [];

        for (const field of config.fields) {
          const input = inputs[field.key];
          let value = "";

          if (field.type === "select") {
            value = input.getValue();
          } else {
            value = String(input.getValue() || "").trim();
          }

          if (value === "" && field.required) {
            hasError = true;
            missingFields.push(field.label);
            continue;
          }

          if (value !== "") {
            values[field.key] = value;
          }
        }

        if (hasError) {
          errorEl.innerHTML = "⚠ Required fields: " + missingFields.join(", ");
          errorEl.style.display = "block";
          return;
        }

        // For create: ensure all required keys exist in the values object (even if empty)
        if (!isUpdate) {
          for (const field of config.fields) {
            if (!(field.key in values)) {
              values[field.key] = "";
            }
          }
        }

        errorEl.style.display = "none";
        modal.result = values;
        modal.close();
      });

      // Allow Enter to submit
      modal.scope.register([], "Enter", (evt) => {
        if (evt.target?.tagName === "TEXTAREA") return; // allow newline in textarea
        submitBtn.click();
      });
    };

    modal.onClose = () => {
      modal.contentEl.empty();
      resolve(modal.result);
    };

    modal.open();
  });
}

/**
 * Fill current values into a form config for update modals.
 */
function applyCurrentValues(config, current) {
  const fields = config.fields.map((f) => ({ ...f }));
  if (!current) return fields;
  for (const field of fields) {
    const cur = current[field.key];
    if (cur !== undefined && cur !== null && cur !== "") {
      field.current = displayValue(field.key, cur);
    }
  }
  return fields;
}

// ===== Batch form operations =====

async function batchCreate(tp, entityName) {
  const context = buildCreateContext(tp);
  const config = buildRuntimeFormConfig(entityName, "create", context);

  // Try the HTML form modal
  const values = await showFormModal(tp, config, null);
  const year = values?.year || context.defaultYear;

  // Fallback if modal unavailable
  if (shouldUseLegacyFallback(values)) {
    notify("Form modal unavailable — falling back to individual prompts.", 4000);
    return await legacyCreate(tp, entityName, year);
  }
  if (wasFormCancelled(values)) return;

  const record = withGeneratedCreateId(entityName, config.map(values), year, context);
  const args = config.buildArgs(record, year);
  const output = runPython(config.script, args);
  const payload = JSON.parse(output);
  showResult(payload.message);
}

async function batchUpdate(tp, entityName) {
  const year = await pickYear(tp);

  let identifier, current, config;

  if (entityName === "task") {
    const task = await pickTask(tp, year);
    identifier = task.id;
    current = lookupById(year, "task-id", identifier);
    config = FORM_CONFIGS.task.update;
  } else if (entityName === "subtask") {
    const task = await pickTask(tp, year);
    const subtask = await pickSubtask(tp, year, task.id);
    identifier = subtask.id;
    current = lookupById(year, "subtask-id", identifier);
    config = FORM_CONFIGS.subtask.update;
  } else if (entityName === "log") {
    const task = await pickTask(tp, year);
    const subtask = await pickSubtask(tp, year, task.id);
    const log = await pickLog(tp, year, subtask.id);
    identifier = log.id;
    current = lookupById(year, "log-id", identifier);
    config = FORM_CONFIGS.log.update;
  } else {
    throw new Error("Unknown entity: " + entityName);
  }

  if (!current) throw new Error(`${entityName} ${identifier} not found.`);
  if (!config) throw new Error(`No form config for update_${entityName}`);

  const values = await showFormModal(tp, config, current);

  if (shouldUseLegacyFallback(values)) {
    notify("Form modal unavailable — falling back to individual prompts.", 4000);
    return await legacyUpdate(tp, entityName, year, identifier, current);
  }
  if (wasFormCancelled(values)) return;

  if (Object.keys(values).length === 0) {
    showResult("No changes submitted.");
    return;
  }

  const record = config.map(values);
  const args = config.buildArgs(record, year);
  args.splice(2, 0, "--id", identifier);

  const output = runPython(config.script, args);
  const payload = JSON.parse(output);
  showResult(payload.message);
}

// ===== Legacy individual-prompt actions (fallback) =====

async function legacyCreate(tp, entityName, year) {
  if (entityName === "task") return await legacyCreateTask(tp, year);
  if (entityName === "subtask") return await legacyCreateSubtask(tp, year);
  if (entityName === "log") return await legacyCreateLog(tp, year);
}
async function legacyUpdate(tp, entityName, year, identifier, current) {
  if (entityName === "task") return await legacyUpdateTask(tp, year, identifier, current);
  if (entityName === "subtask") return await legacyUpdateSubtask(tp, year, identifier, current);
  if (entityName === "log") return await legacyUpdateLog(tp, year, identifier, current);
}

async function legacyCreateTask(tp, year) {
  const title = await promptRequired(tp, "Task title");
  const priority = await promptChoice(tp, "Priority", ["High", "Medium", "Low"], "Medium");
  const status = await promptChoice(tp, "Status", ["Planning", "In Progress", "Completed"], "Planning");
  const estimatedStart = await promptRequired(tp, "Estimated start date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const estimatedEnd = await promptRequired(tp, "Estimated end date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const actualStart = await tp.system.prompt("Actual start date (YYYY-MM-DD, optional)", "", true);
  const actualEnd = await tp.system.prompt("Actual end date (YYYY-MM-DD, optional)", "", true);
  const project = await promptRequired(tp, "Project");
  const identifier = nextTaskId(year, estimatedStart, runListPython("tasks", year));
  const payload = JSON.parse(runPython("workload_upsert_task.py", ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create", "--id", identifier, "--title", title, "--priority", priority, "--status", status, "--estimated-start-date", estimatedStart, "--estimated-end-date", estimatedEnd, "--project", project, ...(String(actualStart || "").trim() ? ["--actual-start-date", String(actualStart).trim()] : []), ...(String(actualEnd || "").trim() ? ["--actual-end-date", String(actualEnd).trim()] : []), "--json"]));
  showResult(payload.message);
}
async function legacyUpdateTask(tp, year, identifier, current) {
  const title = await promptOptional(tp, "Task title", displayValue("title", current.title));
  const priority = await promptChoice(tp, `Priority\nCurrent: ${displayValue("priority", current.priority)}`, ["High", "Medium", "Low"], current.priority, true);
  const status = await promptChoice(tp, `Status\nCurrent: ${displayValue("status", current.status)}`, ["Planning", "In Progress", "Completed"], current.status, true);
  const estimatedStart = await promptOptional(tp, "Est. start date (YYYY-MM-DD)", displayValue("estimated_start_date", current.estimated_start_date));
  const estimatedEnd = await promptOptional(tp, "Est. end date (YYYY-MM-DD)", displayValue("estimated_end_date", current.estimated_end_date));
  const actualStart = await promptOptional(tp, "Actual start date (YYYY-MM-DD)", displayValue("actual_start_date", current.actual_start_date));
  const actualEnd = await promptOptional(tp, "Actual end date (YYYY-MM-DD)", displayValue("actual_end_date", current.actual_end_date));
  const project = await promptOptional(tp, "Project", displayValue("project", current.project));
  const patch = compactPatch({ title, priority, status, estimatedStart, estimatedEnd, actualStart, actualEnd, project });
  const args = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update", "--id", identifier];
  if (patch.title) args.push("--title", patch.title);
  if (patch.priority) args.push("--priority", patch.priority);
  if (patch.status) args.push("--status", patch.status);
  if (patch.estimatedStart) args.push("--estimated-start-date", patch.estimatedStart);
  if (patch.estimatedEnd) args.push("--estimated-end-date", patch.estimatedEnd);
  if (patch.actualStart) args.push("--actual-start-date", patch.actualStart);
  if (patch.actualEnd) args.push("--actual-end-date", patch.actualEnd);
  if (patch.project) args.push("--project", patch.project);
  args.push("--json");
  const payload = JSON.parse(runPython("workload_upsert_task.py", args));
  showResult(payload.message);
}

async function legacyCreateSubtask(tp, year) {
  const task = await pickTask(tp, year);
  const taskId = task.id;
  const title = await promptRequired(tp, "Subtask title");
  const category = await promptRequired(tp, "Category");
  const priority = await promptChoice(tp, "Priority", ["High", "Medium", "Low"], "Medium");
  const status = await promptChoice(tp, "Status", ["Planning", "In Progress", "Completed"], "Planning");
  const estimatedStart = await promptRequired(tp, "Estimated start date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const estimatedEnd = await promptRequired(tp, "Estimated end date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const actualStart = await tp.system.prompt("Actual start date (YYYY-MM-DD, optional)", "", true);
  const actualEnd = await tp.system.prompt("Actual end date (YYYY-MM-DD, optional)", "", true);
  const estimatedHours = await promptRequired(tp, "Estimated hours");
  const actualHours = await tp.system.prompt("Actual hours (optional)", "", true);
  const relatedParty = await promptRequired(tp, "Related party (example: [Ops,QA])");
  const progressPercent = await promptRequired(tp, "Progress percent", "0");
  const identifier = nextSubtaskId(taskId, runListPython("subtasks", year, taskId));
  const payload = JSON.parse(runPython("workload_upsert_subtask.py", ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create", "--id", identifier, "--task-id", taskId, "--title", title, "--category", category, "--priority", priority, "--status", status, "--estimated-start-date", estimatedStart, "--estimated-end-date", estimatedEnd, "--estimated-hours", estimatedHours, "--related-party", relatedParty, "--progress-percent", progressPercent, ...(String(actualStart || "").trim() ? ["--actual-start-date", String(actualStart).trim()] : []), ...(String(actualEnd || "").trim() ? ["--actual-end-date", String(actualEnd).trim()] : []), ...(String(actualHours || "").trim() ? ["--actual-hours", String(actualHours).trim()] : []), "--json"]));
  showResult(payload.message);
}
async function legacyUpdateSubtask(tp, year, identifier, current) {
  const taskId = await promptOptional(tp, "Parent task ID", displayValue("task_id", current.task_id));
  const title = await promptOptional(tp, "Subtask title", displayValue("title", current.title));
  const category = await promptOptional(tp, "Category", displayValue("category", current.category));
  const priority = await promptChoice(tp, `Priority\nCurrent: ${displayValue("priority", current.priority)}`, ["High", "Medium", "Low"], current.priority, true);
  const status = await promptChoice(tp, `Status\nCurrent: ${displayValue("status", current.status)}`, ["Planning", "In Progress", "Completed"], current.status, true);
  const estimatedStart = await promptOptional(tp, "Est. start date (YYYY-MM-DD)", displayValue("estimated_start_date", current.estimated_start_date));
  const estimatedEnd = await promptOptional(tp, "Est. end date (YYYY-MM-DD)", displayValue("estimated_end_date", current.estimated_end_date));
  const actualStart = await promptOptional(tp, "Actual start date (YYYY-MM-DD)", displayValue("actual_start_date", current.actual_start_date));
  const actualEnd = await promptOptional(tp, "Actual end date (YYYY-MM-DD)", displayValue("actual_end_date", current.actual_end_date));
  const estimatedHours = await promptOptional(tp, "Estimated hours", displayValue("estimated_hours", current.estimated_hours));
  const actualHours = await promptOptional(tp, "Actual hours", displayValue("actual_hours", current.actual_hours));
  const relatedParty = await promptOptional(tp, "Related party", displayValue("related_party", current.related_party));
  const progressPercent = await promptOptional(tp, "Progress percent", displayValue("progress_percent", current.progress_percent));
  const patch = compactPatch({ taskId, title, category, priority, status, estimatedStart, estimatedEnd, actualStart, actualEnd, estimatedHours, actualHours, relatedParty, progressPercent });
  const args = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update", "--id", identifier];
  if (patch.taskId) args.push("--task-id", patch.taskId);
  if (patch.title) args.push("--title", patch.title);
  if (patch.category) args.push("--category", patch.category);
  if (patch.priority) args.push("--priority", patch.priority);
  if (patch.status) args.push("--status", patch.status);
  if (patch.estimatedStart) args.push("--estimated-start-date", patch.estimatedStart);
  if (patch.estimatedEnd) args.push("--estimated-end-date", patch.estimatedEnd);
  if (patch.actualStart) args.push("--actual-start-date", patch.actualStart);
  if (patch.actualEnd) args.push("--actual-end-date", patch.actualEnd);
  if (patch.estimatedHours) args.push("--estimated-hours", patch.estimatedHours);
  if (patch.actualHours) args.push("--actual-hours", patch.actualHours);
  if (patch.relatedParty) args.push("--related-party", patch.relatedParty);
  if (patch.progressPercent) args.push("--progress-percent", patch.progressPercent);
  args.push("--json");
  const payload = JSON.parse(runPython("workload_upsert_subtask.py", args));
  showResult(payload.message);
}

async function legacyCreateLog(tp, year) {
  const task = await pickTask(tp, year);
  const subtask = await pickSubtask(tp, year, task.id);
  const subtaskId = subtask.id;
  const logDate = await promptRequired(tp, "Log date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const worktime = await promptRequired(tp, "Worktime (hours)");
  const summary = await promptRequired(tp, "Summary");
  const identifier = nextLogId(subtaskId, runListPython("logs", year, subtaskId));
  const payload = JSON.parse(runPython("workload_upsert_log.py", ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "create", "--id", identifier, "--subtask-id", subtaskId, "--date", logDate, "--worktime", worktime, "--summary", summary, "--json"]));
  showResult(payload.message);
}
async function legacyUpdateLog(tp, year, identifier, current) {
  const logDate = await promptOptional(tp, "Log date (YYYY-MM-DD)", displayValue("date", current.date));
  const worktime = await promptOptional(tp, "Worktime (hours)", displayValue("worktime", current.worktime));
  const summary = await promptOptional(tp, "Summary", displayValue("summary", current.summary));
  const args = ["--base-dir", ROOT_RELATIVE, "--year", year, "--mode", "update", "--id", identifier];
  if (logDate) args.push("--date", logDate);
  if (worktime) args.push("--worktime", worktime);
  if (summary) args.push("--summary", summary);
  args.push("--json");
  const payload = JSON.parse(runPython("workload_upsert_log.py", args));
  showResult(payload.message);
}

// ===== Run =====

async function runAction(action, tp) {
  try {
    await action(tp);
  } catch (error) {
    notify(String(error?.message || error || "Unknown workload intake error"), 10000);
    throw error;
  }
}

const exported = {
  async create_task(tp) {
    await runAction(() => batchCreate(tp, "task"), tp);
    return "";
  },
  async update_task(tp) {
    await runAction(() => batchUpdate(tp, "task"), tp);
    return "";
  },
  async create_subtask(tp) {
    await runAction(() => batchCreate(tp, "subtask"), tp);
    return "";
  },
  async update_subtask(tp) {
    await runAction(() => batchUpdate(tp, "subtask"), tp);
    return "";
  },
  async create_log(tp) {
    await runAction(() => batchCreate(tp, "log"), tp);
    return "";
  },
  async update_log(tp) {
    await runAction(() => batchUpdate(tp, "log"), tp);
    return "";
  },
};
exported.create_subtask.__test__ = {
  buildRuntimeFormConfig,
  buildCreateContextFromRows,
  nextTaskId,
  nextSubtaskId,
  nextLogId,
  FORM_UNAVAILABLE,
  shouldUseLegacyFallback,
  wasFormCancelled,
};

module.exports = exported;

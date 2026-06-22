const fs = require("fs");
const path = require("path");
const { spawnSync } = require("child_process");

// ===== Templater-safe deferred obsidian imports =====

let _Notice = null;
let _NoticeResolved = false;
function getNotice() {
  if (_NoticeResolved) return _Notice;
  _NoticeResolved = true;
  try {
    _Notice = (require("obsidian") || {}).Notice || null;
  } catch {
    _Notice = null;
  }
  return _Notice;
}
function notify(message, duration = 8000) {
  const Notice = getNotice();
  if (Notice) {
    new Notice(message, duration);
  } else {
    console.log(`[workload_intake] ${message}`);
  }
}

// ===== Constants =====

const ROOT_RELATIVE = path.join("HYA", "Workload");
const TASK_FIELDS = [
  ["title", "Task title"],
  ["priority", "Priority"],
  ["status", "Status"],
  ["estimated_start_date", "Estimated start date"],
  ["estimated_end_date", "Estimated end date"],
  ["actual_start_date", "Actual start date"],
  ["actual_end_date", "Actual end date"],
  ["project", "Project"],
];
const SUBTASK_FIELDS = [
  ["task_id", "Parent task ID"],
  ["title", "Subtask title"],
  ["category", "Category"],
  ["priority", "Priority"],
  ["status", "Status"],
  ["estimated_start_date", "Estimated start date"],
  ["estimated_end_date", "Estimated end date"],
  ["actual_start_date", "Actual start date"],
  ["actual_end_date", "Actual end date"],
  ["estimated_hours", "Estimated hours"],
  ["actual_hours", "Actual hours"],
  ["related_party", "Related party"],
  ["progress_percent", "Progress percent"],
];
const LOG_FIELDS = [
  ["subtask_id", "Parent subtask ID"],
  ["date", "Log date"],
  ["worktime", "Worktime (hours)"],
  ["summary", "Summary"],
];

// ===== Helpers (kept from original) =====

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
  if (result.error) {
    throw result.error;
  }
  if (result.status !== 0) {
    const message = (result.stderr || result.stdout || "").trim() || `${scriptName} failed`;
    throw new Error(message);
  }
  return (result.stdout || "").trim();
}

async function pickYear(tp) {
  const years = availableYears();
  if (!years.length) {
    throw new Error("No workload year folders found under HYA/Workload.");
  }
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

// --- Legacy individual prompts (kept as fallback) ---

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
  const picked = await tp.system.suggester(
    (item) => item,
    items,
    true,
    label,
    undefined,
    defaultItem
  );
  if (allowKeep && picked === "Keep current") return "";
  return picked;
}

function lookupById(year, key, identifier) {
  if (!identifier) return null;
  const stdout = runPython("workload_lookup.py", [
    "--base-dir",
    ROOT_RELATIVE,
    "--year",
    year,
    `--${key}`,
    identifier,
    "--json",
  ]);
  const payload = JSON.parse(stdout);
  return payload.task || payload.subtask || payload.log || null;
}

function compactPatch(values) {
  return Object.fromEntries(
    Object.entries(values).filter(([, value]) => value !== undefined && value !== null && value !== "")
  );
}

function showResult(message) {
  notify(message, 8000);
}

// ===== Batch Input (one multi-line modal for all fields) =====

/**
 * Open an Obsidian Modal with a multi-line textarea.
 * Returns the textarea content, or null if cancelled.
 */
async function showBatchModal(tp, title, initialText) {
  let ModalClass;
  try {
    ModalClass = tp?.obsidian?.Modal || (require("obsidian") || {}).Modal;
  } catch {}

  if (!ModalClass) {
    // Fallback: old-style individual prompts will be used
    return null;
  }

  return new Promise((resolve) => {
    const modal = new ModalClass(app);

    modal.onOpen = () => {
      const { contentEl } = modal;
      contentEl.empty();

      contentEl.createEl("h3", { text: title });

      const textarea = contentEl.createEl("textarea");
      textarea.value = initialText;
      textarea.style.width = "100%";
      textarea.style.minHeight = "400px";
      textarea.style.fontFamily = "var(--font-monospace)";
      textarea.style.fontSize = "13px";
      textarea.style.padding = "8px";

      contentEl.createEl("br");

      const cancelBtn = contentEl.createEl("button", { text: "Cancel" });
      cancelBtn.style.marginRight = "8px";
      cancelBtn.addEventListener("click", () => {
        modal.result = null;
        modal.close();
      });

      const submitBtn = contentEl.createEl("button", {
        text: "Submit",
        cls: "mod-cta",
      });
      submitBtn.addEventListener("click", () => {
        modal.result = textarea.value;
        modal.close();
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
 * Parse key=value pairs from multi-line text.
 * Supports quoted values: title="My Task Title"
 * Lines starting with # are treated as comments.
 */
function parseKvPairs(text) {
  const result = {};
  if (!text) return result;

  for (const rawLine of text.split("\n")) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;

    const match = line.match(/^([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*(.*?)$/);
    if (!match) continue;

    const key = match[1].toLowerCase();
    let value = match[2].trim();

    // Strip surrounding matching quotes
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1).trim();
    }

    if (value) result[key] = value;
  }
  return result;
}

// --- Batch entity configuration ---

const BATCH_CONFIG = {
  task: {
    create: {
      title: "Create Task",
      script: "workload_upsert_task.py",
      fields: [
        ["id", "Task ID *"],
        ["title", "Title *"],
        ["priority", "Priority * (High|Medium|Low)"],
        ["status", "Status * (Planning|In Progress|Completed)"],
        ["start", "Est. start * (YYYY-MM-DD)"],
        ["end", "Est. end * (YYYY-MM-DD)"],
        ["actual_start", "Actual start (YYYY-MM-DD)"],
        ["actual_end", "Actual end (YYYY-MM-DD)"],
        ["project", "Project *"],
      ],
      required: ["id", "title", "priority", "status", "start", "end", "project"],
      map(kv) {
        return {
          task_id: kv.id,
          title: kv.title,
          priority: kv.priority,
          status: kv.status,
          estimated_start_date: kv.start,
          estimated_end_date: kv.end,
          actual_start_date: kv.actual_start || "",
          actual_end_date: kv.actual_end || "",
          project: kv.project,
        };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE,
          "--year", year,
          "--mode", "create",
          "--id", record.task_id,
          "--title", record.title,
          "--priority", record.priority,
          "--status", record.status,
          "--estimated-start-date", record.estimated_start_date,
          "--estimated-end-date", record.estimated_end_date,
          "--project", record.project,
          ...(record.actual_start_date ? ["--actual-start-date", record.actual_start_date] : []),
          ...(record.actual_end_date ? ["--actual-end-date", record.actual_end_date] : []),
          "--json",
        ];
      },
      example: `id=TASK-123
title=Build login page
priority=High
status=Planning
start=2025-03-01
end=2025-03-15
project=KH App`,
    },
    update: {
      title: "Update Task",
      script: "workload_upsert_task.py",
      fields: [
        ["title", "Title"],
        ["priority", "Priority (High|Medium|Low)"],
        ["status", "Status (Planning|In Progress|Completed)"],
        ["start", "Est. start (YYYY-MM-DD)"],
        ["end", "Est. end (YYYY-MM-DD)"],
        ["actual_start", "Actual start (YYYY-MM-DD)"],
        ["actual_end", "Actual end (YYYY-MM-DD)"],
        ["project", "Project"],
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
      example: `status=In Progress
priority=High`,
    },
  },
  subtask: {
    create: {
      title: "Create Subtask",
      script: "workload_upsert_subtask.py",
      fields: [
        ["id", "Subtask ID *"],
        ["parent", "Parent task ID *"],
        ["title", "Title *"],
        ["category", "Category *"],
        ["priority", "Priority * (High|Medium|Low)"],
        ["status", "Status * (Planning|In Progress|Completed)"],
        ["start", "Est. start * (YYYY-MM-DD)"],
        ["end", "Est. end * (YYYY-MM-DD)"],
        ["actual_start", "Actual start (YYYY-MM-DD)"],
        ["actual_end", "Actual end (YYYY-MM-DD)"],
        ["hours", "Est. hours *"],
        ["actual_hours", "Actual hours"],
        ["related", "Related party * (e.g. [Ops,QA])"],
        ["progress", "Progress % *"],
      ],
      required: ["id", "parent", "title", "category", "priority", "status", "start", "end", "hours", "related", "progress"],
      map(kv) {
        return {
          subtask_id: kv.id,
          task_id: kv.parent,
          title: kv.title,
          category: kv.category,
          priority: kv.priority,
          status: kv.status,
          estimated_start_date: kv.start,
          estimated_end_date: kv.end,
          actual_start_date: kv.actual_start || "",
          actual_end_date: kv.actual_end || "",
          estimated_hours: kv.hours,
          actual_hours: kv.actual_hours || "",
          related_party: kv.related,
          progress_percent: kv.progress,
        };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE,
          "--year", year,
          "--mode", "create",
          "--id", record.subtask_id,
          "--task-id", record.task_id,
          "--title", record.title,
          "--category", record.category,
          "--priority", record.priority,
          "--status", record.status,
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
      example: `id=SUB-001
parent=TASK-123
title=Design login page UI
category=Design
priority=High
status=Planning
start=2025-03-01
end=2025-03-05
hours=16
related=[Design]
progress=0`,
    },
    update: {
      title: "Update Subtask",
      script: "workload_upsert_subtask.py",
      fields: [
        ["parent", "Parent task ID"],
        ["title", "Title"],
        ["category", "Category"],
        ["priority", "Priority (High|Medium|Low)"],
        ["status", "Status (Planning|In Progress|Completed)"],
        ["start", "Est. start (YYYY-MM-DD)"],
        ["end", "Est. end (YYYY-MM-DD)"],
        ["actual_start", "Actual start (YYYY-MM-DD)"],
        ["actual_end", "Actual end (YYYY-MM-DD)"],
        ["hours", "Est. hours"],
        ["actual_hours", "Actual hours"],
        ["related", "Related party"],
        ["progress", "Progress %"],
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
      example: `status=In Progress
actual_start=2025-03-02
progress=30`,
    },
  },
  log: {
    create: {
      title: "Create Log",
      script: "workload_upsert_log.py",
      fields: [
        ["id", "Log ID *"],
        ["parent", "Parent subtask ID *"],
        ["date", "Date * (YYYY-MM-DD)"],
        ["hours", "Worktime hours *"],
        ["summary", "Summary *"],
      ],
      required: ["id", "parent", "date", "hours", "summary"],
      map(kv) {
        return {
          log_id: kv.id,
          subtask_id: kv.parent,
          date: kv.date,
          worktime: kv.hours,
          summary: kv.summary,
        };
      },
      buildArgs(record, year) {
        return [
          "--base-dir", ROOT_RELATIVE,
          "--year", year,
          "--mode", "create",
          "--id", record.log_id,
          "--subtask-id", record.subtask_id,
          "--date", record.date,
          "--worktime", record.worktime,
          "--summary", record.summary,
          "--json",
        ];
      },
      example: `id=LOG-001
parent=SUB-001
date=2025-03-01
hours=4
summary=Designed login page mockups in Figma`,
    },
    update: {
      title: "Update Log",
      script: "workload_upsert_log.py",
      fields: [
        ["date", "Date (YYYY-MM-DD)"],
        ["hours", "Worktime hours"],
        ["summary", "Summary"],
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
      example: `hours=5
summary=Refined mockups based on feedback`,
    },
  },
};

/**
 * Build the initial text for the batch modal.
 */
function buildPromptText(config, current) {
  const isUpdate = !!current;
  const lines = [];

  lines.push("# key=value, one per line. Lines starting with # are ignored.");
  lines.push("# Blank values will be skipped (for update: the field stays as-is).");

  if (isUpdate) {
    lines.push("# Current values shown in # comments below.");
    lines.push("# ONLY enter the fields you want to change — leave those you want to keep blank.");
  }

  lines.push("");

  for (const [key, label] of config.fields) {
    const curVal = isUpdate && current ? displayValue(key, current[key]) : null;
    if (isUpdate) {
      lines.push(`# ${label}  [current: ${curVal || "(empty)"}]`);
    } else {
      lines.push(`# ${label}`);
    }
    lines.push(`${key}=`);
    lines.push("");
  }

  lines.push("# ─── Example ───");
  for (const exampleLine of config.example.split("\n")) {
    lines.push(`# ${exampleLine}`);
  }

  return lines.join("\n");
}

/**
 * Batch create: one modal for all fields, with validation and retry.
 */
async function batchCreate(tp, entityName) {
  const year = await pickYear(tp);
  const config = BATCH_CONFIG[entityName]?.create;
  if (!config) throw new Error(`No batch config for create_${entityName}`);

  let previousInput = "";
  while (true) {
    const initialText = previousInput || buildPromptText(config, null);
    const raw = await showBatchModal(tp, config.title, initialText);

    // Modal returned null → cancelled. Fall back to legacy prompts.
    if (raw === null) {
      notify("Batch input cancelled — falling back to individual prompts.", 4000);
      return await legacyCreate(tp, entityName, year);
    }

    const kv = parseKvPairs(raw);
    const record = config.map(kv);

    // Validate required fields
    const missing = config.required.filter((r) => !record[r]);
    if (missing.length > 0) {
      previousInput = raw + `\n# ⚠ Missing: ${missing.join(", ")}. Fix and resubmit.`;
      continue;
    }

    try {
      const args = config.buildArgs(record, year);
      const output = runPython(config.script, args);
      const payload = JSON.parse(output);
      showResult(payload.message);
      return;
    } catch (e) {
      previousInput = raw + `\n# ⚠ Error: ${e.message.trim()}. Fix and resubmit.`;
      // Loop back with error message appended
    }
  }
}

/**
 * Batch update: look up current record, then one modal for fields to change.
 */
async function batchUpdate(tp, entityName, lookupKey) {
  const year = await pickYear(tp);
  const identifier = await promptRequired(tp, `${entityName} ID to update`);
  const current = lookupById(year, lookupKey, identifier);
  if (!current) throw new Error(`${entityName} ${identifier} not found.`);

  const config = BATCH_CONFIG[entityName]?.update;
  if (!config) throw new Error(`No batch config for update_${entityName}`);

  let previousInput = "";
  while (true) {
    const initialText = previousInput || buildPromptText(config, current);
    const raw = await showBatchModal(tp, config.title, initialText);

    if (raw === null) {
      notify("Batch update cancelled — falling back to individual prompts.", 4000);
      return await legacyUpdate(tp, entityName, year, identifier, lookupKey, current);
    }

    const kv = parseKvPairs(raw);
    if (Object.keys(kv).length === 0) {
      showResult("No changes submitted.");
      return;
    }

    const record = config.map(kv);
    const args = config.buildArgs(record, year);
    // Prepend identifier (shared by all update scripts)
    args.splice(2, 0, "--id", identifier);

    try {
      const output = runPython(config.script, args);
      const payload = JSON.parse(output);
      showResult(payload.message);
      return;
    } catch (e) {
      previousInput = raw + `\n# ⚠ Error: ${e.message.trim()}. Fix and resubmit.`;
    }
  }
}

// ===== Legacy individual-prompt actions (fallback when modal unavailable) =====

async function legacyCreate(tp, entityName, year) {
  if (entityName === "task") return await legacyCreateTask(tp, year);
  if (entityName === "subtask") return await legacyCreateSubtask(tp, year);
  if (entityName === "log") return await legacyCreateLog(tp, year);
}

async function legacyUpdate(tp, entityName, year, identifier, lookupKey, current) {
  if (entityName === "task") return await legacyUpdateTask(tp, year, identifier, current);
  if (entityName === "subtask") return await legacyUpdateSubtask(tp, year, identifier, current);
  if (entityName === "log") return await legacyUpdateLog(tp, year, identifier, current);
}

async function legacyCreateTask(tp, year) {
  const identifier = await promptRequired(tp, "Task ID");
  const title = await promptRequired(tp, "Task title");
  const priority = await promptChoice(tp, "Priority", ["High", "Medium", "Low"], "Medium");
  const status = await promptChoice(tp, "Status", ["Planning", "In Progress", "Completed"], "Planning");
  const estimatedStart = await promptRequired(tp, "Estimated start date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const estimatedEnd = await promptRequired(tp, "Estimated end date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const actualStart = await tp.system.prompt("Actual start date (YYYY-MM-DD, optional)", "", true);
  const actualEnd = await tp.system.prompt("Actual end date (YYYY-MM-DD, optional)", "", true);
  const project = await promptRequired(tp, "Project");

  const payload = JSON.parse(
    runPython("workload_upsert_task.py", [
      "--base-dir", ROOT_RELATIVE,
      "--year", year,
      "--mode", "create",
      "--id", identifier,
      "--title", title,
      "--priority", priority,
      "--status", status,
      "--estimated-start-date", estimatedStart,
      "--estimated-end-date", estimatedEnd,
      "--project", project,
      ...(String(actualStart || "").trim() ? ["--actual-start-date", String(actualStart).trim()] : []),
      ...(String(actualEnd || "").trim() ? ["--actual-end-date", String(actualEnd).trim()] : []),
      "--json",
    ])
  );
  showResult(payload.message);
}

async function legacyUpdateTask(tp, year, identifier, current) {
  const title = await promptOptional(tp, "Task title", displayValue("title", current.title));
  const priority = await promptChoice(tp, `Priority\nCurrent: ${displayValue("priority", current.priority)}`, ["High", "Medium", "Low"], current.priority, true);
  const status = await promptChoice(tp, `Status\nCurrent: ${displayValue("status", current.status)}`, ["Planning", "In Progress", "Completed"], current.status, true);
  const estimatedStart = await promptOptional(tp, "Estimated start date (YYYY-MM-DD)", displayValue("estimated_start_date", current.estimated_start_date));
  const estimatedEnd = await promptOptional(tp, "Estimated end date (YYYY-MM-DD)", displayValue("estimated_end_date", current.estimated_end_date));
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
  const identifier = await promptRequired(tp, "Subtask ID");
  const taskId = await promptRequired(tp, "Parent task ID");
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

  const payload = JSON.parse(
    runPython("workload_upsert_subtask.py", [
      "--base-dir", ROOT_RELATIVE,
      "--year", year,
      "--mode", "create",
      "--id", identifier,
      "--task-id", taskId,
      "--title", title,
      "--category", category,
      "--priority", priority,
      "--status", status,
      "--estimated-start-date", estimatedStart,
      "--estimated-end-date", estimatedEnd,
      "--estimated-hours", estimatedHours,
      "--related-party", relatedParty,
      "--progress-percent", progressPercent,
      ...(String(actualStart || "").trim() ? ["--actual-start-date", String(actualStart).trim()] : []),
      ...(String(actualEnd || "").trim() ? ["--actual-end-date", String(actualEnd).trim()] : []),
      ...(String(actualHours || "").trim() ? ["--actual-hours", String(actualHours).trim()] : []),
      "--json",
    ])
  );
  showResult(payload.message);
}

async function legacyUpdateSubtask(tp, year, identifier, current) {
  const taskId = await promptOptional(tp, "Parent task ID", displayValue("task_id", current.task_id));
  const title = await promptOptional(tp, "Subtask title", displayValue("title", current.title));
  const category = await promptOptional(tp, "Category", displayValue("category", current.category));
  const priority = await promptChoice(tp, `Priority\nCurrent: ${displayValue("priority", current.priority)}`, ["High", "Medium", "Low"], current.priority, true);
  const status = await promptChoice(tp, `Status\nCurrent: ${displayValue("status", current.status)}`, ["Planning", "In Progress", "Completed"], current.status, true);
  const estimatedStart = await promptOptional(tp, "Estimated start date (YYYY-MM-DD)", displayValue("estimated_start_date", current.estimated_start_date));
  const estimatedEnd = await promptOptional(tp, "Estimated end date (YYYY-MM-DD)", displayValue("estimated_end_date", current.estimated_end_date));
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
  const identifier = await promptRequired(tp, "Log ID");
  const subtaskId = await promptRequired(tp, "Parent subtask ID");
  const logDate = await promptRequired(tp, "Log date (YYYY-MM-DD)", tp.date.now("YYYY-MM-DD"));
  const worktime = await promptRequired(tp, "Worktime (hours)");
  const summary = await promptRequired(tp, "Summary");

  const payload = JSON.parse(
    runPython("workload_upsert_log.py", [
      "--base-dir", ROOT_RELATIVE,
      "--year", year,
      "--mode", "create",
      "--id", identifier,
      "--subtask-id", subtaskId,
      "--date", logDate,
      "--worktime", worktime,
      "--summary", summary,
      "--json",
    ])
  );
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

// ===== Try batch, fall back to legacy =====

async function runAction(action, tp) {
  try {
    await action(tp);
  } catch (error) {
    const message = String(error?.message || error || "Unknown workload intake error");
    notify(message, 10000);
    throw error;
  }
}

module.exports = {
  // --- Primary entry points (batch mode, falls back to legacy) ---
  async create_task(tp) {
    await runAction(() => batchCreate(tp, "task"), tp);
    return "";
  },
  async update_task(tp) {
    await runAction(() => batchUpdate(tp, "task", "task-id"), tp);
    return "";
  },
  async create_subtask(tp) {
    await runAction(() => batchCreate(tp, "subtask"), tp);
    return "";
  },
  async update_subtask(tp) {
    await runAction(() => batchUpdate(tp, "subtask", "subtask-id"), tp);
    return "";
  },
  async create_log(tp) {
    await runAction(() => batchCreate(tp, "log"), tp);
    return "";
  },
  async update_log(tp) {
    await runAction(() => batchUpdate(tp, "log", "log-id"), tp);
    return "";
  },
};

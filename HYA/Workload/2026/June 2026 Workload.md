---
created: 2026-06-16
modified: 2026-06-17
tags:
  - workload
  - 2026-06
period: "2026-06"
month: June
year: 2026
status: active
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---

# 📋 June 2026 Workload

> [[HYA/Workload/2026/tasks-database.sheet|📊 Database]] | [[HYA/Workload/2026/2026|2026 Hub]] | Updated: 2026-06-17

> [!info]
> This monthly view is split into four independent report sections.  
> Dashboard and Progress are open by default; Standalone Tasks and Analytics are collapsed by default.

> [!example]+ 📊 Dashboard | Monthly snapshot
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>   const fallback = String(value);
>   const match = fallback.match(/\d{4}-\d{2}/);
>   return match ? match[0] : fallback;
> }
>
> function toNumber(value) {
>   return typeof value === "number" ? value : Number(value || 0);
> }
>
> function inPeriod(task, period) {
>   if (!task.month) return false;
>   if (task.month === period) return true;
>   if (task.start_month && task.end_month) {
>     return task.start_month <= period && task.end_month >= period;
>   }
>   return false;
> }
>
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   const content = await dv.io.load(folder + "/tasks-database.sheet");
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence));
>   const sheetData = JSON.parse(sheetMatch[1]);
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       task_id: row[0]?.v,
>       month: row[1]?.v,
>       title: row[2]?.v,
>       category: row[3]?.v,
>       priority: row[4]?.v,
>       status: row[5]?.v,
>       start_date: row[6]?.v,
>       due_date: row[7]?.v,
>       completed_date: row[8]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: row[10]?.v === "" || row[10]?.v === undefined ? null : toNumber(row[10]?.v),
>       assignee: row[11]?.v,
>       project: row[12]?.v,
>       tags: row[13]?.v,
>       notes: row[14]?.v,
>       scope: row[15]?.v,
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v || "",
>       start_month: row[18]?.v,
>       end_month: row[19]?.v,
>       detail_note: row[20]?.v || "",
>       worklog: row[21]?.v || "",
>       last_update: row[22]?.v || row[8]?.v || "",
>       next_action: row[23]?.v || "",
>       progress_percent:
>         row[24]?.v === 0 || row[24]?.v
>           ? toNumber(row[24]?.v)
>           : null
>     });
>   }
>
>   return tasks;
> }
>
> const current = typeof dv.current === "function" ? dv.current() : null;
> const currentMonth = normalizePeriod(current?.period || current?.month || current?.file?.frontmatter?.period);
> if (!currentMonth) {
>   dv.paragraph("⚠️ Invalid or missing period frontmatter");
>   return;
> }
>
> const periodMatch = currentMonth.match(/^(\d{4})-(\d{2})$/);
> if (!periodMatch) {
>   dv.paragraph("⚠️ Invalid period format: " + currentMonth);
>   return;
> }
>
> const reportYear = Number(periodMatch[1]);
> const reportMonth = Number(periodMatch[2]);
> const today = new Date();
> const isCurrentPeriod =
>   today.getFullYear() === reportYear &&
>   today.getMonth() + 1 === reportMonth;
> const daysInMonth = new Date(reportYear, reportMonth, 0).getDate();
> const currentDay = isCurrentPeriod ? today.getDate() : null;
> const daysLeft = isCurrentPeriod ? Math.max(daysInMonth - currentDay, 0) : null;
>
> const allTasks = await loadTasks();
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const tasks = periodTasks.filter(task => task.task_type === "Task");
> const subtasks = periodTasks.filter(task => task.task_type === "Subtask");
>
> const totalTasks = tasks.length;
> const totalSubtasks = subtasks.length;
> const doneSubtasks = subtasks.filter(task => task.status === "Done").length;
> const inProgressSubtasks = subtasks.filter(task => task.status === "In Progress").length;
> const onHoldSubtasks = subtasks.filter(task => task.status === "On Hold").length;
> const totalEstimatedHours = subtasks.reduce((sum, task) => sum + task.estimated_hours, 0);
> const totalActualHours = subtasks.reduce((sum, task) => sum + (task.actual_hours || 0), 0);
> const completion = totalSubtasks > 0 ? Math.round((doneSubtasks / totalSubtasks) * 100) : 0;
> const timeEfficiency = totalEstimatedHours > 0
>   ? Math.round((totalActualHours / totalEstimatedHours) * 100)
>   : 0;
> const workItemSummary = `🗂️ Tasks ${totalTasks} | ✅ ${doneSubtasks} | 🔄 ${inProgressSubtasks}`;
> const monthPrimaryLabel = isCurrentPeriod ? `Day ${currentDay}` : currentMonth;
> const monthSecondaryLabel = isCurrentPeriod
>   ? `${daysLeft} days left`
>   : `${daysInMonth} days`;
>
> dv.paragraph(`
> <div style="margin-top: 14px; display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 16px; margin-bottom: 20px;">
>   <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); padding: 20px; border-radius: 12px; color: white;">
>     <div style="font-size: 14px; opacity: 0.9;">Subtasks</div>
>     <div style="font-size: 36px; font-weight: bold; margin: 8px 0;">${totalSubtasks}</div>
>     <div style="font-size: 13px; opacity: 0.85;">${workItemSummary}</div>
>   </div>
>
>   <div style="background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%); padding: 20px; border-radius: 12px; color: white;">
>     <div style="font-size: 14px; opacity: 0.9;">Completion</div>
>     <div style="font-size: 36px; font-weight: bold; margin: 8px 0;">${completion}%</div>
>     <div style="background: rgba(255,255,255,0.3); height: 8px; border-radius: 4px; overflow: hidden;">
>       <div style="background: white; height: 100%; width: ${completion}%;"></div>
>     </div>
>   </div>
>
>   <div style="background: linear-gradient(135deg, #4facfe 0%, #00f2fe 100%); padding: 20px; border-radius: 12px; color: white;">
>     <div style="font-size: 14px; opacity: 0.9;">Hours</div>
>     <div style="font-size: 36px; font-weight: bold; margin: 8px 0;">${totalActualHours}h</div>
>     <div style="font-size: 13px; opacity: 0.85;">Estimated ${totalEstimatedHours}h | Used ${timeEfficiency}%</div>
>   </div>
>
>   <div style="background: linear-gradient(135deg, #fa709a 0%, #fee140 100%); padding: 20px; border-radius: 12px; color: white;">
>     <div style="font-size: 14px; opacity: 0.9;">Period</div>
>     <div style="font-size: 36px; font-weight: bold; margin: 8px 0;">${monthPrimaryLabel}</div>
>     <div style="font-size: 13px; opacity: 0.85;">${monthSecondaryLabel}</div>
>   </div>
> </div>
> `);
>
> dv.table(
>   ["Metric", "Value"],
>   [
>     ["Task count", totalTasks],
>     ["Completed subtasks", doneSubtasks],
>     ["In progress subtasks", inProgressSubtasks],
>     ["On hold subtasks", onHoldSubtasks]
>   ]
> );
>
> dv.paragraph("Execution metrics are computed from Subtasks; Task rows are used as planning and roll-up layers.");
> ```

<div style="height: 1.2rem;"></div>

> [!example]+ 🎯 Progress | Task roll-up and Subtask execution
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>   const fallback = String(value);
>   const match = fallback.match(/\d{4}-\d{2}/);
>   return match ? match[0] : fallback;
> }
>
> function toNumber(value) {
>   return typeof value === "number" ? value : Number(value || 0);
> }
>
> function inPeriod(task, period) {
>   if (!task.month) return false;
>   if (task.month === period) return true;
>   if (task.start_month && task.end_month) {
>     return task.start_month <= period && task.end_month >= period;
>   }
>   return false;
> }
>
> function iconForStatus(status) {
>   if (status === "Done") return "✅";
>   if (status === "In Progress") return "🔄";
>   if (status === "On Hold") return "⏸️";
>   if (status === "Cancelled") return "❌";
>   return "⬜";
> }
>
> function parseWorklog(value) {
>   return String(value || "")
>     .split(/\r?\n/)
>     .map(line => line.trim())
>     .filter(Boolean);
> }
>
> function recentWorklog(value, limit = 1) {
>   return parseWorklog(value).slice(-limit).join(" | ");
> }
>
> function updateTemplate(task) {
>   const today = new Date().toISOString().slice(0, 10);
>   return `${today} | 0h | ${task.title}`;
> }
>
> function actionMarkup(task) {
>   const detail = task.detail_note || "";
>   const sheet = "[[HYA/Workload/2026/tasks-database.sheet]]";
>   const template = updateTemplate(task);
>   const detailMarkup = detail
>     ? `<span style="padding:4px 8px; border-radius:999px; background:#ecfeff;">${detail}</span>`
>     : "";
>   return `
> <div style="display:flex; gap:8px; flex-wrap:wrap; margin-top:6px;">
>   <span style="padding:4px 8px; border-radius:999px; background:#eef2ff;">${sheet}</span>
>   ${detailMarkup}
>   <code style="padding:4px 8px; border-radius:8px; background:#111827; color:#f9fafb;">${template}</code>
> </div>`;
> }
>
> function previewWorklog(value, limit = 3) {
>   return parseWorklog(value).slice(-limit);
> }
>
> function priorityRank(priority) {
>   const map = { High: 0, Medium: 1, Low: 2 };
>   return map[priority] ?? 3;
> }
>
> function effectiveStatus(task, subtasks) {
>   if (task.status) return { value: task.status, manual: true };
>   if (!subtasks.length) return { value: "Not Started", manual: false };
>   const statuses = subtasks.map(item => item.status || "Not Started");
>   if (statuses.every(status => status === "Done")) return { value: "Done", manual: false };
>   if (statuses.every(status => status === "Cancelled")) return { value: "Cancelled", manual: false };
>   if (statuses.some(status => status === "In Progress")) return { value: "In Progress", manual: false };
>   if (statuses.some(status => status === "Done")) return { value: "In Progress", manual: false };
>   if (statuses.some(status => status === "On Hold")) return { value: "On Hold", manual: false };
>   if (statuses.every(status => status === "Not Started")) return { value: "Not Started", manual: false };
>   return { value: "In Progress", manual: false };
> }
>
> function effectiveActualHours(task, subtasks) {
>   if (task.actual_hours !== null && task.actual_hours !== undefined) {
>     return { value: task.actual_hours, manual: true };
>   }
>   return {
>     value: subtasks.reduce((sum, item) => sum + (item.actual_hours || 0), 0),
>     manual: false
>   };
> }
>
> function subtaskProgress(item) {
>   if (item.progress_percent !== null && item.progress_percent !== undefined) return item.progress_percent;
>   if (item.status === "Done") return 100;
>   if (item.status === "Not Started") return 0;
>   if (item.estimated_hours > 0) return Math.min(Math.round(((item.actual_hours || 0) / item.estimated_hours) * 100), 99);
>   if (item.status === "In Progress") return 25;
>   if (item.status === "On Hold") return 0;
>   return 0;
> }
>
> function effectiveProgress(task, subtasks) {
>   if (task.progress_percent !== null && task.progress_percent !== undefined) {
>     return { value: task.progress_percent, manual: true };
>   }
>   if (!subtasks.length) return { value: 0, manual: false };
>   const totalWeight = subtasks.reduce((sum, item) => sum + (item.estimated_hours || 0), 0);
>   if (totalWeight > 0) {
>     const weighted = subtasks.reduce((sum, item) => sum + ((item.estimated_hours || 0) * subtaskProgress(item)), 0) / totalWeight;
>     return { value: Math.round(weighted), manual: false };
>   }
>   const simpleAverage = subtasks.reduce((sum, item) => sum + subtaskProgress(item), 0) / subtasks.length;
>   return { value: Math.round(simpleAverage), manual: false };
> }
>
> function effectiveLastUpdate(task, subtasks) {
>   if (task.last_update) return { value: task.last_update, manual: true };
>   const latest = subtasks
>     .map(item => item.last_update || item.completed_date || "")
>     .filter(Boolean)
>     .sort((a, b) => String(b).localeCompare(String(a)))[0] || "";
>   return { value: latest, manual: false };
> }
>
> function effectiveNextAction(task, subtasks) {
>   if (task.next_action) return { value: task.next_action, manual: true };
>   const candidates = subtasks
>     .filter(item => item.status !== "Done" && item.status !== "Cancelled" && item.next_action)
>     .sort((a, b) => {
>       const statusOrder = { "In Progress": 0, "Not Started": 1, "On Hold": 2 };
>       const statusDiff = (statusOrder[a.status] ?? 3) - (statusOrder[b.status] ?? 3);
>       if (statusDiff !== 0) return statusDiff;
>       const dueA = a.due_date || "9999-99-99";
>       const dueB = b.due_date || "9999-99-99";
>       if (dueA !== dueB) return dueA.localeCompare(dueB);
>       const priorityDiff = priorityRank(a.priority) - priorityRank(b.priority);
>       if (priorityDiff !== 0) return priorityDiff;
>       return String(b.last_update || "").localeCompare(String(a.last_update || ""));
>     });
>   return { value: candidates[0]?.next_action || "", manual: false };
> }
>
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   const content = await dv.io.load(folder + "/tasks-database.sheet");
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence));
>   const sheetData = JSON.parse(sheetMatch[1]);
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       task_id: row[0]?.v,
>       month: row[1]?.v,
>       title: row[2]?.v,
>       category: row[3]?.v,
>       priority: row[4]?.v,
>       status: row[5]?.v,
>       start_date: row[6]?.v,
>       due_date: row[7]?.v,
>       completed_date: row[8]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: row[10]?.v === "" || row[10]?.v === undefined ? null : toNumber(row[10]?.v),
>       assignee: row[11]?.v,
>       project: row[12]?.v,
>       tags: row[13]?.v,
>       notes: row[14]?.v,
>       scope: row[15]?.v,
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v || "",
>       start_month: row[18]?.v,
>       end_month: row[19]?.v,
>       detail_note: row[20]?.v || "",
>       worklog: row[21]?.v || "",
>       last_update: row[22]?.v || row[8]?.v || "",
>       next_action: row[23]?.v || "",
>       progress_percent:
>         row[24]?.v === 0 || row[24]?.v
>           ? toNumber(row[24]?.v)
>           : null
>     });
>   }
>
>   return tasks;
> }
>
> const current = typeof dv.current === "function" ? dv.current() : null;
> const currentMonth = normalizePeriod(current?.period || current?.month || current?.file?.frontmatter?.period);
> if (!currentMonth) {
>   dv.paragraph("⚠️ Invalid or missing period frontmatter");
>   return;
> }
>
> const allTasks = await loadTasks();
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const tasks = periodTasks.filter(task => task.task_type === "Task").sort((a, b) => a.task_id.localeCompare(b.task_id));
> const subtasks = periodTasks.filter(task => task.task_type === "Subtask");
>
> const subtasksByTask = new Map();
> for (const subtask of subtasks) {
>   if (!subtask.parent_task_id) continue;
>   if (!subtasksByTask.has(subtask.parent_task_id)) subtasksByTask.set(subtask.parent_task_id, []);
>   subtasksByTask.get(subtask.parent_task_id).push(subtask);
> }
>
> dv.header(3, "Task hierarchy");
> if (!tasks.length) {
>   dv.paragraph("No Task items found for this period.");
> } else {
>   for (const task of tasks) {
>     const taskSubtasks = (subtasksByTask.get(task.task_id) || []).sort((a, b) => a.task_id.localeCompare(b.task_id));
>     const status = effectiveStatus(task, taskSubtasks);
>     const actual = effectiveActualHours(task, taskSubtasks);
>     const progress = effectiveProgress(task, taskSubtasks);
>     const lastUpdate = effectiveLastUpdate(task, taskSubtasks);
>     const nextAction = effectiveNextAction(task, taskSubtasks);
>     const taskLog = taskSubtasks.length
>       ? previewWorklog(taskSubtasks[taskSubtasks.length - 1].worklog).map(line => `<li>${line}</li>`).join("") || "<li>No updates yet</li>"
>       : "<li>No updates yet</li>";
>
>     const suffix = flag => (flag ? " <span style=\"font-size:12px; color:#1d4ed8;\">(manual)</span>" : "");
>
>     dv.paragraph(`
> <details open style="border:1px solid #dbeafe; border-radius:14px; padding:14px 16px; margin:14px 0; background:#f8fbff;">
>   <summary style="cursor:pointer; font-weight:700; color:#1d4ed8;">
>     🗂️ ${task.title} · ${status.value || "-"}${status.manual ? " (manual)" : ""} · ${actual.value || 0}h / ${task.estimated_hours}h · ${progress.value}% · Last update ${lastUpdate.value || "-"}
>   </summary>
>   <div style="margin-top:12px;">
>     <div><strong>Next:</strong> ${nextAction.value || "-"}${suffix(nextAction.manual)}</div>
>     <div style="margin-top:4px;"><strong>Status:</strong> ${status.value || "-"}${suffix(status.manual)}</div>
>     <div style="margin-top:4px;"><strong>Progress:</strong> ${progress.value}%${suffix(progress.manual)}</div>
>     <div style="margin-top:4px;"><strong>Hours:</strong> ${actual.value || 0}h / ${task.estimated_hours}h${suffix(actual.manual)}</div>
>     <div style="margin-top:4px;"><strong>Recent subtask activity</strong><ul>${taskLog}</ul></div>
>   </div>
> </details>`);
>
>     if (!taskSubtasks.length) {
>       dv.paragraph("> No Subtasks linked to this Task.");
>       continue;
>     }
>
>     for (const subtask of taskSubtasks) {
>       const subtaskLog = previewWorklog(subtask.worklog).map(line => `<li>${line}</li>`).join("") || "<li>No updates yet</li>";
>       dv.paragraph(`
> <div style="margin:8px 0 8px 42px; border-left:3px solid #cbd5e1; padding:10px 12px; background:#f8fafc; border-radius:10px;">
>   <div style="font-weight:600;">${iconForStatus(subtask.status)} ${subtask.title}</div>
>   <div style="color:#64748b; margin-top:4px;">${subtask.status || "-"}${subtask.progress_percent === null ? "" : ` · ${subtask.progress_percent}%`} · ${subtask.actual_hours || 0}h / ${subtask.estimated_hours}h · Updated ${subtask.last_update || "-"}</div>
>   <div style="margin-top:4px;"><strong>Next:</strong> ${subtask.next_action || "-"}</div>
>   ${actionMarkup(subtask)}
>   <div style="margin-top:8px;"><strong>Recent worklog</strong><ul>${subtaskLog}</ul></div>
> </div>`);
>     }
>   }
> }
>
> dv.header(3, "Recently updated");
> const recentlyUpdated = subtasks
>   .filter(task => task.last_update)
>   .sort((a, b) => String(b.last_update).localeCompare(String(a.last_update)))
>   .slice(0, 8);
>
> if (!recentlyUpdated.length) {
>   dv.paragraph("No recent updates recorded yet.");
> } else {
>   dv.table(
>     ["Subtask", "Updated", "Status", "Recent log", "Detail"],
>     recentlyUpdated.map(task => [
>       `${iconForStatus(task.status)} ${task.title}`,
>       task.last_update || "-",
>       task.status || "-",
>       recentWorklog(task.worklog) || "-",
>       task.detail_note || "-"
>     ])
>   );
> }
>
> dv.header(3, "Needs attention");
> const attention = subtasks.filter(task => {
>   const overdue = task.due_date && task.status !== "Done" && task.due_date < `${currentMonth}-31`;
>   const blocked = task.status === "On Hold";
>   const missingNextAction = task.status === "In Progress" && !task.next_action;
>   const overrun = task.estimated_hours > 0 && (task.actual_hours || 0) > task.estimated_hours;
>   return overdue || blocked || missingNextAction || overrun;
> });
>
> if (!attention.length) {
>   dv.paragraph("No attention items for this period.");
> } else {
>   dv.table(
>     ["Subtask", "Status", "Issue", "Next action", "Detail"],
>     attention
>       .sort((a, b) => a.task_id.localeCompare(b.task_id))
>       .map(task => {
>         const reasons = [];
>         if (task.status === "On Hold") reasons.push("On Hold");
>         if (task.status === "In Progress" && !task.next_action) reasons.push("Missing next_action");
>         if (task.estimated_hours > 0 && (task.actual_hours || 0) > task.estimated_hours) reasons.push("Overrun");
>         if (task.due_date && task.status !== "Done") reasons.push(`Due ${task.due_date}`);
>         return [
>           `${iconForStatus(task.status)} ${task.title}`,
>           task.status || "-",
>           reasons.join(", "),
>           task.next_action || "-",
>           task.detail_note || "-"
>         ];
>       })
>   );
> }
> ```

<div style="height: 1.2rem;"></div>

> [!note]- 🧾 Standalone Tasks | Top-level Task roll-ups
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>   const fallback = String(value);
>   const match = fallback.match(/\d{4}-\d{2}/);
>   return match ? match[0] : fallback;
> }
>
> function toNumber(value) {
>   return typeof value === "number" ? value : Number(value || 0);
> }
>
> function inPeriod(task, period) {
>   if (!task.month) return false;
>   if (task.month === period) return true;
>   if (task.start_month && task.end_month) {
>     return task.start_month <= period && task.end_month >= period;
>   }
>   return false;
> }
>
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   const content = await dv.io.load(folder + "/tasks-database.sheet");
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence));
>   const sheetData = JSON.parse(sheetMatch[1]);
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       task_id: row[0]?.v,
>       month: row[1]?.v,
>       title: row[2]?.v,
>       category: row[3]?.v,
>       priority: row[4]?.v,
>       status: row[5]?.v,
>       due_date: row[7]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: row[10]?.v === "" || row[10]?.v === undefined ? null : toNumber(row[10]?.v),
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v || "",
>       start_month: row[18]?.v,
>       end_month: row[19]?.v,
>       detail_note: row[20]?.v || "",
>       worklog: row[21]?.v || "",
>       last_update: row[22]?.v || row[8]?.v || "",
>       next_action: row[23]?.v || "",
>       progress_percent:
>         row[24]?.v === 0 || row[24]?.v
>           ? toNumber(row[24]?.v)
>           : null
>     });
>   }
>
>   return tasks;
> }
>
> const current = typeof dv.current === "function" ? dv.current() : null;
> const currentMonth = normalizePeriod(current?.period || current?.month || current?.file?.frontmatter?.period);
> if (!currentMonth) {
>   dv.paragraph("⚠️ Invalid or missing period frontmatter");
>   return;
> }
>
> const allTasks = await loadTasks();
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const tasks = periodTasks.filter(task => task.task_type === "Task");
>
> if (!tasks.length) {
>   dv.paragraph("No Tasks found for this period.");
>   return;
> }
>
> dv.table(
>   ["Task", "Category", "Due", "Estimated"],
>   tasks
>     .sort((a, b) => a.task_id.localeCompare(b.task_id))
>     .map(task => [
>       task.title,
>       task.category || "-",
>       task.due_date || "-",
>       `${task.estimated_hours}h`
>     ])
> );
> ```

<div style="height: 1.2rem;"></div>

> [!abstract]- 📈 Analytics | Subtask execution summaries
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>   const fallback = String(value);
>   const match = fallback.match(/\d{4}-\d{2}/);
>   return match ? match[0] : fallback;
> }
>
> function toNumber(value) {
>   return typeof value === "number" ? value : Number(value || 0);
> }
>
> function inPeriod(task, period) {
>   if (!task.month) return false;
>   if (task.month === period) return true;
>   if (task.start_month && task.end_month) {
>     return task.start_month <= period && task.end_month >= period;
>   }
>   return false;
> }
>
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   const content = await dv.io.load(folder + "/tasks-database.sheet");
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence));
>   const sheetData = JSON.parse(sheetMatch[1]);
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       task_id: row[0]?.v,
>       month: row[1]?.v,
>       title: row[2]?.v,
>       category: row[3]?.v,
>       priority: row[4]?.v,
>       status: row[5]?.v,
>       due_date: row[7]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: row[10]?.v === "" || row[10]?.v === undefined ? null : toNumber(row[10]?.v),
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v || "",
>       start_month: row[18]?.v,
>       end_month: row[19]?.v,
>       detail_note: row[20]?.v || "",
>       worklog: row[21]?.v || "",
>       last_update: row[22]?.v || row[8]?.v || "",
>       next_action: row[23]?.v || "",
>       progress_percent:
>         row[24]?.v === 0 || row[24]?.v
>           ? toNumber(row[24]?.v)
>           : null
>     });
>   }
>
>   return tasks;
> }
>
> const current = typeof dv.current === "function" ? dv.current() : null;
> const currentMonth = normalizePeriod(current?.period || current?.month || current?.file?.frontmatter?.period);
> if (!currentMonth) {
>   dv.paragraph("⚠️ Invalid or missing period frontmatter");
>   return;
> }
>
> const allTasks = await loadTasks();
> const subtasks = allTasks.filter(task => task.task_type === "Subtask" && inPeriod(task, currentMonth));
>
> if (!subtasks.length) {
>   dv.paragraph("No Subtasks found for this period.");
>   return;
> }
>
> const byCategory = {};
> for (const task of subtasks) {
>   const category = task.category || "Other";
>   if (!byCategory[category]) {
>     byCategory[category] = { count: 0, estimated: 0, actual: 0, done: 0 };
>   }
>   byCategory[category].count += 1;
>   byCategory[category].estimated += task.estimated_hours;
>   byCategory[category].actual += (task.actual_hours || 0);
>   if (task.status === "Done") byCategory[category].done += 1;
> }
>
> const byStatus = {};
> for (const task of subtasks) {
>   const status = task.status || "Unknown";
>   byStatus[status] = (byStatus[status] || 0) + 1;
> }
>
> const categoryRows = Object.entries(byCategory)
>   .sort((a, b) => b[1].actual - a[1].actual || b[1].estimated - a[1].estimated)
>   .map(([category, stats]) => [
>     category,
>     stats.count,
>     `${stats.estimated}h`,
>     `${stats.actual}h`,
>     `${stats.done}/${stats.count}`
>   ]);
>
> const statusRows = Object.entries(byStatus)
>   .sort((a, b) => b[1] - a[1])
>   .map(([status, count]) => [status, count]);
>
> const overrunRows = subtasks
>   .filter(task => task.estimated_hours > 0 && (task.actual_hours || 0) > task.estimated_hours)
>   .sort((a, b) => ((b.actual_hours || 0) - b.estimated_hours) - ((a.actual_hours || 0) - a.estimated_hours))
>   .map(task => [
>     task.title,
>     `${task.actual_hours || 0}h / ${task.estimated_hours}h`,
>     task.status || "-",
>     task.detail_note || "-"
>   ]);
>
> dv.table(["Category", "Subtasks", "Estimated", "Actual", "Done"], categoryRows);
> dv.table(["Status", "Count"], statusRows);
> if (overrunRows.length > 0) {
>   dv.table(["Subtask", "Actual / Est.", "Status", "Detail"], overrunRows);
> }
>
> dv.header(3, "Stale items");
> const staleRows = subtasks
>   .filter(task => task.status === "In Progress" && !task.last_update)
>   .map(task => [
>     task.title,
>     task.status || "-",
>     task.next_action || "-",
>     task.detail_note || "-"
>   ]);
> if (staleRows.length === 0) {
>   dv.paragraph("No stale in-progress items.");
> } else {
>   dv.table(["Subtask", "Status", "Next action", "Detail"], staleRows);
> }
>
> dv.header(3, "This week focus");
> const focusRows = subtasks
>   .filter(task => task.status !== "Done" && task.next_action)
>   .sort((a, b) => (a.priority || "").localeCompare(b.priority || ""))
>   .map(task => [
>     task.title,
>     task.next_action,
>     task.priority || "-",
>     task.detail_note || "-"
>   ]);
> if (focusRows.length === 0) {
>   dv.paragraph("No focus items with next actions yet.");
> } else {
>   dv.table(["Subtask", "Next action", "Priority", "Detail"], focusRows);
> }
> ```

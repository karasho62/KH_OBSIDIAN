---
created: 2026-06-16
modified: 2026-06-16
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

> [[HYA/Workload/2026/tasks-database.sheet|📊 Database]] | Updated: 2026-06-16

> [!info]
> This monthly view is split into four independent report sections.  
> Dashboard and Progress are open by default; Standalone Tasks and Analytics are collapsed by default.

---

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
>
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
>   let content;
>   try {
>     content = await dv.io.load(folder + "/tasks-database.sheet");
>   } catch (e) {
>     dv.paragraph("⚠️ Cannot load database: " + e.message);
>     return null;
>   }
>
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(
>     new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence)
>   );
>   if (!sheetMatch) {
>     dv.paragraph("⚠️ Cannot parse database");
>     return null;
>   }
>
>   let sheetData;
>   try {
>     sheetData = JSON.parse(sheetMatch[1]);
>   } catch (e) {
>     dv.paragraph("⚠️ Invalid JSON: " + e.message);
>     return null;
>   }
>
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       month: row[1]?.v,
>       status: row[5]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: toNumber(row[10]?.v),
>       task_type: row[16]?.v || "Task",
>       start_month: row[19]?.v,
>       end_month: row[20]?.v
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
> if (!allTasks) return;
>
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const epics = periodTasks.filter(task => task.task_type === "Epic");
> const workItems = periodTasks.filter(task => task.task_type !== "Epic");
>
> const totalWorkItems = workItems.length;
> const doneWorkItems = workItems.filter(task => task.status === "Done").length;
> const inProgressWorkItems = workItems.filter(task => task.status === "In Progress").length;
> const onHoldWorkItems = workItems.filter(task => task.status === "On Hold").length;
> const totalEstimatedHours = workItems.reduce((sum, task) => sum + task.estimated_hours, 0);
> const totalActualHours = workItems.reduce((sum, task) => sum + task.actual_hours, 0);
> const completion = totalWorkItems > 0 ? Math.round((doneWorkItems / totalWorkItems) * 100) : 0;
> const timeEfficiency = totalEstimatedHours > 0
>   ? Math.round((totalActualHours / totalEstimatedHours) * 100)
>   : 0;
> const workItemSummary = `📦 Epic ${epics.length} | ✅ ${doneWorkItems} | 🔄 ${inProgressWorkItems}`;
> const monthPrimaryLabel = isCurrentPeriod ? `Day ${currentDay}` : currentMonth;
> const monthSecondaryLabel = isCurrentPeriod
>   ? `${daysLeft} days left`
>   : `${daysInMonth} days`;
>
> dv.paragraph(`
> <div style="margin-top: 14px; display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 16px; margin-bottom: 20px;">
>   <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); padding: 20px; border-radius: 12px; color: white;">
>     <div style="font-size: 14px; opacity: 0.9;">Work items</div>
>     <div style="font-size: 36px; font-weight: bold; margin: 8px 0;">${totalWorkItems}</div>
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
>     ["Completed work items", doneWorkItems],
>     ["In progress work items", inProgressWorkItems],
>     ["On hold work items", onHoldWorkItems],
>     ["Epic count", epics.length]
>   ]
> );
>
> dv.paragraph("Completion and hours are calculated from Task / Subtask items only; Epic budget is not double-counted.");
>
> ```

<div style="height: 1.2rem;"></div>

> [!example]+ 🎯 Progress | Epic progress and child tasks
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>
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
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   let content;
>   try {
>     content = await dv.io.load(folder + "/tasks-database.sheet");
>   } catch (e) {
>     dv.paragraph("⚠️ Cannot load database: " + e.message);
>     return null;
>   }
>
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(
>     new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence)
>   );
>   if (!sheetMatch) {
>     dv.paragraph("⚠️ Cannot parse database");
>     return null;
>   }
>
>   let sheetData;
>   try {
>     sheetData = JSON.parse(sheetMatch[1]);
>   } catch (e) {
>     dv.paragraph("⚠️ Invalid JSON: " + e.message);
>     return null;
>   }
>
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
>       actual_hours: toNumber(row[10]?.v),
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v,
>       epic_id: row[18]?.v,
>       start_month: row[19]?.v,
>       end_month: row[20]?.v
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
> if (!allTasks) return;
>
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const epics = periodTasks.filter(task => task.task_type === "Epic");
> const directTasks = periodTasks.filter(task => task.task_type === "Task");
>
> if (epics.length === 0) {
>   dv.paragraph("No epic items found for this period.");
>   return;
> }
>
> for (const epic of epics) {
>   const epicTasks = directTasks.filter(
>     task => task.epic_id === epic.task_id || task.parent_task_id === epic.task_id
>   );
>   const epicDone = epicTasks.filter(task => task.status === "Done").length;
>   const epicProgress = epicTasks.length > 0
>     ? Math.round((epicDone / epicTasks.length) * 100)
>     : 0;
>
>   dv.paragraph(`
> <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 14px 16px; border-radius: 10px; font-weight: bold; margin: 14px 0 10px 0;">
>   📦 ${epic.title} | ${epicProgress}% (${epicDone}/${epicTasks.length})
> </div>
>   `);
>
>   dv.paragraph(`
> <div style="margin: 0 0 12px 0; padding: 0 4px 0 4px;">
>   <div style="background: #f0f0f0; height: 22px; border-radius: 12px; overflow: hidden; margin: 10px 0;">
>     <div style="background: linear-gradient(90deg, #667eea 0%, #764ba2 100%); height: 100%; width: ${epicProgress}%;"></div>
>   </div>
>   <div style="color: #666; margin-bottom: 10px;">
>     ⏱️ Epic budget ${epic.actual_hours}h / ${epic.estimated_hours}h | 📅 ${epic.start_month} ~ ${epic.end_month}
>   </div>
> </div>
>   `);
>
>   if (epicTasks.length === 0) {
>     dv.paragraph("> No child tasks linked to this epic.");
>     continue;
>   }
>
>   const rows = epicTasks
>     .sort((a, b) => a.task_id.localeCompare(b.task_id))
>     .map(task => [
>       `${iconForStatus(task.status)} ${task.title}`,
>       task.status || "-",
>       task.priority || "-",
>       `${task.actual_hours}h / ${task.estimated_hours}h`,
>       task.due_date || "-"
>     ]);
>
>   dv.table(["Task", "Status", "Priority", "Actual / Est.", "Due"], rows);
> }
>
> ```

<div style="height: 1.2rem;"></div>

> [!note]- 🧾 Standalone Tasks | Tasks not attached to an epic
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>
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
> async function loadTasks() {
>   const current = typeof dv.current === "function" ? dv.current() : null;
>   const folder = current?.file?.folder || "HYA/Workload/2026";
>   let content;
>   try {
>     content = await dv.io.load(folder + "/tasks-database.sheet");
>   } catch (e) {
>     dv.paragraph("⚠️ Cannot load database: " + e.message);
>     return null;
>   }
>
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(
>     new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence)
>   );
>   if (!sheetMatch) {
>     dv.paragraph("⚠️ Cannot parse database");
>     return null;
>   }
>
>   let sheetData;
>   try {
>     sheetData = JSON.parse(sheetMatch[1]);
>   } catch (e) {
>     dv.paragraph("⚠️ Invalid JSON: " + e.message);
>     return null;
>   }
>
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
>       status: row[5]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: toNumber(row[10]?.v),
>       project: row[12]?.v,
>       task_type: row[16]?.v || "Task",
>       parent_task_id: row[17]?.v,
>       epic_id: row[18]?.v,
>       start_month: row[19]?.v,
>       end_month: row[20]?.v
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
> if (!allTasks) return;
>
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const workItems = periodTasks.filter(task => task.task_type !== "Epic");
> const standaloneTasks = workItems.filter(task => !task.parent_task_id && !task.epic_id);
>
> if (standaloneTasks.length === 0) {
>   dv.paragraph("No standalone tasks found for this period.");
>   return;
> }
>
> dv.table(
>   ["Task", "Status", "Category", "Actual / Est.", "Project"],
>   standaloneTasks
>     .sort((a, b) => a.task_id.localeCompare(b.task_id))
>     .map(task => [
>       `${iconForStatus(task.status)} ${task.title}`,
>       task.status || "-",
>       task.category || "-",
>       `${task.actual_hours}h / ${task.estimated_hours}h`,
>       task.project || "-"
>     ])
> );
>
> ```

<div style="height: 1.2rem;"></div>

> [!abstract]- 📈 Analytics | Category and status summaries
>
> ```dataviewjs
> function normalizePeriod(value) {
>   if (!value) return null;
>   if (typeof value === "string") return value;
>   if (typeof value?.toFormat === "function") return value.toFormat("yyyy-MM");
>   if (typeof value === "object" && value.year && value.month) {
>     return `${value.year}-${String(value.month).padStart(2, "0")}`;
>   }
>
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
>   let content;
>   try {
>     content = await dv.io.load(folder + "/tasks-database.sheet");
>   } catch (e) {
>     dv.paragraph("⚠️ Cannot load database: " + e.message);
>     return null;
>   }
>
>   const fence = String.fromCharCode(96, 96, 96);
>   const sheetMatch = content.match(
>     new RegExp(fence + "sheet\\s*\\n([\\s\\S]*?)\\n" + fence)
>   );
>   if (!sheetMatch) {
>     dv.paragraph("⚠️ Cannot parse database");
>     return null;
>   }
>
>   let sheetData;
>   try {
>     sheetData = JSON.parse(sheetMatch[1]);
>   } catch (e) {
>     dv.paragraph("⚠️ Invalid JSON: " + e.message);
>     return null;
>   }
>
>   const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
>   const tasks = [];
>
>   for (const rowNum in cellData) {
>     if (rowNum === "0") continue;
>     const row = cellData[rowNum];
>     if (!row || !row[0]) continue;
>
>     tasks.push({
>       month: row[1]?.v,
>       category: row[3]?.v,
>       status: row[5]?.v,
>       estimated_hours: toNumber(row[9]?.v),
>       actual_hours: toNumber(row[10]?.v),
>       task_type: row[16]?.v || "Task",
>       start_month: row[19]?.v,
>       end_month: row[20]?.v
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
> if (!allTasks) return;
>
> const periodTasks = allTasks.filter(task => inPeriod(task, currentMonth));
> const workItems = periodTasks.filter(task => task.task_type !== "Epic");
>
> if (workItems.length === 0) {
>   dv.paragraph("No work items found for this period.");
>   return;
> }
>
> const byCategory = {};
> for (const task of workItems) {
>   const category = task.category || "Other";
>   if (!byCategory[category]) {
>     byCategory[category] = { count: 0, estimated: 0, actual: 0, done: 0 };
>   }
>   byCategory[category].count += 1;
>   byCategory[category].estimated += task.estimated_hours;
>   byCategory[category].actual += task.actual_hours;
>   if (task.status === "Done") byCategory[category].done += 1;
> }
>
> const byStatus = {};
> for (const task of workItems) {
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
> dv.table(["Category", "Tasks", "Estimated", "Actual", "Done"], categoryRows);
> dv.table(["Status", "Count"], statusRows);
>
> ```
---

*📱 Dashboard powered by Dataview | 🎨 Visual Progress Tracking*

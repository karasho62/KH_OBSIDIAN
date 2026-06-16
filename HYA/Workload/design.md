# 2026 Workload Tracking System - Design Document

> **Version**: 1.3  
> **Last Updated**: 2026-06-16  
> **Status**: Active  
> **Type**: Complete Hybrid Document

---

## 1. Overview

這份 [[HYA/Workload/design]] 是整個 workload system 的主文件。  
它同時扮演兩個角色：

1. **設計文件**：定義資料結構、查詢契約、月度視圖邏輯  
2. **操作手冊**：說明如何新增任務、建立月份、維護欄位、排查問題

### 1.1 System goal

這套系統的目標是用 Obsidian 追蹤月度工作負載，讓你可以：

- 紀錄每月任務
- 管理預估工時與實際工時
- 追蹤 Epic / Task / Subtask 結構
- 快速查看月度進度與工時分布

### 1.2 Scope

目前這份設計對應的實際檔案是：

- [[HYA/Workload/2026/tasks-database.sheet]]
- [[HYA/Workload/2026/June 2026 Workload]]
- [[HYA/Workload/2026/2026]]

### 1.3 What this document should be

這份文件應該：

- 比 README 更完整
- 比逐行程式註解更高階
- 比臨時筆記更穩定

也就是說，它要能讓未來維護者回答三件事：

1. 資料放在哪裡  
2. 報表怎麼生成  
3. 修改後要檢查什麼

---

## 2. System Architecture

### 2.1 File structure

```text
HYA/Workload/
├── design.md
└── 2026/
    ├── 2026.md
    ├── June 2026 Workload.md
    └── tasks-database.sheet
```

### 2.2 File roles

| File | Role |
|---|---|
| [[HYA/Workload/design]] | 主設計文件與維護說明 |
| [[HYA/Workload/2026/tasks-database.sheet]] | 2026 年任務主資料庫 |
| [[HYA/Workload/2026/June 2026 Workload]] | 單月視圖與報表 |
| [[HYA/Workload/2026/2026]] | 年度入口 / 保留頁 |

### 2.3 Design principles

#### Single source of truth

所有任務資料集中放在：

- [[HYA/Workload/2026/tasks-database.sheet]]

月度 Markdown 不直接存 task data，只負責查詢與呈現。

#### Data / view separation

- `.sheet`：資料庫
- 月度 `.md`：視圖
- `design.md`：規格

#### Period-driven reporting

月度視圖依 frontmatter 的 `period` 決定要顯示哪個月份，不建議硬編碼月份字串。

#### Column order as contract

目前 DataviewJS 透過 `row[index]?.v` 取值，因此欄位順序本身就是查詢契約。

#### Avoid double counting

Epic 與子任務都可能有工時。  
如果報表不分層，容易重複計算。

---

## 3. Data Model

### 3.1 Schema summary

目前 `tasks-database.sheet` 主要使用 21 個欄位（index 0–20）。

### 3.2 Schema groups

#### A. Identity

| Field | Purpose |
|---|---|
| `task_id` | 任務唯一 ID |
| `month` | 主要歸屬月份 |
| `title` | 任務標題 |
| `task_type` | `Epic` / `Task` / `Subtask` |

#### B. Planning and execution

| Field | Purpose |
|---|---|
| `priority` | 優先級 |
| `status` | 任務狀態 |
| `estimated_hours` | 預估工時 |
| `actual_hours` | 實際工時 |
| `start_date` | 開始日期 |
| `due_date` | 截止日期 |
| `completed_date` | 完成日期 |

#### C. Context

| Field | Purpose |
|---|---|
| `category` | 任務分類 |
| `assignee` | 負責人 |
| `project` | 所屬專案 |
| `tags` | 標籤 |
| `notes` | 備註 |
| `scope` | 任務拆解 |

#### D. Hierarchy and duration

| Field | Purpose |
|---|---|
| `parent_task_id` | 直接父任務 ID |
| `epic_id` | 所屬頂層 Epic |
| `start_month` | 跨月開始月份 |
| `end_month` | 跨月結束月份 |

### 3.3 Required fields

新增任務時，至少應填：

- `task_id`
- `month`
- `title`
- `category`
- `priority`
- `status`
- `estimated_hours`
- `task_type`

### 3.4 Task hierarchy

```text
Epic
├── Task
│   ├── Subtask
│   └── Subtask
└── Task
```

| Type | Purpose | Example |
|---|---|---|
| `Epic` | 跨月、跨季或大型專案 | `2026-Q2-001` |
| `Task` | 可執行工作項 | `2026-06-001` |
| `Subtask` | 細分步驟 | `2026-06-001-01` |

### 3.5 Relationship rules

| Field | Rule |
|---|---|
| `parent_task_id` | 指向直接父任務 |
| `epic_id` | 指向頂層 Epic，方便月度視圖分組 |

建議做法：

- Task 掛在 Epic 底下時，同時填 `parent_task_id` 與 `epic_id`
- Subtask 至少填 `parent_task_id`
- 若 Subtask 仍屬於某個 Epic，也補上 `epic_id`

### 3.6 Cross-month rules

對跨月任務或 Epic，應補上：

- `start_month`
- `end_month`

這樣月度視圖才能在不是主 `month` 的月份中仍然正確顯示該任務。

### 3.7 Controlled values

#### Status flow

```text
Not Started → In Progress → Done
              ↓
              On Hold → In Progress
              ↓
              Cancelled
```

#### Priority

- `High`
- `Medium`
- `Low`

#### Category

- `Development`
- `Analysis`
- `Testing`
- `Meeting`
- `Documentation`
- `Support`

### 3.8 Format rules

#### task_id

```text
2026-06-001
2026-Q2-001
2026-06-001-01
```

#### month / start_month / end_month

```text
YYYY-MM
```

#### start_date / due_date / completed_date

```text
YYYY-MM-DD
```

#### scope

```text
1. Review (0.5h) | 2. Implement (1.5h) | 3. Test (0.5h)
```

---

## 4. Monthly View Design

這一節描述月度報表如何從 `.sheet` 生成。

### 4.1 Frontmatter contract

月度視圖應至少有以下 frontmatter：

```yaml
---
created: 2026-06-16
modified: 2026-06-16
tags:
  - workload
  - 2026-06
period: 2026-06
month: June
year: 2026
status: active
database: "[[HYA/Workload/2026/tasks-database.sheet]]"
---
```

其中最重要的是：

- `period`：查詢用月份
- `database`：資料庫入口 link

### 4.2 Current monthly sections

目前 [[HYA/Workload/2026/June 2026 Workload]] 包含三個主要區塊：

| Section | Purpose |
|---|---|
| `Dashboard` | 總任務數、完成率、工時、月進度 |
| `Progress` | 依 Epic 顯示進度 |
| `Analytics` | 按分類統計任務數與工時 |

### 4.3 Load contract

月度視圖目前使用：

```javascript
dv.current().file.folder + "/tasks-database.sheet"
```

這代表目前有一個隱含前提：

- 月度視圖與 `tasks-database.sheet` 必須在同一個資料夾

### 4.4 Parse contract

月度視圖需要：

1. 載入 `.sheet` 檔案
2. 找到 `sheet` code block
3. 解析其中的 JSON
4. 將每列資料映射成 task object

核心流程：

```javascript
const currentMonth = dv.current().period;

let content;
try {
  content = await dv.io.load(dv.current().file.folder + "/tasks-database.sheet");
} catch (e) {
  dv.paragraph("⚠️ Cannot load database: " + e.message);
  return;
}

const sheetMatch = content.match(/```sheet\s*\n([\s\S]*?)\n```/);
if (!sheetMatch) {
  dv.paragraph("⚠️ Cannot parse database");
  return;
}

const sheetData = JSON.parse(sheetMatch[1]);
const cellData = sheetData.sheets[Object.keys(sheetData.sheets)[0]].cellData;
```

### 4.5 Row mapping contract

```javascript
row[0]  // task_id
row[1]  // month
row[2]  // title
row[3]  // category
row[4]  // priority
row[5]  // status
row[6]  // start_date
row[7]  // due_date
row[8]  // completed_date
row[9]  // estimated_hours
row[10] // actual_hours
row[11] // assignee
row[12] // project
row[13] // tags
row[14] // notes
row[15] // scope
row[16] // task_type
row[17] // parent_task_id
row[18] // epic_id
row[19] // start_month
row[20] // end_month
```

### 4.6 Period filter contract

月度視圖應顯示：

1. `month === currentMonth` 的任務
2. `start_month <= currentMonth <= end_month` 的跨月任務

```javascript
function inPeriod(task, currentMonth) {
  if (!task.month) return false;
  if (task.month === currentMonth) return true;
  if (task.start_month && task.end_month) {
    return task.start_month <= currentMonth && task.end_month >= currentMonth;
  }
  return false;
}
```

### 4.7 Reporting rule

若報表目的是統計工時，建議優先使用：

```javascript
const workItems = periodTasks.filter(t => t.task_type !== "Epic");
```

避免 Epic 與底下 Task 重複計算。

---

## 5. Operating Guide

### 5.1 Add a new task

1. 開啟 [[HYA/Workload/2026/tasks-database.sheet]]
2. 新增一列
3. 填入必要欄位
4. 若任務屬於 Epic，補上 `parent_task_id` 與 `epic_id`
5. 若任務跨月，補上 `start_month` 與 `end_month`
6. 回到月度視圖檢查是否正確出現

### 5.2 Update task status

#### Start

- `status` → `In Progress`
- `start_date` → 當天日期

#### Complete

- `status` → `Done`
- `completed_date` → 完成日期
- `actual_hours` → 實際工時

#### Pause

- `status` → `On Hold`
- `notes` → 記錄暫停原因

### 5.3 Create a new month view

以 2026-07 為例：

```powershell
Copy-Item "HYA/Workload/2026/June 2026 Workload.md" "HYA/Workload/2026/July 2026 Workload.md"
```

接著調整 frontmatter：

```yaml
tags:
  - workload
  - 2026-07
period: 2026-07
month: July
year: 2026
```

再修改標題：

```markdown
# 📋 July 2026
```

最後確認 DataviewJS 沒有把 `2026-06` 寫死在查詢邏輯裡。

### 5.4 Recommended usage rhythm

建議節奏：

- 任務開始時更新 `status` / `start_date`
- 任務完成時更新 `actual_hours` / `completed_date`
- 每週看一次月度視圖
- 每月底回顧預估 vs 實際工時差異

---

## 6. Maintenance and Extension

### 6.1 Adding a new column

建議流程：

1. 優先加在右側
2. 更新本文件的 schema 說明
3. 更新 DataviewJS row mapping
4. 若報表會用到該欄位，更新對應 view logic

### 6.2 Changing column order

不建議直接改。若一定要改：

1. 先備份 `.sheet`
2. 搜尋所有 `row[` 的使用位置
3. 一次更新所有 index
4. 回頭驗證所有月度視圖

### 6.3 Changing folder structure

若移動以下檔案：

- [[HYA/Workload/2026/tasks-database.sheet]]
- [[HYA/Workload/2026/June 2026 Workload]]

要同步檢查：

- 查詢路徑是否仍有效
- wiki-links 是否仍正確
- `database` frontmatter 是否仍正確

### 6.4 Extending analytics

未來可擴充：

- 按 `assignee` 統計工時
- 按 `priority` 統計未完成任務
- 顯示 overdue 任務
- 顯示 estimated vs actual 偏差最大的任務

### 6.5 Verification checklist

每次調整結構後，至少檢查：

1. 月度視圖可正常開啟
2. DataviewJS 沒有報錯
3. 本月任務數量合理
4. 跨月任務有出現
5. Progress / Analytics 沒有明顯重複計算

---

## 7. Troubleshooting

### 7.1 `Cannot load database`

**可能原因**

- 月度檔與 `tasks-database.sheet` 不在同一資料夾
- 檔名被改過

**檢查方式**

- 確認 [[HYA/Workload/2026/June 2026 Workload]] 與 [[HYA/Workload/2026/tasks-database.sheet]] 仍在同一層

### 7.2 `Cannot parse database`

**可能原因**

- `.sheet` 內容不再包含 `sheet` code block

**檢查方式**

- 用 Sheet Plus 重新開啟並儲存

### 7.3 `Invalid JSON`

**可能原因**

- `.sheet` 裡的 JSON 被手動改壞

**檢查方式**

- 還原備份
- 重新用 Sheet Plus 儲存一次

### 7.4 `Cannot read properties of undefined`

**可能原因**

- 欄位 index 變了，但查詢沒更新
- 某些欄位資料缺失

**檢查方式**

- 檢查 `row[index]?.v` 對應是否仍正確

### 7.5 Wrong month filtering

**可能原因**

- `month`、`start_month`、`end_month` 格式不一致

**檢查方式**

- 統一使用 `YYYY-MM`

### 7.6 Wrong hour totals

**可能原因**

- Epic 與 Task 被一起算進工時
- `estimated_hours` / `actual_hours` 出現非數字資料

**檢查方式**

- 優先統計 `task_type !== "Epic"` 的工作項

---

## 8. Worked Examples

### 8.1 Epic example

```text
task_id: 2026-Q2-001
month: 2026-06
title: NetSuite Integration Project
category: Development
priority: High
status: In Progress
start_date: 2026-04-01
due_date: 2026-06-30
estimated_hours: 40
actual_hours: 15
assignee: Self
project: NetSuite Integration
tags: netsuite, integration, epic
notes: Q2 major project for NetSuite integration
task_type: Epic
start_month: 2026-04
end_month: 2026-06
```

### 8.2 Task under epic

```text
task_id: 2026-06-001
month: 2026-06
title: US Purchase Order UserEvent Script for CSV Upload
category: Development
priority: High
status: Done
start_date: 2026-06-16
due_date: 2026-06-16
completed_date: 2026-06-16
estimated_hours: 4
actual_hours: 4.5
assignee: Self
project: NetSuite Integration
tags: netsuite, production, userevent, csv-upload
notes: Production environment - handle with care
scope: 1. Review script (0.5h) | 2. Analyze CSV requirements (1h) | 3. Implement script (1.5h) | 4. Test in Production (0.5h) | 5. Document changes (0.5h)
task_type: Task
parent_task_id: 2026-Q2-001
epic_id: 2026-Q2-001
start_month: 2026-06
end_month: 2026-06
```

### 8.3 Standalone task

```text
task_id: 2026-06-010
month: 2026-06
title: Weekly Team Sync
category: Meeting
priority: Medium
status: Done
start_date: 2026-06-16
due_date: 2026-06-16
completed_date: 2026-06-16
estimated_hours: 1
actual_hours: 1
assignee: Self
project: General
tags: meeting, team, weekly
notes: Discussed Q3 roadmap and priorities
task_type: Task
start_month: 2026-06
end_month: 2026-06
```

---

## 9. Reference Appendix

### 9.1 Full column index map

| # | Field |
|---:|---|
| 0 | `task_id` |
| 1 | `month` |
| 2 | `title` |
| 3 | `category` |
| 4 | `priority` |
| 5 | `status` |
| 6 | `start_date` |
| 7 | `due_date` |
| 8 | `completed_date` |
| 9 | `estimated_hours` |
| 10 | `actual_hours` |
| 11 | `assignee` |
| 12 | `project` |
| 13 | `tags` |
| 14 | `notes` |
| 15 | `scope` |
| 16 | `task_type` |
| 17 | `parent_task_id` |
| 18 | `epic_id` |
| 19 | `start_month` |
| 20 | `end_month` |

### 9.2 Quick reference

| Item | Rule |
|---|---|
| Month format | `YYYY-MM` |
| Date format | `YYYY-MM-DD` |
| Task ID example | `2026-06-001` |
| Epic ID example | `2026-Q2-001` |
| Subtask ID example | `2026-06-001-01` |

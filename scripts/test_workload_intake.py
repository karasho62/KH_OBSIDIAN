import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKLOAD_ROOT = ROOT / 'HYA' / 'Workload'
SCRIPTS_DIR = ROOT / 'scripts'


def copy_year_fixture(temp_root: Path, year: str) -> Path:
    source = WORKLOAD_ROOT / year
    target = temp_root / year
    if source.exists():
        shutil.copytree(source, target)
        return target

    template = WORKLOAD_ROOT / '2026'
    target.mkdir(parents=True)
    for sheet_name in ('tasks-database.sheet', 'subtasks-database.sheet', 'logs-database.sheet'):
        shutil.copy2(template / sheet_name, target / sheet_name)
    return target


def seed_year_fixture(base_dir: Path, year: str) -> None:
    sys.path.insert(0, str(SCRIPTS_DIR))
    try:
        from workload_intake_common import LOG_HEADERS, SUBTASK_HEADERS, TASK_HEADERS, write_rows
        from workload_sheet_utils import read_sheet_payload
    finally:
        sys.path.pop(0)

    rows_by_sheet = {
        'tasks-database.sheet': (
            TASK_HEADERS,
            [
                {
                    'task_id': f'{year}-BASE-001',
                    'title': f'{year} Base Task',
                    'priority': 'Medium',
                    'status': 'Planning',
                    'estimated_start_date': f'{year}-01-01',
                    'estimated_end_date': f'{year}-01-31',
                    'actual_start_date': '',
                    'actual_end_date': '',
                    'project': 'Fixture',
                }
            ],
        ),
        'subtasks-database.sheet': (
            SUBTASK_HEADERS,
            [
                {
                    'subtask_id': f'{year}-BASE-001-A',
                    'task_id': f'{year}-BASE-001',
                    'title': f'{year} Base Subtask',
                    'category': 'Fixture',
                    'priority': 'Medium',
                    'status': 'Planning',
                    'estimated_start_date': f'{year}-01-01',
                    'estimated_end_date': f'{year}-01-15',
                    'actual_start_date': '',
                    'actual_end_date': '',
                    'estimated_hours': 8,
                    'actual_hours': '',
                    'related_party': '[QA]',
                    'progress_percent': 0,
                }
            ],
        ),
        'logs-database.sheet': (
            LOG_HEADERS,
            [
                {
                    'log_id': f'{year}-BASE-001-A-001',
                    'subtask_id': f'{year}-BASE-001-A',
                    'date': f'{year}-01-02',
                    'worktime': 1,
                    'summary': f'{year} base log',
                }
            ],
        ),
    }

    for sheet_name, (headers, rows) in rows_by_sheet.items():
        path = base_dir / year / sheet_name
        payload = read_sheet_payload(path)
        write_rows(path, payload, headers, rows)


def run_cli(script_name: str, *args: str) -> subprocess.CompletedProcess[str]:
    script_path = SCRIPTS_DIR / script_name
    command = [sys.executable, str(script_path), *args]
    return subprocess.run(
        command,
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=False,
    )


def read_rows(base_dir: Path, year: str, sheet_name: str):
    sys.path.insert(0, str(SCRIPTS_DIR))
    try:
        from workload_sheet_utils import read_sheet_payload, rows_as_dicts
    finally:
        sys.path.pop(0)
    payload = read_sheet_payload(base_dir / year / sheet_name)
    return rows_as_dicts(payload)


class WorkloadIntakeCliTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.base_dir = Path(self.temp_dir.name)
        copy_year_fixture(self.base_dir, '2025')
        copy_year_fixture(self.base_dir, '2026')
        seed_year_fixture(self.base_dir, '2025')
        seed_year_fixture(self.base_dir, '2026')

    def tearDown(self) -> None:
        self.temp_dir.cleanup()

    def test_create_and_update_task_in_selected_year_only(self) -> None:
        create = run_cli(
            'workload_upsert_task.py',
            '--base-dir', str(self.base_dir),
            '--year', '2025',
            '--mode', 'create',
            '--id', '2025-HUB-900',
            '--title', 'Hub Created Task',
            '--priority', 'Medium',
            '--status', 'Planning',
            '--estimated-start-date', '2025-06-18',
            '--estimated-end-date', '2025-06-25',
            '--project', 'Ops',
            '--json',
        )
        self.assertEqual(create.returncode, 0, msg=create.stderr or create.stdout)

        update = run_cli(
            'workload_upsert_task.py',
            '--base-dir', str(self.base_dir),
            '--year', '2025',
            '--mode', 'update',
            '--id', '2025-HUB-900',
            '--title', 'Hub Updated Task',
            '--status', 'In Progress',
            '--json',
        )
        self.assertEqual(update.returncode, 0, msg=update.stderr or update.stdout)

        rows_2025 = read_rows(self.base_dir, '2025', 'tasks-database.sheet')
        rows_2026 = read_rows(self.base_dir, '2026', 'tasks-database.sheet')
        record = next((row for row in rows_2025 if row.get('task_id') == '2025-HUB-900'), None)
        self.assertIsNotNone(record)
        self.assertEqual(record['title'], 'Hub Updated Task')
        self.assertEqual(record['status'], 'In Progress')
        self.assertEqual(record['priority'], 'Medium')
        self.assertFalse(any(row.get('task_id') == '2025-HUB-900' for row in rows_2026))

    def test_create_task_bootstraps_missing_year_sheet(self) -> None:
        empty_year = self.base_dir / '2027'
        empty_year.mkdir()

        create = run_cli(
            'workload_upsert_task.py',
            '--base-dir', str(self.base_dir),
            '--year', '2027',
            '--mode', 'create',
            '--id', '2027-01-001',
            '--title', 'First 2027 Task',
            '--priority', 'High',
            '--status', 'Planning',
            '--estimated-start-date', '2027-01-02',
            '--estimated-end-date', '2027-01-05',
            '--project', 'Ops',
            '--json',
        )

        self.assertEqual(create.returncode, 0, msg=create.stderr or create.stdout)
        rows = read_rows(self.base_dir, '2027', 'tasks-database.sheet')
        record = next((row for row in rows if row.get('task_id') == '2027-01-001'), None)
        self.assertIsNotNone(record)
        self.assertEqual(record['title'], 'First 2027 Task')

    def test_create_task_bootstraps_missing_year_directory(self) -> None:
        create = run_cli(
            'workload_upsert_task.py',
            '--base-dir', str(self.base_dir),
            '--year', '2028',
            '--mode', 'create',
            '--id', '2028-01-001',
            '--title', 'First 2028 Task',
            '--priority', 'High',
            '--status', 'Planning',
            '--estimated-start-date', '2028-01-02',
            '--estimated-end-date', '2028-01-05',
            '--project', 'Ops',
            '--json',
        )

        self.assertEqual(create.returncode, 0, msg=create.stderr or create.stdout)
        rows = read_rows(self.base_dir, '2028', 'tasks-database.sheet')
        self.assertTrue(any(row.get('task_id') == '2028-01-001' for row in rows))

    def test_create_subtask_accepts_cross_year_parent_task(self) -> None:
        create = run_cli(
            'workload_upsert_subtask.py',
            '--base-dir', str(self.base_dir),
            '--year', '2025',
            '--mode', 'create',
            '--id', '2025-X-001-A',
            '--task-id', '2026-BASE-001',
            '--title', 'Cross Year Subtask',
            '--category', 'Ops',
            '--priority', 'Medium',
            '--status', 'Planning',
            '--estimated-start-date', '2025-02-01',
            '--estimated-end-date', '2025-02-03',
            '--estimated-hours', '3',
            '--related-party', '[Ops]',
            '--progress-percent', '0',
            '--json',
        )

        self.assertEqual(create.returncode, 0, msg=create.stderr or create.stdout)
        rows = read_rows(self.base_dir, '2025', 'subtasks-database.sheet')
        self.assertTrue(any(row.get('subtask_id') == '2025-X-001-A' for row in rows))

    def test_create_log_accepts_cross_year_parent_subtask(self) -> None:
        create = run_cli(
            'workload_upsert_log.py',
            '--base-dir', str(self.base_dir),
            '--year', '2025',
            '--mode', 'create',
            '--id', '2025-X-001-A-001',
            '--subtask-id', '2026-BASE-001-A',
            '--date', '2025-02-01',
            '--worktime', '1',
            '--summary', 'Cross year log',
            '--json',
        )

        self.assertEqual(create.returncode, 0, msg=create.stderr or create.stdout)
        rows = read_rows(self.base_dir, '2025', 'logs-database.sheet')
        self.assertTrue(any(row.get('log_id') == '2025-X-001-A-001' for row in rows))

    def test_list_tasks_returns_empty_for_missing_year_sheet(self) -> None:
        empty_year = self.base_dir / '2027'
        empty_year.mkdir()

        result = run_cli(
            'workload_list.py',
            '--base-dir', str(self.base_dir),
            '--year', '2027',
            '--type', 'tasks',
            '--json',
        )

        self.assertEqual(result.returncode, 0, msg=result.stderr or result.stdout)
        self.assertEqual(json.loads(result.stdout), [])

    def test_create_subtask_rejects_missing_parent_task(self) -> None:
        result = run_cli(
            'workload_upsert_subtask.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'create',
            '--id', '2026-HUB-404-A',
            '--task-id', '2026-HUB-404',
            '--title', 'Missing Parent Subtask',
            '--category', 'Ops',
            '--priority', 'Low',
            '--status', 'Planning',
            '--estimated-start-date', '2026-06-18',
            '--estimated-end-date', '2026-06-20',
            '--estimated-hours', '4',
            '--related-party', '[Ops]',
            '--progress-percent', '0',
            '--json',
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('missing parent task', (result.stderr + result.stdout).lower())

    def test_update_subtask_preserves_numeric_field_types(self) -> None:
        result = run_cli(
            'workload_upsert_subtask.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'update',
            '--id', '2026-BASE-001-A',
            '--estimated-hours', '33',
            '--actual-hours', '12.5',
            '--progress-percent', '38',
            '--json',
        )
        self.assertEqual(result.returncode, 0, msg=result.stderr or result.stdout)

        rows = read_rows(self.base_dir, '2026', 'subtasks-database.sheet')
        record = next(row for row in rows if row.get('subtask_id') == '2026-BASE-001-A')
        self.assertIsInstance(record['estimated_hours'], int)
        self.assertIsInstance(record['actual_hours'], float)
        self.assertIsInstance(record['progress_percent'], int)
        self.assertEqual(record['estimated_hours'], 33)
        self.assertEqual(record['actual_hours'], 12.5)
        self.assertEqual(record['progress_percent'], 38)

    def test_create_log_rejects_missing_parent_subtask(self) -> None:
        result = run_cli(
            'workload_upsert_log.py',
            '--base-dir', str(self.base_dir),
            '--year', '2025',
            '--mode', 'create',
            '--id', '2025-HUB-LOG-404',
            '--subtask-id', '2025-HUB-SUB-404',
            '--date', '2025-06-18',
            '--worktime', '1.5',
            '--summary', 'Should fail',
            '--json',
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('missing parent subtask', (result.stderr + result.stdout).lower())

    def test_update_log_changes_only_selected_fields(self) -> None:
        before = read_rows(self.base_dir, '2026', 'logs-database.sheet')
        original = next(row for row in before if row.get('log_id') == '2026-BASE-001-A-001')

        result = run_cli(
            'workload_upsert_log.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'update',
            '--id', '2026-BASE-001-A-001',
            '--date', '2025-01-05',
            '--worktime', '7',
            '--summary', 'Updated from hub',
            '--json',
        )
        self.assertEqual(result.returncode, 0, msg=result.stderr or result.stdout)

        after = read_rows(self.base_dir, '2026', 'logs-database.sheet')
        updated = next(row for row in after if row.get('log_id') == '2026-BASE-001-A-001')
        self.assertEqual(updated['subtask_id'], original['subtask_id'])
        self.assertEqual(updated['summary'], 'Updated from hub')
        self.assertEqual(updated['worktime'], 7)
        self.assertNotEqual(updated['date'], original['date'])

    def test_validator_passes_after_cross_year_intake_flow(self) -> None:
        create_task = run_cli(
            'workload_upsert_task.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'create',
            '--id', '2026-HUB-901',
            '--title', 'Validator Task',
            '--priority', 'High',
            '--status', 'Planning',
            '--estimated-start-date', '2026-06-18',
            '--estimated-end-date', '2026-06-30',
            '--project', 'Validation',
            '--json',
        )
        self.assertEqual(create_task.returncode, 0, msg=create_task.stderr or create_task.stdout)

        create_subtask = run_cli(
            'workload_upsert_subtask.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'create',
            '--id', '2026-HUB-901-A',
            '--task-id', '2026-HUB-901',
            '--title', 'Validator Subtask',
            '--category', 'Validation',
            '--priority', 'High',
            '--status', 'In Progress',
            '--estimated-start-date', '2026-06-18',
            '--estimated-end-date', '2026-06-21',
            '--actual-start-date', '2026-06-18',
            '--estimated-hours', '6',
            '--actual-hours', '2',
            '--related-party', '[QA]',
            '--progress-percent', '35',
            '--json',
        )
        self.assertEqual(create_subtask.returncode, 0, msg=create_subtask.stderr or create_subtask.stdout)

        create_log = run_cli(
            'workload_upsert_log.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
            '--mode', 'create',
            '--id', '2026-HUB-901-A-001',
            '--subtask-id', '2026-HUB-901-A',
            '--date', '2026-06-18',
            '--worktime', '2',
            '--summary', 'Validator log',
            '--json',
        )
        self.assertEqual(create_log.returncode, 0, msg=create_log.stderr or create_log.stdout)

        validate = run_cli(
            'workload_validate_three_sheet.py',
            '--base-dir', str(self.base_dir),
            '--year', '2026',
        )
        self.assertEqual(validate.returncode, 0, msg=validate.stderr or validate.stdout)
        self.assertIn('2026', validate.stdout)


if __name__ == '__main__':
    unittest.main()

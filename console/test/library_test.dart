import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';

class LibraryClient extends RelayClient {
  final rows = <RowData>[];
  int runs = 0;
  bool manual = false;
  bool paused = false;
  RowData? probe, save;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'dashboard') {
      return {
        'library': true,
        'manualEnter': true,
        'desktopApps': ['auto', 'msedge'],
        'desktopVideo': true,
        'taskVideo': true,
        'desktopRecording': false,
        'state': paused ? 'paused' : 'ready',
        'draftRecovery': true,
        'queued': 0,
        'history': 'ready',
        'rows': [],
      };
    }
    if (cmd == 'studio') {
      return {
        'names': ['orders'],
      };
    }
    if (cmd == 'desktop') {
      probe = input;
      return {'id': input!['id']};
    }
    if (cmd != 'library') throw StateError('Unexpected command $cmd');
    switch (input!['op']) {
      case 'list':
        return {
          'items': [...rows],
        };
      case 'save':
        save = input;
        final row = {
          'id': 'a' * 24,
          'version': (input['version'] ?? 0) + 1,
          'task': input['task'],
        };
        rows
          ..clear()
          ..add(row);
        return row;
      case 'delete':
        rows.clear();
        return {'deleted': true};
      case 'run':
        manual = input['manualEnter'] == true;
        runs++;
        return {'id': 'run-$runs', 'recordId': 'abc', 'state': 'review'};
      default:
        throw StateError('op');
    }
  }
}

void main() {
  for (final width in [554.0, 1192.0]) {
    testWidgets('save desktop, reopen, edit schedule, run, delete at $width', (
      t,
    ) async {
      t.view.physicalSize = Size(width, width < 600 ? 468 : 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final client = LibraryClient();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await tap(find.text('新建任务'));
      expect(find.text('文字问答'), findsNothing);
      expect(find.text('本次手动按回车'), findsNothing);
      await t.enterText(find.byType(TextField).first, '打开计算器');
      await t.pumpAndSettle();
      await tap(find.text('录制此任务的桌面操作'));
      await tap(find.text('定时运行'));
      await tap(find.text('允许外部触发'));
      await tap(find.text('仅保存'));
      expect(client.runs, 0);
      expect(client.rows.single['task']['record'], true);
      expect(client.rows.single['task']['recordMode'], 'task');
      expect(client.rows.single['task']['daily'], '09:00');
      expect(find.text('复制触发编号'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await tap(find.byIcon(Icons.bookmarks_outlined).first);
      await tap(find.byTooltip('编辑'));
      expect(find.textContaining('仅对此任务开启'), findsOneWidget);
      await tap(find.text('录制此任务的桌面操作'));
      await tap(find.text('定时运行'));
      await tap(find.text('仅保存'));
      expect(client.rows.single['version'], 2);
      expect(client.rows.single['task']['record'], false);
      expect(client.rows.single['task'].containsKey('recordMode'), false);
      expect(client.rows.single['task']['daily'], isNull);
      await tap(find.text('运行'));
      expect(find.text('本次手动按回车'), findsNothing);
      await tap(find.text('确认执行'));
      expect(client.manual, false);
      expect(client.rows.single['task'].containsKey('manualEnter'), false);
      expect(client.runs, 1);
      await tap(find.byTooltip('删除'));
      await tap(find.text('删除'));
      expect(client.rows, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('canvas is reusable as a plan', (t) async {
    final client = LibraryClient();
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('流程画布'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('保存流程'));
    await t.pumpAndSettle();
    await t.tap(find.text('保存到任务库'));
    await t.pumpAndSettle();
    expect(client.rows.single['task']['nodes'], hasLength(4));
    expect(client.runs, 0);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.bookmarks_outlined).first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('编辑'));
    await t.pumpAndSettle();
    expect(find.text('工单优先级'), findsWidgets);
    expect(client.runs, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('reuse canvas as independent scheduled plan', (t) async {
    final client = LibraryClient();
    Future<void> tap(String label) async {
      final f = find.text(label).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    final nodes = [
      {
        'id': 1,
        'kind': 'desktop',
        'name': '计算',
        'prompt': '本地测试',
        'x': 25.0,
        'y': 120.0,
      },
    ];
    client.rows.add({
      'id': 'b' * 24,
      'version': 4,
      'task': {
        'name': '原流程',
        'nodes': nodes,
        'record': false,
        'external': true,
        'daily': '12:30',
      },
    });
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await tap('新建任务');
    await tap('流程任务');
    await tap('原流程');
    await tap('保存为任务');
    expect(find.text('原流程 · 副本'), findsOneWidget);
    expect(find.text('12:30'), findsNothing);
    await tap('定时运行');
    await tap('周一至周五');
    await tap('添加时间');
    await tap('确定');
    await tap('保存到任务库');
    expect(client.save!.containsKey('id'), false);
    final task = client.save!['task'];
    expect(task['external'], false);
    expect(task['schedule'], {
      'days': [1, 2, 3, 4, 5],
      'times': ['09:00', '10:00'],
    });
    expect(task['nodes'].single['prompt'], '本地测试');
    expect(task['nodes'].single['x'], 25);
    expect(client.runs, 0);
    await tap('查看任务库');
    expect(find.text('原流程 · 副本'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('recover saved text while paused without running the plan', (
    t,
  ) async {
    final client = LibraryClient()..paused = true;
    client.rows.add({
      'task': {'name': '原任务', 'app': 'msedge', 'prompt': '核对示例'},
    });
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.tune_rounded).first);
    await t.pumpAndSettle();
    for (final label in ['核对草稿', '原任务', '核对并清理']) {
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(client.probe?['probe'], 'recover');
    expect(client.probe?['app'], 'msedge');
    expect(client.probe?['prompt'], '核对示例');
    expect(client.runs, 0);
    await t.pumpWidget(const SizedBox());
  });
  test('schedule preview matches ISO weekdays and strictly future times', () {
    final plan = PlanSchedule({
      'schedule': {
        'days': [1, 5],
        'times': ['17:30', '09:00'],
      },
    });
    expect(
      plan.next(DateTime(2026, 12, 18, 9)),
      DateTime(2026, 12, 18, 17, 30),
    );
    expect(
      plan.next(DateTime(2026, 12, 18, 17, 30)),
      DateTime(2026, 12, 21, 9),
    );
    plan.days.clear();
    expect(plan.valid, false);
  });

  test(
    'interval preview and round trip preserve start day across midnight',
    () {
      final plan = PlanSchedule(null)
        ..enabled = true
        ..days = {1}
        ..interval = true
        ..start = '23:50'
        ..end = '00:10';
      expect(plan.next(DateTime(2026, 12, 21, 23, 55)), DateTime(2026, 12, 22));
      final saved = PlanSchedule(plan.data);
      expect(
        saved.next(DateTime(2026, 12, 22, 0, 5)),
        DateTime(2026, 12, 22, 0, 10),
      );
      expect(
        saved.next(DateTime(2026, 12, 22, 0, 10)),
        DateTime(2026, 12, 28, 23, 50),
      );
      expect(saved.summary, contains('次日'));
      saved.end = saved.start;
      expect(saved.valid, false);
      expect(saved.next(DateTime.now()), isNull);
    },
  );
  testWidgets(
    'interval presets, custom minutes and fixed times share one editor',
    (t) async {
      final plan = PlanSchedule(null)..enabled = true;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 380,
              child: StatefulBuilder(
                builder: (_, update) =>
                    SchedulePanel(plan, () => update(() {}), false),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('间隔循环');
      await tap('周一至周五');
      for (final m in [10, 30, 5]) {
        await tap('$m 分钟');
        expect(plan.data['schedule']['intervalMinutes'], m);
        expect(find.text('$m 分钟'), findsOneWidget);
      }
      await t.enterText(find.byType(TextField), '0');
      await t.pumpAndSettle();
      expect(plan.valid, false);
      await t.enterText(find.byType(TextField), '17');
      await t.pumpAndSettle();
      expect(plan.data['schedule'], {
        'days': [1, 2, 3, 4, 5],
        'intervalMinutes': 17,
        'start': '09:00',
        'end': '18:00',
      });
      await tap('固定时间');
      expect(plan.data['schedule']['times'], ['09:00']);
      await tap('间隔循环');
      expect(plan.minutes, 17);
      expect(t.takeException(), isNull);
    },
  );
  test('library errors expose codes without raw stderr or unsafe retries', () {
    expect(
      planError(relayError('library', 'RELAY_ERROR http_413')),
      contains('128 KiB'),
    );
    expect(
      planError(relayError('library', 'RELAY_ERROR http_400 invalid_graph')),
      contains('invalid_graph'),
    );
    expect(
      planError(relayError('library', 'RELAY_ERROR ipc_timeout')),
      contains('ipc_timeout'),
    );
    expect(
      planError(relayError('library', 'private prompt')),
      isNot(contains('private')),
    );
  });
}

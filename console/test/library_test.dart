import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';

class LibraryClient extends RelayClient {
  final rows = <RowData>[];
  int runs = 0;
  bool manual = false;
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
        'state': 'ready',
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
    if (cmd != 'library') throw StateError('Unexpected command $cmd');
    switch (input!['op']) {
      case 'list':
        return {
          'items': [...rows],
        };
      case 'save':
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
      await t.enterText(find.byType(TextField).first, '打开计算器');
      await t.pumpAndSettle();
      await tap(find.text('录制此任务的桌面操作'));
      await tap(find.text('每天定时运行'));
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
      await tap(find.text('每天定时运行'));
      await tap(find.text('仅保存'));
      expect(client.rows.single['version'], 2);
      expect(client.rows.single['task']['record'], false);
      expect(client.rows.single['task'].containsKey('recordMode'), false);
      expect(client.rows.single['task']['daily'], isNull);
      await tap(find.text('运行'));
      await tap(find.text('本次手动按回车'));
      await tap(find.text('确认执行'));
      expect(client.manual, true);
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
}

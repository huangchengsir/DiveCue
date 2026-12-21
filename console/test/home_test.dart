import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/client.dart';

class Mock extends RelayClient {
  final commands = <String>[];
  final RowData data = {
    'state': 'paused',
    'history': 'error',
    'historyIssue': 'EBUSY',
    'failure': 'history_write_failed',
    'requests': 1,
    'workerPid': 42,
    'queued': 1,
    'skydive': true,
    'recording': true,
    'encoder': true,
    'rows': [
      {
        'id': 'ws-1',
        'state': 'verified',
        'key': 'abc',
        'channel': 'WebSocket',
        'stepCount': 2,
        'created': 1000,
        'events': [
          {'state': 'verified', 'at': 1100},
        ],
      },
    ],
    'queue': [
      {'id': 'ws-2', 'recordId': 'xyz'},
    ],
  };
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'control') {
      commands.add(input!['action']);
      data.addAll({'state': 'ready', 'history': 'ready', 'failure': null});
    }
    if (cmd == 'submit-ui') commands.add(input!['prompt']);
    if (cmd.startsWith('get ')) return {'recordId': 'abc', 'text': '本次回答'};
    return Map.of(data);
  }
}

void main() {
  for (final w in [600, 850, 1192]) {
    testWidgets('dashboard navigation and recovery at $w', (tester) async {
      tester.view.physicalSize = Size(w.toDouble(), 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final mock = Mock();
      await tester.pumpWidget(ConsoleApp(client: mock));
      await tester.pumpAndSettle();
      expect(find.text('派发已暂停'), findsOneWidget);
      await tester.tap(find.text('恢复派发'));
      await tester.pumpAndSettle();
      expect(mock.commands, ['resume']);
      expect(find.text('服务就绪'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.layers_outlined).first);
      await tester.pumpAndSettle();
      expect(find.text('ws-2'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.history_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ws-1'));
      await tester.pumpAndSettle();
      expect(find.text('本次回答'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('交互桌面'), findsOneWidget);
      await tester.tap(find.text('新建任务'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '你好');
      await tester.pump();
      await tester.tap(find.text('确认派发'));
      await tester.pumpAndSettle();
      expect(mock.commands.last, '你好');
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('small desktop still exposes tools and task confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(554, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final mock = Mock()..data['state'] = 'ready';
    await tester.pumpWidget(ConsoleApp(client: mock));
    await tester.pumpAndSettle();
    expect(find.byTooltip('接口与编排'), findsOneWidget);
    await tester.tap(find.text('新建任务'));
    await tester.pumpAndSettle();
    expect(find.text('确认派发').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('legacy services cannot be controlled', (tester) async {
    final mock = Mock();
    mock.data['legacy'] = true;
    await tester.pumpWidget(ConsoleApp(client: mock));
    await tester.pumpAndSettle();
    expect(find.textContaining('旧版因记录'), findsOneWidget);
    expect(find.text('恢复派发'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}

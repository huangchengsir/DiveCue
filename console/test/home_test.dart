import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/client.dart';

class Mock extends RelayClient {
  final commands = <String>[];
  RowData? desktopJob;
  @override
  Future<void> launchNet10() async {
    commands.add('start-net10');
  }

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
    if (cmd == 'check-net10') {
      commands.add(cmd);
      return {'ok': true, 'code': 0};
    }
    if (cmd == 'control') {
      commands.add(input!['action']);
      data.addAll({'state': 'ready', 'history': 'ready', 'failure': null});
    }
    if (cmd == 'desktop') commands.add(input!['prompt'] ?? input['probe']);
    if (cmd == 'desktop') desktopJob = input;
    if (cmd.startsWith('get ')) return {'recordId': 'abc', 'text': '本次回答'};
    return Map.of(data);
  }
}

void main() {
  test(
    'runtime failures distinguish slow startup, missing files and early exit',
    () {
      String message(int code) =>
          runtimeCheckMessage({'ok': false, 'code': code});
      expect(message(6), isNot(contains('解压')));
      expect(message(10), contains('解压'));
      expect(message(12), contains('等待连接'));
      expect(message(13), contains('首次回复'));
      expect(message(14), contains('后续通信'));
      expect(message(-2146233082), contains('0x80131506'));
      expect(message(-2146233082), contains('执行引擎'));
      expect(message(-532462766), contains('0xE0434352'));
    },
  );
  testWidgets('net10 check never dispatches and launch requires confirmation', (
    t,
  ) async {
    final mock = Mock();
    mock.data.addAll({
      'state': 'offline',
      'net10Available': true,
      'queue': [],
      'queued': 0,
    });
    await t.pumpWidget(ConsoleApp(client: mock));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.tune_rounded).first);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('运行自检'));
    await t.tap(find.text('运行自检'));
    await t.pumpAndSettle();
    expect(find.text('通信 3/3 通过 · 未测试按键'), findsOneWidget);
    await t.ensureVisible(find.text('用 .NET 10 启动'));
    await t.tap(find.text('用 .NET 10 启动'));
    await t.pumpAndSettle();
    expect(find.textContaining('dotnet.exe'), findsWidgets);
    expect(find.textContaining('DiveCueWorker.dll'), findsOneWidget);
    expect(mock.commands, ['check-net10']);
    await t.tap(find.text('启动测试进程'));
    await t.pumpAndSettle();
    expect(mock.commands, ['check-net10', 'start-net10']);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'notepad comparison requires confirmation and sends a fixed diagnostic',
    (t) async {
      final mock = Mock();
      mock.data.addAll({
        'state': 'ready',
        'history': 'ready',
        'failure': null,
        'queued': 0,
        'queue': [],
        'inputProbe': true,
      });
      await t.pumpWidget(ConsoleApp(client: mock));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.tune_rounded).first);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('开始对照'));
      await t.tap(find.text('开始对照'));
      await t.pumpAndSettle();
      expect(mock.commands, isEmpty);
      await t.tap(find.widgetWithText(FilledButton, '开始对照'));
      await t.pumpAndSettle();
      expect(mock.commands, ['notepad']);
      expect(
        mock.desktopJob!.keys,
        unorderedEquals(['id', 'action', 'app', 'probe']),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('desktop lets Skydive choose apps by default', (t) async {
    final mock = Mock();
    mock.data.addAll({
      'desktopApps': ['auto', 'msedge'],
      'desktopVideo': true,
      'desktopRecording': true,
      'state': 'ready',
      'history': 'ready',
      'failure': null,
      'queued': 0,
      'queue': [],
    });
    await t.pumpWidget(ConsoleApp(client: mock));
    await t.pumpAndSettle();
    await t.tap(find.text('新建任务'));
    await t.pumpAndSettle();
    expect(find.text('文字问答'), findsNothing);
    await t.pumpAndSettle();
    expect(find.text('自动选择应用'), findsOneWidget);
    expect(find.text('仅 Edge'), findsOneWidget);
    await t.tap(find.text('仅 Edge'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    await t.tap(find.text('自动选择应用'));
    await t.pumpAndSettle();
    expect(
      t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      true,
    );
    await t.ensureVisible(find.text('录制本次桌面操作'));
    await t.tap(find.text('录制本次桌面操作'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await t.enterText(find.byType(TextField), '打开计算器和记事本');
    await t.pumpAndSettle();
    await t.tap(find.text('交给 Skydive 执行'));
    await t.pumpAndSettle();
    expect(mock.desktopJob?['app'], 'auto');
    expect(mock.desktopJob?.containsKey('expected'), false);
    expect(mock.desktopJob?['record'], false);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'desktop execution uses the Edge control route without recording',
    (t) async {
      final mock = Mock();
      mock.data.addAll({
        'desktopApps': ['msedge'],
        'state': 'ready',
        'history': 'ready',
        'failure': null,
        'queued': 0,
        'queue': [],
      });
      await t.pumpWidget(ConsoleApp(client: mock));
      await t.pumpAndSettle();
      await t.tap(find.text('新建任务'));
      await t.pumpAndSettle();
      expect(find.text('文字问答'), findsNothing);
      await t.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      await t.enterText(find.byType(TextField).first, '打开项目主页');
      await t.enterText(find.byType(TextField).last, '项目名称');
      await t.pumpAndSettle();
      await t.tap(find.text('交给 Skydive 执行'));
      await t.pumpAndSettle();
      expect(mock.desktopJob?['action'], 'desktop');
      expect(mock.desktopJob?['expected'], '项目名称');
      expect(mock.desktopJob?['app'], 'msedge');
      expect(mock.desktopJob?.containsKey('record'), false);
      await t.pumpWidget(const SizedBox());
    },
  );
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
      await tester.tap(find.text('交给 Skydive 执行'));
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
    expect(find.text('交给 Skydive 执行').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Skydive loss blocks new tasks and preserves access to diagnostics',
    (t) async {
      t.view.physicalSize = const Size(554, 468);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final mock = Mock();
      mock.data.addAll({
        'state': 'paused',
        'history': 'ready',
        'failure': 'skydive_missing',
        'skydive': false,
        'skydiveStatus': 'missing',
        'canResume': false,
        'accepting': false,
      });
      await t.pumpWidget(ConsoleApp(client: mock));
      await t.pumpAndSettle();
      bool canSend() =>
          t
              .widget<FilledButton>(find.widgetWithText(FilledButton, '新建任务'))
              .onPressed !=
          null;
      expect(canSend(), false);
      expect(find.text('未检测到 Skydive'), findsOneWidget);
      expect(find.textContaining('保留 1 条等待任务'), findsOneWidget);
      expect(find.text('恢复派发'), findsNothing);
      mock.data['skydiveStatus'] = 'unknown';
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('Skydive 检测异常'), findsOneWidget);
      mock.data.addAll({
        'skydiveStatus': 'running',
        'skydive': true,
        'canResume': true,
      });
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('恢复派发'), findsOneWidget);
      expect(canSend(), false);
      expect(mock.commands, isEmpty);
      mock.data['accepting'] = true;
      await t.tap(find.text('恢复派发'));
      await t.pumpAndSettle();
      expect(mock.commands, ['resume']);
      expect(canSend(), true);
      expect(find.text('服务就绪'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'fallback process check prevents false ready on legacy dashboards',
    (t) async {
      final mock = Mock();
      mock.data.addAll({
        'state': 'ready',
        'history': 'ready',
        'failure': null,
        'skydive': false,
      });
      await t.pumpWidget(ConsoleApp(client: mock));
      await t.pumpAndSettle();
      expect(find.text('未检测到 Skydive'), findsOneWidget);
      expect(find.text('服务就绪'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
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

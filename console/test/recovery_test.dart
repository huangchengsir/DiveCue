import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';

import 'home_test.dart' show Mock;
import 'studio_test.dart' show StudioFixture;

class TextFixture extends Mock {
  TextFixture() {
    data['state'] = 'ready';
  }
  final ids = <String>[];
  String? refusal;
  final played = <String>[];
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd.startsWith('play ')) played.add(cmd);
    if (cmd == 'desktop') {
      ids.add(input!['id']);
      if (refusal != null) throw relayError(cmd, 'RELAY_ERROR $refusal');
    }
    return super.invoke(cmd, input);
  }
}

class WorkflowFixture extends StudioFixture {
  String failure = 'http_409 tool_changed';
  bool wrongRecord = false;
  bool missing = false;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'dashboard' && missing) {
      return {
        'state': 'paused',
        'skydiveStatus': 'missing',
        'accepting': false,
      };
    }
    final data = await super.invoke(cmd, input);
    if (cmd == 'desktop') {
      if (failure.isNotEmpty) throw relayError(cmd, 'RELAY_ERROR $failure');
      data['recordId'] = 'key-a';
    }
    if (cmd.startsWith('get ')) {
      data['recordId'] = wrongRecord ? 'key-b' : 'key-a';
    }
    return data;
  }
}

Future<void> tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> startFlow(WidgetTester t, WorkflowFixture client) async {
  await t.pumpWidget(ConsoleApp(client: client, studio: true));
  await t.pumpAndSettle();
  await tap(t, find.byTooltip('选择已保存查询'));
  await tap(t, find.widgetWithText(MenuItemButton, 'orders'));
  await tap(t, find.text('加入编排'));
  await t.enterText(find.widgetWithText(TextField, '任务说明'), '核对订单');
  await t.pumpAndSettle();
  await tap(t, find.text('运行编排'));
  await tap(t, find.text('确认派发'));
}

void main() {
  void mockPlayback(WidgetTester t, String clip) {
    const ch = MethodChannel('divecue/replay');
    bool first = true;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'open') {
        expect(call.arguments, clip);
        return 42;
      }
      if (call.method == 'frame') {
        if (!first) {
          return [
            ((call.arguments as List).last as int).clamp(0, 22000),
            22200,
            16 / 9,
          ];
        }
        first = false;
        return [
          ((call.arguments as List).last as int).clamp(0, 22000),
          22200,
          16 / 9,
          1,
          1,
          Uint8List.fromList([23, 100, 220, 255]),
        ];
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
  }

  test('classify only explicit refusals and validate the relay text limit', () {
    for (final reason in [
      'http_503 paused',
      'http_503 draining',
      'http_413',
      'http_422 tool_unavailable',
      'http_409 tool_changed',
      'http_429 queue_full',
    ]) {
      expect(
        relayError('desktop', 'RELAY_ERROR $reason\r\n'),
        isA<DispatchRejected>(),
      );
    }
    for (final reason in [
      'timeout',
      'offline',
      'http_502',
      'client_error',
      'http_503',
    ]) {
      expect(
        relayError('desktop', 'RELAY_ERROR $reason'),
        isNot(isA<DispatchRejected>()),
      );
    }
    expect(promptError('测试\n第二行\t😀'), isNull);
    expect(promptError('a\u200Bb'), isNotNull);
    expect(promptError('😀' * 251), isNotNull);
    expect(promptError('😀' * 250), isNull);
  });

  testWidgets(
    'text rejection keeps the draft and reuses its id on manual retry',
    (t) async {
      final client = TextFixture()..refusal = 'http_429 queue_full';
      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await tap(t, find.text('新建任务'));
      await t.enterText(find.byType(TextField), '测试内容');
      await t.pump();
      await tap(t, find.text('交给 Skydive 执行'));
      expect(find.textContaining('等待队列已满'), findsOneWidget);
      expect(find.text('测试内容'), findsOneWidget);
      client.refusal = null;
      await tap(t, find.text('交给 Skydive 执行'));
      expect(client.ids.length, 2);
      expect(client.ids.toSet().length, 1);
      expect(find.text('等待队列'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unknown text submission opens its history filter without resending',
    (t) async {
      final client = TextFixture()..refusal = 'timeout';
      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await tap(t, find.text('新建任务'));
      await t.enterText(find.byType(TextField), '任务');
      await t.pump();
      await tap(t, find.text('交给 Skydive 执行'));
      await t.pump(const Duration(seconds: 3));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        client.ids.single,
      );
      expect(find.text('匹配 0 / 1 条'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'offline Skydive prevents workflow submission before the dialog',
    (t) async {
      final client = WorkflowFixture()..missing = true;
      await t.pumpWidget(ConsoleApp(client: client, studio: true));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('选择已保存查询'));
      await tap(t, find.widgetWithText(MenuItemButton, 'orders'));
      await tap(t, find.text('加入编排'));
      await t.enterText(find.widgetWithText(TextField, '任务说明'), '测试');
      await t.pumpAndSettle();
      await tap(t, find.text('运行编排'));
      expect(find.textContaining('未检测到 Skydive'), findsOneWidget);
      expect(find.text('确认派发'), findsNothing);
      expect(client.submissions, isEmpty);
    },
  );
  testWidgets('refused workflow allows correction and manual dispatch', (
    t,
  ) async {
    final client = WorkflowFixture();
    await startFlow(t, client);
    expect(find.textContaining('查询配置已变更'), findsOneWidget);
    expect(find.text('按原编号查询'), findsNothing);
    expect(client.polls, 0);
    client.failure = '';
    await tap(t, find.text('运行编排'));
    await tap(t, find.text('确认派发'));
    expect(find.text('结果已核对'), findsOneWidget);
    expect(client.submissions.length, 2);
  });

  testWidgets(
    'lost acknowledgement permits lookup without duplicate dispatch',
    (t) async {
      final client = WorkflowFixture()..failure = 'timeout';
      await startFlow(t, client);
      expect(find.text('派发待确认'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '运行编排'))
            .onPressed,
        isNull,
      );
      await tap(t, find.text('按原编号查询'));
      expect(find.text('结果已核对'), findsOneWidget);
      expect(client.submissions.length, 1);
    },
  );

  testWidgets(
    'reject a different record and require confirmation to stop tracking',
    (t) async {
      final client = WorkflowFixture()
        ..failure = ''
        ..wrongRecord = true;
      await startFlow(t, client);
      expect(find.textContaining('回执与原任务不匹配'), findsOneWidget);
      expect(find.text('结果已核对'), findsNothing);
      await tap(t, find.text('停止跟踪'));
      await tap(t, find.text('取消'));
      expect(find.text('按原编号查询'), findsOneWidget);
      await tap(t, find.text('停止跟踪'));
      await tap(t, find.text('停止跟踪').last);
      expect(find.text('按原编号查询'), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '运行编排'))
            .onPressed,
        isNotNull,
      );
      expect(client.submissions.length, 1);
    },
  );

  testWidgets(
    'incomplete Enter shows the event count without claiming success',
    (t) async {
      final client = TextFixture();
      client.data['rows'] = [
        {
          'id': 'key-fail',
          'action': 'desktop',
          'state': 'unverified',
          'reason': 'enter_failed',
          'workerPid': 222,
          'processInfo': {
            'sender': {
              'pid': 222,
              'integrityLevel': 'High',
              'integrityRid': 12288,
              'workerPidMatch': true,
              'tokenElevation': true,
              'tokenUIAccess': false,
              'prompt': 'private',
            },
          },
          'attempted': true,
          'submitted': false,
          'working': false,
          'input': {'mode': 'vk', 'inserted': 1, 'win32': 0},
          'delivery': [
            {
              'stage': 'enter_vk',
              'ms': 800,
              'inserted': 1,
              'win32': 0,
              'prompt': 'private',
            },
          ],
        },
      ];
      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await tap(t, find.byIcon(Icons.history_rounded).first);
      await tap(t, find.text('key-fail'));
      expect(find.textContaining('Windows 接收 1/2'), findsOneWidget);
      expect(find.textContaining('请勿重发'), findsOneWidget);
      expect(find.text('复制发送诊断'), findsOneWidget);
      final report = deliveryReport(client.data['rows'][0]);
      expect(report, contains('enter_vk'));
      expect(report, contains('workerPidMatch'));
      expect(report, contains('tokenUIAccess'));
      expect(find.textContaining('实际按键进程'), findsOneWidget);
      expect(report, isNot(contains('private')));
      expect(report, isNot(contains('key-fail')));
      expect(client.ids, isEmpty);
      expect(
        inputDiagnostic({
          'input': {'mode': 'scan', 'inserted': 0, 'win32': 5},
        }),
        contains('扫描码 · Win32 5'),
      );
      expect(inputDiagnostic({'reason': 'enter_failed'}), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('review desktop video from history without resubmitting', (
    t,
  ) async {
    final client = TextFixture();
    const clip = '12345678901234567890123456789012.mp4';
    client.data['rows'] = [
      {
        'id': 'desktop-clip',
        'action': 'desktop',
        'state': 'review',
        'video': clip,
      },
    ];
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await tap(t, find.byIcon(Icons.history_rounded).first);
    await tap(t, find.text('有录像'));
    await tap(t, find.text('desktop-clip'));
    mockPlayback(t, clip);
    await t.tap(find.text('播放桌面录像'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 150));
    for (
      int i = 0;
      i < 20 && find.byKey(const ValueKey('replayImage')).evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 70));
    }
    expect(client.played, isEmpty);
    expect(find.byKey(const ValueKey('replayImage')), findsOneWidget);
    await t.tap(find.byTooltip('暂停'));
    await t.pumpAndSettle();
    expect(find.byTooltip('播放'), findsOneWidget);
    await t.tap(find.byTooltip('前进 5 秒'));
    await t.pumpAndSettle();
    expect(
      t.widget<Slider>(find.byType(Slider)).value,
      greaterThanOrEqualTo(5000),
    );
    await t.tap(find.byTooltip('放大'));
    await t.pumpAndSettle();
    expect(find.byTooltip('还原'), findsOneWidget);
    await t.tap(find.byTooltip('关闭回放'));
    await t.pumpAndSettle();
    expect(client.desktopJob, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('play only the selected local recording', (t) async {
    final client = TextFixture();
    const clip = '12345678901234567890123456789012.mp4';
    client.data['rows'] = [
      {'id': 'invalid', 'state': 'cancelled', 'video': '../other.mp4'},
      {'id': 'wanted', 'state': 'cancelled', 'video': clip},
    ];
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await tap(t, find.byIcon(Icons.history_rounded).first);
    await tap(t, find.text('invalid'));
    expect(find.text('播放录像'), findsNothing);
    await tap(t, find.text('关闭'));
    await tap(t, find.text('wanted'));
    mockPlayback(t, clip);
    await t.tap(find.text('播放录像'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 150));
    expect(client.played, isEmpty);
    expect(find.byType(ReplayView), findsOneWidget);
    await t.tap(find.byTooltip('关闭回放'));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('history filters compose, reset and lazily render 200 records', (
    t,
  ) async {
    t.view.physicalSize = const Size(554, 468);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final client = TextFixture();
    client.data['rows'] = [
      {
        'id': 'first',
        'state': 'verified',
        'video': 'clip.mp4',
        'events': [
          {
            'step': {'name': 'parcel', 'tool': 'shipping', 'state': 'failed'},
          },
        ],
      },
      for (var i = 1; i < 200; i++)
        {'id': 'task-$i', 'state': 'cancelled', 'events': []},
    ];
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await tap(t, find.text('已核验').first);
    expect(find.text('匹配 1 / 200 条'), findsOneWidget);
    await tap(t, find.text('有录像'));
    await tap(t, find.text('需处理'));
    for (final term in ['SHIPPING', 'parcel', 'null']) {
      await t.enterText(find.byType(TextField), term);
      await t.pumpAndSettle();
      expect(
        find.text('first'),
        term == 'null' ? findsNothing : findsOneWidget,
      );
    }
    await tap(t, find.text('重置筛选'));
    expect(find.text('共 200 条记录'), findsOneWidget);
    expect(find.text('task-199'), findsNothing);
    expect(find.text('task-1'), findsOneWidget);
    await t.drag(find.byType(ListView), const Offset(0, -650));
    await t.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    await t.enterText(find.byType(TextField), 'first');
    await t.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('first')),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });
}

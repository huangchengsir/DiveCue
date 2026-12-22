import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/sequence.dart';

class Fixture extends RelayClient {
  final jobs = <RowData>[];
  final answers = ['21', '42'];
  bool wrong = false;
  bool disconnected = false;
  RowData? failure;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'dashboard') {
      return {
        'state': 'ready',
        'sessionDisconnected': disconnected,
        'queued': 0,
        'desktopApps': ['auto'],
        'desktopVideo': true,
        'history': 'ready',
        'rows': [],
      };
    }
    if (input != null) {
      jobs.add(input);
      return {'id': input['id'], 'recordId': 'ref', 'state': 'queued'};
    }
    final job = jobs.last;
    final text = job['action'] == 'ask';
    return {
      'id': job['id'],
      'recordId': wrong ? 'wrong' : 'ref',
      'state': text ? 'verified' : 'review',
      'verified': text,
      if (text) 'text': answers.removeAt(0),
      ...?failure,
    };
  }
}

void main() {
  Sequence make(Fixture f, TaskFlow flow) => Sequence(
    f,
    flow,
    screen: true,
    panel: false,
    interval: Duration.zero,
    event: (_, _, _, _) {},
  );
  test(
    'use earlier reply, gate a fixed desktop instruction, halt at review',
    () async {
      final f = Fixture();
      final flow = TaskFlow([
        FlowNode(1, FlowKind.ask, 'one', prompt: '3*7', next: 2),
        FlowNode(2, FlowKind.ask, 'two', prompt: 'double', input: 1, next: 3),
        FlowNode(
          3,
          FlowKind.condition,
          'gate',
          rules: [
            FlowRule(2, value: '42'),
            FlowRule(1, op: Comparison.min, value: '20'),
          ],
          next: 4,
        ),
        FlowNode(4, FlowKind.desktop, 'action', prompt: 'fixed'),
      ]);
      final seq = make(f, flow);
      flow.nodes.last.prompt = 'changed after confirmation';
      expect(await seq.run(), contains('核对桌面'));
      expect(f.jobs.length, 3);
      expect(f.jobs[1]['prompt'], contains('21'));
      expect(f.jobs.last['prompt'], 'fixed');
      expect(f.jobs.last['action'], 'desktop');
      expect(f.jobs.first['record'], false);
      expect(f.jobs.last.containsKey('record'), false);
      await expectLater(seq.run(), throwsStateError);
      flow.nodes.last.input = 1;
      expect(flow.validate(), isNotNull);
    },
  );
  test('AND and OR route exactly one branch, permit a terminal edge', () async {
    for (final all in [true, false]) {
      final f = Fixture(), g = TaskFlow.example();
      g.nodes[1]
        ..all = all
        ..rules.add(FlowRule(1, value: '0'));
      expect(await make(f, g).run(), contains('跳过 1'));
      expect(f.jobs.length, 2);
      expect(f.jobs.last['prompt'], g.nodes[all ? 3 : 2].prompt);
    }
    final f = Fixture(), g = TaskFlow.example();
    g.nodes.removeLast();
    g.nodes[1]
      ..otherwise = null
      ..rules.first.value = '30';
    expect(await make(f, g).run(), contains('跳过 1'));
    expect(f.jobs.length, 1);
  });
  test(
    'merges only see guaranteed sources, reject cycles and detached nodes',
    () {
      final g = TaskFlow.example();
      g.nodes.add(FlowNode(5, FlowKind.ask, 'merged', input: 3, prompt: 'x'));
      expect(g.validate(), contains('未接入'));
      g.nodes[2].next = g.nodes[3].next = 5;
      expect(g.validate(), contains('重新选择'));
      g.nodes.last.input = 1;
      expect(g.validate(), isNull);
      g.nodes.last.next = 2;
      expect(g.validate(), contains('循环'));
    },
  );
  test(
    'comparison trims, handles case and fails closed on invalid numbers',
    () async {
      final r = FlowRule(1, op: Comparison.contains, value: 'RED');
      expect(r.matches(' red flag ', false), true);
      expect(r.matches('red flag', true), false);
      r.op = Comparison.empty;
      expect(r.matches('  ', true), true);
      final f = Fixture()..answers[0] = 'NaN';
      expect(await make(f, TaskFlow.example()).run(), contains('有效数字'));
      expect(f.jobs.length, 1);
    },
  );
  test('nested AND and OR each visit just one branch then merge', () async {
    for (final (factor, branch, value) in [(7, 4, 42), (8, 5, 29), (4, 6, 9)]) {
      final f = Fixture();
      f.answers
        ..clear()
        ..addAll(['${factor * 3}', '$value', '${100 + factor * 3}']);
      final plan = TaskFlow.branchExample(factor);
      expect(await make(f, plan).run(), contains('执行完成'));
      expect(f.jobs.map((j) => j['id'].toString().split('-').last), [
        '1',
        '$branch',
        '7',
      ]);
      expect(f.jobs.last['prompt'], endsWith('\n${factor * 3}'));
    }
  });
  testWidgets('seven-node template loads without dispatch', (t) async {
    final f = Fixture(), draft = FlowDraft();
    await t.pumpWidget(
      MaterialApp(
        home: SequenceView(
          client: f,
          draft: draft,
          desktop: true,
          screen: false,
          panel: false,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('新建流程或载入示例'));
    await t.pumpAndSettle();
    await t.tap(find.text('七节点示例'));
    await t.pumpAndSettle();
    expect(draft.flow.nodes.length, 7);
    expect(draft.positions[6]!.dy, greaterThan(draft.positions[5]!.dy));
    expect(f.jobs, isEmpty);
  });
  test('stop on wrong receipt without replaying', () async {
    final f = Fixture()..wrong = true;
    expect(await make(f, TaskFlow.example()).run(), contains('未确认'));
    expect(f.jobs.length, 1);
  });
  test(
    'disconnected desktop stops before any request, preview remains local',
    () async {
      final f = Fixture()..disconnected = true;
      expect(await make(f, TaskFlow.example()).run(), contains('会话已断开'));
      expect(
        await make(f, TaskFlow.example()).run(preview: true),
        contains('预演完成'),
      );
      expect(f.jobs, isEmpty);
    },
  );
  test(
    'distinguish unavailable composer, submitted and uncertain requests',
    () async {
      for (final (attempted, submitted, label) in [
        (false, false, '未发送'),
        (true, true, '已发送，待核对'),
        (true, false, '结果未确认'),
      ]) {
        final f = Fixture()
          ..failure = {
            'state': 'unverified',
            'verified': false,
            'bridgeState': 'composer_not_open',
            'attempted': attempted,
            'submitted': submitted,
          };
        expect(await make(f, TaskFlow.example()).run(), contains(label));
        expect(f.jobs.length, 1);
      }
    },
  );
  testWidgets('new task opens a graph and simulates both routes locally', (
    t,
  ) async {
    final f = Fixture();
    await t.pumpWidget(ConsoleApp(client: f));
    await t.pumpAndSettle();
    await t.tap(find.text('新建任务'));
    await t.pumpAndSettle();
    await t.tap(find.text('多步骤任务'));
    await t.pumpAndSettle();
    expect(find.text('流程画布'), findsOneWidget);
    for (final value in ['9', '2']) {
      await t.tap(find.text('本地预演'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).last, value);
      await t.tap(find.text('预演路径'));
      await t.pumpAndSettle();
      expect(find.textContaining('预演完成'), findsOneWidget);
      expect(
        find.textContaining(value == '9' ? '通过  ·  #1' : '未通过  ·  #1'),
        findsOneWidget,
      );
    }
    expect(f.jobs, isEmpty);
    await t.tap(find.text('清除结果'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('添加规则'));
    await t.tap(find.text('添加规则'));
    await t.pumpAndSettle();
    expect(find.text('规则  2'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('流程画布'));
    await t.pumpAndSettle();
    expect(find.text('规则  2'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('small window exposes independent canvas and inspector', (
    t,
  ) async {
    t.view.physicalSize = const Size(554, 468);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ConsoleApp(client: Fixture()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('流程画布'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('展开属性'));
    await t.pumpAndSettle();
    expect(find.text('匹配方式'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('drag a node, add a task and wire to another card', (t) async {
    await t.binding.setSurfaceSize(const Size(1180, 740));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: SequenceView(
          client: Fixture(),
          screen: false,
          panel: false,
          desktop: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    final name = find.text('安排常规跟进').first;
    final p = t.getCenter(name);
    await t.drag(name, const Offset(-35, 52));
    await t.pumpAndSettle();
    expect(t.getCenter(name).dy, greaterThan(p.dy + 20));
    await t.tap(find.text('问答'));
    await t.pumpAndSettle();
    expect(find.text('新的问答'), findsWidgets);
    final port = find.byKey(const ValueKey('port-3-false'));
    final dest = t.getCenter(find.text('新的问答').first);
    await t.drag(port, dest - t.getCenter(port));
    await t.pumpAndSettle();
    expect(find.text('下一步  →  #5'), findsNWidgets(2));
    await t.tap(find.byTooltip('缩小'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('port-3-false')));
    await t.pumpAndSettle();
    await t.tap(name);
    await t.pumpAndSettle();
    expect(find.text('下一步  →  #4'), findsOneWidget);
    await t.tap(find.text('自动布局'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}

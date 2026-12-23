import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/sequence.dart';

class Fixture extends RelayClient {
  final jobs = <RowData>[];
  bool wrong = false;
  bool disconnected = false;
  RowData? failure;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'studio' && input?['command'] == 'list') {
      return {'names': <String>[]};
    }
    if (cmd == 'library' && input?['op'] == 'list') return {'items': []};
    if (cmd == 'dashboard') {
      return {
        'state': 'ready',
        'library': true,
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
    return {
      'id': job['id'],
      'recordId': wrong ? 'wrong' : 'ref',
      'state': 'review',
      'verified': false,
      ...?failure,
    };
  }
}

void main() {
  Sequence make(Fixture f, TaskFlow flow) => Sequence(
    f,
    flow,
    screen: true,

    row: {'id': 'plan', 'version': 1},
    interval: Duration.zero,
    event: (_, _, _, _) {},
  );
  test(
    'dispatches only the saved version, never a verification form',
    () async {
      final f = Fixture(), seq = make(f, TaskFlow.example());
      expect(await seq.run(), contains('核对桌面'));
      expect(f.jobs.single, {'op': 'run', 'id': 'plan', 'version': 1});
      await expectLater(seq.run(), throwsStateError);
    },
  );
  test('reject cycles, invalid references and orphan nodes', () {
    final g = TaskFlow.example();
    g.nodes[1].next = 1;
    expect(g.validate(), contains('循环'));
    g.nodes[1].next = 3;
    g.nodes[1].rules.first.source = 3;
    expect(g.validate(), contains('来源'));
    g.nodes[1].rules.first.source = 1;
    g.nodes[1].next = null;
    expect(g.validate(), contains('未接入'));
  });
  test(
    'preserve graph positions and input data, never save preview samples',
    () async {
      final g = FlowDraft()..flow = TaskFlow.branchExample(7);
      g.flow.nodes.first.sample = 'sensitive preview';
      for (final n in g.flow.nodes) {
        g.positions[n.id] = Offset(n.id.toDouble(), 100);
      }
      final encoded = g.encode();
      expect(encoded.toString(), isNot(contains('sensitive preview')));
      final copy = FlowDraft.load({
        'task': {'nodes': encoded},
      });
      expect(copy.encode(), encoded);
      expect(copy.flow.validate(), isNull);
      expect(
        await make(Fixture(), copy.flow).run(preview: true),
        contains('预演完成'),
      );
    },
  );
  test('invalid numeric input aborts local preview', () async {
    final g = TaskFlow.example();
    g.nodes.first.sample = 'NaN';
    expect(await make(Fixture(), g).run(preview: true), contains('有效数字'));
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
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('新建流程或载入示例'));
    await t.pumpAndSettle();
    await t.tap(find.text('七节点示例'));
    await t.pumpAndSettle();
    expect(draft.flow.nodes.length, 7);
    expect(draft.positions[6]!.dy, greaterThan(0));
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
  testWidgets('new task opens a graph and simulates both routes locally', (
    t,
  ) async {
    final f = Fixture();
    await t.pumpWidget(ConsoleApp(client: f));
    await t.pumpAndSettle();
    await t.tap(find.text('新建任务'));
    await t.pumpAndSettle();
    await t.tap(find.text('流程任务'));
    await t.pumpAndSettle();
    await t.tap(find.text('使用示例流程'));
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
        home: SequenceView(client: Fixture(), screen: false, desktop: true),
      ),
    );
    await t.pumpAndSettle();
    final name = find.text('工单优先级').first;
    final p = t.getCenter(name);
    await t.drag(name, const Offset(-35, 52));
    await t.pumpAndSettle();
    expect(t.getCenter(name).dy, greaterThan(p.dy + 20));
    await t.tap(find.text('数据'));
    await t.pumpAndSettle();
    expect(find.text('新的数据'), findsWidgets);
    final port = find.byKey(const ValueKey('port-5-false'));
    final dest = t.getCenter(find.text('安排常规跟进').first);
    await t.drag(port, dest - t.getCenter(port));
    await t.pumpAndSettle();
    expect(find.text('下一步  →  #4'), findsWidgets);
    await t.tap(find.byTooltip('缩小'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('port-5-false')));
    await t.pumpAndSettle();
    await t.tap(name);
    await t.pumpAndSettle();
    expect(find.text('下一步  →  #4'), findsWidgets);
    await t.tap(find.text('自动布局'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}

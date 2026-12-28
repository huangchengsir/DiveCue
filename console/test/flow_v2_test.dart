import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/sequence.dart';

void main() {
  test('capture is a downstream source with isolated samples and copy', () {
    final a = FlowNode(
      1,
      FlowKind.desktop,
      '生成',
      prompt: '生成结果',
      next: 2,
      capture: {'type': 'window', 'app': 'msedge', 'prefix': 'DC-'},
    );
    final b = FlowNode(2, FlowKind.output, '输出', prompt: '{{#1}}');
    final flow = TaskFlow([a, b]);
    expect(flow.validate(), isNull);
    expect(flow.sources(2), [a]);
    expect(() => previewValue(a, {}, {}), throwsFormatException);
    a.sample = '123';
    expect(previewValue(b, {}, {1: previewValue(a, {}, {})}), '123');
    a.copy().capture!['app'] = 'test';
    expect(a.capture!['app'], 'msedge');
  });
  test('retention and missed slot window survive edits', () {
    final opts = PlanOptions({
      'task': {
        'saveOutput': true,
        'schedule': {
          'days': [1, 2, 3, 4, 5, 6, 7],
          'times': ['09:00'],
          'catchUpMinutes': 15,
        },
      },
    });
    expect(opts.data('demo')['schedule']['catchUpMinutes'], 15);
    expect(opts.data('demo')['saveOutput'], true);
    expect(PlanOptions().data('test').containsKey('saveOutput'), false);
  });
  final param = <String, dynamic>{
    'name': '联系人',
    'type': 'choice',
    'choices': ['甲', '乙'],
    'required': true,
    'max': 4,
  };
  test('scheduled parameters require valid defaults and unique names', () {
    expect(definitionsIssue([param], true), isNotNull);
    expect(definitionsIssue([param, param], false), isNotNull);
    expect(
      definitionsIssue([
        {...param, 'default': '甲'},
      ], true),
      isNull,
    );
    expect(paramIssue(param, '丙'), isNotNull);
    expect(paramIssue({...param, 'type': 'number'}, 'NaN'), isNotNull);
  });
  test(
    'snapshot remaps links, sources, references, parameters and breakpoints',
    () async {
      final data = <String, dynamic>{
        'task': {
          'parameters': [param],
          'nodes': <RowData>[
            {
              'id': 1,
              'kind': 'input',
              'name': 'source',
              'prompt': '{{联系人}}',
              'next': 2,
            },
            {
              'id': 2,
              'kind': 'verify',
              'name': 'check',
              'breakpoint': true,
              'rules': [
                {'source': 1, 'op': 'equals', 'value': '甲'},
              ],
              'next': 3,
            },
            {'id': 3, 'kind': 'output', 'name': 'out', 'prompt': 'ok {{#1}}'},
          ],
        },
      };
      final draft = FlowDraft.blank('')..flow.nodes.first.prompt = 'hello';
      expect(draft.insertSnapshot(data, draft.flow.nodes.first), isNull);
      expect(draft.flow.validate(), isNull);
      expect(draft.parameters.single['name'], '联系人');
      expect(draft.encode().last['prompt'], 'ok {{#2}}');
      expect(draft.encode()[2]['breakpoint'], true);
      expect(draft.flow.nodes[2].rules.single.source, 2);
      String? result;
      final seq = Sequence(
        RelayClient(),
        draft.flow,
        screen: false,
        params: {'联系人': '甲'},
        event: (i, s, id, value) {
          if (i == 4) result = value;
        },
      );
      expect(await seq.run(preview: true), contains('预演完成'));
      expect(result, 'ok 甲');
    },
  );
  test('transforms, desktop chains and graph validation', () {
    final n = FlowNode(
      2,
      FlowKind.transform,
      'field',
      prompt: '{{#1}}',
      transform: 'json',
      field: 'rows.0.name',
    );
    expect(previewValue(n, {}, {1: '{"rows":[{"name":"OK"}]}'}), 'OK');
    final flow = TaskFlow([
      FlowNode(1, FlowKind.input, 'a', prompt: 'a', next: 2),
      n..next = 3,
      FlowNode(3, FlowKind.desktop, 'b', prompt: 'show {{#2}}', next: 4),
      FlowNode(4, FlowKind.wait, 'delay', prompt: '1', next: 5),
      FlowNode(5, FlowKind.desktop, 'c', prompt: 'done'),
    ]);
    expect(flow.validate(), isNull);
    flow.nodes.last.prompt = '{{#3}}';
    expect(flow.validate(), isNotNull);
    flow.nodes.last.prompt = 'done';
    flow.nodes[3].prompt = '301';
    expect(flow.validate(), isNotNull);
  });
  testWidgets(
    'parameter dialog blocks out of range input and returns valid data',
    (tester) async {
      RowData? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await askParams(context, {
                    'parameters': [
                      {...param, 'type': 'number'},
                    ],
                  });
                },
                child: const Text('start'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'no');
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextFormField), '123');
      await tester.pumpAndSettle();
      await tester.tap(find.text('继续'));
      await tester.pumpAndSettle();
      expect(result, {'联系人': '123'});
    },
  );
  testWidgets('new nodes menu adds a wait and enables a breakpoint offline', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final draft = FlowDraft.blank('');
    await tester.pumpWidget(
      MaterialApp(
        home: SequenceView(
          client: RelayClient(),
          screen: false,
          desktop: true,
          offline: true,
          draft: draft,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多节点'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('等待'));
    await tester.pumpAndSettle();
    expect(draft.flow.nodes.last.kind, FlowKind.wait);
    await tester.tap(find.text('运行至此暂停'));
    await tester.pumpAndSettle();
    expect(draft.flow.nodes.last.breakpoint, true);
    expect(tester.takeException(), isNull);
  });
}

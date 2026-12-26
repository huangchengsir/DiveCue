import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/sequence.dart';

class _Fixture extends RelayClient {
  @override
  String get dir => Platform.environment['DIVECUE_TEST_PIPE']!;
}

void main() {
  test(
    'Windows Flutter pipe, real library and isolated worker',
    () async {
      final c = _Fixture();
      expect(File('${c.dir}\\fixture.txt').existsSync(), true);
      final status = await c.invoke('dashboard');
      expect(status['state'], 'ready');
      Future<List> list() async =>
          (await c.invoke('library', {'op': 'list'}))['items'];
      expect(await list(), isEmpty);
      final short = FlowDraft.blank('打开计算器，计算 12 乘 26，停留在结果页面。');
      short.flow.nodes.first.prompt = '固定值';
      short.positions.addAll({
        1: const Offset(25.25, 12),
        2: const Offset(320, 170.5),
      });
      RowData body(FlowDraft draft, String name) => {
        ...PlanOptions().data(name),
        'record': false,
        'nodes': draft.encode(),
      };
      final a = await savePlan(c, body(short, '全新两节点'));
      expect((await list()).single['task'], a['task']);
      expect(FlowDraft.load(a).encode(), short.encode());
      for (final size in [1024, 1025, 4096, 65536, 131072]) {
        stdout.writeln('testing $size');
        final data = {'op': 'list', 'extra': '中'};
        data['extra'] =
            '中${' ' * (size - utf8.encode(jsonEncode(data)).length)}';
        await expectLater(
          c.invoke('library', data),
          throwsA(
            isA<DispatchRejected>().having(
              (e) => e.message,
              'reason',
              contains('invalid_task'),
            ),
          ),
        );
      }
      final seven = FlowDraft.blank('');
      for (int i = 1; i <= 7; i++) {
        if (i > 1) {
          seven.flow.nodes.add(
            FlowNode(i, i == 7 ? FlowKind.desktop : FlowKind.input, '步骤 $i'),
          );
        }
        final node = seven.flow.nodes.last;
        node.prompt = i == 7
            ? '打开计算器并计算 125 乘 36。'
            : '固定数据 $i ${'通过中文测试' * 22}';
        node.next = i == 7 ? null : i + 1;
        seven.positions[i] = Offset(310.4 * i, 80.5);
      }
      expect(seven.flow.validate(), isNull);
      final first = await savePlan(c, body(seven, '七节点'));
      seven.flow.nodes.last.prompt = '打开计算器并计算 123 乘 45。';
      final updated = await savePlan(c, body(seven, '更新七节点'), first);
      expect(updated['version'], 2);
      expect(updated['id'], first['id']);
      final copy = await savePlan(c, body(FlowDraft.copy(updated), '另存为'));
      expect(copy['id'], isNot(first['id']));
      expect((await list()).length, 3);
      expect(FlowDraft.load(copy).encode(), seven.encode());
      final saved = await savePlan(c, body(seven, '保存并执行'), updated);
      final seen = <int>{};
      final run = Sequence(
        c,
        seven.flow,
        row: saved,
        screen: false,
        event: (i, state, id, answer) {
          seen.add(i);
        },
        interval: const Duration(milliseconds: 50),
      );
      expect(await run.run(), '请核对桌面结果');
      expect(seen.length, 7);
      final local = FlowDraft.blank('');
      local.flow.nodes.first
        ..prompt = '本地逻辑'
        ..next = 2;
      local.flow.nodes.add(
        FlowNode(2, FlowKind.output, '核验输出', prompt: '{{#1}}'),
      );
      final row = await savePlan(c, body(local, '本地执行'));
      final logic = Sequence(
        c,
        local.flow,
        row: row,
        screen: false,
        event: (_, _, _, _) {},
      );
      expect(await logic.run(), contains('执行完成'));
      final old = await Process.start('${c.dir}\\relay.exe', [
        'library',
      ], workingDirectory: c.dir);
      old.stdin.write('{"op":"list"}');
      await old.stdin.close();
      final items = jsonDecode(
        await old.stdout.transform(utf8.decoder).join(),
      )['items'];
      expect(await old.exitCode, 0);
      expect(items.length, 4);
    },
    skip: Platform.environment['DIVECUE_TEST_PIPE'] == null
        ? 'Run node test/verify-library-windows.mjs'
        : false,
    timeout: const Timeout(Duration(seconds: 80)),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';

class StudioFixture extends RelayClient {
  final submissions = <RowData>[];
  int polls = 0;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'studio') {
      return switch (input!['command']) {
        'list' => {
          'names': ['orders', 'shipping'],
        },
        'load' => {
          'revision': 'r1',
          'url': 'https://example.com/orders/{value}',
          'field': 'data.code',
          'hasHeaders': true,
        },
        'send' => {
          'status': 'HTTP 200',
          'elapsed': 42,
          'ok': true,
          'body': '{"data":{"code":"A233"}}',
          'value': 'A233',
          'ticket': 'mock',
        },
        'save' => {'revision': 'r2', 'hasHeaders': true},
        _ => {},
      };
    }
    if (cmd == 'dashboard') return {'state': 'ready'};
    if (cmd == 'submit-ui') {
      submissions.add(input!);
      return {'state': 'queued'};
    }
    if (cmd.startsWith('get ')) {
      final steps = submissions.last['steps'] as List;
      final complete = polls++ >= steps.length;
      return {
        'id': submissions.last['id'],
        'state': complete ? 'verified' : 'running',
        if (complete)
          'text': steps.length == 1 ? '结果已核对' : '订单 A1024 正在运输中，预计周三 17 点送达。',
        'stepCount': steps.length,
        'steps': [
          for (final (i, step) in steps.take(polls).indexed)
            {'name': step['name'], 'state': 'ok', 'elapsedMs': 88 + 17 * i},
        ],
      };
    }
    return {};
  }
}

void main() {
  testWidgets('reduce motion keeps form state and immediate navigation', (
    t,
  ) async {
    final client = StudioFixture();
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 720),
            disableAnimations: true,
          ),
          child: Studio(client: client),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextField, '请求地址'),
      'https://example.com/read',
    );
    await t.tap(find.text('任务编排'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<AnimatedPositioned>(find.byType(AnimatedPositioned).first)
          .duration,
      Duration.zero,
    );
    expect(find.text('运行编排'), findsOneWidget);
    await t.tap(find.text('接口调试'));
    await t.pumpAndSettle();
    expect(find.text('https://example.com/read'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  for (final width in [600, 1192]) {
    testWidgets('studio request, transitions and dispatch $width', (t) async {
      t.view.physicalSize = Size(width.toDouble(), 850);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final client = StudioFixture();
      await t.pumpWidget(ConsoleApp(client: client, studio: true));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('选择已保存查询'));
      await tap(find.widgetWithText(MenuItemButton, 'orders'));
      expect(find.text('已使用本机加密请求头'), findsOneWidget);
      await tap(find.text('发送'));
      expect(find.text('HTTP 200'), findsOneWidget);
      await tap(find.text('加入编排'));
      await tap(find.text('添加查询步骤'));
      expect(find.text(r'$order'), findsWidgets);
      await tap(find.text('执行条件'));
      expect(find.text('前序步骤名'), findsOneWidget);
      await tap(find.byTooltip('移除步骤').last);
      await t.enterText(find.widgetWithText(TextField, '任务说明'), '核对订单');
      await t.pumpAndSettle();
      await tap(find.text('运行编排'));
      await tap(find.text('确认派发'));
      expect(client.submissions.length, 1);
      expect(client.submissions.single['record'], false);
      expect(find.text('结果已核对'), findsOneWidget);
      await tap(find.text('接口调试'));
      expect(find.text('HTTP 200'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('open the Flutter tool route and return to overview', (t) async {
    final client = StudioFixture();
    await t.pumpWidget(ConsoleApp(client: client));
    await t.pumpAndSettle();
    await t.tap(find.text('接口与编排'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpAndSettle();
    await t.tap(find.text('任务编排'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.text('接口调试'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('返回控制台'));
    await t.pumpAndSettle();
    expect(find.text('服务就绪'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}

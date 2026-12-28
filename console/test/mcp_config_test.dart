import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';

class _Client extends RelayClient {
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    expect(cmd, 'dashboard');
    return {'state': 'ready', 'queued': 0};
  }
}

void main() {
  testWidgets(
    'management config requires explicit choice and does not change basic mode',
    (t) async {
      final client = _Client();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await t.pumpWidget(ConsoleApp(client: client));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.tune_rounded).first);
      await t.pumpAndSettle();
      final button = find.text('复制管理配置');
      await t.scrollUntilVisible(
        button,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await tap(button);
      await tap(find.text('返回'));
      expect(copied, isNull);
      await tap(button);
      await tap(find.text('确认复制'));
      expect(copied, client.mcpConfiguration(role: 'full'));
      final args = jsonDecode(copied!)['mcpServers']['divecue']['args'];
      expect(args.last, '--full');
      expect(args.first, endsWith('mcp.mjs'));
      await tap(find.text('复制执行配置'));
      expect(copied, client.mcpConfiguration(role: 'execute'));
      await tap(find.text('复制只读配置'));
      expect(copied, client.mcpConfiguration(role: 'read'));
      await tap(find.text('复制配置'));
      expect(copied, client.mcpConfig);
      expect(copied, isNot(contains('--manage')));
      await t.pumpWidget(const SizedBox());
    },
  );
}

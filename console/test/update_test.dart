import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/client.dart';
import 'package:relay_console/main.dart';
import 'package:relay_console/update.dart';

class _Client extends RelayClient {
  RowData status = {'state': 'ready', 'queued': 0};
  int stops = 0;
  @override
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    if (cmd == 'control') {
      expect(input?['action'], 'quitIfIdle');
      stops++;
      status = {'state': 'offline'};
    }
    return status;
  }
}

void main() {
  test(
    'stable releases only, numeric ordering, promote RC but never downgrade',
    () {
      expect(newerStable('v0.3.12', 'v0.3.12-rc.1'), true);
      expect(newerStable('v0.3.11', 'v0.3.12-rc.1'), false);
      expect(newerStable('v0.3.11', 'v0.3.9'), true);
      expect(newerStable('v0.3.12', 'v0.3.12'), false);
      expect(newerStable('v1.0.0-beta.1', 'v0.3.12'), false);
      expect(newerStable('bogus', 'v0.3.12'), false);
    },
  );
  test('no update shutdown with jobs in flight', () async {
    final c = _Client();
    final u = PortableUpdate(c);
    c.status['active'] = 'one';
    await expectLater(u.stopIdleRelay(), throwsException);
    c.status = {'state': 'ready', 'queued': 1};
    await expectLater(u.stopIdleRelay(), throwsException);
    expect(c.stops, 0);
    c.status['queued'] = 0;
    await u.stopIdleRelay();
    expect(c.stops, 1);
    await u.stopIdleRelay();
    expect(c.stops, 1);
  });
  testWidgets('settings exposes manual update without network on startup', (
    t,
  ) async {
    await t.pumpWidget(ConsoleApp(client: _Client()));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.tune_rounded).first);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('检查更新'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pumpAndSettle();
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.textContaining(consoleVersion), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}

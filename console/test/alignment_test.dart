import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/main.dart';

import 'studio_test.dart' show StudioFixture;

void main() {
  for (final (width, scale) in [
    (554, 1.0),
    (700, 1.25),
    (900, 1.5),
    (1024, 1.0),
    (1192, 1.25),
  ]) {
    testWidgets('Windows controls centered at $width × $scale', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width * scale, 760 * scale);
      tester.view.devicePixelRatio = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ConsoleApp(client: StudioFixture(), studio: true),
      );
      await tester.pumpAndSettle();
      void check(String label, String first, {bool primary = true}) {
        final button = find.byKey(ValueKey('choice-$label'));
        final target = tester.getRect(button);
        final text = tester.getRect(
          find.descendant(of: button, matching: find.text(label)),
        );
        expect(text.center.dy, closeTo(target.center.dy, .51), reason: label);
        final selected = tester.getRect(
          find.byKey(ValueKey('selected-$first')),
        );
        expect(selected.center.dx, closeTo(target.center.dx, .51));
        expect(selected.center.dy, closeTo(target.center.dy, .51));
        if (primary) {
          final icon = tester.getRect(
            find.descendant(of: button, matching: find.byType(Icon)),
          );
          expect(icon.center.dy, closeTo(target.center.dy, .51));
          expect((icon.left + text.right) / 2, closeTo(target.center.dx, .51));
          expect(
            (tester.getCenter(find.byKey(const ValueKey('choice-接口调试'))).dx +
                    tester
                        .getCenter(find.byKey(const ValueKey('choice-任务编排')))
                        .dx) /
                2,
            closeTo(width / 2, .51),
          );
        } else {
          expect(text.center.dx, closeTo(target.center.dx, .51));
        }
      }

      check('接口调试', '接口调试');
      check('请求头', '请求头', primary: false);
      for (final label in ['发送', '保存查询', '加入编排']) {
        final text = find.text(label);
        final btn = find
            .ancestor(of: text, matching: find.bySubtype<ButtonStyleButton>())
            .first;
        final icon = tester.getRect(
          find.descendant(of: btn, matching: find.byType(Icon)),
        );
        final box = tester.getRect(btn);
        expect(
          tester.getCenter(text).dy,
          closeTo(box.center.dy, .51),
          reason: label,
        );
        expect(icon.center.dy, closeTo(box.center.dy, .51), reason: label);
        expect(
          (icon.left + tester.getRect(text).right) / 2,
          closeTo(box.center.dx, .51),
          reason: label,
        );
      }
      expect(
        tester.getCenter(find.text('保存查询')).dy,
        closeTo(tester.getCenter(find.text('加入编排')).dy, .51),
      );
      await tester.tap(find.text('正文'));
      await tester.pumpAndSettle();
      check('正文', '请求头', primary: false);
      await tester.tap(find.text('任务编排'));
      await tester.pumpAndSettle();
      check('任务编排', '接口调试');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  }
}

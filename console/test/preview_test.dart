import 'dart:io';
import 'dart:typed_data' show Endian;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay_console/main.dart';

import 'home_test.dart' show Mock;
import 'studio_test.dart' show StudioFixture;

void main() {
  testWidgets('render a sample desktop overview', (tester) async {
    tester.view.physicalSize = const Size(1192, 764);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fonts = Platform.environment['WINDIR'] ?? r'C:\Windows';
    await tester.runAsync(() async {
      final font = FontLoader('Microsoft YaHei UI')
        ..addFont(
          File('$fonts/Fonts/msyh.ttc')
              .readAsBytes()
              .then(ByteData.sublistView),
        )
        ..addFont(
          File('$fonts/Fonts/msyhbd.ttc')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      await font.load();
      final display = FontLoader('Segoe UI')
        ..addFont(
          File('$fonts/Fonts/segoeui.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        )
        ..addFont(
          File('$fonts/Fonts/segoeuib.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      await display.load();
      final mono = FontLoader('Consolas')
        ..addFont(
          File('$fonts/Fonts/consola.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      await mono.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    final mock = Mock();
    mock.data.addAll({
      'state': 'ready',
      'library': true,
      'items': [],
      'desktopApps': ['auto', 'msedge'],
      'desktopRecording': true,
      'desktopVideo': true,
      'failure': null,
      'history': 'ready',
      'queued': 0,
      'rows': [
        for (final (i, name) in ['WebSocket', 'MCP', '控制台', 'HTTP'].indexed)
          {
            'id': 'demo-order-00$i',
            'state': 'verified',
            'stepCount': 2,
            'channel': name,
            'elapsedMs': 8520 + i * 320,
            'created': DateTime(
              2026,
              12,
              21,
              10,
              30 - i * 4,
            ).millisecondsSinceEpoch,
            'events': [],
            'video': 'sample',
          },
      ],
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ConsoleApp(client: mock),
      ),
    );
    await tester.runAsync(() async {
      final image = tester.widget<Image>(find.byType(Image).first);
      await precacheImage(
        image.image,
        tester.element(find.byType(Image).first),
      );
    });
    Future<void> shot(String? name) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final path = File(Platform.environment['RELAY_PREVIEW']!);
        final file = name == null
            ? path
            : File.fromUri(path.parent.uri.resolve(name));
        await file.writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    final encoder = Platform.environment['RELAY_ENCODER'];
    Process? proc;
    var tick = 0;
    if (encoder != null) {
      await tester.runAsync(() async {
        final root = File(Platform.environment['RELAY_PREVIEW']!).parent;
        proc = await Process.start(encoder, [
          root.uri.resolve('studio-preview.mp4').toFilePath(),
        ]);
        proc!.stderr.listen((v) => stderr.add(v));
      });
    }
    Future<void> frames(int count, {int hold = 0}) async {
      if (proc == null) return;
      for (int i = 0; i < count; i++) {
        await tester.pump(const Duration(microseconds: 33333));
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          final buffer = data!.buffer.asUint8List();
          for (int byte = 0; byte < buffer.length; byte += 4) {
            final r = buffer[byte];
            buffer[byte] = buffer[byte + 2];
            buffer[byte + 2] = r;
          }
          for (
            int repeat = 0;
            repeat <= (i == count - 1 ? hold : 0);
            repeat++
          ) {
            proc!.stdin.add(
              (ByteData(
                4,
              )..setUint32(0, tick++, Endian.little)).buffer.asUint8List(),
            );
            proc!.stdin.add(buffer);
            await proc!.stdin.flush();
          }
        });
      }
    }

    await frames(30, hold: 10);
    await shot(null);
    await tester.tap(find.text('新建任务'));
    await tester.pumpAndSettle();
    expect(find.text('文字问答'), findsNothing);
    await shot('compose.png');
    await tester.tap(find.text('仅 Edge'));
    await shot('edge.png');
    await tester.tap(find.text('流程任务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用示例流程'));
    await tester.pumpAndSettle();
    await shot('sequence.png');
    await tester.tap(find.text('本地预演'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预演路径'));
    await tester.pumpAndSettle();
    await shot('sequence-preview.png');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.history_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '有录像'));
    await tester.pumpAndSettle();
    await shot('history.png');
    mock.data.addAll({
      'state': 'paused',
      'skydive': false,
      'skydiveStatus': 'missing',
      'failure': 'skydive_missing',
      'accepting': false,
      'canResume': false,
      'queue': [],
    });
    await tester.tap(find.byIcon(Icons.space_dashboard_outlined).first);
    await tester.pump(const Duration(seconds: 2));
    await shot('skydive-missing.png');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ConsoleApp(client: StudioFixture(), studio: true),
      ),
    );
    await tester.pumpAndSettle();
    await shot('empty.png');
    tester.view.physicalSize = const Size(1024, 632);
    await tester.pumpAndSettle();
    await shot('studio-1024.png');
    expect(
      tester.getCenter(find.text('请求配置')).dy,
      closeTo(tester.getCenter(find.text('响应')).dy, .51),
    );
    expect(tester.getBottomLeft(find.text('保存查询')).dy, lessThan(610));
    expect(
      tester.getCenter(find.text('接口调试')).dy,
      closeTo(
        tester.getCenter(find.byKey(const ValueKey('selected-接口调试'))).dy,
        .51,
      ),
    );
    tester.view.physicalSize = const Size(1192, 764);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('选择已保存查询'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'orders'));
    await tester.pumpAndSettle();
    await frames(1, hold: 16);
    await tester.tap(find.text('发送'));
    await frames(13, hold: 23);
    await shot('debug.png');
    await tester.tap(find.text('加入编排'));
    await frames(14, hold: 14);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加查询步骤'));
    await frames(15, hold: 13);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(StudioChoice, '选择查询').last);
    await frames(10, hold: 5);
    await tester.pumpAndSettle();
    await shot('menu.png');
    await tester.tap(find.widgetWithText(MenuItemButton, 'shipping'));
    await frames(11, hold: 7);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '任务说明'),
      '核对订单与物流状态，用一句话告诉我预计到达时间。',
    );
    await frames(7, hold: 24);
    await shot('flow.png');
    if (proc != null) {
      await tester.tap(find.text('执行条件'));
      await frames(13, hold: 14);
      await tester.tap(find.text('执行条件'));
      await frames(14, hold: 10);
      await tester.tap(find.text('运行编排'));
      await frames(12, hold: 22);
      await tester.tap(find.text('确认派发'));
      await frames(30, hold: 4);
      await tester.pump(const Duration(milliseconds: 150));
      await frames(31, hold: 2);
      await tester.pump(const Duration(milliseconds: 130));
      await frames(16, hold: 40);
      await tester.runAsync(() async {
        await proc!.stdin.close();
        expect(await proc!.exitCode, 0);
      });
    }
    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = const Size(1280, 640);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xff0e1835),
                  Color(0xff1e3164),
                  Color(0xff4e46ac),
                ],
              ),
            ),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  right: -74,
                  top: 0,
                  width: 1290,
                  height: 640,
                  child: CustomPaint(
                    painter: Contours(const AlwaysStoppedAnimation(1)),
                  ),
                ),
                Positioned(
                  left: 88,
                  top: 88,
                  child: Row(
                    children: [
                      Image.asset('brand.png', width: 56),
                      const SizedBox(width: 20),
                      const Text(
                        'WINDOWS   /   DESKTOP AUTOMATION',
                        style: TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 20,
                          letterSpacing: 1.5,
                          color: Color(0xffb2d7ff),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 80,
                  top: 172,
                  child: Text(
                    'DiveCue',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: 'Segoe UI',
                      fontSize: 136,
                      height: 1.12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -3,
                    ),
                  ),
                ),
                const Positioned(
                  left: 90,
                  top: 358,
                  child: Text(
                    'Call Skydive from your code.',
                    style: TextStyle(
                      color: Color(0xffe1eaff),
                      fontSize: 38,
                      fontFamily: 'Segoe UI',
                      letterSpacing: -.5,
                    ),
                  ),
                ),
                const Positioned(
                  left: 92,
                  bottom: 82,
                  child: Text(
                    'HTTP   /   WebSocket   /   MCP',
                    style: TextStyle(
                      color: Color(0xff93e4ff),
                      fontFamily: 'Consolas',
                      fontSize: 24,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final icon = tester.widget<Image>(find.byType(Image));
      await precacheImage(icon.image, tester.element(find.byType(Image)));
    });
    await shot('DiveCue-social.png');
    await tester.pumpWidget(const SizedBox());
  }, skip: Platform.environment['RELAY_PREVIEW'] == null);
}

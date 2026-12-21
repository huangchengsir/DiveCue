import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef RowData = Map<String, dynamic>;

class RelayClient {
  String get dir => File(Platform.resolvedExecutable).parent.path;
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    final studio = cmd == 'studio';
    final command = studio ? ['--studio'] : cmd.split(' ');
    final p = await Process.start(
      '$dir\\${studio ? 'RelayTools.exe' : 'relay.exe'}',
      command,
      workingDirectory: dir,
    );
    final out = p.stdout.transform(utf8.decoder).join();
    final errors = p.stderr.transform(utf8.decoder).join();
    final timeout = Timer(Duration(seconds: studio ? 25 : 10), p.kill);
    try {
      if (input != null) p.stdin.add(utf8.encode(jsonEncode(input)));
      await p.stdin.close();
      final result = await out;
      final error = await errors;
      if (await p.exitCode != 0) {
        throw Exception(
          error.contains('409')
              ? '队列已变化，请刷新后重试'
              : error.contains('503')
              ? '服务尚未恢复，请检查执行记录目录'
              : error.contains('404')
              ? '本次会话中没有这条记录'
              : '无法确认操作结果，请刷新后核对',
        );
      }
      final data = jsonDecode(result) as RowData;
      if (studio && data['error'] != null) throw Exception(data['error']);
      return data;
    } finally {
      timeout.cancel();
    }
  }

  Future<void> launch(bool tools) async {
    final p = await Process.start(
      '$dir\\${tools ? 'RelayTools.exe' : 'SkydiveRelay.exe'}',
      tools ? [] : ['--start'],
      workingDirectory: dir,
      mode: ProcessStartMode.detached,
    );
    if (p.pid <= 0) throw Exception('无法启动，请检查发行包');
  }

  String get mcpConfig {
    final portable = File('$dir\\node.exe').existsSync();
    final script = portable
        ? '$dir\\mcp.mjs'
        : File('$dir\\..\\..\\relay\\mcp.mjs').absolute.uri
              .normalizePath()
              .toFilePath();
    return const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'divecue': {
          'command': portable ? '$dir\\node.exe' : 'node',
          'args': [script],
        },
      },
    });
  }

  String newId() =>
      'ui-${DateTime.now().millisecondsSinceEpoch}-${Random.secure().nextInt(10000000)}';
}

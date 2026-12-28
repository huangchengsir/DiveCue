import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef RowData = Map<String, dynamic>;

// Only explicit server refusals mean that the task did not enter the queue.
// A local timeout can occur after the server has accepted a request.
class DispatchRejected implements Exception {
  const DispatchRejected(this.message);
  final String message;
  @override
  String toString() => 'Exception: $message';
}

Exception relayError(String cmd, String stderr) {
  final code = stderr.trim();
  // Only surface machine codes. Raw stderr can contain user data or paths.
  final detail = RegExp(r'^RELAY_ERROR ([a-z0-9_]{1,48}(?: [a-z_]{1,48})?)$')
      .firstMatch(code)
      ?.group(1);
  final suffix = detail == null ? '' : '（$detail）';
  if (cmd == 'library' || cmd == 'desktop') {
    final reason = switch (code) {
      'RELAY_ERROR http_400 prompt_too_long' => '参数展开后超过 700 字，请缩短模板或参数。',
      'RELAY_ERROR http_400 invalid_params' => '请核对任务参数、默认值及长度。',
      'RELAY_ERROR http_409 plan_changed' => '任务已被修改，请刷新任务库后再试。',
      'RELAY_ERROR http_404 not_found' => '任务已删除，请刷新任务库。',
      'RELAY_ERROR http_503 library_unavailable' => '无法写入本机任务库，请检查磁盘。',
      'RELAY_ERROR http_409 desktop_busy' => '当前有任务正在执行，请等待桌面空闲后再提交。',
      'RELAY_ERROR http_429 queue_full' => '等待队列已满，请等队列腾出位置后再提交。',
      'RELAY_ERROR http_503 skydive_missing' => '未检测到 Skydive，请先打开官方客户端。',
      'RELAY_ERROR http_503 skydive_unknown' => '暂时无法确认 Skydive 进程，请检查运行诊断。',
      'RELAY_ERROR http_503 paused' => '派发已暂停，请先在控制台恢复派发。',
      'RELAY_ERROR http_503 draining' => '中转正在退出，请重新启动服务后再提交。',
      'RELAY_ERROR http_503 unavailable' => '服务尚未就绪，请检查中转状态。',
      'RELAY_ERROR http_503 history_write_failed' => '执行记录写入失败，请检查目录和磁盘后恢复派发。',
      'RELAY_ERROR http_409 tool_changed' => '查询配置已变更，请核对工具后重新确认。',
      'RELAY_ERROR http_409 id_conflict' => '任务编号已被占用，请先核对执行记录。',
      'RELAY_ERROR http_422 tool_unavailable' => '查询工具不可用，请检查已保存的配置。',
      'RELAY_ERROR http_413' =>
        cmd == 'library'
            ? '任务库请求超过 128 KiB，请缩短流程内容。'
            : '请求超过 4096 字节，请缩短任务说明或条件。',
      'RELAY_ERROR stdin_truncated' => '任务数据传输中断，未提交。',
      'RELAY_ERROR invalid_utf8' ||
      'RELAY_ERROR invalid_length' => '任务编码或长度错误，未提交。',
      'RELAY_ERROR http_400 invalid_schedule' => '请检查周期、间隔和起止时间。',
      'RELAY_ERROR http_400 invalid_graph' => '请检查流程节点、分支连线和变量引用。',
      'RELAY_ERROR http_400' ||
      'RELAY_ERROR http_400 invalid_task' => '任务参数无效，请检查输入内容和编排条件。',
      _ => null,
    };
    if (reason != null) return DispatchRejected(reason + suffix);
  }
  return Exception(
    (switch (code) {
          'RELAY_ERROR http_409' => '队列已变化，请刷新后重试',
          'RELAY_ERROR http_503' => '服务尚未恢复，请检查执行记录目录',
          'RELAY_ERROR http_404' => '本次会话中没有这条记录',
          'RELAY_ERROR timeout' => '等待本机服务响应超时，请核对执行记录',
          'RELAY_ERROR offline' => '未连接到中转，请刷新后检查服务状态',
          'RELAY_ERROR ipc_timeout' => '等待本机进程超时，请刷新核对后再操作',
          'RELAY_ERROR invalid_response' => '中转返回的数据无法解析，请刷新核对',
          'RELAY_ERROR pipe_error' => '本机进程通信中断，请刷新核对',
          _ => '无法确认操作结果，请刷新后核对',
        }) +
        suffix,
  );
}

String? skydiveIssue(RowData data) => switch (data['skydiveStatus']) {
  'missing' => '未检测到 Skydive',
  'unknown' => 'Skydive 检测异常',
  'running' => null,
  _ => data['skydive'] == false ? '未检测到 Skydive' : null,
};

String? promptError(String text) {
  if (text.trim().isEmpty || text.length > 500) {
    return '请输入 1–500 个字符，部分符号占两个字符。';
  }
  if (RegExp(
    r'[\p{Cc}\p{Cf}]',
    unicode: true,
  ).hasMatch(text.replaceAll(RegExp(r'[\r\n\t]'), ''))) {
    return '任务说明含不可见控制字符，请检查粘贴的内容。';
  }
  return null;
}

class RelayClient {
  bool _offline = false;
  String get dir => File(Platform.resolvedExecutable).parent.path;
  Future<RowData> invoke(String cmd, [RowData? input]) async {
    final studio = cmd == 'studio';
    final local =
        _offline &&
        cmd == 'library' &&
        ['list', 'save', 'delete'].contains(input?['op']);
    final packaged = File('$dir\\offline.mjs').existsSync();
    final command = local
        ? [
            packaged
                ? '$dir\\offline.mjs'
                : File('$dir\\..\\..\\relay\\offline.mjs').absolute.path,
          ]
        : studio
        ? ['--studio']
        : cmd.split(' ');
    final payload = input == null ? null : utf8.encode(jsonEncode(input));
    if (payload != null) {
      if (payload.length >
          (studio
              ? 524288
              : cmd == 'library'
              ? 131072
              : 4096)) {
        throw relayError(cmd, 'RELAY_ERROR http_413');
      }
      if (!local) command.add(payload.length.toString());
    }
    final Process p;
    try {
      p = await Process.start(
        local
            ? (packaged ? '$dir\\node.exe' : 'node.exe')
            : '$dir\\${studio ? 'RelayTools.exe' : 'relay.exe'}',
        command,
        workingDirectory: dir,
      );
    } on ProcessException catch (e) {
      throw Exception('无法启动本机组件，请检查便携包（start_${e.errorCode}）');
    }
    bool expired = false;
    // Attach handlers before writing. A quick refusal may close stdin early.
    final result = Future.wait<Object>([
      p.stdout.transform(utf8.decoder).join(),
      p.stderr.transform(const Utf8Decoder(allowMalformed: true)).join(),
      p.exitCode,
      () async {
        try {
          if (payload != null) p.stdin.add(payload);
          await p.stdin.close();
          return true;
        } on IOException {
          return false;
        }
      }(),
    ]);
    final timeout = Timer(
      Duration(
        seconds: cmd == 'check-net10'
            ? 44
            : studio
            ? 25
            : 10,
      ),
      () {
        expired = true;
        p.kill();
      },
    );
    try {
      final response = await result;
      if (expired) throw relayError(cmd, 'RELAY_ERROR ipc_timeout');
      final error = response[1] as String;
      if (response[2] != 0) {
        final code = error
            .split('\n')
            .firstWhere(
              (s) => s.startsWith('RELAY_ERROR '),
              orElse: () => 'RELAY_ERROR exit_${response[2]}',
            );
        throw relayError(cmd, code);
      }
      if (response[3] != true) throw relayError(cmd, 'RELAY_ERROR pipe_error');
      final data = jsonDecode(response[0] as String);
      if (data is! RowData) throw const FormatException();
      if (cmd == 'dashboard') {
        _offline = data['state'] == 'offline';
        if (_offline) {
          data.addAll({
            'offlineEditor': true,
            'library': true,
            'desktopApps': ['auto', 'msedge'],
            'desktopVideo': true,
            'taskVideo': true,
          });
        }
      }
      if (studio && data['error'] != null) throw Exception(data['error']);
      return data;
    } on FormatException {
      throw relayError(cmd, 'RELAY_ERROR invalid_response');
    } on IOException {
      throw relayError(
        cmd,
        expired ? 'RELAY_ERROR ipc_timeout' : 'RELAY_ERROR pipe_error',
      );
    } finally {
      timeout.cancel();
    }
  }

  Future<void> launchNet10() => _launch(false, true);
  Future<void> launch(bool tools) => _launch(tools, false);
  Future<void> _launch(bool tools, bool net10) async {
    final p = await Process.start(
      '$dir\\${tools ? 'RelayTools.exe' : 'SkydiveRelay.exe'}',
      tools ? [] : [net10 ? '--start-net10' : '--start'],
      workingDirectory: dir,
      mode: ProcessStartMode.detached,
    );
    if (p.pid <= 0) throw Exception('无法启动，请检查发行包');
  }

  String get mcpConfig => mcpConfiguration();
  String mcpConfiguration({bool manage = false, String? role}) {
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
          'args': [
            script,
            if (role != null) '--$role' else if (manage) '--manage',
          ],
        },
      },
    });
  }

  String newId() =>
      'ui-${DateTime.now().millisecondsSinceEpoch}-${Random.secure().nextInt(10000000)}';
}

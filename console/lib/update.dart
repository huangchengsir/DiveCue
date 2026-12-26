import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'client.dart';

const consoleVersion = 'v0.3.12';
bool newerStable(String tag, String current) {
  final stable = RegExp(r'^v[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$');
  final base = current.split('-').first;
  if (!stable.hasMatch(tag) || !stable.hasMatch(base)) return false;
  final a = tag.substring(1).split('.').map(int.parse).toList();
  final b = base.substring(1).split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return current.contains('-');
}

String updateError(String stage) => switch (stage) {
  'metadata' => '无法核对 GitHub 正式版，请检查网络、请求频率或发布文件。',
  'prepare' => '无法创建升级目录，请确认便携包位于独立且可写的文件夹。',
  'download' => '下载中断或 SHA-256 校验失败，已保留旧版。',
  'extract' => '解压或版本核对失败，请检查剩余空间及目录长度。',
  'busy' => '有任务运行或排队，请在空闲时更新。当前派发未取消。',
  'service' => '无法确认中转已退出，请检查托盘状态后再试。',
  _ => '更新组件未完成，请确认已完整解压便携包。',
};

class PortableUpdate {
  PortableUpdate(this.client);
  final RelayClient client;
  String get helper => '${client.dir}\\DiveCueUpdate.exe';
  Future<RowData> check() async {
    final p = await Process.start(helper, [], workingDirectory: client.dir);
    final timeout = Timer(const Duration(seconds: 45), p.kill);
    try {
      final text = await p.stdout.transform(utf8.decoder).join();
      if (await p.exitCode != 0) throw Exception(updateError('metadata'));
      return jsonDecode(text) as RowData;
    } finally {
      timeout.cancel();
    }
  }

  Future<void> stopIdleRelay() async {
    final state = await client.invoke('dashboard');
    if (state['state'] == 'offline') return;
    if (state['active'] != null || state['queued'] != 0) {
      throw Exception(updateError('busy'));
    }
    if (!['ready', 'paused'].contains(state['state'])) {
      throw Exception(updateError('service'));
    }
    try {
      await client.invoke('control', {'action': 'quitIfIdle'});
    } catch (_) {
      throw Exception(updateError('service'));
    }
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if ((await client.invoke('dashboard'))['state'] == 'offline') return;
    }
    throw Exception(updateError('service'));
  }

  Future<void> install(RowData release, void Function(String) progress) async {
    if (!newerStable(release['tag'], consoleVersion)) {
      throw Exception(updateError('metadata'));
    }
    final tmp = await Directory.systemTemp.createTemp('DiveCue-update-');
    final binary = await File(helper).copy('${tmp.path}\\DiveCueUpdate.exe');
    final child = await Process.start(
      binary.path,
      ['$pid', release['tag'], release['digest']],
      workingDirectory: tmp.path,
      mode: ProcessStartMode.detachedWithStdio,
    );
    var authorized = false;
    try {
      await for (final line
          in child.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(const Duration(seconds: 100))) {
        final event = jsonDecode(line);
        if (event['error'] != null) {
          throw Exception(updateError(event['error']));
        }
        if (event['percent'] != null) progress('正在下载  ${event['percent']}%');
        if (event['unpacking'] == true) progress('校验通过，正在解压…');
        if (event['ready'] == true && !authorized) {
          progress('正在确认中转空闲…');
          await stopIdleRelay();
          authorized = true;
          child.stdin.add([89]);
          await child.stdin.flush();
        }
        if (authorized && event['restart'] == true) exit(0);
      }
      throw Exception(updateError('install'));
    } finally {
      try {
        await child.stdin.close();
      } catch (_) {}
    }
  }
}

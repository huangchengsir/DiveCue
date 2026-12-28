import 'dart:async';
import 'dart:convert';
import 'dart:io' show exit;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'client.dart';
import 'sequence.dart';
import 'update.dart';

part 'studio.dart';
part 'replay.dart';
part 'library.dart';
part 'parameters.dart';
part 'schedule.dart';
part 'choices.dart';
part 'sequence_view.dart';

const ink = Color(0xff192238),
    muted = Color(0xff637089),
    indigo = Color(0xff4354cc),
    success = Color(0xff11765e),
    ice = Color(0xfff2f5ff),
    line = Color(0xffdfe4ef),
    warm = Color(0xffa65c17),
    red = Color(0xffb83d45);
const pages = ['概览', '任务队列', '执行记录', '连接与设置', '任务库'];
const pageIcons = [
  Icons.space_dashboard_outlined,
  Icons.layers_outlined,
  Icons.history_rounded,
  Icons.tune_rounded,
  Icons.bookmarks_outlined,
];
const labels = {
  'review': '待核对',
  'sending': '正在提交',
  'unknown': '派发待确认',
  'queued': '等待中',
  'running': '执行中',
  'cancelled': '已取消',
  'unverified': '未核验',
  'interrupted': '已中断',
  'verified': '已核验',
  'tool': '接口查询',
  'step': '查询步骤',
};
const failures = {
  'notepad_enter_failed': '记事本未确认换行，请核对执行记录中的按键计数和进程权限',
  'notepad_window': '请只保留一个普通权限的空白记事本窗口',
  'notepad_elevated': '请使用普通权限运行记事本',
  'notepad_not_empty': '记事本已有内容，未按回车',
  'notepad_focus': '未确认空白记事本输入焦点，未按回车',
  'notepad_unsupported': '仅支持 Windows 经典记事本的标准编辑框',
  'notepad_unconfirmed': '按键已插入，但未确认记事本换行',
  'manual_timeout': '60 秒内未观察到开始执行。请核对 Skydive 和草稿，勿重复发送',
  'manual_changed': '无法核对指令，已停止监测。请检查 Skydive',
  'integrity_mismatch': 'Skydive 完整性级别更高，已停止派发',
  'collapsed': 'Skydive 输入面板已收起，请重新唤起后再试',
  'draft_unavailable': '当前没有可核对的编辑框，未清除草稿',
  'draft_mismatch': '原指令与当前草稿不匹配，已保留草稿',
  'probe_cleanup_failed': '未能确认测试指令已清空，请检查 Skydive',
  'probe_write_mismatch': '未能核对刚写入的测试标记',
  'focus_denied': '无法获得输入焦点，请确认 Skydive 输入框可用',
  'panel_focus_denied': '旧版面板未能切到前台，请确认桌面未锁定且没有弹窗',
  'button_unavailable': '发送按钮状态已变化，请核对 Skydive 输入框',
  'send_not_available': '未识别到可用的发送按钮或回车提示，请核对 Skydive 输入框',
  'send_disabled': 'Skydive 的发送按钮尚未启用，请检查登录和输入框',
  'button_not_invokable': '当前 Skydive 发送按钮不支持自动点击，未尝试发送',
  'ambiguous_send': '发现多个发送按钮，已停止以免误发',
  'draft_retained': '已尝试发送，但指令仍在输入框，未观察到执行。请先核对，避免重复发送',
  'unexpected_input_site': '焦点不在 Skydive 的输入控件内，未按回车',
  'key_held': '检测到按键未松开，已停止发送',
  'button_key_failed': '未能确认按钮激活结果，请先核对 Skydive',
  'enter_failed': '未能确认回车发送结果，请先核对 Skydive',
  'draft_changed': 'Skydive 输入框内容发生变化，请核对草稿',
  'finished_unverified': 'Skydive 已结束，请在目标应用中核对结果',
  'expected_already_present': '预期文字已在窗口中，未派发',
  'app_not_open': '请先打开 Edge',
  'multiple_instances': '请仅保留一个可见的 Edge 窗口',
  'window_unavailable': '请恢复目标窗口',
  'history_write_failed': '执行记录写入失败',
  'timeout': '等待窗口回执超时',
  'queue_expired': '已超过最长等待时间，未派发',
  'capture_missing': '没有找到带标记的结果，请核对目标',
  'capture_unchanged': '结果与执行前一致，未采用旧值',
  'capture_ambiguous': '找到多个同前缀窗口，请使用唯一标记',
  'capture_invalid': '结果内容、长度或来源不符合要求',
  'capture_unavailable': '无法读取结果，请检查窗口、文件或剪贴板',
  'verification_failed': '结果验证未通过，请检查后恢复派发',
  'invalid_params': '参数校验未通过',
  'draft_present': 'Skydive 中已有草稿，可在「连接与设置」核对清理',
  'tool_changed': '接口配置已更改',
  'tool_failed': '接口查询失败',
  'user_cancelled': '已从队列取消',
  'tray_exit': '中转退出时取消',
  'composer_not_open': '请打开 Skydive 输入框',
  'history_busy': '记录目录正被占用',
  'skydive_missing': '未检测到 Skydive 进程',
  'skydive_unknown': 'Skydive 进程检测异常',
};
Map<String, RowData> processInfo(RowData row) {
  final info = row['processInfo'];
  if (info is! Map) return {};
  return {
    for (final role in ['worker', 'sender', 'skydive', 'notepad'])
      if (info[role] is Map)
        role: {
          for (final key in [
            'pid',
            'integrityRid',
            'integrityLevel',
            'tokenElevation',
            'tokenUIAccess',
            'workerPidMatch',
          ])
            if (info[role].containsKey(key)) key: info[role][key],
        },
  };
}

String processLine(String role, RowData p) {
  final name = const {
    'worker': '工作进程',
    'sender': '实际按键进程',
    'skydive': 'Skydive',
    'notepad': '记事本',
  }[role];
  String flag(dynamic v) => v == null
      ? '未知'
      : v == true
      ? '是'
      : '否';
  final match = p['workerPidMatch'];
  return '$name  ·  PID ${p["pid"]}  ·  ${p["integrityLevel"]} (${p["integrityRid"] ?? "未知"})\n已提升 ${flag(p["tokenElevation"])}   UIAccess ${flag(p["tokenUIAccess"])}${match == null ? "" : "   与授权进程 PID 一致 ${flag(match)}"}';
}

String deliveryReport(RowData row) {
  final trace = row['delivery'] as List? ?? [];
  return const JsonEncoder.withIndent('  ').convert({
    for (final key in [
      'state',
      'reason',
      'elapsedMs',
      'attempted',
      'submitted',
      'working',
      'manualEnter',
      'inputProbe',
      'workerPid',
      'workerRuntime',
    ])
      if (row.containsKey(key)) key: row[key],
    if (row['processInfo'] is Map) 'processInfo': processInfo(row),
    'delivery': [
      for (final event in trace.whereType<Map>())
        {
          for (final key in ['ms', 'stage', 'inserted', 'win32'])
            if (event.containsKey(key)) key: event[key],
        },
    ],
  });
}

String deliveryLine(Map event) {
  final stage =
      const {
        'draft_removed': '已自动清理本次草稿',
        'manual_wait': '等待手动回车',
        'manual_observed': '手动模式已观察到任务启动',
        'written': '已写入输入框',
        'sent': '已操作发送控件',
        'working': '观察到执行',
        'invoke': '调用发送按钮',
        'legacy': '调用按钮默认操作',
        'enter_vk': '回车 · 虚拟键',
        'enter_scan': '回车 · 扫描码',
        'button_key_vk': '激活发送按钮',
      }[event['stage']] ??
      '发送检查';
  final count = event['inserted'];
  final code = event['win32'];
  return '${event["ms"]} ms   $stage${count == null ? "" : " · $count/2"}${count == null || count == 2 ? "" : " · Win32 $code"}';
}

String runtimeCheckMessage(RowData result) {
  if (result['ok'] == true) return '通信 3/3 通过 · 未测试按键';
  final code = result['code'];
  if (code is! int) return '未收到有效的自检结果，请检查控制台和中转版本。';
  final reason = switch (code) {
    2 => '工作进程参数不匹配，请确认所有组件来自同一版本',
    3 || 21 => '进程身份或会话校验失败',
    4 || 22 => '运行时或 Windows UI 自动化初始化失败',
    5 || 7 => '通信内容校验失败，请确认所有组件来自同一版本',
    6 => '旧版通信超时或中断，请使用新版完整目录',
    8 || 9 => '自检进程未按时结束',
    10 => '缺少 .NET 10 宿主或工作进程文件，请完整解压到新目录',
    -2146233082 => '.NET 执行引擎异常，工作进程已退出',
    11 => 'Windows 未能启动工作进程，请检查文件和运行权限',
    12 => '等待连接超过 15 秒，工作进程未连上',
    13 => '已连接，等待首次回复超过 10 秒',
    14 => '已收到首次回复，后续通信超时',
    15 || 23 => '工作进程在自检完成前断开',
    16 => '等待自检主进程超时',
    20 => '工作进程无法连接本地管道',
    1 => '自检主进程异常',
    _ => '工作进程提前退出',
  };
  final id = code < 0
      ? '0x${code.toUnsigned(32).toRadixString(16).padLeft(8, '0').toUpperCase()}'
      : '$code';
  return '自检失败（$id）· $reason';
}

String runtimeName(dynamic runtime) => switch (runtime) {
  'net10' => '.NET 10',
  'framework' => '.NET Framework',
  _ => '版本未知',
};

String? inputDiagnostic(RowData row) {
  final input = row['input'];
  if (input is! Map || input['inserted'] is! int || input['win32'] is! int) {
    return null;
  }
  final count = input['inserted'];
  final mode = input['mode'] == 'scan' ? '扫描码' : '虚拟键';
  final code = input['win32'];
  final advice = count == 1
      ? '可能已触发，请勿重发。'
      : switch (code) {
          5 => '系统拒绝访问，请检查启动授权。',
          0 => '系统未提供具体错误，请检查当前桌面的输入状态。',
          _ => '请检查当前桌面的输入状态。',
        };
  return 'Windows 接收 $count/2 个按键事件 · $mode · Win32 $code\n$advice';
}

const issues = {
  'ENOSPC': '磁盘空间不足',
  'EPERM': '记录文件被占用或无权替换',
  'EACCES': '无法访问记录文件',
  'EBUSY': '文件被其他程序占用',
  'ENOENT': '记录目录缺失',
  'EIO': '磁盘读写错误',
  'EROFS': '存储位置不可写',
};
String timeOf(dynamic at, {bool date = true}) {
  if (at is! int) return '—';
  final t = DateTime.fromMillisecondsSinceEpoch(at);
  String two(int i) => i.toString().padLeft(2, '0');
  return '${date ? '${two(t.month)}/${two(t.day)}  ' : ''}${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String duration(dynamic ms) =>
    ms is num ? '${(ms / 1000).toStringAsFixed(1)} 秒' : '—';
TextStyle type(
  double size, {
  FontWeight weight = FontWeight.w500,
  Color color = ink,
}) => TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.4);
Widget gap(double size) => SizedBox(width: size, height: size);
Widget txt(
  String s, [
  double size = 14,
  Color color = ink,
  FontWeight weight = FontWeight.w500,
]) => Text(
  s,
  style: type(size, color: color, weight: weight),
  overflow: TextOverflow.ellipsis,
);
void main(List<String> args) {
  if (args.length == 3 &&
      args.first == '--replay' &&
      args.last == '--self-test' &&
      validClip(args[1])) {
    runApp(ReplayCheck(file: args[1]));
    return;
  }
  runApp(
    ConsoleApp(
      client: RelayClient(),
      studio: args.contains('--studio'),
      initialUpdate: args.length == 1 && args.first == '--check-update',
      replay:
          args.length == 2 && args.first == '--replay' && validClip(args.last)
          ? args.last
          : null,
    ),
  );
}

class ConsoleApp extends StatelessWidget {
  const ConsoleApp({
    super.key,
    required this.client,
    this.studio = false,
    this.initialUpdate = false,
    this.replay,
  });
  final String? replay;
  final bool studio, initialUpdate;
  final RelayClient client;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'DiveCue',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: indigo,
        primary: indigo,
        surface: Colors.white,
      ),
      fontFamily: 'Microsoft YaHei UI',
      dividerColor: line,
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 400),
      ),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(40),
          padding: EdgeInsets.zero,
          alignment: Alignment.center,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: indigo,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          minimumSize: const Size(0, 42),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xfff3f5fa),
        hintStyle: type(14, color: const Color(0xff738099)),
        floatingLabelStyle: const TextStyle(
          color: muted,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: indigo, width: 1.4),
        ),
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    ),
    home: replay != null
        ? ReplayView(file: replay!, title: '本地录像', standalone: true)
        : studio
        ? Studio(client: client)
        : Home(client: client, initialUpdate: initialUpdate),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.client, this.initialUpdate = false});
  final bool initialUpdate;
  final RelayClient client;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int page = 0;
  RowData h = {'state': 'loading'};
  Timer? timer;
  bool fetching = false, changing = false;
  final search = TextEditingController();
  bool onlyIssues = false, onlyVideo = false, onlyVerified = false;
  String get query => search.text.trim().toLowerCase();
  int generation = 0;
  String get phase => h['state'] ?? 'offline';
  bool get old => h['legacy'] == true;
  bool get waiting => phase == 'paused';
  bool get online => phase == 'ready' || waiting;
  bool get available => online && !old && !changing;
  bool get active => h['active'] != null;
  String? get clientIssue => skydiveIssue(h);
  bool get blocked => clientIssue != null;
  bool get canResume =>
      available && waiting && !blocked && h['canResume'] != false;
  String get status => switch (phase) {
    'ready' || 'paused' when blocked && h['history'] != 'error' => clientIssue!,
    'ready' when h['current']?['waitingForEnter'] == true => '等待手动回车',
    'ready' when h['current']?['inputProbe'] == true => '等待记事本换行',
    'ready' when active && h['current']?['action'] == 'desktop' =>
      h['current']['working'] == true
          ? 'Skydive 执行中'
          : h['current']['attempted'] == true
          ? '等待执行确认'
          : '正在派发',
    'ready' => active ? '正在执行' : '服务就绪',
    'paused' => '派发已暂停',
    'starting' => '等待授权',
    'draining' => '正在退出',
    'loading' => '正在连接',
    'unreachable' => '连接异常',
    _ => '中转未启动',
  };
  String get detail {
    if (h['current']?['waitingForEnter'] == true) {
      return '核对 Skydive 指令后，60 秒内只按一次 Enter。';
    }
    if (old) {
      return h['history'] == 'error'
          ? '旧版因记录写入失败暂停。请从托盘退出旧版后启动新版。'
          : '旧版服务仅支持查看状态。请从托盘退出旧版后再启动新版。';
    }
    if (phase == 'offline') {
      if (blocked) return '$clientIssue。请先打开官方客户端，启动中转后会持续检测。';
      return '启动时需确认一次 Windows 授权，关闭控制台后中转仍会运行。';
    }
    if (phase == 'unreachable') return '无法读取本机会话，请检查服务和当前登录用户。';
    if (phase == 'draining') return '停止接收新任务，正在等待当前操作完成。';
    if (phase == 'starting') {
      return '请核对 Windows 授权窗口。默认进程为 DiveCueHost.exe，测试进程为包内 net10\\dotnet.exe。';
    }
    if (phase == 'loading') return '正在获取本机状态。';
    if (h['history'] == 'error') {
      return '${issues[h['historyIssue']] ?? '执行记录写入失败'}。请检查目录和磁盘，再点恢复派发。';
    }
    if (blocked) {
      final next = h['skydiveStatus'] == 'unknown'
          ? '正在重新检测当前 Windows 会话。'
          : '请打开本会话中的官方客户端。';
      if (active) return '$next已停止新派发，请先核对当前任务的执行结果。';
      if (queue.isNotEmpty) {
        return '$next已保留 ${queue.length} 条等待任务，核对后请手动恢复。';
      }
      return '$next检测期间暂停接收新任务。';
    }
    if (['skydive_missing', 'skydive_unknown'].contains(h['failure'])) {
      return active
          ? '已检测到 Skydive，正在等待当前任务结束。'
          : '已检测到 Skydive。请核对执行记录和等待队列，再恢复派发。';
    }
    if (h['failure'] != null) {
      return '${failures[h['failure']] ?? h['failure']}。请核对执行记录后恢复。';
    }
    if (waiting) return active ? '当前任务继续执行，队列将等待恢复。' : '新任务暂不接收，等待队列已保留。';
    if (active) return '当前任务   ${h['active']}';
    if (h['accepting'] == false) return '等待队列已满，请稍后再提交。';
    return h['skydive'] == true
        ? '已检测到 Skydive 进程，正在监听本机请求。'
        : '正在监听本机请求，等待下一条任务。';
  }

  List<RowData> get rows => (h['rows'] as List? ?? []).cast<RowData>();
  List<RowData> get queue => (h['queue'] as List? ?? []).cast<RowData>();
  bool attention(RowData r) =>
      [
        'review',
        'unverified',
        'interrupted',
        'cancelled',
      ].contains(r['state']) ||
      ['missing', 'failed'].contains(r['recording']) ||
      ['changed', 'failed'].contains(r['toolState']) ||
      (r['events'] as List? ?? []).any((e) => e['step']?['state'] == 'failed');
  @override
  void initState() {
    super.initState();
    if (widget.initialUpdate) {
      page = 3;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) checkUpdate();
      });
    }
    refresh();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> refresh({bool force = false}) async {
    if ((fetching || changing) && !force) return;
    final n = ++generation;
    fetching = true;
    RowData data;
    try {
      data = await widget.client.invoke('dashboard');
    } catch (_) {
      data = {'state': 'unreachable', 'rows': rows};
    }
    if (!mounted || generation != n) return;
    setState(() {
      h = data;
      fetching = false;
    });
  }

  void toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> apply(Future<void> Function() operation) async {
    if (changing || !mounted) return;
    setState(() => changing = true);
    try {
      await operation();
    } catch (e) {
      toast(
        e is Exception && e.toString().startsWith('Exception: ')
            ? e.toString().substring(11)
            : '操作失败，请检查中转状态和安装目录',
      );
    } finally {
      if (mounted) {
        setState(() => changing = false);
        await refresh(force: true);
      }
    }
  }

  Future<bool> confirm(String title, String message, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> control(String action, [RowData? row]) async {
    if (action == 'quit' &&
        !await confirm('退出中转？', '当前桌面任务会完成后退出。仍在准备的查询和所有等待任务将取消。', '退出中转')) {
      return;
    }
    if (action == 'cancel' &&
        !await confirm('取消等待任务？', '将从队列移除 ${row?['id']}。', '确认取消')) {
      return;
    }
    await apply(() async {
      await widget.client.invoke('control', {
        'action': action,
        if (row != null) ...{'id': row['id'], 'recordId': row['recordId']},
      });
    });
  }

  void tools() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: motion(context, 340),
        reverseTransitionDuration: motion(context, 220),
        pageBuilder: (_, a, b) => Studio(client: widget.client),
        transitionsBuilder: (_, a, b, child) => reveal(child, a),
      ),
    );
  }

  void clearFilters() {
    search.clear();
    onlyIssues = onlyVideo = onlyVerified = false;
  }

  void go(int dest, {bool verified = false, bool issuesOnly = false}) =>
      setState(() {
        page = dest;
        clearFilters();
        onlyVerified = verified;
        onlyIssues = issuesOnly;
      });

  int libraryRevision = 0;
  FlowDraft flowDraft = FlowDraft();
  bool get canDispatch =>
      available &&
      !waiting &&
      !blocked &&
      h['accepting'] != false &&
      h['sessionDisconnected'] != true;
  bool get canQueue =>
      h['canQueue'] == true &&
      available &&
      !waiting &&
      !blocked &&
      h['sessionDisconnected'] != true;
  bool get hasLibrary => h['library'] == true;
  void editPlan(RowData row) {
    if (row['task']['nodes'] != null) {
      flowDraft = FlowDraft.load(row);
      openFlow();
    } else {
      compose(row);
    }
  }

  Future<void> openFlow() async {
    final history = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SequenceView(
          draft: flowDraft,
          offline: h['offlineEditor'] == true,
          client: widget.client,
          desktop:
              (h['desktopApps'] as List? ?? const []).contains('auto') &&
              h['desktopVideo'] == true,
          screen: h['desktopRecording'] == true,
          taskVideo: h['taskVideo'] == true,
          library: hasLibrary,
        ),
      ),
    );
    if (mounted && history != true && flowDraft.row != null) {
      libraryRevision++;
      go(4);
    }
    if (mounted && history == true) {
      go(2);
      await refresh(force: true);
    }
  }

  Future<List<RowData>> loadPlans() async {
    final response = await widget.client.invoke('library', {'op': 'list'});
    return (response['items'] as List).cast<RowData>();
  }

  Future<FlowDraft?> chooseFlow(String prompt) async {
    final data = loadPlans();
    return showDialog<FlowDraft>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('新建流程任务'),
        scrollable: true,
        content: SizedBox(
          width: 450,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('在画布中编辑节点和分支，保存时可设置定时与外部触发。', style: type(13, color: muted)),
              gap(14),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                tileColor: ice,
                leading: const Icon(Icons.add_box_outlined, color: indigo),
                title: txt('新建画布', 15, indigo, FontWeight.w700),
                subtitle: Text(
                  prompt.trim().isEmpty ? '从一个起始节点开始' : '将当前指令带入桌面节点',
                ),
                onTap: () => Navigator.pop(c, FlowDraft.blank(prompt)),
              ),
              ListTile(
                leading: const Icon(Icons.route_outlined, color: indigo),
                title: const Text('使用示例流程'),
                subtitle: const Text('含数据、条件和两个桌面分支'),
                onTap: () => Navigator.pop(c, FlowDraft()),
              ),
              const Divider(color: line, height: 24),
              txt('从任务库复用', 14, ink, FontWeight.w700),
              gap(5),
              Text(
                '创建独立副本，默认关闭定时与外部触发。原任务保持不变。',
                style: type(12, color: muted),
              ),
              gap(8),
              FutureBuilder<List<RowData>>(
                future: data,
                builder: (context, state) {
                  if (state.hasError) {
                    return Text(
                      planError(state.error!),
                      style: type(13, color: red),
                    );
                  }
                  if (!state.hasData) return const LinearProgressIndicator();
                  final flows = state.data!.where(
                    (r) => r['task']['nodes'] != null,
                  );
                  if (flows.isEmpty) return txt('暂无已保存的流程', 13, muted);
                  return Column(
                    children: [
                      for (final r in flows)
                        ListTile(
                          leading: const Icon(
                            Icons.account_tree_outlined,
                            color: indigo,
                          ),
                          title: txt(r['task']['name']),
                          subtitle: Text('${r["task"]["nodes"].length} 个节点'),
                          trailing: const Icon(Icons.copy_outlined, size: 17),
                          onTap: () => Navigator.pop(c, FlowDraft.copy(r)),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }

  Future<void> compose([RowData? row]) async {
    final modes = h['desktopApps'] as List? ?? const ['auto'];
    final saved = row?['task'];
    bool automatic = saved == null
        ? modes.contains('auto')
        : saved['app'] == 'auto';
    String prompt = saved?['prompt'] ?? '', expected = saved?['expected'] ?? '';
    final options = PlanOptions(row);
    final supported = h['desktopVideo'] == true;
    final screen = h['desktopRecording'] == true;
    final independent = h['taskVideo'] == true;
    bool explicit = saved?['recordMode'] == 'task';
    bool record = explicit || (screen && saved?['record'] != false);
    FlowDraft? newFlow;
    bool editedRecording = false;
    bool busy = false, multi = false, savedOnly = false;
    final useLibrary = hasLibrary;
    final id = widget.client.newId();
    String? error;

    String? issue() {
      if (prompt.trim().isEmpty || prompt.length > 700) return '请输入 1–700 个字符。';
      if (!automatic &&
          expected.isNotEmpty &&
          (expected.length > 160 || expected.trim().isEmpty)) {
        return '预期文字应为 1–160 个字符或留空。';
      }
      if (RegExp(
        r'[\p{Cc}\p{Cf}]',
        unicode: true,
      ).hasMatch(prompt + (automatic ? '' : expected))) {
        return '桌面指令请使用单行文字。';
      }
      return null;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (ctx, update) {
          void changed() => update(() => error = null);
          Future<void> submit(bool run) async {
            if (busy) return;
            update(() {
              busy = true;
              error = null;
            });
            final spec = {
              'app': automatic ? 'auto' : 'msedge',
              'prompt': prompt,
              if (!automatic && expected.isNotEmpty) 'expected': expected,
            };
            bool dispatched = false;
            try {
              if (useLibrary) {
                final params = run
                    ? await askParams(ctx, options.data(prompt))
                    : <String, dynamic>{};
                if (!ctx.mounted || params == null) {
                  if (ctx.mounted) update(() => busy = false);
                  return;
                }
                row = await savePlan(widget.client, {
                  ...spec,
                  ...options.data(prompt.trim()),
                  'record': editedRecording
                      ? record
                      : saved?['record'] ?? record,
                  if (explicit) 'recordMode': 'task',
                }, row);
                if (run) {
                  dispatched = true;
                  await runPlan(widget.client, row!, params);
                }
              } else {
                dispatched = true;
                await widget.client.invoke('desktop', {
                  'id': id,
                  'action': 'desktop',
                  ...spec,
                  if (supported && !record) 'record': false,
                  if (explicit) 'recordMode': 'task',
                });
              }
              savedOnly = !run;
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              if (!ctx.mounted) return;
              if (dispatched && e is! DispatchRejected) {
                Navigator.pop(ctx, false);
                return;
              }
              update(() {
                busy = false;
                error = planError(e);
              });
            }
          }

          final reference = useLibrary
              ? referenceIssue([prompt], options.parameters)
              : null;
          final valid =
              !busy && issue() == null && options.valid && reference == null;
          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              scrollable: true,
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: txt(
                      row == null ? '新建任务' : '编辑任务',
                      20,
                      ink,
                      FontWeight.w700,
                    ),
                  ),
                  if (row == null)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              if (useLibrary) {
                                newFlow = await chooseFlow(
                                  automatic ? prompt : '',
                                );
                                if (!c.mounted || newFlow == null) return;
                                if (newFlow!.parameters.isEmpty &&
                                    definitionsIssue(
                                          options.parameters,
                                          false,
                                        ) ==
                                        null) {
                                  newFlow!.parameters = parameterCopy({
                                    'parameters': options.parameters,
                                  });
                                }
                              }
                              multi = true;
                              Navigator.pop(c);
                            },
                      icon: const Icon(Icons.account_tree_outlined, size: 17),
                      label: Text(useLibrary ? '流程任务' : '多步骤任务'),
                    ),
                ],
              ),
              content: SizedBox(
                width: 490,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (modes.contains('msedge') && modes.contains('auto')) ...[
                      ScopeChoices(
                        automatic: automatic,
                        select: busy
                            ? null
                            : (v) {
                                automatic = v;
                                changed();
                              },
                      ),
                      gap(12),
                    ],
                    Text(
                      automatic
                          ? 'Skydive 将直接操作桌面，请收起敏感窗口并留出键鼠。'
                          : '请先打开 Edge，遇到登录请接手。',
                      style: type(13, color: muted),
                    ),
                    gap(14),
                    TextFormField(
                      initialValue: prompt,
                      autofocus: row == null,
                      readOnly: busy,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: 700,
                      onChanged: (v) {
                        prompt = v;
                        changed();
                      },
                      decoration: InputDecoration(
                        hintText: '例如，用计算器算出 125 × 36，把结果写入新建的记事本标签页',
                        errorText: prompt.isEmpty ? null : issue(),
                      ),
                    ),
                    if (!automatic)
                      TextFormField(
                        initialValue: expected,
                        readOnly: busy,
                        maxLength: 160,
                        onChanged: (v) {
                          expected = v;
                          changed();
                        },
                        decoration: const InputDecoration(
                          labelText: '预期出现的完整文字（选填）',
                          helperText: '留空时需要在目标应用核对结果',
                        ),
                      ),
                    if (supported)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: txt(useLibrary ? '录制此任务的桌面操作' : '录制本次桌面操作'),
                        subtitle: Text(
                          recordingHint(independent, screen, explicit, record),
                        ),
                        value: record,
                        onChanged: busy || (!independent && !screen)
                            ? null
                            : (v) {
                                record = v!;
                                explicit = independent && record;
                                editedRecording = true;
                                changed();
                              },
                      ),
                    if (useLibrary) ...[
                      const Divider(height: 26),
                      options.fields(changed, busy),
                      if (reference != null)
                        Text(reference, style: type(12, color: warm)),
                    ] else
                      Text(
                        '当前中转版本仅支持单次派发，请从托盘退出旧版后启动新版以保存任务。',
                        style: type(12, color: warm),
                      ),
                    if (error != null)
                      Text(error!, style: type(13, color: red)),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(c),
                  child: const Text('取消'),
                ),
                if (useLibrary)
                  OutlinedButton(
                    onPressed: valid ? () => submit(false) : null,
                    child: const Text('仅保存'),
                  ),
                FilledButton(
                  onPressed: valid && (canDispatch || options.wait && canQueue)
                      ? () => submit(true)
                      : null,
                  child: Text(
                    busy
                        ? '正在处理'
                        : useLibrary
                        ? (!canDispatch && canQueue ? '保存并排队' : '保存并执行')
                        : '交给 Skydive 执行',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (multi) {
      if (newFlow != null) flowDraft = newFlow!;
      await openFlow();
      return;
    }
    if (ok == null) return;
    go(
      savedOnly || useLibrary && !ok
          ? 4
          : ok
          ? 1
          : 2,
    );
    if (!ok && !useLibrary) search.text = id;
    toast(
      !ok
          ? '未能确认派发，请先核对任务库和执行记录，避免重复派发。'
          : savedOnly
          ? '已保存到任务库'
          : useLibrary
          ? '已保存，中转已接单，等待 Skydive 执行'
          : '中转已接单，等待 Skydive 执行  $id',
    );
    await refresh(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 960;
    final narrow = width < 700;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffe9edfb), Color(0xfff7f8fc), Color(0xffedf2fa)],
          ),
        ),
        child: Row(
          children: [
            if (!narrow) sidebar(compact),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 34),
                child: Column(
                  children: [
                    SizedBox(
                      height: 82,
                      child: Row(
                        children: [
                          Expanded(
                            child: txt(pages[page], 24, ink, FontWeight.w700),
                          ),
                          IconButton(
                            onPressed: changing
                                ? null
                                : () => refresh(force: true),
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            tooltip: '刷新状态',
                          ),
                          gap(8),
                          if (width >= 920)
                            TextButton.icon(
                              onPressed: openFlow,
                              icon: const Icon(Icons.route_outlined, size: 18),
                              label: const Text('流程画布'),
                            )
                          else
                            IconButton(
                              onPressed: openFlow,
                              tooltip: '流程画布',
                              icon: const Icon(Icons.route_outlined, size: 19),
                            ),
                          gap(8),
                          if (width >= 570) ...[
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: line),
                                backgroundColor: Colors.white70,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                minimumSize: const Size(0, 42),
                              ),
                              onPressed: tools,
                              icon: const Icon(
                                Icons.account_tree_outlined,
                                size: 17,
                              ),
                              label: const Text('接口与编排'),
                            ),
                            gap(10),
                          ] else ...[
                            IconButton(
                              onPressed: tools,
                              tooltip: '接口与编排',
                              icon: const Icon(
                                Icons.account_tree_outlined,
                                size: 19,
                              ),
                            ),
                            gap(8),
                          ],
                          FilledButton.icon(
                            onPressed: canDispatch || hasLibrary
                                ? () => compose()
                                : null,
                            icon: const Icon(Icons.add, size: 19),
                            label: const Text('新建任务'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: page == 4
                          ? hasLibrary
                                ? TaskLibrary(
                                    key: ValueKey(libraryRevision),
                                    client: widget.client,
                                    ready: canDispatch,
                                    queueable: canQueue,
                                    offline: h['offlineEditor'] == true,
                                    edit: editPlan,
                                    history: (id) {
                                      go(2);
                                      search.text = id;
                                    },
                                  )
                                : Center(
                                    child: Text(
                                      online
                                          ? "请先从托盘退出旧版中转并启动新版。"
                                          : "请先启动中转服务，再使用本机任务库。",
                                    ),
                                  )
                          : page == 2
                          ? historyPage()
                          : ListView(
                              key: ValueKey(page),
                              padding: const EdgeInsets.only(bottom: 26),
                              children: [
                                if (page == 0) ...[
                                  hero(),
                                  gap(18),
                                  stats(),
                                  gap(24),
                                  section(
                                    '最近执行',
                                    TextButton(
                                      onPressed: () => go(2),
                                      child: const Text('全部记录  →'),
                                    ),
                                  ),
                                  history(rows.take(5).toList()),
                                ],
                                if (page == 1) ...[
                                  hero(),
                                  gap(20),
                                  section(
                                    '等待队列',
                                    txt(
                                      old
                                          ? '旧版仅支持查看数量'
                                          : '${queue.length} / 24',
                                      13,
                                      muted,
                                    ),
                                  ),
                                  card(
                                    queue.isEmpty
                                        ? empty('暂无等待任务', Icons.layers_outlined)
                                        : Column(
                                            children: [
                                              for (final r in queue)
                                                queueRow(r),
                                            ],
                                          ),
                                  ),
                                ],
                                if (page == 3) ...settings(),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: !narrow
          ? null
          : NavigationBar(
              selectedIndex: page,
              onDestinationSelected: go,
              destinations: [
                for (int i = 0; i < pages.length; i++)
                  NavigationDestination(
                    icon: Icon(pageIcons[i]),
                    label: pages[i],
                  ),
              ],
            ),
    );
  }

  Widget sidebar(bool small) => Container(
    width: small ? 76 : 214,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .52),
      border: const Border(right: BorderSide(color: Colors.white70)),
    ),
    padding: EdgeInsets.symmetric(vertical: 26, horizontal: small ? 10 : 16),
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset('brand.png', width: 37),
            if (!small) ...[
              gap(10),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: txt('DiveCue', 18, ink, FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
        gap(42),
        for (int i = 0; i < pages.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tooltip(
              message: small ? pages[i] : '',
              child: Material(
                color: i == page ? const Color(0xffe1e6ff) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => go(i),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisAlignment: small
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        Icon(
                          pageIcons[i],
                          size: 21,
                          color: page == i ? indigo : muted,
                        ),
                        if (!small) ...[
                          gap(13),
                          txt(
                            pages[i],
                            14,
                            page == i ? indigo : muted,
                            page == i ? FontWeight.bold : FontWeight.w500,
                          ),
                          const Spacer(),
                          if (i == 1 && (h['queued'] ?? 0) > 0)
                            txt('${h['queued']}', 13, indigo),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        const Spacer(),
        if (!small && MediaQuery.sizeOf(context).height >= 520) ...[
          const Divider(),
          gap(16),
          Row(
            children: [
              gap(8),
              Icon(Icons.desktop_windows_outlined, color: muted, size: 20),
              gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [txt('本机工作区', 13), txt(consoleVersion, 11, muted)],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
  Widget card(Widget child) => Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .86),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0a23345c),
          blurRadius: 16,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
  Widget section(String name, Widget action) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [txt(name, 17, ink, FontWeight.bold), const Spacer(), action],
    ),
  );
  Widget hero() {
    final warning = blocked || waiting || old || phase == 'unreachable';
    final accent = warning ? const Color(0xffffd397) : ice;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment(-1, -.55),
          end: Alignment(1, .55),
          colors: [Color(0xff172340), Color(0xff263970), Color(0xff5652b6)],
          stops: [0, .55, 1],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(child: _Signal(active: active)),
          ),
          Padding(
            padding: const EdgeInsets.all(25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 10,
                      color: warning
                          ? accent
                          : online
                          ? const Color(0xff6be5c2)
                          : const Color(0xffb7c7f6),
                    ),
                    gap(10),
                    AnimatedSwitcher(
                      duration: motion(context, 220),
                      child: KeyedSubtree(
                        key: ValueKey(status),
                        child: txt(status, 22, Colors.white, FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                gap(8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 515),
                  child: Text(
                    detail,
                    style: type(13, color: const Color(0xffe1e6fe)),
                  ),
                ),
                gap(22),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!old)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: ink,
                          disabledBackgroundColor: Colors.white24,
                        ),
                        onPressed: phase == 'offline' && !changing
                            ? () => apply(() => widget.client.launch(false))
                            : blocked && online
                            ? () => refresh(force: true)
                            : (waiting ? canResume : available)
                            ? () => control(waiting ? 'resume' : 'pause')
                            : null,
                        icon: Icon(
                          blocked && online
                              ? Icons.refresh_rounded
                              : waiting || phase == 'offline'
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                          size: 19,
                        ),
                        label: Text(
                          phase == 'offline'
                              ? '启动服务'
                              : blocked && online
                              ? '刷新状态'
                              : waiting
                              ? '恢复派发'
                              : '暂停派发',
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () => go(3),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.monitor_heart_outlined, size: 18),
                      label: const Text('运行诊断'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget stats() {
    final metrics = [
      ('当前执行', active ? '1' : '0', Icons.bolt_rounded),
      ('等待派发', '${h['queued'] ?? 0}', Icons.layers_outlined),
      (
        '已核验',
        '${rows.where((r) => r['state'] == 'verified').length}',
        Icons.check_circle_outline,
      ),
      ('需处理', '${rows.where(attention).length}', Icons.error_outline),
    ];
    return card(
      LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth < 620 ? 2 : 4;
          return Wrap(
            children: [
              for (final (i, m) in metrics.indexed)
                SizedBox(
                  width: c.maxWidth / cols,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      go(i < 2 ? 1 : 2, verified: i == 2, issuesOnly: i == 3);
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 18),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(
                        border: i % cols == 0
                            ? null
                            : const Border(left: BorderSide(color: line)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            m.$3,
                            color: const [
                              indigo,
                              Color(0xff7855c6),
                              success,
                              warm,
                            ][i],
                            size: 21,
                          ),
                          gap(10),
                          Expanded(child: txt(m.$1, 13, muted)),
                          txt(m.$2, 23, ink, FontWeight.w600),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget empty(String text, IconData icon) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: muted, size: 32),
          gap(12),
          txt(text, 14, muted),
        ],
      ),
    ),
  );
  Widget queueRow(RowData r) => ListTile(
    title: txt(r['id']),
    subtitle: txt(
      r['expiresAt'] != null
          ? '${const ["低", "普通", "高"][r["priority"] ?? 1]}优先级 · ${timeOf(r["expiresAt"])} 前开始'
          : r['stepCount'] != null
          ? '${r['stepCount']} 步查询'
          : '历史任务',
      12,
      muted,
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: available && r != queue.first
              ? () => control('first', r)
              : null,
          icon: const Icon(Icons.vertical_align_top),
          tooltip: '移到队首',
        ),
        IconButton(
          onPressed: available ? () => control('cancel', r) : null,
          icon: const Icon(Icons.close),
          tooltip: '取消等待',
        ),
      ],
    ),
  );
  bool matches(RowData row, String term) {
    if (onlyVideo && row['video'] == null ||
        onlyIssues && !attention(row) ||
        onlyVerified && row['state'] != 'verified') {
      return false;
    }
    if (term.isEmpty) return true;
    final fields = [
      row['id'],
      row['channel'] ?? '本机',
      row['planId'] ?? '',
      row['tool'],
      labels[row['state']],
      row['reason'],
      failures[row['reason']],
      row['toolError'],
      for (final event in row['events'] ?? [])
        if (event['step'] != null) ...[
          event['step']['name'],
          event['step']['tool'],
          event['step']['error'],
        ],
    ];
    return fields.whereType<String>().any(
      (s) => s.toLowerCase().contains(term),
    );
  }

  Widget historyPage() {
    final all = rows;
    final term = query;
    final results = all.where((r) => matches(r, term)).toList();
    final filtered = onlyVideo || onlyVerified || onlyIssues || term.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 265,
                child: TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: '搜索编号、来源、工具或步骤',
                    fillColor: Colors.white,
                    isDense: true,
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清空搜索',
                            onPressed: () => setState(search.clear),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                  ),
                ),
              ),
              FilterChip(
                selected: onlyVerified,
                onSelected: (b) => setState(() => onlyVerified = b),
                label: const Text('已核验'),
              ),
              FilterChip(
                selected: onlyIssues,
                onSelected: (b) => setState(() => onlyIssues = b),
                label: const Text('需处理'),
              ),
              FilterChip(
                selected: onlyVideo,
                onSelected: (b) => setState(() => onlyVideo = b),
                label: const Text('有录像'),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: txt(
                  filtered
                      ? '匹配 ${results.length} / ${all.length} 条'
                      : '共 ${all.length} 条记录',
                  13,
                  muted,
                ),
              ),
              if (filtered)
                TextButton(
                  onPressed: () => setState(clearFilters),
                  child: const Text('重置筛选'),
                ),
              TextButton.icon(
                onPressed: () => apply(() async {
                  await widget.client.invoke('history');
                }),
                icon: const Icon(Icons.play_circle_outline, size: 19),
                label: const Text('网页时间线'),
              ),
            ],
          ),
          gap(6),
          Expanded(child: history(results, full: true)),
        ],
      ),
    );
  }

  Widget history(List<RowData> data, {bool full = false}) => card(
    data.isEmpty
        ? empty(
            h['archiveUnreadable'] == true
                ? '无法打开本地记录'
                : rows.isEmpty
                ? '暂无执行记录'
                : '没有符合条件的执行记录',
            Icons.inbox_outlined,
          )
        : ListView.separated(
            key: full
                ? ValueKey((query, onlyIssues, onlyVideo, onlyVerified))
                : null,
            shrinkWrap: !full,
            physics: full ? null : const NeverScrollableScrollPhysics(),
            itemCount: data.length,
            separatorBuilder: (c, i) => const Divider(
              height: 1,
              indent: 18,
              endIndent: 18,
              color: line,
            ),
            itemBuilder: (c, i) {
              final r = data[i];
              final color = r['state'] == 'verified'
                  ? success
                  : attention(r)
                  ? warm
                  : muted;
              final channel = r['channel'] ?? '本机';
              final width = MediaQuery.sizeOf(context).width;
              return InkWell(
                onTap: () => showReceipt(r),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 18,
                  ),
                  child: Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xffedf0ff),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.all(9),
                        child: Icon(
                          r['stepCount'] != null
                              ? Icons.account_tree_outlined
                              : r['action'] == 'desktop'
                              ? Icons.desktop_windows_outlined
                              : Icons.chat_bubble_outline,
                          size: 18,
                          color: indigo,
                        ),
                      ),
                      gap(14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            txt(
                              r['inputProbe'] == true
                                  ? '记事本对照'
                                  : r['stepCount'] != null
                                  ? '组合查询  ·  ${r['stepCount']} 步'
                                  : r['action'] == 'desktop'
                                  ? '桌面执行'
                                  : r['tool'] ?? '历史任务',
                              14,
                              ink,
                              FontWeight.w600,
                            ),
                            gap(2),
                            txt(r['id'] ?? '', 12, muted),
                          ],
                        ),
                      ),
                      if (width > 600)
                        SizedBox(width: 95, child: txt(channel, 13, muted)),
                      if (width > 800)
                        SizedBox(
                          width: 132,
                          child: txt(timeOf(r['created']), 12, muted),
                        ),
                      if (width > 1030)
                        SizedBox(
                          width: 94,
                          child: txt(duration(r['elapsedMs']), 13, muted),
                        ),
                      if (width > 650) ...[
                        if (validClip(r['video']))
                          IconButton(
                            tooltip: '在应用内播放',
                            icon: const Icon(
                              Icons.play_circle_outline,
                              size: 22,
                              color: indigo,
                            ),
                            onPressed: () => openReplay(context, r),
                          )
                        else
                          const SizedBox(
                            width: 40,
                            child: Icon(
                              Icons.videocam_off_outlined,
                              size: 18,
                              color: Color(0xffbac2d4),
                            ),
                          ),
                        gap(6),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 5,
                          horizontal: 10,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: .09),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: txt(labels[r['state']] ?? '未知', 12, color),
                      ),
                      gap(12),
                      const Icon(Icons.chevron_right, size: 18, color: muted),
                    ],
                  ),
                ),
              );
            },
          ),
  );
  Future<void> showReceipt(RowData r) async {
    String? answer;
    RowData? output;
    if (r['outputSaved'] == true) {
      try {
        output = (await widget.client.invoke(
          "saved-output ${r['key']}",
        ))['output'];
      } catch (_) {}
    }
    if (['review', 'verified', 'unverified'].contains(r['state']) &&
        online &&
        RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(r['id'])) {
      try {
        final receipt = await widget.client.invoke('get ${r['id']}');
        if (receipt['recordId'] != null && receipt['recordId'] == r['key']) {
          answer = receipt['text'];
          output ??= receipt['output'];
        }
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: SelectableText(
                r['id'],
                style: type(17, weight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: '复制任务编号',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: r['id']));
                toast('任务编号已复制');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
            ),
          ],
        ),
        content: SizedBox(
          width: 490,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt(
                  '${r['channel']}    /    ${timeOf(r['created'])}    /    ${duration(r['elapsedMs'])}',
                  13,
                  muted,
                ),
                gap(18),
                if (r['unverifiedNodes'] is List) ...[
                  Text(
                    "待核对节点  #${(r['unverifiedNodes'] as List).join('、#')}",
                    style: type(13, color: indigo),
                  ),
                  gap(12),
                ],
                if (output != null) ...[
                  Row(
                    children: [
                      Expanded(child: txt("流程输出 · ${output['name']}", 14)),
                      IconButton(
                        tooltip: '复制输出',
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: output!['value'].toString()),
                          );
                          toast('结果已复制');
                        },
                      ),
                    ],
                  ),
                  SelectableText(output['value'].toString()),
                  gap(15),
                ] else if (r['outputSaved'] == true ||
                    r['outputError'] != null) ...[
                  const Text('结果无法读取，请检查原 Windows 账户及本地存档。'),
                  gap(12),
                ],
                if (r['workerRuntime'] != null)
                  Text(
                    '派发进程 · ${runtimeName(r['workerRuntime'])}',
                    style: type(13, color: indigo),
                  ),
                if (r['manualEnter'] == true) const Text('手动回车模式 · 未自动发送'),
                if (r['inputProbe'] == true) ...[
                  Text(
                    r['reason'] == 'notepad_verified'
                        ? '已在空白记事本确认一次换行。'
                        : '未确认记事本换行。未向 Skydive 发送任务。',
                  ),
                  if (inputDiagnostic(r) case final String advice) Text(advice),
                  gap(15),
                ] else if (r['reason'] == 'draft_cleaned' ||
                    r['reason'] == 'draft_recovered') ...[
                  Text(
                    r['reason'] == 'draft_cleaned'
                        ? '输入框自检通过。已写入测试标记，发送前取消并核对输入框为空。'
                        : '已清理匹配的旧指令，未发送任务。',
                  ),
                  gap(15),
                ] else if (r['action'] == 'desktop') ...[
                  Text(
                    inputDiagnostic(r) ??
                        (r['source'] == 'file' && r['state'] == 'verified'
                            ? '已确认目标文件新增或修改。'
                            : r['source'] == 'api' && r['state'] == 'verified'
                            ? '查询结果与预期值一致。'
                            : r['reason'] == 'local_complete'
                            ? '流程已在本机完成，未操作桌面。'
                            : r['state'] == 'verified'
                            ? '窗口中新出现了预期文字。请在网站核对实际操作结果。'
                            : '请在目标应用中核对实际结果。'),
                  ),
                  gap(15),
                ] else if (answer != null) ...[
                  SelectableText(answer, style: type(15)),
                  gap(15),
                ] else if (r['state'] == 'verified') ...[
                  txt('历史索引不保存回答正文', 13, muted),
                  gap(14),
                ],
                if (r['manualEnter'] == true && r['working'] != true)
                  const Text('未观察到 Skydive 启动任务，请勿重复发送。')
                else if (r['inputProbe'] != true &&
                    r['action'] == 'desktop' &&
                    r['attempted'] != null &&
                    r['state'] != 'verified')
                  Text(
                    r['input']?['inserted'] == 0
                        ? '按键未送达 Skydive'
                        : r['working'] == true
                        ? '已观察到 Skydive 开始执行'
                        : r['attempted'] == true
                        ? '已尝试发送，未确认 Skydive 开始执行'
                        : '未尝试发送到 Skydive',
                    style: type(13, color: muted),
                  )
                else if (r['inputProbe'] != true &&
                    r['submitted'] == false &&
                    r['state'] != 'verified')
                  Text('未派发到 Skydive', style: type(13, color: muted)),
                if (r['reason'] != null &&
                    ![
                      'verified',
                      'notepad_verified',
                      'draft_cleaned',
                      'draft_recovered',
                    ].contains(r['reason']))
                  Text(
                    r['inputProbe'] == true && r['reason'] == 'enter_failed'
                        ? '记事本对照未通过（enter_failed）'
                        : failures.containsKey(r['reason'])
                        ? '${failures[r['reason']]}（${r['reason']}）'
                        : r['reason'],
                    style: type(14, color: warm),
                  ),
                if (r['toolError'] != null)
                  Text(r['toolError'], style: type(13, color: red)),
                if (r['delivery'] is List || r['processInfo'] is Map) ...[
                  for (final p in processInfo(r).entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SelectableText(
                        processLine(p.key, p.value),
                        style: type(13),
                      ),
                    ),
                  gap(12),
                  for (final event
                      in (r['delivery'] as List? ?? []).whereType<Map>())
                    Text(deliveryLine(event), style: type(13, color: muted)),
                  TextButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制发送诊断'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: deliveryReport(r)),
                      );
                      toast('已复制发送诊断，不含任务正文');
                    },
                  ),
                ],
                const Divider(height: 30),
                for (final e in r['events'] ?? [])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        txt(timeOf(e['at'], date: false), 12, muted),
                        gap(16),
                        Expanded(
                          child: Text(
                            e['step'] == null
                                ? (labels[e['state']] ?? '事件')
                                : '${e['step']['name']}   ·   ${e['step']['error'] ?? e['step']['state']}   ·   ${e['step']['elapsedMs']} ms',
                            style: type(13),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (r['recording'] != null)
                  txt(
                    {
                          'expired': '录像已清理',
                          'failed': '录像保存失败',
                          'missing': '录像文件缺失',
                          'off': '本次未录制',
                        }[r['recording']] ??
                        '',
                    13,
                    muted,
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (answer != null)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: answer!));
                toast('回答已复制');
              },
              child: const Text('复制回答'),
            ),
          if (r['clips'] is List)
            PopupMenuButton<String>(
              tooltip: '分段录像',
              onSelected: (clip) => openReplay(c, {...r, 'video': clip}),
              itemBuilder: (_) => [
                for (final e in (r['clips'] as List).reversed.indexed)
                  if (validClip(e.$2))
                    PopupMenuItem(
                      value: e.$2,
                      child: Text('播放第 ${e.$1 + 1} 段'),
                    ),
              ],
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Text('分段录像'),
              ),
            )
          else if (validClip(r['video']))
            TextButton.icon(
              onPressed: () => openReplay(c, r),
              icon: const Icon(Icons.play_circle_outline, size: 18),
              label: Text(r['action'] == 'desktop' ? '播放桌面录像' : '播放录像'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget item(IconData icon, String title, String desc, [Widget? trailing]) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        leading: Icon(icon, color: indigo, size: 21),
        title: txt(title, 14, ink, FontWeight.w600),
        subtitle: Text(desc, style: type(13, color: muted)),
        trailing: trailing,
      );
  String? runtimeResult;
  bool checkingRuntime = false;
  Future<void> checkRuntime() async {
    if (changing || checkingRuntime) return;
    setState(() => checkingRuntime = true);
    String message;
    try {
      final result = await widget.client.invoke('check-net10');
      message = runtimeCheckMessage(result);
    } catch (_) {
      message = '未收到自检结果，请检查控制台和中转版本';
    }
    if (mounted) {
      setState(() {
        checkingRuntime = false;
        runtimeResult = message;
      });
    }
  }

  Future<void> startNet10() async {
    if (!await confirm(
          '本次用 .NET 10 启动？',
          '本次使用包内的 net10\\dotnet.exe 加载 DiveCueWorker.dll。请核对 UAC 路径和 DLL 所在目录。仍使用 Windows SendInput，请先做空白记事本对照。退出中转后恢复默认启动方式。',
          '启动测试进程',
        ) ||
        !mounted ||
        phase != 'offline' ||
        changing ||
        checkingRuntime) {
      return;
    }
    await apply(widget.client.launchNet10);
  }

  bool get canClean =>
      available &&
      !active &&
      !blocked &&
      queue.isEmpty &&
      h['sessionDisconnected'] != true;
  Future<void> recoverDraft() async {
    final candidates = <RowData>[];
    try {
      if (hasLibrary) {
        for (final row in await loadPlans()) {
          final task = row['task'];
          if (task['nodes'] == null) {
            candidates.add(task);
          } else {
            for (final node in task['nodes']) {
              if (node['kind'] == 'desktop') {
                candidates.add({
                  'name': '${task["name"]} · ${node["name"]}',
                  'app': 'auto',
                  'prompt': node['prompt'],
                });
              }
            }
          }
        }
      }
    } catch (e) {
      if (mounted) toast(planError(e));
    }
    if (!mounted || !canClean) return;
    final chosen = await showDialog<RowData>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('核对遗留草稿'),
        scrollable: true,
        backgroundColor: Colors.white,
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '选择产生草稿的原任务。只清除与完整指令一致的内容，不发送任务。',
                style: type(13, color: muted),
              ),
              for (final task in candidates)
                ListTile(
                  title: txt(task['name']),
                  subtitle: txt(task['prompt'], 12, muted),
                  leading: const Icon(
                    Icons.description_outlined,
                    color: indigo,
                  ),
                  onTap: () => Navigator.pop(c, task),
                ),
              TextButton.icon(
                onPressed: () => Navigator.pop(c, <String, dynamic>{}),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('填写原指令'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted || !canClean) return;
    var prompt = chosen['prompt'] as String? ?? '';
    var automatic = chosen['app'] != 'msedge';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('确认核对并清理？'),
          scrollable: true,
          backgroundColor: Colors.white,
          content: SizedBox(
            width: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (chosen.isEmpty) ...[
                  ScopeChoices(
                    automatic: automatic,
                    select: (v) => update(() => automatic = v),
                  ),
                  gap(12),
                  TextField(
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 700,
                    onChanged: (v) => update(() => prompt = v),
                    decoration: const InputDecoration(
                      labelText: '原任务指令（不含系统前缀）',
                    ),
                  ),
                ] else ...[
                  txt(automatic ? '自动选择应用' : '仅 Edge', 13, indigo),
                  gap(8),
                  Text(prompt),
                  gap(12),
                ],
                Text(
                  '请确认这是要清理的草稿。内容不同会保留原文，完成后不会自动恢复派发。',
                  style: type(13, color: muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: prompt.trim().isEmpty
                  ? null
                  : () => Navigator.pop(c, true),
              child: const Text('核对并清理'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted || !canClean) return;
    final id = widget.client.newId();
    try {
      await widget.client.invoke('desktop', {
        'id': id,
        'action': 'desktop',
        'app': automatic ? 'auto' : 'msedge',
        'probe': 'recover',
        'prompt': prompt,
      });
      if (!mounted) return;
      go(2);
      search.text = id;
      toast('已请求核对草稿，请查看清理结果');
      await refresh(force: true);
    } catch (e) {
      if (mounted) toast(planError(e));
    }
  }

  Future<void> checkNotepad() async {
    if (!await confirm(
          '运行记事本对照？',
          '请先打开一个普通权限的空白经典记事本，仅保留这一个记事本窗口。点击开始后，15 秒内切到空白编辑区并松开键鼠。DiveCue 会尝试按一次回车并检查换行，不保存文件、不录屏、不向 Skydive 发任务。',
          '开始对照',
        ) ||
        !mounted ||
        !canDispatch ||
        active) {
      return;
    }
    final id = widget.client.newId();
    try {
      await widget.client.invoke('desktop', {
        'id': id,
        'action': 'desktop',
        'app': 'auto',
        'probe': 'notepad',
      });
      if (!mounted) return;
      go(2);
      search.text = id;
      toast('请在 15 秒内切到空白记事本编辑区并松开键鼠');
      await refresh(force: true);
    } catch (e) {
      if (mounted) toast(planError(e));
    }
  }

  String? updateNote;
  bool updating = false;
  Future<void> checkUpdate() async {
    if (updating || changing) return;
    setState(() {
      updating = true;
      updateNote = '正在检查 GitHub 正式版…';
    });
    final updater = PortableUpdate(widget.client);
    try {
      final release = await updater.check();
      if (!mounted) return;
      final tag = release['tag'] as String;
      if (!newerStable(tag, consoleVersion)) {
        updateNote = '当前 $consoleVersion · 暂无更新的正式版（最新 $tag）';
        return;
      }
      updateNote = '可更新到 $tag';
      final size = (release['size'] / 1048576).toStringAsFixed(1);
      if (!await confirm(
            '更新到 $tag？',
            'Windows x64 · $size MB\n\n将自动下载并核对 SHA-256。确认桌面空闲后退出中转，备份当前目录，再重开控制台。请先保存草稿。任务和录像保留，更新后需重新启动服务。',
            '下载并安装',
          ) ||
          !mounted) {
        return;
      }
      final note = ValueNotifier<String>('正在准备更新…');
      final navigator = Navigator.of(context);
      final dialog = showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text('更新到 $tag'),
            content: ValueListenableBuilder<String>(
              valueListenable: note,
              builder: (_, value, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value),
                  gap(16),
                  const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      );
      try {
        await updater.install(release, (s) => note.value = s);
      } finally {
        if (mounted) navigator.pop();
        await dialog;
        note.dispose();
      }
    } catch (e) {
      updateNote = e is Exception && e.toString().startsWith('Exception: ')
          ? planError(e)
          : updateError('install');
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  List<Widget> settings() => [
    section('运行诊断', txt(status, 13, waiting ? warm : indigo)),
    card(
      Column(
        children: [
          item(
            Icons.monitor_heart_outlined,
            '派发进程',
            online
                ? '${runtimeName(h['workerRuntime'])} · PID ${h['workerPid']}   ·   已派发 ${h['round']} 次   ·   UAC 请求 ${h['requests']} 次'
                : status,
          ),
          if (h['net10Available'] != true)
            item(
              Icons.science_outlined,
              '.NET 10 兼容性测试',
              h['net10Available'] == false
                  ? '未找到完整的 net10 组件。请将测试包完整解压到新目录。'
                  : '尚未读取到本机组件状态，请刷新。',
            ),
          if (h['net10Available'] == true) ...[
            item(
              Icons.science_outlined,
              '.NET 10 兼容性测试',
              checkingRuntime
                  ? '正在核对工作进程和通信…'
                  : runtimeResult ?? '无需启动中转。只检查进程通信和 UI 自动化组件，不发送按键。',
              OutlinedButton(
                onPressed: changing || active || checkingRuntime
                    ? null
                    : checkRuntime,
                child: const Text('运行自检'),
              ),
            ),
            if (phase == 'offline')
              item(
                Icons.play_circle_outline,
                '测试派发',
                '本次由包内 dotnet.exe 启动，默认启动方式不变。',
                FilledButton(
                  onPressed: changing || checkingRuntime ? null : startNet10,
                  child: const Text('用 .NET 10 启动'),
                ),
              )
            else if (online && h['workerRuntime'] != 'net10')
              item(Icons.info_outline, '切换工作进程', '退出中转后可在此用 .NET 10 启动。')
            else if (phase == 'unreachable')
              item(Icons.info_outline, '测试派发', '当前连接异常。请检查托盘中转状态，确认已退出后刷新。'),
          ],
          if (h['draftRecovery'] == true)
            item(
              Icons.cleaning_services_outlined,
              '清理遗留草稿',
              '按原任务核对全文，不重发任务，不恢复派发。',
              OutlinedButton(
                onPressed: canClean ? recoverDraft : null,
                child: const Text('核对草稿'),
              ),
            ),
          if (h['inputProbe'] == true)
            item(
              Icons.keyboard_return_rounded,
              '记事本对照',
              '打开 Skydive 输入框可同步对比权限。结果见执行记录。',
              OutlinedButton(
                onPressed: canDispatch && !active ? checkNotepad : null,
                child: const Text('开始对照'),
              ),
            ),
          item(
            Icons.desktop_windows_outlined,
            '交互桌面',
            '${h['remote'] == true ? '远程桌面' : '本地会话'}   ·   ${clientIssue ?? (h['skydive'] == true ? '检测到 Skydive 进程' : '等待检测')}。进程状态不能确认登录、网络或图形捕获可用。',
          ),
          item(
            Icons.folder_outlined,
            '执行记录',
            h['history'] == 'error'
                ? '写入失败  ${h['historyIssue'] ?? ''}  ·  $detail'
                : h['history'] == 'ready'
                ? '存档可写，保留最近 200 条任务'
                : '服务未连接，仅读取本地存档',
            canResume
                ? TextButton(
                    onPressed: () => control('resume'),
                    child: const Text('恢复派发'),
                  )
                : null,
          ),
          if (old) item(Icons.update_rounded, '旧版服务', detail),
        ],
      ),
    ),
    gap(22),
    section('本机连接', txt('仅回环地址', 12, muted)),
    card(
      Column(
        children: [
          for (final proto in ['HTTP', 'WebSocket']) ...[
            Builder(
              builder: (_) {
                final endpoint = h['endpoint'] as String?;
                final url = endpoint == null
                    ? '尚未连接'
                    : proto == 'HTTP'
                    ? endpoint
                    : '${endpoint.replaceFirst('http:', 'ws:')}/ws';
                return item(
                  Icons.link,
                  proto,
                  url,
                  IconButton(
                    tooltip: '复制地址',
                    onPressed: endpoint == null
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: url));
                            toast('地址已复制');
                          },
                    icon: const Icon(Icons.copy_outlined, size: 18),
                  ),
                );
              },
            ),
          ],
          item(
            Icons.hub_outlined,
            'MCP · stdio',
            '基础配置 · 查询执行状态，运行已开放外部触发的任务。',
            TextButton(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: widget.client.mcpConfig),
                );
                toast('MCP 配置已复制');
              },
              child: const Text('复制配置'),
            ),
          ),
          for (final readOnly in [true, false])
            item(
              readOnly ? Icons.visibility_outlined : Icons.play_circle_outline,
              readOnly ? 'MCP · 只读' : 'MCP · 执行',
              readOnly
                  ? '可读取任务正文、执行记录和接口配置摘要，可本地预演。'
                  : '包含只读权限，可触发已授权任务、管理队列和断点。',
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text: widget.client.mcpConfiguration(
                        role: readOnly ? 'read' : 'execute',
                      ),
                    ),
                  );
                  toast('已复制配置，请替换原配置并重启 MCP 客户端');
                },
                child: Text(readOnly ? '复制只读配置' : '复制执行配置'),
              ),
            ),
          item(
            Icons.playlist_add_check_rounded,
            'MCP · 完整管理',
            '包含执行权限，可管理任务、调试接口、控制服务和设置。敏感操作需本机确认。',
            OutlinedButton(
              onPressed: () async {
                if (!await confirm(
                  '复制完整管理配置？',
                  '替换原 MCP 配置并重启客户端后，客户端可查看任务正文和参数、创建或修改流程，设置自动运行、开放外部触发、调试接口、派发桌面任务、管理录像和系统偏好。请仅交给可信客户端，并为写入和运行工具开启逐次确认。复制本身不会修改任务。',
                  '确认复制',
                )) {
                  return;
                }
                await Clipboard.setData(
                  ClipboardData(
                    text: widget.client.mcpConfiguration(role: 'full'),
                  ),
                );
                toast('已复制管理配置，请替换原配置并重启 MCP 客户端');
              },
              child: const Text('复制管理配置'),
            ),
          ),
        ],
      ),
    ),
    gap(22),
    section('偏好设置', const SizedBox.shrink()),
    card(
      Column(
        children: [
          item(
            Icons.system_update_alt_rounded,
            '版本更新',
            updateNote ?? '当前 $consoleVersion · 从 GitHub 获取 Windows 正式版',
            OutlinedButton.icon(
              onPressed: updating || changing ? null : checkUpdate,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(updating ? '检查中…' : '检查更新'),
            ),
          ),
          if (h.containsKey('desktopRecording'))
            item(
              Icons.screen_share_outlined,
              '新任务默认录屏',
              '录制全部显示器和通知，无音频。单独开启录屏的任务不受此开关影响。可在托盘停止当前录屏。',
              Switch(
                value: h['desktopRecording'] == true,
                onChanged: changing || old
                    ? null
                    : (v) => apply(() async {
                        await widget.client.invoke(
                          v ? 'desktop-record-on' : 'desktop-record-off',
                        );
                      }),
              ),
            ),
          item(
            Icons.power_settings_new,
            '登录 Windows 后启动',
            '仅当前用户生效。每次启动服务仍需手动确认 UAC。',
            Switch(
              value: h['autostart'] == true,
              onChanged: changing
                  ? null
                  : (v) => apply(() async {
                      await widget.client.invoke(
                        v ? 'autostart-on' : 'autostart-off',
                      );
                    }),
            ),
          ),
          item(
            Icons.account_tree_outlined,
            '接口调试与编排',
            '调试 API，配置 GET 查询和执行步骤。',
            TextButton(onPressed: tools, child: const Text('打开工具')),
          ),
          item(
            Icons.stop_circle_outlined,
            '退出中转服务',
            '关闭控制台窗口不会结束中转。',
            TextButton(
              onPressed: available ? () => control('quit') : null,
              child: const Text('退出中转'),
            ),
          ),
        ],
      ),
    ),
  ];
}

class _Signal extends StatefulWidget {
  const _Signal({required this.active});
  final bool active;
  @override
  State<_Signal> createState() => _SignalState();
}

class _SignalState extends State<_Signal> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this);
  bool? running;
  void sync() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final next = widget.active && !reduced;
    if (reduced) {
      controller.value = 1;
      running = false;
      return;
    }
    if (running == next) return;
    running = next;
    if (next) {
      controller.repeat(period: const Duration(seconds: 5));
    } else {
      controller.animateTo(
        1,
        duration: const Duration(milliseconds: 1050),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(_Signal old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: Contours(controller));
}

class Contours extends CustomPainter {
  final Animation<double> time;
  Contours(this.time) : super(repaint: time);
  @override
  void paint(Canvas canvas, Size s) {
    final origin = Offset(s.width * .89, s.height * .82);
    canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = ui.Gradient.radial(origin, s.width * .39, const [
          Color(0x734b97ff),
          Color(0x006381fb),
        ]),
    );
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (int i = 0; i < 29; i++) {
      final f = i / 28;
      final bend =
          .115 * (math.sin(math.pi * 2 * time.value + f * 3) - math.sin(f * 3));
      final tone = Color.lerp(
        const Color(0xff8ae5ff),
        const Color(0xffd6b5ff),
        f,
      )!;
      p.shader = ui.Gradient.linear(
        Offset(s.width * .45, 0),
        Offset(s.width, 0),
        [
          tone.withValues(alpha: 0),
          tone.withValues(alpha: .72),
          tone.withValues(alpha: .36),
        ],
        [0, .68, 1],
      );
      final wave = Path()..moveTo(s.width * .42, s.height * (.56 + f * .77));
      wave.cubicTo(
        s.width * .67,
        s.height * (1.32 - f * .37),
        s.width * .67,
        s.height * (-.52 + f * .66 + bend),
        s.width * .83,
        s.height * (.36 + math.cos(f * 3.14) * .18 + bend * .6),
      );
      wave.cubicTo(
        s.width * .94,
        s.height * (1.05 - f * .48 - bend),
        s.width * .97,
        s.height * (.32 - f * .15),
        s.width * 1.04,
        s.height * (-.1 + f * .96),
      );
      canvas.drawPath(wave, p);
    }
  }

  @override
  bool shouldRepaint(Contours old) => old.time != time;
}

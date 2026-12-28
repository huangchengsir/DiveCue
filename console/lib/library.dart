part of 'main.dart';

String recordingHint(
  bool independent,
  bool defaultOn,
  bool explicit,
  bool enabled,
) {
  if (!independent && !defaultOn) return '当前服务需先开启默认录屏。请重启新版中转以单独录制。';
  if (explicit) return '仅对此任务开启，每次执行录制全部屏幕和通知，不录音。';
  if (enabled) return '跟随默认设置，录制全部屏幕和通知，不录音。';
  return '勾选后将录制全部屏幕和通知，不录音。';
}

String describePlan(RowData task) {
  final nodes = task['nodes'] as List?;
  if (nodes == null) return task['prompt'];
  return nodes
      .map(
        (n) =>
            "#${n['id']}  ${n['name']}${n['kind'] == 'desktop'
                ? '   ${n['prompt']}'
                : n['tool'] == null
                ? ''
                : '   ${n['tool']}'}",
      )
      .join('\n');
}

class PlanOptions {
  PlanOptions([RowData? row]) {
    final task = row?['task'];
    name = task?['name'] ?? '';
    schedule = PlanSchedule(task);
    parameters = parameterCopy(task);
    saveOutput = task?['saveOutput'] == true;
    external = task?['external'] == true;
    final policy = task?['policy'];
    wait = policy?['busy'] == 'wait';
    timeout = (policy?['timeout'] ?? 300).toString();
    priority = policy?['priority'] ?? 1;
    final v = task?['verify'];
    check = v?['type'] ?? 'none';
    path = v?['path'] ?? '';
    tool = v?['tool'] ?? '';
    value = v?['value'] ?? '';
    equals = v?['equals'] ?? '';
  }
  late List<RowData> parameters;
  late String name;
  late bool external, saveOutput;
  late final PlanSchedule schedule;
  late bool wait;
  late int priority;
  late String timeout, check, path, tool, value, equals;
  static const checks = {
    'none': '不附加验证',
    'file': '文件新增或修改',
    'api': 'GET 字段等于预期值',
  };
  static const priorities = ['低', '普通', '高'];
  bool get valid =>
      definitionsIssue(parameters, schedule.enabled) == null &&
      schedule.valid &&
      (!wait ||
          (int.tryParse(timeout) ?? 0) >= 1 &&
              (int.tryParse(timeout) ?? 0) <= 3600) &&
      (check == 'none' ||
          (check == 'file'
              ? RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path)
              : RegExp(r'^[a-z][a-z0-9_-]{0,31}$').hasMatch(tool) &&
                    RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(value) &&
                    equals.trim().isNotEmpty));
  RowData data(String fallback) => {
    'name': name.trim().isEmpty
        ? String.fromCharCodes(fallback.runes.take(28))
        : name.trim(),
    'external': external,
    if (saveOutput) 'saveOutput': true,
    if (parameters.isNotEmpty) 'parameters': parameters,
    ...schedule.data,
    if (wait)
      'policy': {
        'busy': 'wait',
        'priority': priority,
        'timeout': int.parse(timeout),
      },
    if (check == 'file') 'verify': {'type': 'file', 'path': path},
    if (check == 'api')
      'verify': {'type': 'api', 'tool': tool, 'value': value, 'equals': equals},
  };
  Widget fields(VoidCallback changed, bool busy, {bool flow = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        initialValue: name,
        enabled: !busy,
        onChanged: (s) {
          name = s;
          changed();
        },
        maxLength: 60,
        decoration: const InputDecoration(
          labelText: '任务名称',
          hintText: '留空自动命名',
          counterText: '',
        ),
      ),
      gap(8),
      parameterEditor(parameters, schedule.enabled, busy, changed),
      SchedulePanel(schedule, changed, busy),
      if (flow)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: txt('保留流程输出'),
          subtitle: const Text(
            '用当前 Windows 账户加密，随最近 200 条执行记录保留。已授权的 MCP 客户端可按需读取。',
          ),
          value: saveOutput,
          onChanged: busy
              ? null
              : (v) {
                  saveOutput = v;
                  changed();
                },
        ),
      gap(5),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: txt('允许外部触发'),
        subtitle: const Text('允许通过 HTTP、WebSocket 或 MCP 按编号运行。触发请求只能填写已声明的参数。'),
        value: external,
        onChanged: busy
            ? null
            : (v) {
                external = v;
                changed();
              },
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: const Icon(Icons.tune_rounded, color: indigo, size: 19),
        title: txt('运行策略与结果验证', 14, ink, FontWeight.w600),
        subtitle: Text(
          '${wait ? "忙时排队 · 最多 $timeout 秒" : "忙时跳过"}  ·  ${checks[check]}',
          style: type(12, color: muted),
        ),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: txt('桌面忙时排队'),
            subtitle: const Text('仅限不同任务。中转退出不补跑，等待超时自动取消。'),
            value: wait,
            onChanged: busy
                ? null
                : (v) {
                    wait = v;
                    changed();
                  },
          ),
          if (wait) ...[
            Row(
              children: [
                Expanded(
                  child: StudioChoice(
                    label: '优先级',
                    current: priorities[priority],
                    options: priorities,
                    select: busy
                        ? null
                        : (v) {
                            priority = priorities.indexOf(v);
                            changed();
                          },
                  ),
                ),
                gap(12),
                Expanded(
                  child: TextFormField(
                    initialValue: timeout,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '等待秒数 · 1–3600',
                    ),
                    onChanged: (v) {
                      timeout = v;
                      changed();
                    },
                  ),
                ),
              ],
            ),
            gap(12),
          ],
          StudioChoice(
            label: '完成后核对',
            current: checks[check]!,
            options: checks.values.toList(),
            select: busy
                ? null
                : (v) {
                    check = checks.keys.firstWhere((k) => checks[k] == v);
                    changed();
                  },
          ),
          if (check == 'file') ...[
            gap(12),
            TextFormField(
              key: const ValueKey('file'),
              initialValue: path,
              enabled: !busy,
              decoration: const InputDecoration(
                labelText: '本机文件绝对路径',
                hintText: r'C:\Reports\today.csv',
              ),
              onChanged: (v) {
                path = v;
                changed();
              },
            ),
          ],
          if (check == 'api') ...[
            for (final f in [
              ('已保存 GET 工具名', tool),
              ('查询参数', value),
              ('预期字段值', equals),
            ]) ...[
              gap(10),
              TextFormField(
                key: ValueKey(f.$1),
                initialValue: f.$2,
                enabled: !busy,
                decoration: InputDecoration(labelText: f.$1),
                onChanged: (v) {
                  if (f.$1 == '已保存 GET 工具名') {
                    tool = v;
                  } else if (f.$1 == '查询参数') {
                    value = v;
                  } else {
                    equals = v;
                  }
                  changed();
                },
              ),
            ],
          ],
          if (check != 'none')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: txt('未通过时暂停派发，保留回执，不自动重试。', 12, warm),
            ),
        ],
      ),
      Text('任务内容保存在本机 SQLite，请勿填写密码或密钥。', style: type(12, color: muted)),
    ],
  );
}

Future<RowData> savePlan(
  RelayClient client,
  RowData task, [
  RowData? row,
]) async {
  final result = await client.invoke('library', {
    'op': 'save',
    if (row != null) ...{'id': row['id'], 'version': row['version']},
    'task': task,
  });
  if (result['id'] == null || result['version'] == null) {
    throw Exception('无法确认保存，请检查任务库');
  }
  return result;
}

String planError(Object e) => e is DispatchRejected
    ? e.message
    : e.toString().replaceFirst('Exception: ', '');
Future<RowData> runPlan(
  RelayClient client,
  RowData row, [
  RowData params = const {},
]) => client.invoke('library', {
  'op': 'run',
  if (params.isNotEmpty) 'params': params,
  'id': row['id'],
  'version': row['version'],
});

class TaskLibrary extends StatefulWidget {
  const TaskLibrary({
    super.key,
    required this.client,
    required this.ready,
    this.queueable = false,
    this.offline = false,
    required this.edit,
    required this.history,
  });
  final RelayClient client;
  final bool ready, queueable, offline;
  final ValueChanged<RowData> edit;
  final ValueChanged<String> history;
  @override
  State<TaskLibrary> createState() => _TaskLibraryState();
}

class _TaskLibraryState extends State<TaskLibrary> {
  List<RowData>? items;
  bool loading = false, busy = false;
  String error = '';
  Timer? timer;
  @override
  void initState() {
    super.initState();
    reload();
    timer = Timer.periodic(const Duration(seconds: 4), (_) => reload());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> reload() async {
    if (loading || busy) return;
    loading = true;
    try {
      final response = await widget.client.invoke('library', {'op': 'list'});
      if (mounted) {
        setState(() {
          items = (response['items'] as List).cast<RowData>();
          error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = planError(e));
    } finally {
      loading = false;
    }
  }

  void toast(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> act(RowData row, bool remove) async {
    if (busy) return;
    final task = row['task'];
    final notice = task['recordMode'] == 'task'
        ? '此任务单独录制全部屏幕和通知。'
        : task['record'] == true
        ? '默认录屏开启时将录制全部屏幕。'
        : '本次不录屏。';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(remove ? '删除任务？' : '运行保存的任务？'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                remove
                    ? '将删除「${task["name"]}」及其定时和外部触发设置，保留执行记录。'
                    : '${describePlan(task)}\n\n请收起敏感窗口并留出键鼠。$notice',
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
            onPressed: () => Navigator.pop(c, true),
            child: Text(remove ? '删除' : '确认执行'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || busy) return;
    setState(() => busy = true);
    try {
      if (remove) {
        await widget.client.invoke('library', {
          'op': 'delete',
          'id': row['id'],
          'version': row['version'],
        });
        toast('任务已删除');
      } else {
        final values = await askParams(context, row['task']);
        if (!mounted || values == null) return;
        final result = await runPlan(widget.client, row, values);
        toast('中转已接单  ${result["id"]}');
      }
    } catch (e) {
      toast(planError(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              '已保存  ${items?.length ?? 0}    ·    ${widget.offline ? "离线编辑 · 启动服务后执行" : "关闭控制台后，托盘仍可按计划运行"}',
              style: type(13, color: muted),
            ),
          ),
          IconButton(
            tooltip: '刷新任务库',
            onPressed: reload,
            icon: const Icon(Icons.sync_rounded, size: 19),
          ),
        ],
      ),
      if (error.isNotEmpty) Text(error, style: type(13, color: red)),
      if (items == null && error.isEmpty) const LinearProgressIndicator(),
      if (items?.isEmpty == true)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 58),
          child: Column(
            children: [
              const Icon(Icons.bookmarks_outlined, size: 36, color: indigo),
              gap(14),
              txt('还没有保存的任务', 17, ink, FontWeight.w700),
              gap(8),
              txt('点击「新建任务」，保存常用指令或多节点流程。', 13, muted),
            ],
          ),
        ),
      for (final r in items ?? <RowData>[]) entry(r),
    ],
  );
  Widget entry(RowData row) {
    final RowData task = row['task'];
    final graph = task['nodes'] != null;
    final state = row['lastState'];
    final status =
        labels[state] ??
        failures[state] ??
        ({
              'missed': '错过执行时间',
              'desktop_busy': '桌面忙，未执行',
              'paused': '派发暂停',
              'tool_changed': '查询配置已变更',
              'skydive_missing': 'Skydive 未启动',
              'skydive_unknown': '会话不可用',
            }[state] ??
            state ??
            '尚未执行');
    final deferred = task['policy']?['busy'] == 'wait';
    final locked = busy || ['running', 'queued'].contains(state);
    return Container(
      key: ValueKey(row['id']),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .94),
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ice,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  graph
                      ? Icons.account_tree_outlined
                      : Icons.desktop_windows_outlined,
                  color: indigo,
                  size: 20,
                ),
              ),
              gap(14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(task['name'], 16, ink, FontWeight.w700),
                    gap(3),
                    txt(
                      graph
                          ? '${task["nodes"].length} 个节点 · 流程任务'
                          : task['prompt'],
                      13,
                      muted,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '编辑',
                onPressed: locked ? null : () => widget.edit(row),
                icon: const Icon(Icons.edit_outlined, size: 19),
              ),
              IconButton(
                tooltip: '删除',
                onPressed: locked ? null : () => act(row, true),
                icon: const Icon(Icons.delete_outline, size: 19),
              ),
              gap(6),
              FilledButton.icon(
                onPressed:
                    locked || !(widget.ready || deferred && widget.queueable)
                    ? null
                    : () => act(row, false),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(
                  !widget.ready && widget.queueable && deferred ? '排队' : '运行',
                ),
              ),
            ],
          ),
          gap(12),
          const Divider(height: 1, color: line),
          gap(6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            children: [
              Text(
                row['due'] == null
                    ? '手动运行'
                    : '${PlanSchedule(task).summary}   ·   下次 ${timeOf(row["due"])}',
                style: type(12, color: muted),
              ),
              if (deferred)
                txt('排队 ≤ ${task["policy"]["timeout"]} 秒', 12, indigo),
              if ((row['slots'] as List? ?? []).isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.schedule, size: 14),
                  label: const Text('触发记录'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('最近 5 次定时触发'),
                      scrollable: true,
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final slot in row['slots'])
                            ListTile(
                              title: Text(timeOf(slot['due'])),
                              subtitle: Text(
                                const {
                                      'caught_up': '已补跑最近一次',
                                      'accepted': '已接单',
                                      'missed': '错过时间',
                                      'desktop_busy': '桌面或任务忙，已跳过',
                                      'paused': '暂停中',
                                      'unavailable': '服务未就绪',
                                    }[slot['outcome']] ??
                                    failures[slot['outcome']] ??
                                    slot['outcome'],
                              ),
                            ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (task['recordMode'] == 'task') txt('独立录屏', 12, indigo),
              if (task['external'] == true)
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: row['id']));
                    toast(
                      '已复制触发编号。向 /trigger 提交含 id 的 JSON，或使用 relay_trigger。',
                    );
                  },
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text('复制触发编号'),
                ),
              TextButton(
                onPressed: row['lastId'] == null
                    ? null
                    : () => widget.history(row['lastId']),
                child: Text(
                  row['lastAt'] == null
                      ? status
                      : '${timeOf(row["lastAt"])}   $status',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

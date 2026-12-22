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
    daily = task?['daily'] != null;
    time = task?['daily'] ?? '09:00';
    external = task?['external'] == true;
  }
  late String name, time;
  late bool daily, external;
  bool get valid =>
      !daily || RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time);
  RowData data(String fallback) => {
    'name': name.trim().isEmpty
        ? String.fromCharCodes(fallback.runes.take(28))
        : name.trim(),
    'external': external,
    if (daily) 'daily': time,
  };
  Widget fields(VoidCallback changed, bool busy) => Column(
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
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: txt('每天定时运行'),
        subtitle: const Text('使用本机时间，需要托盘在线、桌面解锁。错过不补跑。'),
        value: daily,
        onChanged: busy
            ? null
            : (v) {
                daily = v;
                changed();
              },
      ),
      if (daily)
        TextFormField(
          initialValue: time,
          enabled: !busy,
          onChanged: (s) {
            time = s;
            changed();
          },
          decoration: InputDecoration(
            labelText: '执行时间  HH:mm',
            errorText: valid ? null : '请输入 00:00 至 23:59',
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: txt('允许外部触发'),
        subtitle: const Text(
          '持有本机会话密钥的客户端可通过 HTTP、WebSocket 或 MCP 运行此任务，不能修改指令。',
        ),
        value: external,
        onChanged: busy
            ? null
            : (v) {
                external = v;
                changed();
              },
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
Widget manualOption(bool value, ValueChanged<bool?>? change) =>
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: const Text('本次手动按回车'),
      subtitle: const Text('写入后等待 60 秒。核对指令后在 Skydive 按一次 Enter。不改变定时和外部触发。'),
      value: value,
      onChanged: change,
    );

Future<RowData> runPlan(
  RelayClient client,
  RowData row, {
  bool manualEnter = false,
}) => client.invoke('library', {
  'op': 'run',
  'id': row['id'],
  'version': row['version'],
  if (manualEnter) 'manualEnter': true,
});

class TaskLibrary extends StatefulWidget {
  const TaskLibrary({
    super.key,
    required this.client,
    required this.ready,
    this.manualAvailable = false,
    required this.edit,
    required this.history,
  });
  final RelayClient client;
  final bool ready, manualAvailable;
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
    bool manualEnter = false;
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
              if (!remove && widget.manualAvailable)
                StatefulBuilder(
                  builder: (context, update) => manualOption(
                    manualEnter,
                    (v) => update(() => manualEnter = v!),
                  ),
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
        final result = await runPlan(
          widget.client,
          row,
          manualEnter: manualEnter,
        );
        toast(
          manualEnter
              ? '等待写入完成，看到提示后在 Skydive 按一次回车'
              : '中转已接单  ${result["id"]}',
        );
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
              '已保存  ${items?.length ?? 0}    ·    关闭控制台后，托盘仍可按计划运行',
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
                      graph ? '${task["nodes"].length} 个节点' : task['prompt'],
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
                onPressed: locked || !widget.ready
                    ? null
                    : () => act(row, false),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('运行'),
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
              txt(
                row['due'] == null
                    ? '手动运行'
                    : '每天 ${task["daily"]}   ·   下次 ${timeOf(row["due"])}',
                12,
                muted,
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

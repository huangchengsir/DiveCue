part of 'main.dart';

const _tileW = 208.0, _tileH = 146.0, _origin = Offset(2000, 2000);
const _yes = Color(0xff118777), _no = Color(0xffc56838);
typedef _Socket = ({int id, bool alt});
typedef _Trace = ({String status, String id, String? result});

extension _NodeLook on FlowNode {
  Color get tint => branch
      ? const Color(0xff8053c8)
      : desktop
      ? const Color(0xff246ca5)
      : indigo;
  IconData get glyph => branch
      ? Icons.call_split_rounded
      : desktop
      ? Icons.desktop_windows_outlined
      : Icons.data_object;
  String get kindTitle => branch
      ? '条件分支'
      : desktop
      ? '桌面执行'
      : '输入数据';
  String get summary => branch
      ? (rules.length == 1
            ? rules.first.summary
            : '${all ? "全部" : "任意"} · ${rules.length} 条规则')
      : prompt.isEmpty
      ? '点击填写任务内容'
      : prompt;
  Offset port(bool alt) =>
      Offset(_tileW, branch ? (alt ? 120 : 89) : _tileH / 2);
}

// Retain structure and positions while navigating. Never retain real receipts.
class FlowDraft {
  FlowDraft();
  RowData? row;
  String? suggestedName;
  FlowDraft.blank(String prompt) {
    flow = TaskFlow([FlowNode(1, FlowKind.input, '起始数据')]);
    if (prompt.trim().isNotEmpty) {
      flow.nodes.first.next = 2;
      flow.nodes.add(FlowNode(2, FlowKind.desktop, '桌面执行', prompt: prompt));
    }
    serial = flow.nodes.length;
    selected = 1;
    example = false;
  }
  FlowDraft.copy(RowData saved) {
    _load(saved);
    suggestedName = copyName(saved['task']['name']);
  }
  static String copyName(String name) =>
      '${String.fromCharCodes(name.runes.take(26))} · 副本';
  FlowDraft.load(RowData saved) {
    row = saved;
    _load(saved);
  }
  void _load(RowData saved) {
    final list = (saved['task']['nodes'] as List).cast<RowData>();
    flow = TaskFlow([
      for (final n in list)
        FlowNode(
          n['id'],
          FlowKind.values.byName(n['kind']),
          n['name'],
          tool: n['tool'],
          prompt: n['prompt'] ?? '',
          sample: n['tool'] == null ? n['prompt'] ?? '' : '',
          input: n['input'],
          next: n['next'],
          otherwise: n['otherwise'],
          all: n['all'] ?? true,
          exact: n['exact'] ?? false,
          rules: [
            for (final r in n['rules'] as List? ?? [])
              FlowRule(
                r['source'],
                op: Comparison.values.byName(r['op']),
                value: r['value'],
              ),
          ],
        ),
    ]);
    selected = flow.nodes.first.id;
    serial = flow.nodes.map((n) => n.id).reduce(math.max);
    example = false;
    if (list.every((n) => n['x'] != null && n['y'] != null)) {
      for (final n in list) {
        positions[n['id']] = Offset(n['x'].toDouble(), n['y'].toDouble());
      }
    }
  }

  List<RowData> encode() => [
    for (final n in flow.nodes)
      {
        'id': n.id,
        'kind': n.kind.name,
        'name': n.name,
        if (!n.branch) 'prompt': n.prompt,
        if (n.tool != null) 'tool': n.tool,
        if (n.input != null) 'input': n.input,
        if (n.next != null) 'next': n.next,
        if (n.otherwise != null) 'otherwise': n.otherwise,
        if (positions[n.id] != null) ...{
          'x': positions[n.id]!.dx,
          'y': positions[n.id]!.dy,
        },
        if (n.branch) ...{
          'all': n.all,
          'exact': n.exact,
          'rules': [
            for (final r in n.rules)
              {'source': r.source, 'op': r.op.name, 'value': r.value},
          ],
        },
      },
  ];
  TaskFlow flow = TaskFlow.example();
  final positions = <int, Offset>{};
  int serial = 4, selected = 2;
  bool example = true;
}

class SequenceView extends StatefulWidget {
  const SequenceView({
    super.key,
    this.draft,
    required this.client,
    required this.screen,
    this.library = false,
    this.taskVideo = false,
    required this.desktop,
  });
  final FlowDraft? draft;
  final RelayClient client;
  final bool screen, library, desktop, taskVideo;
  @override
  State<SequenceView> createState() => _SequenceViewState();
}

class _SequenceViewState extends State<SequenceView> {
  late final draft = widget.draft ?? FlowDraft();
  TaskFlow get flow => draft.flow;
  late FlowNode selected = flow.find(draft.selected) ?? flow.nodes.first;
  final tr = TransformationController();
  Map<int, Offset> get positions => draft.positions;
  final trace = <int, _Trace>{};
  final scroll = ScrollController();
  bool expanded = true;
  bool initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initialized) {
      expanded = MediaQuery.sizeOf(context).width >= 680;
      initialized = true;
    }
  }

  Size viewport = Size.zero;
  _Socket? wiring;
  Offset? cursor;
  bool active = false, preview = false;
  late bool explicit = draft.row?['task']['recordMode'] == 'task';
  late bool screen =
      explicit || (widget.screen && draft.row?['task']['record'] != false);
  bool editedRecording = false;
  List<String> tools = [];
  Future<void> loadTools() async {
    try {
      final data = await widget.client.invoke('studio', {'command': 'list'});
      if (mounted) {
        setState(() => tools = (data['names'] as List).cast<String>());
      }
    } catch (_) {}
  }

  Future<bool> saveGraph({bool copy = false, bool execute = false}) async {
    final issue = flow.validate();
    if (issue != null || !widget.library) {
      setState(() => message = issue ?? '请启动带任务库的新版中转。');
      return false;
    }
    final target = copy ? null : draft.row;
    final options = PlanOptions(target);
    if (copy) {
      options.name = FlowDraft.copyName(draft.row!['task']['name']);
    } else if (target == null) {
      options.name = draft.suggestedName ?? '';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(
            execute
                ? '保存并执行流程'
                : copy
                ? '另存为新任务'
                : target == null
                ? '保存流程任务'
                : '更新流程任务',
          ),
          scrollable: true,
          content: SizedBox(
            width: 430,
            child: options.fields(() => update(() {}), false),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: options.valid ? () => Navigator.pop(c, true) : null,
              child: Text(
                execute
                    ? '保存并执行'
                    : target == null
                    ? '保存到任务库'
                    : '更新任务',
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || ok != true) return false;
    setState(() => active = true);
    try {
      draft.row = await savePlan(widget.client, {
        ...options.data(flow.nodes.first.title),
        'record': editedRecording
            ? screen
            : draft.row?['task']['record'] ?? screen,
        if (explicit) 'recordMode': 'task',
        'nodes': draft.encode(),
      }, target);
      draft.example = false;
      draft.suggestedName = null;
      if (mounted) setState(() => message = '已保存到任务库');
      return true;
    } catch (e) {
      if (mounted) setState(() => message = planError(e));
      return false;
    } finally {
      if (mounted) setState(() => active = false);
    }
  }

  Sequence? run;
  String message = '';
  bool get locked => active || run != null;
  @override
  void initState() {
    super.initState();
    if (widget.library) loadTools();
    if (positions.isEmpty) layout();
  }

  @override
  void dispose() {
    run?.stopped = true;
    tr.dispose();
    scroll.dispose();
    super.dispose();
  }

  void layout() {
    final levels = <int, int>{for (final n in flow.nodes) n.id: 0};
    for (int i = 0; i < flow.nodes.length; i++) {
      for (final n in flow.nodes) {
        for (final t in n.targets) {
          levels[t] = math.max(levels[t]!, levels[n.id]! + 1);
        }
      }
    }
    positions.clear();
    // Visit the positive edge first to keep sibling branches in reading order.
    final order = <int>{};
    void visit(FlowNode n) {
      if (!order.add(n.id)) return;
      for (final t in n.targets) {
        visit(flow.find(t)!);
      }
    }

    for (final n in flow.nodes) {
      visit(n);
    }
    for (final depth in levels.values.toSet()) {
      // Reserve a lane for each path crossing this column on its way to a merge.
      final col = <int?>[
        for (final id in order)
          if (levels[id] == depth)
            id
          else if (levels[id]! < depth)
            for (final target in flow.find(id)!.targets)
              if (levels[target]! > depth) null,
      ];
      for (int j = 0; j < col.length; j++) {
        if (col[j] == null) continue;
        positions[col[j]!] =
            _origin + Offset(depth * 281, (j - (col.length - 1) / 2) * 210);
      }
    }
    fit();
  }

  void fit() {
    if (viewport.isEmpty) return;
    final bounds = positions.values
        .map((p) => p & const Size(_tileW, _tileH))
        .reduce((a, b) => a.expandToInclude(b));
    final z = math
        .min(
          1.1,
          math.min(
            (viewport.width - 72) / bounds.width,
            (viewport.height - 150) / bounds.height,
          ),
        )
        .clamp(.1, 1.1);
    final d = viewport.center(Offset.zero) - bounds.center * z;
    tr.value = Matrix4.identity()
      ..translateByDouble(d.dx, d.dy, 0, 1)
      ..scaleByDouble(z, z, z, 1);
  }

  void zoom(double factor) {
    final p = viewport.center(Offset.zero), old = tr.value.getMaxScaleOnAxis();
    final z = (old * factor).clamp(.1, 2.0), d = p - tr.toScene(p) * z;
    tr.value = Matrix4.identity()
      ..translateByDouble(d.dx, d.dy, 0, 1)
      ..scaleByDouble(z, z, z, 1);
  }

  void edit(VoidCallback fn) => setState(() {
    message = '';
    draft.example = false;
    wiring = null;
    cursor = null;
    trace.clear();
    preview = false;
    fn();
  });
  void selectNode(FlowNode n) {
    if (scroll.hasClients && n != selected) scroll.jumpTo(0);
    draft.selected = n.id;
    selected = n;
  }

  void choose(FlowNode n) {
    final socket = wiring;
    if (socket == null) {
      setState(() => selectNode(n));
      return;
    }
    if (!flow.canLink(socket.id, n.id)) {
      setState(() {
        message = '不能连接起点、自己或形成循环';
        wiring = null;
        cursor = null;
      });
      return;
    }
    edit(() {
      final from = flow.find(socket.id)!;
      if (socket.alt) {
        from.otherwise = n.id;
      } else {
        from.next = n.id;
      }
      selectNode(from);
    });
  }

  void add(FlowKind kind) => edit(() {
    final from = selected;
    final n = FlowNode(++draft.serial, kind, switch (kind) {
      FlowKind.input => '新的数据',
      FlowKind.condition => '新的条件',
      FlowKind.desktop => '桌面操作',
    });
    flow.nodes.add(n);
    if (!from.desktop && from.next == null) {
      from.next = n.id;
    } else if (from.branch && from.otherwise == null) {
      from.otherwise = n.id;
    } else if (!from.desktop && !from.branch && !n.desktop) {
      n.next = from.next;
      from.next = n.id;
    } else {
      message = '新节点尚未接入，点击上游节点的输出圆点，再点击新节点';
    }
    expanded = true;
    if (n.branch) n.rules.add(FlowRule(flow.sources(n.id).lastOrNull?.id));
    selectNode(n);
    layout();
  });
  void removeNode(FlowNode n) => edit(() {
    for (final p in flow.nodes) {
      if (p.next == n.id) p.next = null;
      if (p.otherwise == n.id) p.otherwise = null;
      // Keep invalid references visible so a deletion cannot silently change a task.
    }
    flow.nodes.remove(n);
    selectNode(flow.nodes.first);
    layout();
  });
  Future<void> reset() async {
    final template = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('新建流程'),
        content: const Text(
          '将替换当前画布的节点、连线和预演结果。\n七节点示例预演时填 21、24、12，分别测试三条路径。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(c, 7),
            child: const Text('七节点示例'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 1),
            child: const Text('空白流程'),
          ),
        ],
      ),
    );
    if (mounted && template != null) {
      edit(() {
        draft.row = null;
        draft.suggestedName = null;
        screen = widget.screen;
        explicit = editedRecording = false;
        draft.serial = template;
        draft.example = template == 7;
        draft.flow = template == 7
            ? TaskFlow.branchExample(7)
            : TaskFlow([FlowNode(1, FlowKind.input, '起始数据')]);
        selectNode(template == 7 ? flow.nodes[2] : flow.nodes.first);
        layout();
      });
    }
  }

  Future<void> start({bool simulate = false}) async {
    if (locked) return;
    final error = flow.validate();
    if (error != null) {
      setState(() {
        final problem = flow.nodes
            .where((n) => error.startsWith(n.label))
            .firstOrNull;
        if (problem != null) {
          selectNode(problem);
          expanded = true;
        }
        message = error;
        trace.clear();
        preview = false;
      });
      return;
    }
    if (simulate) {
      final inputs = flow.nodes.where(
        (n) =>
            n.kind == FlowKind.input &&
            flow.nodes.any(
              (s) => s.input == n.id || s.rules.any((r) => r.source == n.id),
            ),
      );
      final samples = {for (final n in inputs) n.id: n.sample};
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('预演分支'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '填写上游数据的模拟返回值。只在本地判断路径，不会派发任务或操作桌面。',
                    style: type(13, color: muted),
                  ),
                  for (final n in inputs) ...[
                    gap(16),
                    TextFormField(
                      initialValue: n.sample,
                      onChanged: (s) => samples[n.id] = s,
                      decoration: InputDecoration(
                        labelText: n.label,
                        hintText: '模拟数据',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('预演路径'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
      for (final n in inputs) {
        n.sample = samples[n.id]!;
      }
    } else if (flow.nodes.any((s) => s.desktop)) {
      final actions = flow.nodes
          .where((s) => s.desktop)
          .map((s) => '${s.label}\n${s.prompt}')
          .join('\n\n');
      final notice = screen ? '将录制全部屏幕和通知。' : '本次不录桌面。';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('确认跨应用操作'),
          content: SingleChildScrollView(
            child: Text(
              '以下步骤可能操作桌面，请收起敏感窗口并留出键鼠。桌面操作结束后停下核对。\n\n$actions\n\n$notice',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认执行'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }

    if (!simulate && (!await saveGraph(execute: true) || !mounted)) return;
    final seq = Sequence(
      widget.client,
      flow,
      screen: screen,
      row: draft.row,
      event: (i, status, id, answer) {
        if (!mounted) return;
        setState(() {
          trace[i] = (status: status, id: id, result: answer);
          if (['未发送', '待核对', '已发送，待核对', '无法比较', '回执缺失'].contains(status)) {
            selectNode(flow.find(i)!);
            expanded = true;
          }
          if (status != '已跳过') message = '#$i · $status';
        });
      },
    );
    setState(() {
      preview = simulate;
      run = seq;
      trace.clear();
      active = true;
      wiring = null;
      cursor = null;
      message = '检查流程中';
    });
    try {
      final result = await seq.run(preview: simulate);
      if (mounted) setState(() => message = result);
    } catch (_) {
      if (mounted) setState(() => message = '未能确认中转状态，已停止跟踪');
    } finally {
      if (mounted) {
        setState(() {
          active = false;
          if (simulate) run = null;
        });
      }
    }
  }

  Widget field(
    String label,
    String value,
    ValueChanged<String> update, {
    int lines = 1,
    int? max,
    Object? id,
  }) => TextFormField(
    key: ValueKey(id ?? label),
    initialValue: value,
    enabled: !locked,
    style: type(13),
    minLines: lines,
    maxLines: lines == 1 ? 1 : lines + 4,
    maxLength: max,
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
    ),
    onChanged: (v) => edit(() => update(v)),
  );
  Widget pointer(
    String label,
    List<FlowNode> options,
    int? current,
    ValueChanged<int?> update, {
    String? none,
  }) {
    final names = <String, int?>{
      ?none: null,
      for (final n in options) n.label: n.id,
    };
    return StudioChoice(
      label: label,
      current: names.keys.where((s) => names[s] == current).firstOrNull ?? '',
      options: names.keys.toList(),
      select: locked ? null : (s) => edit(() => update(names[s])),
    );
  }

  Widget section(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: txt(title, 13, ink, FontWeight.bold),
  );
  Widget inspector() {
    final n = selected,
        inputs = flow.sources(n.id),
        targets = flow.nodes.where((s) => flow.canLink(n.id, s.id)).toList();
    final t = trace[n.id];
    return Container(
      width: viewport.width < 580 ? 270 : 304,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: line)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
            child: Row(
              children: [
                Icon(n.glyph, size: 19, color: n.tint),
                gap(8),
                Expanded(
                  child: txt(
                    '${n.kindTitle}  ·  #${n.id}',
                    15,
                    ink,
                    FontWeight.bold,
                  ),
                ),
                if (n != flow.nodes.first)
                  IconButton(
                    tooltip: '删除节点',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: muted,
                    ),
                    onPressed: locked ? null : () => removeNode(n),
                  )
                else
                  const SizedBox(height: 40),
              ],
            ),
          ),
          const Divider(height: 1, color: line),
          Expanded(
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.all(17),
              child: Column(
                key: ObjectKey(n),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (t != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ice,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(
                            '${preview ? "本地预演" : "节点回执"} · ${t.status}',
                            13,
                            indigo,
                            FontWeight.bold,
                          ),
                          if (t.id.isNotEmpty)
                            SelectableText(t.id, style: type(11, color: muted)),
                          if (t.result?.isNotEmpty == true)
                            SelectableText(t.result!, style: type(13)),
                        ],
                      ),
                    ),
                    gap(16),
                  ],
                  field('节点名称', n.name, (s) => n.name = s),
                  if (n.branch) ...[
                    section('匹配方式'),
                    Row(
                      children: [
                        for (final all in [true, false])
                          Expanded(
                            child: InkWell(
                              onTap: locked
                                  ? null
                                  : () => edit(() => n.all = all),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                alignment: Alignment.center,
                                height: 35,
                                decoration: BoxDecoration(
                                  color: n.all == all ? ice : Colors.white,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: n.all == all ? indigo : line,
                                  ),
                                ),
                                child: txt(
                                  all ? '全部满足 · AND' : '任一满足 · OR',
                                  12,
                                  n.all == all ? indigo : muted,
                                  FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ].expand((w) => [w, gap(6)]).toList()..removeLast(),
                    ),
                    gap(12),
                    for (final r in n.rules)
                      Container(
                        key: ObjectKey(r),
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: line),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: txt(
                                    '规则  ${n.rules.indexOf(r) + 1}',
                                    12,
                                    muted,
                                  ),
                                ),
                                if (n.rules.length > 1)
                                  IconButton(
                                    tooltip: '移除规则',
                                    icon: const Icon(Icons.close, size: 15),
                                    onPressed: locked
                                        ? null
                                        : () => edit(() => n.rules.remove(r)),
                                  ),
                              ],
                            ),
                            gap(6),
                            pointer(
                              '数据来源',
                              inputs,
                              r.source,
                              (v) => r.source = v,
                            ),
                            gap(8),
                            Row(
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: StudioChoice(
                                    label: '比较方式',
                                    current: r.op.label,
                                    options: Comparison.values
                                        .map((o) => o.label)
                                        .toList(),
                                    menuWidth: 166,
                                    select: locked
                                        ? null
                                        : (v) => edit(
                                            () => r.op = Comparison.values
                                                .firstWhere(
                                                  (o) => o.label == v,
                                                ),
                                          ),
                                  ),
                                ),
                                if (!r.op.unary) ...[
                                  gap(8),
                                  Expanded(
                                    flex: 5,
                                    child: field(
                                      '比较值',
                                      r.value,
                                      (s) => r.value = s,
                                      id: r,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: locked || n.rules.length >= 8
                              ? null
                              : () => edit(
                                  () => n.rules.add(
                                    FlowRule(inputs.lastOrNull?.id),
                                  ),
                                ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('添加规则'),
                        ),
                        const Spacer(),
                        Checkbox(
                          visualDensity: VisualDensity.compact,
                          value: n.exact,
                          onChanged: locked
                              ? null
                              : (v) => edit(() => n.exact = v!),
                        ),
                        txt('区分大小写', 12, muted),
                      ],
                    ),
                  ] else ...[
                    gap(16),
                    if (!n.desktop) ...[
                      StudioChoice(
                        label: '数据来源',
                        current: n.tool ?? '固定值',
                        options: ['固定值', ...tools],
                        select: locked
                            ? null
                            : (v) => edit(() {
                                n.tool = v == '固定值' ? null : v;
                                n.input = null;
                                if (n.prompt.isEmpty) n.prompt = 'A1';
                                n.sample = '';
                              }),
                      ),
                      if (tools.isEmpty)
                        TextButton(
                          onPressed: loadTools,
                          child: const Text('在接口调试中保存查询后，点此刷新'),
                        ),
                      if (n.tool != null && n != flow.nodes.first)
                        pointer(
                          '参数来源',
                          inputs,
                          n.input,
                          (v) => n.input = v,
                          none: '手动填写',
                        ),
                      gap(12),
                    ],
                    if (n.input == null)
                      field(
                        n.desktop
                            ? '桌面指令'
                            : n.tool == null
                            ? '固定值'
                            : '查询参数',
                        n.prompt,
                        (s) {
                          n.prompt = s;
                          if (n.tool == null) n.sample = s;
                        },
                        lines: n.desktop ? 3 : 1,
                        max: 700,
                      ),
                    if (n.desktop) ...[
                      Text('采用固定指令。桌面操作后停下核对。', style: type(12, color: muted)),
                      Material(
                        color: Colors.white,
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text('录制此流程的桌面操作'),
                          subtitle: Text(
                            recordingHint(
                              widget.taskVideo,
                              widget.screen,
                              explicit,
                              screen,
                            ),
                          ),
                          value: screen,
                          onChanged:
                              locked || (!widget.taskVideo && !widget.screen)
                              ? null
                              : (v) => edit(() {
                                  screen = v!;
                                  explicit = widget.taskVideo && screen;
                                  editedRecording = true;
                                }),
                        ),
                      ),
                    ],
                  ],
                  if (!n.desktop) ...[
                    section(n.branch ? '分支去向' : '执行后'),
                    for (final alt in [false, if (n.branch) true])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: n.branch ? (alt ? _no : _yes) : indigo,
                            ),
                            gap(9),
                            Expanded(
                              child: pointer(
                                n.branch ? (alt ? '不满足' : '满足') : '下一节点',
                                targets,
                                alt ? n.otherwise : n.next,
                                (v) {
                                  if (alt) {
                                    n.otherwise = v;
                                  } else {
                                    n.next = v;
                                  }
                                },
                                none: '结束流程',
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget tile(FlowNode n) {
    final highlight = n == selected,
        t = trace[n.id],
        skipped = t?.status == '已跳过';
    final border = highlight ? n.tint : line;
    return Positioned(
      key: ValueKey('node-${n.id}'),
      left: positions[n.id]!.dx - 12,
      top: positions[n.id]!.dy,
      width: _tileW + 24,
      height: _tileH,
      child: Stack(
        children: [
          Positioned.fill(
            left: 12,
            right: 12,
            child: MouseRegion(
              cursor: wiring == null
                  ? SystemMouseCursors.grab
                  : SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => choose(n),
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: wiring == null
                    ? (_) => setState(() => selectNode(n))
                    : null,
                onPanUpdate: wiring == null
                    ? (d) => setState(() {
                        final p = positions[n.id]! + d.delta;
                        positions[n.id] = Offset(
                          p.dx.clamp(25, 11000),
                          p.dy.clamp(25, 11000),
                        );
                      })
                    : null,
                child: AnimatedOpacity(
                  opacity: skipped ? .53 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: border,
                        width: highlight ? 1.7 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: highlight
                              ? n.tint.withValues(alpha: .13)
                              : const Color(0x0c243658),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                        if (highlight)
                          BoxShadow(
                            color: n.tint.withValues(alpha: .09),
                            spreadRadius: 4,
                          ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 27,
                              height: 27,
                              decoration: BoxDecoration(
                                color: n.tint.withValues(alpha: .1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(n.glyph, size: 16, color: n.tint),
                            ),
                            gap(8),
                            Expanded(
                              child: txt(
                                n.kindTitle,
                                12,
                                n.tint,
                                FontWeight.w600,
                              ),
                            ),
                            txt(
                              n == flow.nodes.first
                                  ? '起点  ·  #${n.id}'
                                  : '#${n.id}',
                              11,
                              muted,
                            ),
                          ],
                        ),
                        gap(8),
                        txt(n.title, 15, ink, FontWeight.w700),
                        gap(4),
                        if (n.branch) ...[
                          Row(
                            children: [
                              Expanded(child: txt(n.summary, 12, muted)),
                              gap(5),
                              txt('满足', 11, _yes, FontWeight.bold),
                            ],
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              Expanded(
                                child: txt(
                                  t?.status ?? (n.all ? '全部满足' : '任一满足'),
                                  11,
                                  muted,
                                ),
                              ),
                              txt('不满足', 11, _no, FontWeight.bold),
                            ],
                          ),
                        ] else ...[
                          Text(
                            n.summary,
                            style: type(12, color: muted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const Spacer(),
                          txt(
                            preview &&
                                    t?.status == '模拟数据' &&
                                    n.sample.isNotEmpty
                                ? '模拟返回  ·  ${n.sample}'
                                : t?.status ??
                                      (n.desktop
                                          ? '执行后核对'
                                          : n.next == null
                                          ? '结束流程'
                                          : '下一步  →  #${n.next}'),
                            11,
                            t == null || skipped ? muted : indigo,
                            FontWeight.w600,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (n != flow.nodes.first)
            Positioned(
              left: 7,
              top: _tileH / 2 - 5,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: const Color(0xffa4b0cb), width: 2),
                ),
              ),
            ),
          if (!n.desktop)
            for (final alt in [false, if (n.branch) true]) socket(n, alt),
        ],
      ),
    );
  }

  Widget socket(FlowNode n, bool alt) {
    final port = (id: n.id, alt: alt);
    final color = n.branch ? (alt ? _no : _yes) : indigo;
    void begin() {
      selectNode(n);
      wiring = port;
      message = '';
      cursor = null;
    }

    return Positioned(
      right: 0,
      top: n.port(alt).dy - 12,
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: GestureDetector(
          key: ValueKey('port-${n.id}-$alt'),
          behavior: HitTestBehavior.opaque,
          onTap: locked
              ? null
              : () => setState(() {
                  if (wiring == port) {
                    wiring = null;
                  } else {
                    begin();
                  }
                }),
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: locked ? null : (_) => setState(begin),
          onPanUpdate: locked
              ? null
              : (d) => setState(() {
                  cursor = tr.toScene(
                    (board.currentContext!.findRenderObject()! as RenderBox)
                        .globalToLocal(d.globalPosition),
                  );
                }),
          onPanEnd: locked
              ? null
              : (_) {
                  final target = flow.nodes.reversed
                      .where(
                        (s) =>
                            cursor != null &&
                            (positions[s.id]! & const Size(_tileW, _tileH))
                                .inflate(10)
                                .contains(cursor!),
                      )
                      .firstOrNull;
                  if (target != null) {
                    choose(target);
                  } else {
                    setState(() {
                      cursor = null;
                      wiring = null;
                    });
                  }
                },
          onPanCancel: () => setState(() {
            cursor = null;
            wiring = null;
          }),
          child: SizedBox.square(
            dimension: 24,
            child: Center(
              child: Container(
                width: wiring == port ? 18 : 13,
                height: wiring == port ? 18 : 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  final board = GlobalKey();
  Widget floating(List<Widget> children) => Material(
    color: Colors.white,
    shadowColor: const Color(0x19263561),
    elevation: 2,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
  Widget canvas() => LayoutBuilder(
    builder: (context, c) {
      if (viewport != c.biggest) {
        viewport = c.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) fit();
        });
      }
      return Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _GridPainter(tr),
              child: InteractiveViewer(
                key: board,
                constrained: false,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                minScale: .1,
                maxScale: 2,
                transformationController: tr,
                child: GestureDetector(
                  onTap: () => setState(() {
                    wiring = null;
                    cursor = null;
                  }),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 12000,
                    height: 12000,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _FlowLines(
                                flow,
                                positions,
                                trace,
                                wiring,
                                cursor,
                              ),
                            ),
                          ),
                        ),
                        for (final n in flow.nodes) tile(n),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!locked && viewport.width >= 335)
            Positioned(
              top: 17,
              left: 16,
              child: floating([
                for (final k in FlowKind.values)
                  TextButton.icon(
                    onPressed:
                        flow.nodes.length >= TaskFlow.limit ||
                            (k == FlowKind.desktop && !widget.desktop)
                        ? null
                        : () => add(k),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: ink,
                    ),
                    icon: Icon(
                      Icons.add,
                      size: 15,
                      color: k == FlowKind.condition
                          ? const Color(0xff8053c8)
                          : null,
                    ),
                    label: txt(
                      switch (k) {
                        FlowKind.input => '数据',
                        FlowKind.condition => '条件',
                        FlowKind.desktop => '桌面',
                      },
                      13,
                      k == FlowKind.desktop && !widget.desktop ? muted : ink,
                    ),
                  ),
                if (viewport.width > 440 || viewport.width <= 360) ...[
                  const SizedBox(
                    height: 20,
                    child: VerticalDivider(color: line),
                  ),
                  IconButton(
                    tooltip: '新建流程或载入示例',
                    onPressed: reset,
                    icon: const Icon(
                      Icons.note_add_outlined,
                      size: 18,
                      color: muted,
                    ),
                  ),
                ],
              ]),
            ),
          Positioned(
            left: 16,
            bottom: 16,
            child: floating([
              IconButton(
                tooltip: '缩小',
                onPressed: () => zoom(.8),
                icon: const Icon(Icons.remove, size: 17),
              ),
              ValueListenableBuilder(
                valueListenable: tr,
                builder: (_, m, _) => SizedBox(
                  width: 48,
                  child: Center(
                    child: txt(
                      '${(m.getMaxScaleOnAxis() * 100).round()}%',
                      12,
                      muted,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '放大',
                onPressed: () => zoom(1.25),
                icon: const Icon(Icons.add, size: 17),
              ),
              IconButton(
                tooltip: '适应窗口',
                onPressed: fit,
                icon: const Icon(Icons.center_focus_strong_outlined, size: 18),
              ),
              const SizedBox(height: 20, child: VerticalDivider(color: line)),
              if (viewport.width > 340)
                TextButton.icon(
                  onPressed: () => setState(layout),
                  icon: const Icon(Icons.account_tree_outlined, size: 16),
                  label: const Text('自动布局'),
                ),
            ]),
          ),
          if (viewport.width <= 440 && viewport.width > 360 && !locked)
            Positioned(
              bottom: 18,
              right: 10,
              child: IconButton(
                tooltip: '新建流程或载入示例',
                onPressed: reset,
                icon: const Icon(
                  Icons.note_add_outlined,
                  size: 18,
                  color: muted,
                ),
              ),
            ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !active,
    child: Scaffold(
      backgroundColor: const Color(0xfff5f7fc),
      appBar: AppBar(
        automaticallyImplyLeading: !active,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 66,
        title: Row(
          children: [
            if (MediaQuery.sizeOf(context).width > 620)
              txt('流程画布', 19, ink, FontWeight.bold),
            if (MediaQuery.sizeOf(context).width > 620) gap(14),
            Expanded(
              child: txt(
                '${draft.row?["task"]["name"] ?? draft.suggestedName ?? (draft.example ? "示例" : "新流程")} · ${flow.nodes.length} 个节点',
                13,
                muted,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: expanded ? '收起属性' : '展开属性',
            onPressed: () => setState(() => expanded = !expanded),
            icon: Icon(
              expanded
                  ? Icons.view_sidebar_outlined
                  : Icons.view_sidebar_rounded,
              color: muted,
              size: 19,
            ),
          ),
          gap(8),
          if (active && run == null)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(),
            )
          else if (active)
            OutlinedButton(
              onPressed: run!.stopped
                  ? null
                  : () => setState(() {
                      run!.stopped = true;
                      message = '托盘继续执行，请到执行记录查看结果';
                    }),
              child: const Text('停止后续步骤'),
            )
          else if (locked) ...[
            TextButton(
              onPressed: () => edit(() => run = null),
              child: const Text('返回编辑'),
            ),
            gap(10),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('查看执行记录'),
            ),
          ] else ...[
            Tooltip(
              message: '保存流程',
              child: TextButton.icon(
                onPressed: () => saveGraph(),
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(
                  MediaQuery.sizeOf(context).width < 680
                      ? '保存'
                      : draft.row == null
                      ? '保存为任务'
                      : '更新任务',
                ),
              ),
            ),
            gap(6),
            OutlinedButton.icon(
              onPressed: () => start(simulate: true),
              icon: const Icon(Icons.route_outlined, size: 17),
              label: const Text('本地预演'),
            ),
            gap(10),
            FilledButton.icon(
              onPressed: () => start(),
              icon: const Icon(Icons.play_arrow_rounded, size: 19),
              label: const Text('运行流程'),
            ),
          ],
          gap(18),
        ],
      ),
      body: Column(
        children: [
          const Divider(height: 1, color: line),
          Expanded(
            child: Row(
              children: [
                Expanded(child: canvas()),
                if (expanded)
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width < 860 ? 270 : 304,
                    child: inspector(),
                  ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: line)),
            ),
            child: Row(
              children: [
                Icon(
                  preview ? Icons.route_rounded : Icons.info_outline_rounded,
                  size: 15,
                  color: indigo,
                ),
                gap(9),
                Expanded(
                  child: Text(
                    wiring != null
                        ? '点击目标节点完成连线，点击空白处取消'
                        : message.isNotEmpty
                        ? message
                        : '拖动节点调整位置，拖出右侧圆点连线。滚轮缩放，拖动空白处平移。',
                    style: type(12, color: message.isEmpty ? muted : indigo),
                  ),
                ),
                if (!locked && draft.row != null)
                  TextButton(
                    onPressed: () => saveGraph(copy: true),
                    child: const Text('另存为'),
                  ),
                if (!locked && message == '已保存到任务库')
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('查看任务库'),
                  )
                else if (!locked && message.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      trace.clear();
                      preview = false;
                      message = '';
                    }),
                    child: const Text('清除结果'),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.tr) : super(repaint: tr);
  final TransformationController tr;
  @override
  void paint(Canvas canvas, Size size) {
    final o = tr.value.getTranslation(),
        paint = Paint()..color = const Color(0xffced6e6);
    final step = (22 * tr.value.getMaxScaleOnAxis()).clamp(14.0, 34.0);
    for (double x = o.x % step; x < size.width; x += step) {
      for (double y = o.y % step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), .85, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => tr != old.tr;
}

class _FlowLines extends CustomPainter {
  _FlowLines(this.flow, this.positions, this.trace, this.wiring, this.cursor);
  final TaskFlow flow;
  final Map<int, Offset> positions;
  final Map<int, _Trace> trace;
  final _Socket? wiring;
  final Offset? cursor;
  @override
  void paint(Canvas canvas, Size size) {
    for (final n in flow.nodes) {
      for (final alt in [false, if (n.branch) true]) {
        final to = alt ? n.otherwise : n.next;
        final a = positions[n.id]! + n.port(alt);
        final color = n.branch ? (alt ? _no : _yes) : const Color(0xff7385df);
        final state = trace[n.id]?.status;
        final taken = n.branch
            ? state == (alt ? '不满足' : '满足')
            : state == '已核验' || state == '模拟数据';
        if (to != null) {
          final b = positions[to]! + const Offset(-6, _tileH / 2);
          draw(
            canvas,
            a,
            b,
            trace.isEmpty || taken ? color : const Color(0xffd4dae6),
            taken ? 3.2 : 2,
          );
        }
        if (wiring == (id: n.id, alt: alt) && cursor != null) {
          draw(canvas, a, cursor!, color, 2);
        }
      }
    }
  }

  void draw(Canvas c, Offset a, Offset b, Color color, double width) {
    final d = ((b.dx - a.dx) * .52).clamp(35.0, 150.0);
    final path = Path()..moveTo(a.dx, a.dy);
    if (b.dx - a.dx > _tileW + 75) {
      // Route long merge edges outside the intervening cards.
      final blocks = positions.values
          .where((p) => p.dx > a.dx && p.dx + _tileW < b.dx)
          .map((p) => (p & const Size(_tileW, _tileH)).inflate(22))
          .toList();
      final lanes = [
        a.dy,
        b.dy,
        for (final r in blocks) ...[r.top, r.bottom],
      ].where((v) => blocks.every((r) => v <= r.top || v >= r.bottom)).toList();
      double cost(double y) => (y - a.dy).abs() * 1.2 + (y - b.dy).abs();
      lanes.sort((x, y) => cost(x).compareTo(cost(y)));
      final y = lanes.first;
      path
        ..cubicTo(a.dx + 34, a.dy, a.dx + 24, y, a.dx + 56, y)
        ..lineTo(b.dx - 56, y)
        ..cubicTo(b.dx - 20, y, b.dx - 36, b.dy, b.dx, b.dy);
    } else if (b.dx - a.dx < 35) {
      final y = (a.dy - b.dy).abs() > 180
          ? (a.dy + b.dy) / 2
          : math.max(a.dy, b.dy) + 110;
      path
        ..cubicTo(a.dx + 60, a.dy, a.dx + 50, y, a.dx, y)
        ..lineTo(b.dx, y)
        ..cubicTo(b.dx - 55, y, b.dx - 60, b.dy, b.dx, b.dy);
    } else {
      path.cubicTo(a.dx + d, a.dy, b.dx - d, b.dy, b.dx, b.dy);
    }
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = color
        ..strokeWidth = width,
    );
    c.drawPath(
      Path()
        ..moveTo(b.dx, b.dy)
        ..relativeLineTo(-8, -4.5)
        ..relativeLineTo(0, 9)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FlowLines old) => true;
}

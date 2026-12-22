import 'client.dart';

enum FlowKind { input, condition, desktop }

enum Comparison {
  equals('等于'),
  differs('不等于'),
  contains('包含'),
  excludes('不包含'),
  starts('开头是'),
  ends('结尾是'),
  above('大于'),
  min('大于等于'),
  below('小于'),
  max('小于等于'),
  empty('为空'),
  present('不为空');

  const Comparison(this.label);
  final String label;
  bool get numeric => index >= above.index && index <= max.index;
  bool get unary => this == empty || this == present;
}

class FlowRule {
  FlowRule(this.source, {this.op = Comparison.equals, this.value = ''});
  int? source;
  Comparison op;
  String value;
  FlowRule copy() => FlowRule(source, op: op, value: value);
  String get summary =>
      '#${source ?? "?"} ${op.label}${op.unary ? "" : " $value"}';
  bool? matches(String answer, bool exact) {
    String norm(String s) => exact ? s.trim() : s.trim().toLowerCase();
    final a = norm(answer), b = norm(value);
    if (op.numeric) {
      final x = double.tryParse(answer.trim()),
          y = double.tryParse(value.trim());
      if (x == null || y == null || !x.isFinite || !y.isFinite) return null;
      return switch (op) {
        Comparison.above => x > y,
        Comparison.min => x >= y,
        Comparison.below => x < y,
        _ => x <= y,
      };
    }
    return switch (op) {
      Comparison.equals => a == b,
      Comparison.differs => a != b,
      Comparison.contains => a.contains(b),
      Comparison.excludes => !a.contains(b),
      Comparison.starts => a.startsWith(b),
      Comparison.ends => a.endsWith(b),
      Comparison.empty => a.isEmpty,
      Comparison.present => a.isNotEmpty,
      _ => throw StateError('未知比较方式'),
    };
  }
}

class FlowNode {
  FlowNode(
    this.id,
    this.kind,
    this.name, {
    this.prompt = '',
    this.tool,
    this.input,
    this.next,
    this.otherwise,
    this.all = true,
    this.exact = false,
    this.sample = '',
    List<FlowRule>? rules,
  }) : rules = rules ?? [];
  final int id;
  final FlowKind kind;
  String name, prompt, sample;
  String? tool;
  int? input, next, otherwise;
  bool all, exact;
  final List<FlowRule> rules;
  bool get desktop => kind == FlowKind.desktop;
  bool get branch => kind == FlowKind.condition;
  String get title => name.trim().isEmpty ? '未命名节点' : name.trim();
  String get label => '#$id · $title';
  Iterable<int> get targets => <int>{?next, ?otherwise};
  FlowNode copy() => FlowNode(
    id,
    kind,
    name,
    prompt: prompt,
    tool: tool,
    input: input,
    next: next,
    otherwise: otherwise,
    all: all,
    exact: exact,
    sample: sample,
    rules: rules.map((r) => r.copy()).toList(),
  );
}

class TaskFlow {
  TaskFlow(this.nodes);
  static const limit = 24;
  final List<FlowNode> nodes;
  factory TaskFlow.branchExample(int multiplier) => TaskFlow([
    FlowNode(
      1,
      FlowKind.input,
      '库存数量',
      prompt: '${multiplier * 3}',
      sample: '${multiplier * 3}',
      next: 2,
    ),
    FlowNode(
      2,
      FlowKind.condition,
      '库存 20 到 30',
      rules: [
        FlowRule(1, op: Comparison.min, value: '20'),
        FlowRule(1, op: Comparison.max, value: '30'),
      ],
      next: 3,
      otherwise: 6,
    ),
    FlowNode(
      3,
      FlowKind.condition,
      '库存为 21 或 27',
      all: false,
      rules: [
        FlowRule(1, value: '21'),
        FlowRule(1, value: '27'),
      ],
      next: 4,
      otherwise: 5,
    ),
    FlowNode(4, FlowKind.input, '优先处理', prompt: '优先', next: 7),
    FlowNode(5, FlowKind.input, '正常处理', prompt: '常规', next: 7),
    FlowNode(6, FlowKind.desktop, '区间外核对', prompt: '打开计算器，等待人工核对库存。'),
    FlowNode(
      7,
      FlowKind.desktop,
      '创建盘点备忘',
      prompt: '在记事本新建标签页，写入「库存处于 20 到 30 之间」。不要保存。',
    ),
  ]);
  factory TaskFlow.example() => TaskFlow([
    FlowNode(1, FlowKind.input, '工单优先级', prompt: '9', sample: '9', next: 2),
    FlowNode(
      2,
      FlowKind.condition,
      '是否需要加急',
      rules: [FlowRule(1, op: Comparison.min, value: '8')],
      next: 3,
      otherwise: 4,
    ),
    FlowNode(
      3,
      FlowKind.desktop,
      '制定应急方案',
      prompt: '在记事本新建标签页，列出三条登录故障排查步骤，不保存。',
    ),
    FlowNode(
      4,
      FlowKind.desktop,
      '安排常规跟进',
      prompt: '在记事本新建标签页，起草一段客服回访话术，不保存。',
    ),
  ]);
  FlowNode? find(int? id) => nodes.where((n) => n.id == id).firstOrNull;
  Set<int> reach(int from, {int? omit}) {
    final seen = <int>{}, pending = [from];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (id != omit && seen.add(id)) pending.addAll(find(id)?.targets ?? []);
    }
    return seen;
  }

  // Only values guaranteed to exist along every route into this node are usable.
  List<FlowNode> sources(int id) {
    final entry = nodes.first.id;
    if (!reach(entry).contains(id)) return [];
    return nodes
        .where(
          (n) =>
              n.id != id &&
              n.kind == FlowKind.input &&
              !reach(entry, omit: n.id).contains(id),
        )
        .toList();
  }

  bool canLink(int from, int to) =>
      to != nodes.first.id && !reach(to).contains(from);
  String? validate() {
    if (nodes.isEmpty || nodes.length > limit || nodes.first.branch) {
      return '请以数据或桌面节点开始，最多 $limit 个节点';
    }
    if (nodes.map((n) => n.id).toSet().length != nodes.length) return '节点编号重复';
    final reachable = reach(nodes.first.id);
    for (final n in nodes) {
      String issue(String s) => '${n.label} · $s';
      if (!reachable.contains(n.id)) return issue('未接入流程，请连线或删除');
      for (final target in n.targets) {
        if (find(target) == null) return issue('目标不存在');
        if (!canLink(n.id, target)) return issue('不支持循环');
      }
      if (!n.branch && n.otherwise != null) return issue('只有条件节点可分支');
      final allowed = sources(n.id).map((s) => s.id).toSet();
      if (n.input != null &&
          (n.kind != FlowKind.input ||
              n.tool == null ||
              !allowed.contains(n.input))) {
        return issue('请重新选择可用的数据');
      }
      if (n.branch) {
        if (n.rules.isEmpty || n.rules.length > 8) return issue('需要 1 至 8 条规则');
        if (n.next == null && n.otherwise == null) return issue('请至少连接一个分支');
        for (final r in n.rules) {
          if (!allowed.contains(r.source)) {
            return issue('条件来源必须是每条上游路径都经过的数据节点');
          }
          if (!r.op.unary && r.value.trim().isEmpty) return issue('请填写比较值');
          if (r.op.numeric &&
              double.tryParse(r.value.trim())?.isFinite != true) {
            return issue('请填写有效数字');
          }
        }
      } else if (n.desktop) {
        if (n.next != null) return issue('桌面执行结束后需要核对，不能继续连线');
        if (n.prompt.trim().isEmpty ||
            n.prompt.length > 700 ||
            RegExp(r'[\p{Cc}\p{Cf}]', unicode: true).hasMatch(n.prompt)) {
          return issue('请填写单行桌面指令，最多 700 字');
        }
      } else if (n.prompt.trim().isEmpty ||
          n.prompt.length > 700 ||
          RegExp(r'[\p{Cc}\p{Cf}]', unicode: true).hasMatch(n.prompt)) {
        return issue('请输入单行数据或查询参数');
      } else if (n.tool != null &&
          n.input == null &&
          !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(n.prompt)) {
        return issue('查询参数限 1 至 64 个字母、数字、下划线或短横线');
      }
    }
    return null;
  }
}

typedef StepEvent = void Function(
  int node,
  String state,
  String id,
  String? answer,
);

class Sequence {
  Sequence(
    this.client,
    TaskFlow plan, {
    required this.event,
    required this.screen,
    this.row,
    this.interval = const Duration(milliseconds: 800),
  }) : flow = TaskFlow(plan.nodes.map((n) => n.copy()).toList());
  final RelayClient client;
  final TaskFlow flow;
  final StepEvent event;
  final bool screen;
  final RowData? row;
  final Duration interval;
  bool stopped = false, _started = false;
  Future<String> run({bool preview = false}) async {
    if (_started) throw StateError('此流程已派发');
    _started = true;
    final problem = flow.validate();
    if (problem != null) return problem;
    if (!preview) return runSaved();
    final answers = <int, String>{}, visited = <int>{};
    int? current = flow.nodes.first.id;
    while (current != null) {
      if (stopped) return '已停止后续步骤';
      final node = flow.find(current)!;
      visited.add(node.id);
      current = node.next;
      if (node.branch) {
        final checks = <bool>[];
        for (final r in node.rules) {
          final match = r.matches(answers[r.source]!, node.exact);
          if (match == null) {
            event(node.id, '无法比较', '', r.summary);
            return '${node.label} · #${r.source} 的数据不是有效数字，已停止';
          }
          checks.add(match);
        }
        final pass = node.all ? checks.every((v) => v) : checks.any((v) => v);
        current = pass ? node.next : node.otherwise;
        event(
          node.id,
          pass ? '满足' : '不满足',
          '',
          [
            for (int j = 0; j < checks.length; j++)
              '${checks[j] ? "通过" : "未通过"}  ·  ${node.rules[j].summary}',
          ].join('\n'),
        );
        continue;
      }
      answers[node.id] = node.sample.isEmpty && node.tool == null
          ? node.prompt
          : node.sample;
      event(
        node.id,
        node.desktop ? '模拟终点' : '模拟数据',
        '',
        node.desktop ? node.prompt : answers[node.id],
      );
    }
    for (final n in flow.nodes) {
      if (!visited.contains(n.id)) event(n.id, '已跳过', '', null);
    }
    if (stopped) return '已停止后续步骤';
    return '预演完成，未派发 · 经过 ${visited.length} 个节点，跳过 ${flow.nodes.length - visited.length} 个';
  }

  Future<String> runSaved() async {
    final health = await client.invoke('dashboard');
    if (health['sessionDisconnected'] == true) return 'Windows 桌面会话已断开';
    if (health['state'] != 'ready' ||
        health['active'] != null ||
        health['queued'] != 0 ||
        skydiveIssue(health) != null) {
      return '中转尚未就绪或桌面忙';
    }
    if (row == null || health['library'] != true) return '请启动带任务库的新版中转';
    if (stopped) return '未派发';
    try {
      var result = await client.invoke('library', {
        'op': 'run',
        'id': row!['id'],
        'version': row!['version'],
      });
      final id = result['id'], key = result['recordId'];
      if (id == null || key == null) throw StateError('缺少回执');
      final timer = Stopwatch()..start();
      final visited = <int>{};
      while (!stopped) {
        if (result['id'] != id || result['recordId'] != key) {
          throw StateError('回执不匹配');
        }
        for (final s in result['steps'] as List? ?? []) {
          final i = int.tryParse(s['name'].toString().replaceFirst('#', ''));
          if (i == null) continue;
          visited.add(i);
          final state = s['state'] == 'selected' ? result['state'] : s['state'];
          event(
            i,
            {
                  'ok': '已核验',
                  'matched': '满足',
                  'unmatched': '不满足',
                  'running': '执行中',
                  'review': '待核对',
                  'verified': '已核验',
                  'failed': '失败',
                  'unverified': '未核验',
                }[state] ??
                state,
            id,
            s['error'],
          );
        }
        if (!['running', 'queued'].contains(result['state'])) {
          for (final n in flow.nodes) {
            if (!visited.contains(n.id)) event(n.id, '已跳过', '', null);
          }
          return switch (result['state']) {
            'review' => '请核对桌面结果',
            'verified' =>
              '执行完成 · 经过 ${visited.length} 个节点，跳过 ${flow.nodes.length - visited.length} 个',
            _ =>
              '任务停止 · ${result["reason"] ?? result["bridgeState"] ?? result["state"]}，请查看执行记录',
          };
        }
        if (timer.elapsed.inMinutes >= 10) break;
        await Future<void>.delayed(interval);
        if (stopped) break;
        result = await client.invoke('get $id');
      }
      return '已停止跟踪，任务可能仍在执行，请核对执行记录';
    } on DispatchRejected catch (e) {
      return e.message;
    } catch (_) {
      return '回执未确认，请核对执行记录，不自动重发';
    }
  }
}

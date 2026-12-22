part of 'main.dart';

Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);
Widget reveal(Widget child, Animation<double> animation) {
  final a = animation.drive(CurveTween(curve: Curves.easeOutCubic));
  return FadeTransition(
    opacity: a,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, .045),
        end: Offset.zero,
      ).animate(a),
      child: child,
    ),
  );
}

// The segment content, hit region and sliding indicator share one track.
class _ChoiceBar extends StatelessWidget {
  const _ChoiceBar({
    required this.labels,
    required this.index,
    required this.onSelect,
    this.icons,
  });
  final List<String> labels;
  final List<IconData>? icons;
  final int index;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final primary = icons != null;
    final height = primary ? 48.0 : 40.0;
    final inset = primary ? 4.0 : 3.0;
    final radius = BorderRadius.circular(primary ? 11 : 9);
    return Container(
      height: height,
      padding: EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: const Color(0xffe8ecf7),
        borderRadius: BorderRadius.circular(primary ? 15 : 12),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final width = c.maxWidth / labels.length;
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPositioned(
                left: width * index,
                top: 0,
                bottom: 0,
                width: width,
                duration: motion(context, primary ? 260 : 190),
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  key: ValueKey('selected-${labels.first}'),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: radius,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x14313f79),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, label) in labels.indexed)
                    Expanded(
                      child: Semantics(
                        selected: index == i,
                        child: TextButton(
                          key: ValueKey('choice-$label'),
                          onPressed: onSelect == null
                              ? null
                              : () => onSelect!(i),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.standard,
                            alignment: Alignment.center,
                            foregroundColor: index == i ? indigo : muted,
                            shape: RoundedRectangleBorder(borderRadius: radius),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (icons != null) ...[
                                Icon(icons![i], size: 18),
                                gap(8),
                              ],
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: primary ? 14 : 13,
                                  fontWeight: index == i
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  height: 1.3,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class Studio extends StatefulWidget {
  const Studio({super.key, required this.client});
  final RelayClient client;
  @override
  State<Studio> createState() => _StudioState();
}

class _QueryStep {
  _QueryStep(String key, String service, String arg)
    : name = TextEditingController(text: key),
      tool = service,
      value = TextEditingController(text: arg);
  final TextEditingController name, value;
  final when = TextEditingController(), equals = TextEditingController();
  String tool;
  bool optional = false, conditional = false;
  void dispose() {
    for (final t in [name, value, when, equals]) {
      t.dispose();
    }
  }

  RowData get json => {
    'name': name.text.trim(),
    'tool': tool,
    'value': value.text.trim(),
    if (conditional) 'when': {'step': when.text.trim(), 'equals': equals.text},
    if (optional) 'onError': 'continue',
  };
}

class _StudioState extends State<Studio> {
  final url = TextEditingController(),
      name = TextEditingController(),
      field = TextEditingController(text: 'data.status'),
      arg = TextEditingController(text: 'A1024'),
      headers = TextEditingController(),
      body = TextEditingController(),
      prompt = TextEditingController();
  final steps = <_QueryStep>[];
  final scroll = ScrollController();
  final argPattern = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  final keyPattern = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');
  String method = 'GET',
      loaded = '',
      revision = '',
      originalUrl = '',
      error = '',
      job = '';
  bool busy = false,
      confirming = false,
      savedHasHeaders = false,
      flow = false,
      reuse = false,
      record = false,
      asJson = true,
      showBody = false;
  List<String> names = [];
  RowData? response, receipt;

  Duration get speed => motion(context, 290);
  @override
  void initState() {
    super.initState();
    steps.add(_QueryStep('order', '', 'A1024'));
    reload();
  }

  @override
  void dispose() {
    for (final t in [url, name, field, arg, headers, body, prompt]) {
      t.dispose();
    }
    for (final s in steps) {
      s.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<RowData> api(String command, [RowData? data]) =>
      widget.client.invoke('studio', {'command': command, ...?data});
  Future<void> reload() async {
    try {
      final data = await api('list');
      if (mounted) {
        setState(() => names = (data['names'] as List).cast<String>());
      }
    } catch (_) {
      if (mounted) setState(() => error = '无法读取工具列表，请检查 RelayTools.exe。');
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e.toString().startsWith('Exception: ')
              ? e.toString().substring(11)
              : '操作未完成，请检查接口配置与本机服务。',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String desc, String label) async {
    setState(() => confirming = true);
    try {
      return await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              scrollable: true,
              title: Text(title),
              content: SizedBox(width: 420, child: Text(desc)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(label),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      if (mounted) setState(() => confirming = false);
    }
  }

  void changed([String? _]) => setState(() {
    response = null;
    error = '';
    if (method != 'GET' ||
        url.text.trim() != originalUrl ||
        name.text.trim() != loaded) {
      reuse = false;
    }
  });
  void tab(bool next) {
    if (next == flow) return;
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      flow = next;
      error = '';
    });
  }

  Future<void> load(String key) => run(() async {
    final data = await api('load', {'name': key});
    if (!mounted) return;
    setState(() {
      name.text = loaded = key;
      url.text = originalUrl = data['url'];
      field.text = savedField = data['field'];
      headers.clear();
      body.clear();
      reuse = savedHasHeaders = data['hasHeaders'] == true;
      revision = data['revision'];
      method = 'GET';
      response = null;
      showBody = false;
    });
  });
  Future<void> send() async {
    if (method != 'GET' &&
        !await confirm('发送 $method 请求？', '这可能修改远端数据，请确认请求内容和目标地址。', '发送请求')) {
      return;
    }
    await run(() async {
      if (url.text.trim().isEmpty) throw Exception('请先填写接口地址。');
      if (!argPattern.hasMatch(arg.text.trim())) {
        throw Exception('参数需为 1–64 个字母、数字、下划线或短横线。');
      }
      setState(() => response = null);
      final data = await api('send', {
        'method': method,
        'url': url.text.trim(),
        'field': field.text.trim(),
        'name': name.text.trim(),
        'value': arg.text.trim(),
        'headers': headers.text,
        'body': body.text,
        'reuse': reuse ? 'yes' : 'no',
        'revision': revision,
      });
      if (!mounted) return;
      try {
        data['pretty'] = const JsonEncoder.withIndent('  ')
            .convert(jsonDecode(data['body']));
      } catch (_) {}
      setState(() => response = data);
    });
  }

  Future<void> save() async {
    final key = name.text.trim();
    if (!await confirm(
      loaded == key ? '更新 $key？' : '保存 $key？',
      '本机持有中转密钥的程序将能用不同参数调用这条只读查询。仅保存你确认可共享的 GET 接口。',
      '确认保存',
    )) {
      return;
    }
    await run(() async {
      final result = await api('save', {
        'ticket': response!['ticket'],
        'name': key,
        'revision': loaded == key ? revision : '',
      });
      if (!mounted) return;
      setState(() {
        revision = result['revision'];
        loaded = key;
        savedField = field.text.trim();
        originalUrl = url.text.trim();
        reuse = savedHasHeaders = result['hasHeaders'] == true;
        headers.clear();
        response!.remove('ticket');
      });
      await reload();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已保存 $key')));
      }
    });
  }

  Future<void> remove() async {
    if (!await confirm('删除 $loaded？', '依赖该工具的排队任务将无法使用该配置。', '删除')) return;
    await run(() async {
      await api('delete', {'name': loaded, 'revision': revision});
      if (!mounted) return;
      setState(() {
        loaded = revision = originalUrl = '';
        response = null;
        reuse = false;
        headers.clear();
        url.clear();
        name.clear();
      });
      await reload();
    });
  }

  String availableStepName() {
    final taken = steps.map((s) => s.name.text.trim()).toSet();
    var n = 2;
    while (taken.contains('step$n')) {
      n++;
    }
    return 'step$n';
  }

  void addStep([String? key]) {
    if (steps.length >= 5) return;
    final prev = steps.last.name.text.trim();
    setState(
      () => steps.add(
        _QueryStep(
          availableStepName(),
          key ?? '',
          prev.isEmpty ? '' : '\$$prev',
        ),
      ),
    );
  }

  void useSaved() {
    if (steps.first.tool.isEmpty) {
      steps.first.tool = loaded;
      steps.first.value.text = arg.text.trim();
    } else if (steps.length == 1 && steps.first.tool == loaded) {
      steps.first.value.text = arg.text.trim();
    } else if (steps.length < 5) {
      addStep(loaded);
    } else {
      setState(() => error = "编排最多支持 5 个步骤，请先移除一个步骤。");
      return;
    }
    tab(true);
  }

  Future<void> dispatch() async {
    await run(() async {
      final seen = <String>{};
      final revisions = <String>[];
      final issue = promptError(prompt.text);
      if (RegExp(r'[\r\n\t]').hasMatch(prompt.text)) {
        throw Exception('桌面指令请使用单行文字。');
      }
      if (issue != null) throw Exception(issue);
      final list = steps.map((s) => s.json).toList();
      for (final (index, s) in steps.indexed) {
        final key = s.name.text.trim(),
            value = s.value.text.trim(),
            prefix = '第 ${index + 1} 步';
        if (!keyPattern.hasMatch(key) || seen.contains(key)) {
          throw Exception('$prefix 的名称无效或重复，请用小写字母开头。');
        }
        if (!names.contains(s.tool)) throw Exception('$prefix 请选择已保存的查询。');
        if (value.startsWith(r'$')
            ? !seen.contains(value.substring(1))
            : !argPattern.hasMatch(value)) {
          throw Exception('$prefix 请输入合法参数或引用前面的步骤。');
        }
        if (s.conditional &&
            (!seen.contains(s.when.text.trim()) ||
                s.equals.text.isEmpty ||
                s.equals.text.length > 240)) {
          throw Exception('$prefix 请填写前序步骤名和比较值。');
        }
        seen.add(key);
      }
      for (final step in list) {
        final saved = await api('load', {'name': step['tool']});
        revisions.add(saved['revision']);
      }
      final id = widget.client.newId();
      final task = {
        'action': 'desktop',
        'app': 'auto',
        'id': id,
        'prompt': prompt.text.trim(),
        'steps': list,
        'revisions': revisions,
        if (!record) 'record': false,
        if (record) 'recordMode': 'task',
      };
      if (utf8.encode(jsonEncode(task)).length > 4096) {
        throw Exception('编排内容过长，请缩短说明或条件。');
      }
      if (!mounted) return;
      final h = await widget.client.invoke('dashboard');
      if (record && h['taskVideo'] != true) throw Exception('单独录屏需要重新启动新版中转。');
      final clientIssue = skydiveIssue(h);
      if (clientIssue != null) throw Exception('$clientIssue，请检查官方客户端。');
      if (h['state'] != 'ready') throw Exception('请先在控制台启动或恢复中转。');
      if (h['accepting'] == false) throw Exception('等待队列已满，请稍后再提交。');
      if (!mounted) return;
      final summary = list
          .map((s) => '${s['tool']} (${s['value']})')
          .join('  →  ');
      if (!await confirm(
        '派发给 Skydive？',
        '$summary\n\n将选定的返回字段发送给 Skydive，并直接操作桌面。请先收起敏感窗口，派发期间留出键鼠。\n${record ? '本次录制所有屏幕和通知，不录音。' : '本次不录像。'}',
        '确认派发',
      )) {
        return;
      }
      if (!mounted) return;
      setState(() {
        job = id;
        receipt = {'state': 'sending'};
      });
      if (scroll.hasClients) {
        scroll.animateTo(
          0,
          duration: motion(context, 260) == Duration.zero
              ? const Duration(milliseconds: 1)
              : motion(context, 260),
          curve: Curves.easeOutCubic,
        );
      }
      try {
        final accepted = await widget.client.invoke('desktop', task);
        if (!mounted) return;
        if (accepted['id'] != null && accepted['id'] != id) {
          throw Exception('回执编号不匹配。');
        }
        setState(() => receipt = accepted);
      } on DispatchRejected {
        if (mounted) setState(() => receipt = null);
        rethrow;
      } catch (_) {
        if (mounted) setState(() => receipt = {'state': 'unknown'});
        throw Exception('未能确认派发，请先按原编号查询，避免重复执行。');
      }
      await follow();
    });
  }

  Future<void> stopTracking() async {
    final id = job;
    if (!await confirm(
      '停止跟踪这条任务？',
      '任务 $id 仍可能执行。停止跟踪不会取消任务，请先在执行记录中核对结果，避免重复派发。',
      '停止跟踪',
    )) {
      return;
    }
    if (mounted && job == id && !busy) {
      setState(() {
        receipt = null;
        error = '';
      });
    }
  }

  Future<void> follow() async {
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (mounted) {
      final data = await widget.client.invoke('get $job');
      if (!mounted) return;
      final key = receipt?['recordId'];
      if (data['id'] != job || (key != null && key != data['recordId'])) {
        throw Exception('回执与原任务不匹配，请核对执行记录。');
      }
      setState(() => receipt = data);
      if (!['queued', 'running'].contains(data['state'])) break;
      if (DateTime.now().isAfter(deadline)) {
        throw Exception('等待超时。原任务可能仍在执行，请重新查询。');
      }
      await Future<void>.delayed(const Duration(milliseconds: 1100));
    }
  }

  bool get shortWindow => MediaQuery.sizeOf(context).height < 715;
  Widget panel(Widget child, {EdgeInsets? padding}) => Container(
    width: double.infinity,
    padding:
        padding ??
        EdgeInsets.symmetric(horizontal: 21, vertical: shortWindow ? 14 : 21),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .94),
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(18),
      boxShadow: const [
        BoxShadow(
          color: Color(0x06234d8b),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
  InputDecoration fieldStyle(String label, {String? hint, Widget? suffix}) {
    final shape = UnderlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      alignLabelWithHint: true,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      floatingLabelStyle: const TextStyle(
        color: muted,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      border: shape,
      focusedBorder: shape.copyWith(
        borderSide: const BorderSide(width: 1.8, color: indigo),
      ),
      contentPadding: const EdgeInsets.fromLTRB(14, 8, 14, 9),
    );
  }

  Widget input(
    TextEditingController c,
    String label, {
    String? hint,
    int lines = 1,
    Widget? suffix,
    bool invalidate = true,
  }) => TextField(
    controller: c,
    enabled: !busy,
    minLines: lines,
    maxLines: lines == 1 ? 1 : lines + 2,
    onChanged: invalidate ? changed : null,
    style: type(14),
    decoration: fieldStyle(label, hint: hint, suffix: suffix),
  );
  Widget title(IconData icon, String name, {Widget? end}) => Row(
    children: [
      Icon(icon, color: indigo, size: 19),
      gap(10),
      Expanded(child: txt(name, 16, ink, FontWeight.w700)),
      ?end,
    ],
  );
  Widget pick(
    String current,
    List<String> options,
    String label,
    ValueChanged<String> select,
  ) => StudioChoice(
    current: current,
    options: options,
    label: label,
    select: busy ? null : select,
  );
  // A zero-duration AnimatedSize can request layout during its own layout.
  Widget resize({
    required Duration duration,
    AlignmentGeometry alignment = Alignment.center,
    Curve curve = Curves.linear,
    required Widget child,
  }) => duration == Duration.zero
      ? child
      : AnimatedSize(
          duration: duration,
          alignment: alignment,
          curve: curve,
          child: child,
        );
  Widget swap(Widget child) => speed == Duration.zero
      ? child
      : AnimatedSwitcher(
          duration: speed,
          transitionBuilder: reveal,
          child: child,
        );
  Widget tabs() => _ChoiceBar(
    labels: const ['接口调试', '任务编排'],
    icons: const [Icons.data_object_rounded, Icons.account_tree_outlined],
    index: flow ? 1 : 0,
    onSelect: busy ? null : (i) => tab(i == 1),
  );
  Widget toolbar(bool wide) {
    final back = Navigator.canPop(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 30 : 16,
        vertical: shortWindow ? 11 : 17,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (back)
                  IconButton(
                    tooltip: '返回控制台',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded),
                  )
                else
                  Image.asset('brand.png', width: 36),
                if (wide) ...[
                  gap(10),
                  Flexible(
                    child: txt(
                      back ? '接口与编排' : 'DiveCue',
                      21,
                      ink,
                      FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(width: wide ? 330 : 300, child: tabs()),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: '刷新工具',
                onPressed: busy ? null : reload,
                icon: const Icon(Icons.refresh_rounded, color: muted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffe8edfd), Color(0xfff6f7fc), Color(0xfff0f0fa)],
          ),
        ),
        child: Column(
          children: [
            toolbar(wide),
            SizedBox(
              height: 2,
              child:
                  busy &&
                      !confirming &&
                      !MediaQuery.disableAnimationsOf(context)
                  ? LinearProgressIndicator(
                      minHeight: 2,
                      color: indigo,
                      backgroundColor: Colors.white,
                    )
                  : null,
            ),
            if (error.isNotEmpty)
              Container(
                color: const Color(0xffffede8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: red, size: 19),
                    gap(10),
                    Expanded(
                      child: Text(error, style: type(13, color: red)),
                    ),
                    IconButton(
                      onPressed: () => setState(() => error = ''),
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(
                  wide ? 30 : 16,
                  4,
                  wide ? 30 : 16,
                  28,
                ),
                child: swap(
                  KeyedSubtree(
                    key: ValueKey(flow),
                    child: flow ? workflow(wide) : debuggerPage(wide),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget split(Widget left, Widget right, bool wide) => wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: left),
            gap(18),
            Expanded(flex: 5, child: right),
          ],
        )
      : Column(children: [left, gap(16), right]);
  Widget debuggerPage(bool wide) {
    final key = name.text.trim();
    final selected =
        loaded.isNotEmpty &&
        loaded == key &&
        originalUrl == url.text.trim() &&
        method == 'GET' &&
        revision.isNotEmpty;
    final tested = response?['ticket'] != null;
    return Column(
      children: [
        panel(
          Row(
            children: [
              SizedBox(
                width: 118,
                child: pick(
                  method,
                  ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
                  '方法',
                  (v) {
                    method = v;
                    showBody = false;
                    changed();
                  },
                ),
              ),
              gap(10),
              Expanded(
                child: input(
                  url,
                  '请求地址',
                  hint: 'https://example.com/orders/{value}',
                ),
              ),
              gap(12),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(96, 50)),
                onPressed: busy ? null : send,
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('发送'),
              ),
            ],
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: shortWindow ? 12 : 16,
          ),
        ),
        gap(shortWindow ? 14 : 18),
        split(
          Column(
            children: [
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title(
                      Icons.tune_rounded,
                      '请求配置',
                      end: SizedBox(
                        width: 158,
                        child: _ChoiceBar(
                          labels: const ['请求头', '正文'],
                          index: showBody ? 1 : 0,
                          onSelect: busy
                              ? null
                              : (i) => setState(() => showBody = i == 1),
                        ),
                      ),
                    ),
                    gap(14),
                    resize(
                      duration: speed,
                      alignment: Alignment.topCenter,
                      child: swap(
                        KeyedSubtree(
                          key: ValueKey((showBody, reuse)),
                          child: showBody
                              ? method == 'GET'
                                    ? const SizedBox(
                                        height: 64,
                                        child: Center(
                                          child: Text('GET 请求不发送正文'),
                                        ),
                                      )
                                    : input(
                                        body,
                                        '请求正文',
                                        hint: 'JSON 或文本',
                                        lines: 3,
                                      )
                              : reuse
                              ? ListTile(
                                  leading: const Icon(
                                    Icons.lock_outline,
                                    color: indigo,
                                  ),
                                  title: txt('已使用本机加密请求头'),
                                  subtitle: txt('修改地址或方法后需要重新填写', 12, muted),
                                  trailing: TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => setState(() {
                                            reuse = false;
                                            response = null;
                                          }),
                                    child: const Text('替换'),
                                  ),
                                )
                              : input(
                                  headers,
                                  '请求头',
                                  hint: '每行一个，例如 Accept: application/json',
                                  lines: 2,
                                ),
                        ),
                      ),
                    ),
                    gap(18),
                    Row(
                      children: [
                        Expanded(
                          child: input(arg, '参数 {value}', hint: 'A1024'),
                        ),
                        gap(12),
                        Expanded(
                          child: input(field, 'JSON 返回字段', hint: 'data.status'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              gap(16),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title(
                      Icons.bookmarks_outlined,
                      '本机工具',
                      end: StudioChoice(
                        label: '选择已保存查询',
                        menuWidth: 230,
                        current: loaded,
                        options: names,
                        select: busy ? null : load,
                        trigger: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 36,
                              child: Center(
                                child: txt(
                                  '已保存  ${names.length}',
                                  13,
                                  names.isEmpty ? muted : indigo,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: names.isEmpty ? muted : indigo,
                            ),
                          ],
                        ),
                      ),
                    ),
                    gap(shortWindow ? 8 : 16),
                    input(
                      name,
                      '工具名称',
                      hint: 'orders',
                      suffix: loaded == key && key.isNotEmpty
                          ? IconButton(
                              onPressed: busy ? null : remove,
                              tooltip: '删除工具',
                              icon: const Icon(Icons.delete_outline, size: 19),
                            )
                          : null,
                    ),
                    gap(12),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: !busy && tested ? save : null,
                          icon: const Icon(Icons.save_outlined, size: 17),
                          label: Text(
                            loaded == key && key.isNotEmpty ? '更新查询' : '保存查询',
                          ),
                        ),
                        TextButton.icon(
                          onPressed:
                              !busy &&
                                  selected &&
                                  headers.text.isEmpty &&
                                  reuse == savedHasHeaders &&
                                  field.text == savedField
                              ? useSaved
                              : null,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('加入编排'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(
                  Icons.terminal_rounded,
                  '响应',
                  end: SizedBox(height: 40, child: ifCopy(response?['body'])),
                ),
                gap(16),
                resize(
                  duration: speed,
                  child: swap(
                    response == null
                        ? Container(
                            key: const ValueKey('idle'),
                            height: wide ? (shortWindow ? 270 : 313) : 140,
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(17),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xffedf0ff),
                                  ),
                                  child: const Icon(
                                    Icons.data_object_rounded,
                                    size: 28,
                                    color: indigo,
                                  ),
                                ),
                                gap(16),
                                txt(
                                  busy ? '正在等待响应' : '发送请求后，响应会显示在这里',
                                  14,
                                  muted,
                                ),
                              ],
                            ),
                          )
                        : Column(
                            key: ValueKey(response),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  txt(
                                    response!['status'],
                                    14,
                                    response!['ok'] == true ? success : red,
                                    FontWeight.bold,
                                  ),
                                  gap(14),
                                  txt("${response!['elapsed']} ms", 12, muted),
                                  const Spacer(),
                                  if (response!['pretty'] != null)
                                    TextButton(
                                      onPressed: () =>
                                          setState(() => asJson = !asJson),
                                      child: Text(asJson ? '查看原文' : '格式化'),
                                    ),
                                ],
                              ),
                              gap(8),
                              Container(
                                height: shortWindow ? 163 : 205,
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xff192442),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    (asJson ? response!['pretty'] : null) ??
                                        response!['body'] ??
                                        '',
                                    style: const TextStyle(
                                      fontFamily: 'Consolas',
                                      fontFamilyFallback: [
                                        'Microsoft YaHei UI',
                                      ],
                                      height: 1.65,
                                      color: Color(0xffc8e2ff),
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                              gap(14),
                              txt('字段预览', 12, muted),
                              gap(6),
                              SelectableText(
                                response!['value'] ?? '未提取到可用字段',
                                style: type(
                                  15,
                                  color: response!['value'] == null
                                      ? warm
                                      : ink,
                                ),
                              ),
                              if (response!['value'] != null &&
                                  !keyPattern.hasMatch(key))
                                Text(
                                  '请填写合法工具名后重新发送，才能保存。',
                                  style: type(12, color: warm),
                                ),
                            ],
                          ),
                  ),
                ),
                const Divider(height: 30, color: line),
                Text(
                  '只允许将验证过的 GET 保存为任务查询。每步仅提供选定字段，最多 240 个字符。',
                  style: type(12, color: muted),
                ),
              ],
            ),
          ),
          wide,
        ),
      ],
    );
  }

  String savedField = '';
  Widget? ifCopy(String? value) => value == null || value.isEmpty
      ? null
      : IconButton(
          tooltip: '复制内容',
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('已复制')));
            }
          },
          icon: const Icon(Icons.copy_outlined, size: 18),
        );
  Widget workflow(bool wide) {
    return split(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 6, 3, 16),
            child: title(
              Icons.route_outlined,
              '查询步骤',
              end: txt('${steps.length} / 5', 13, muted),
            ),
          ),
          if (names.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: panel(
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '还没有已保存的查询。先调试一个 GET 接口并保存。',
                        style: type(13, color: muted),
                      ),
                    ),
                    TextButton(
                      onPressed: () => tab(false),
                      child: const Text('去调试'),
                    ),
                  ],
                ),
              ),
            ),
          resize(
            alignment: Alignment.topCenter,
            duration: speed,
            curve: Curves.easeOutCubic,
            child: Column(
              children: [
                for (final (i, s) in steps.indexed)
                  TweenAnimationBuilder<double>(
                    key: ObjectKey(s),
                    duration: motion(context, 370),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 0, end: 1),
                    builder: (c, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, (1 - t) * 20),
                        child: child,
                      ),
                    ),
                    child: stepCard(i, s),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
                side: const BorderSide(color: Color(0xffb6c1e2)),
              ),
              onPressed: !busy && steps.length < 5 ? () => addStep() : null,
              icon: const Icon(Icons.add),
              label: const Text('添加查询步骤'),
            ),
          ),
          gap(12),
          Text(
            '参数可填写固定值，或使用 \$步骤名 引用前序结果。步骤名使用小写字母、数字、短横线或下划线。',
            style: type(12, color: muted),
          ),
        ],
      ),
      Column(
        children: [
          resize(
            duration: speed,
            alignment: Alignment.topCenter,
            curve: Curves.easeOutCubic,
            child: receipt == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: resultPanel(),
                  ),
          ),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(Icons.auto_awesome_outlined, '交给 Skydive'),
                gap(16),
                input(
                  prompt,
                  '任务说明',
                  hint: '例如：用一句话告诉顾客当前物流状态和预计送达时间。',
                  lines: 4,
                  invalidate: false,
                ),
                gap(12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: txt('录制本次桌面操作', 14),
                  subtitle: Text(
                    record ? '录制所有屏幕和通知' : '本次任务不录像',
                    style: type(12, color: muted),
                  ),
                  value: record,
                  onChanged: busy ? null : (v) => setState(() => record = v),
                ),
                gap(12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        busy ||
                            names.isEmpty ||
                            [
                              'sending',
                              'unknown',
                              'running',
                              'queued',
                            ].contains(receipt?['state'])
                        ? null
                        : dispatch,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(busy ? '正在处理' : '运行编排'),
                  ),
                ),
              ],
            ),
          ),
          gap(16),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(Icons.shield_outlined, '执行规则'),
                gap(12),
                Text(
                  '查询从上到下依次执行。条件不符时跳过，接口失败时默认停止。没有可用数据时不会派发给 Skydive。',
                  style: type(13, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
      wide,
    );
  }

  Widget stepCard(int i, _QueryStep s) {
    return Column(
      children: [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xffe7ebff),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: txt(
                      '${i + 1}'.padLeft(2, '0'),
                      13,
                      indigo,
                      FontWeight.bold,
                    ),
                  ),
                  gap(12),
                  Expanded(child: txt('GET 查询', 14, ink, FontWeight.bold)),
                  if (i > 0)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () =>
                                setState(() => s.conditional = !s.conditional),
                      icon: AnimatedRotation(
                        duration: speed,
                        turns: s.conditional ? 0.5 : 0,
                        child: const Icon(Icons.expand_more_rounded, size: 18),
                      ),
                      label: const Text('执行条件'),
                    ),
                  if (steps.length > 1)
                    IconButton(
                      tooltip: '移除步骤',
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              final removed = steps.removeAt(i);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                removed.dispose();
                              });
                              if (steps.isNotEmpty) {
                                steps.first.conditional = false;
                              }
                            }),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: muted,
                      ),
                    ),
                ],
              ),
              gap(12),
              Row(
                children: [
                  Expanded(child: input(s.name, '步骤名', invalidate: false)),
                  gap(12),
                  Expanded(
                    child: pick(
                      s.tool,
                      names,
                      '选择查询',
                      (v) => setState(() => s.tool = v),
                    ),
                  ),
                ],
              ),
              gap(10),
              input(
                s.value,
                '参数值',
                hint: '输入参数',
                invalidate: false,
                suffix: i > 0
                    ? StudioChoice(
                        label: '引用前序结果',
                        menuWidth: 228,
                        prefix: '引用  ',
                        current: s.value.text.startsWith(r'$')
                            ? s.value.text.substring(1)
                            : '',
                        options: [
                          for (final p in steps.take(i)) p.name.text.trim(),
                        ],
                        select: busy
                            ? null
                            : (v) => setState(() => s.value.text = r'$' + v),
                        trigger: const SizedBox(
                          width: 42,
                          child: Icon(
                            Icons.data_object_rounded,
                            color: indigo,
                            size: 19,
                          ),
                        ),
                      )
                    : null,
              ),
              resize(
                duration: speed,
                alignment: Alignment.topCenter,
                curve: Curves.easeInOutCubic,
                child: s.conditional
                    ? Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: input(s.when, '前序步骤名', invalidate: false),
                            ),
                            gap(12),
                            Expanded(
                              child: input(s.equals, '等于', invalidate: false),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              gap(6),
              Row(
                children: [
                  txt('查询失败时继续', 12, muted),
                  const Spacer(),
                  Switch(
                    value: s.optional,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => s.optional = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (i + 1 < steps.length)
          const SizedBox(
            height: 28,
            child: Icon(Icons.south_rounded, size: 18, color: indigo),
          )
        else
          gap(14),
      ],
    );
  }

  Widget resultPanel() {
    final state = receipt!['state'];
    final items = (receipt!['steps'] as List? ?? []).cast<RowData>();
    final done = state == 'verified';
    final failed = ['cancelled', 'unverified', 'interrupted'].contains(state);
    final fraction = done
        ? 1.0
        : items.length / ((receipt!['stepCount'] ?? steps.length) + 1);
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          swap(
            KeyedSubtree(
              key: ValueKey((job, state)),
              child: title(
                failed
                    ? Icons.error_outline
                    : done
                    ? Icons.check_circle_outline
                    : Icons.bolt_rounded,
                labels[state] ?? '正在查询',
                end: ifCopy(receipt!['text']),
              ),
            ),
          ),
          gap(6),
          SelectableText(job, style: type(11, color: muted)),
          gap(14),
          TweenAnimationBuilder<double>(
            duration: speed,
            curve: Curves.easeOut,
            tween: Tween(begin: 0, end: fraction),
            builder: (c, v, _) => LinearProgressIndicator(
              value: v,
              color: failed
                  ? red
                  : done
                  ? success
                  : indigo,
              borderRadius: BorderRadius.circular(6),
              minHeight: 6,
            ),
          ),
          gap(12),
          for (final step in items)
            TweenAnimationBuilder<double>(
              key: ValueKey((job, step['name'])),
              tween: Tween(begin: 0, end: 1),
              duration: speed,
              curve: Curves.easeOutCubic,
              builder: (c, v, child) => Opacity(
                opacity: v,
                child: Transform.translate(
                  offset: Offset(10 * (1 - v), 0),
                  child: child,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      step['state'] == 'ok'
                          ? Icons.check_circle_outline
                          : Icons.info_outline,
                      size: 17,
                      color: step['state'] == 'ok' ? success : warm,
                    ),
                    gap(8),
                    Expanded(
                      child: txt(
                        "${step['name']}   ·   ${step['error'] ?? {'ok': '成功', 'failed': '失败', 'skipped': '跳过'}[step['state']]}",
                        13,
                      ),
                    ),
                    if (step['elapsedMs'] != null)
                      txt("${step['elapsedMs']} ms", 12, muted),
                  ],
                ),
              ),
            ),
          if (receipt!['text'] != null) ...[
            const Divider(height: 28),
            SelectableText(receipt!['text'], style: type(15)),
          ],
          if (failed)
            Text(
              inputDiagnostic(receipt!) ??
                  failures[receipt!['reason'] ?? receipt!['bridgeState']] ??
                  receipt!['reason'] ??
                  receipt!['bridgeState'] ??
                  '未能核验，请查看执行记录。',
              style: type(13, color: red),
            ),
          if (!busy && !done && !failed)
            Wrap(
              children: [
                TextButton(
                  onPressed: () => run(follow),
                  child: const Text('按原编号查询'),
                ),
                TextButton(onPressed: stopTracking, child: const Text('停止跟踪')),
              ],
            ),
        ],
      ),
    );
  }
}

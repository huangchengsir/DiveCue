part of 'main.dart';

class PlanSchedule {
  PlanSchedule(RowData? task) {
    final rule = task?['schedule'];
    enabled = rule != null || task?['daily'] != null;
    days = rule == null
        ? {...every}
        : (rule['days'] as List).cast<int>().toSet();
    interval = rule?['intervalMinutes'] != null;
    catchUp = rule?['catchUpMinutes'] ?? 0;
    minutes = rule?['intervalMinutes'] ?? 5;
    start = rule?['start'] ?? '09:00';
    end = rule?['end'] ?? '18:00';
    times =
        rule?['times'] == null
              ? <String>[task?['daily'] ?? '09:00']
              : List<String>.from(rule['times'])
          ..sort();
  }
  static const every = {1, 2, 3, 4, 5, 6, 7}, weekdays = {1, 2, 3, 4, 5};
  static const labels = '一二三四五六日';
  late bool enabled;
  late Set<int> days;
  late List<String> times;
  late bool interval;
  late int minutes, catchUp;
  late String start, end;
  static int minuteOf(String value) =>
      int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));
  bool get overnight => end.compareTo(start) < 0;
  int get span => minuteOf(end) - minuteOf(start) + (overnight ? 1440 : 0);
  String? get issue {
    if (!enabled) return null;
    if (days.isEmpty) return '请至少选择一天';
    if (interval && (minutes < 1 || minutes > 1440)) return '间隔应为 1–1440 分钟';
    if (interval && start == end) return '开始和结束时间不能相同';
    return null;
  }

  bool get valid => issue == null;
  bool get work => days.length == 5 && days.containsAll(weekdays);
  String get frequency => days.length == 7
      ? '每天'
      : work
      ? '周一至周五'
      : '周${(days.toList()..sort()).map((n) => labels[n - 1]).join('、')}';
  String get summary => interval
      ? '$frequency  $start–${overnight ? "次日" : ""}$end · 每 $minutes 分钟'
      : '$frequency  ${times.join("、")}';
  RowData get data {
    if (!enabled) return {};
    if (interval) {
      return {
        'schedule': {
          if (catchUp > 0) 'catchUpMinutes': catchUp,
          'days': days.toList()..sort(),
          'intervalMinutes': minutes,
          'start': start,
          'end': end,
        },
      };
    }
    if (catchUp == 0 && days.length == 7 && times.length == 1) {
      return {'daily': times.single};
    }
    return {
      'schedule': {
        if (catchUp > 0) 'catchUpMinutes': catchUp,
        'days': days.toList()..sort(),
        'times': [...times],
      },
    };
  }

  DateTime? next(DateTime now) {
    if (!enabled || !valid) return null;
    final first = minuteOf(start);
    final count = interval ? span ~/ minutes + 1 : times.length;
    for (int delta = interval && overnight ? -1 : 0; delta <= 14; delta++) {
      final day = DateTime(now.year, now.month, now.day + delta, 12);
      if (!days.contains(day.weekday)) continue;
      for (int i = 0; i < count; i++) {
        final slot = interval ? first + i * minutes : minuteOf(times[i]);
        final at = DateTime(now.year, now.month, now.day + delta, 0, slot);
        if (at.hour * 60 + at.minute == slot % 1440 && at.isAfter(now)) {
          return at;
        }
      }
    }
    return null;
  }
}

String _digits(int n) => n.toString().padLeft(2, '0');

class SchedulePanel extends StatelessWidget {
  const SchedulePanel(this.plan, this.changed, this.busy, {super.key});
  final PlanSchedule plan;
  final VoidCallback changed;
  final bool busy;

  Future<void> pick(BuildContext context, [String? old]) async {
    final slots = plan.times;
    var start =
        int.parse((old ?? slots.last).substring(0, 2)) * 60 +
        int.parse((old ?? slots.last).substring(3));
    String stamp(int n) => '${_digits(n ~/ 60)}:${_digits(n % 60)}';
    if (old == null) {
      start = (start + 60) % 1440;
      while (slots.contains(stamp(start))) {
        start = (start + 1) % 1440;
      }
    }
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _TimeDialog(start, slots.where((s) => s != old).toSet()),
    );
    if (result == null || !context.mounted) return;
    if (old != null) slots.remove(old);
    slots
      ..add(result)
      ..sort();
    changed();
  }

  Future<void> pickBound(BuildContext context, bool from) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _TimeDialog(
        PlanSchedule.minuteOf(from ? plan.start : plan.end),
        const <String>{},
      ),
    );
    if (value == null || !context.mounted) return;
    if (from) {
      plan.start = value;
    } else {
      plan.end = value;
    }
    changed();
  }

  Widget toggle(String label, bool selected, VoidCallback change) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: busy
          ? null
          : () {
              change();
              changed();
            },
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        alignment: Alignment.center,
        height: 32,
        decoration: BoxDecoration(
          color: selected ? indigo : Colors.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: selected ? indigo : line),
        ),
        child: txt(label, 13, selected ? Colors.white : muted, FontWeight.w600),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final at = plan.enabled ? plan.next(DateTime.now()) : null;
    final days = plan.days;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
      decoration: BoxDecoration(
        color: plan.enabled ? ice : Colors.white,
        border: Border.all(
          color: plan.enabled ? const Color(0xffd5dcff) : line,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 19, color: indigo),
              gap(9),
              Expanded(
                child: InkWell(
                  onTap: busy
                      ? null
                      : () {
                          plan.enabled = !plan.enabled;
                          changed();
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: txt('定时运行', 14, ink, FontWeight.w700),
                  ),
                ),
              ),
              if (!plan.enabled) txt('未开启', 12, muted),
              gap(6),
              Switch(
                value: plan.enabled,
                onChanged: busy
                    ? null
                    : (v) {
                        plan.enabled = v;
                        changed();
                      },
              ),
            ],
          ),
          if (plan.enabled) ...[
            Row(
              children: [
                for (final entry in {
                  '每天': PlanSchedule.every,
                  '周一至周五': PlanSchedule.weekdays,
                  '周末': const {6, 7},
                }.entries) ...[
                  Expanded(
                    child: toggle(
                      entry.key,
                      days.length == entry.value.length &&
                          days.containsAll(entry.value),
                      () => plan.days = {...entry.value},
                    ),
                  ),
                  gap(5),
                ],
              ],
            ),
            gap(8),
            Row(
              children: [
                for (int i = 1; i <= 7; i++) ...[
                  Expanded(
                    child: toggle(
                      PlanSchedule.labels[i - 1],
                      days.contains(i),
                      () {
                        if (!days.remove(i)) days.add(i);
                      },
                    ),
                  ),
                  gap(5),
                ],
              ],
            ),
            const Divider(height: 22, color: line),
            Row(
              children: [
                Expanded(
                  child: toggle(
                    '固定时间',
                    !plan.interval,
                    () => plan.interval = false,
                  ),
                ),
                gap(6),
                Expanded(
                  child: toggle(
                    '间隔循环',
                    plan.interval,
                    () => plan.interval = true,
                  ),
                ),
                gap(5),
              ],
            ),
            gap(10),
            if (plan.interval) ...[
              Row(
                children: [
                  for (final n in [5, 10, 30]) ...[
                    Expanded(
                      child: toggle(
                        '$n 分钟',
                        plan.minutes == n,
                        () => plan.minutes = n,
                      ),
                    ),
                    gap(5),
                  ],
                  Expanded(
                    flex: 2,
                    child: _MinuteField(plan.minutes, busy, (v) {
                      plan.minutes = v;
                      changed();
                    }),
                  ),
                  gap(5),
                ],
              ),
              gap(8),
              Row(
                children: [
                  for (final from in [true, false]) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy ? null : () => pickBound(context, from),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 4,
                          ),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: line),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          from
                              ? '开始  ${plan.start}'
                              : '${plan.overnight ? "次日结束" : "结束"}  ${plan.end}',
                          style: type(13, color: ink, weight: FontWeight.w600),
                        ),
                      ),
                    ),
                    gap(5),
                  ],
                ],
              ),
              if (plan.valid) ...[
                gap(4),
                Text(
                  '每个时段计划 ${plan.span ~/ plan.minutes + 1} 次 · 含结束分钟${plan.overnight ? " · 归开始日" : ""}',
                  style: type(12, color: muted),
                ),
              ],
            ] else
              Wrap(
                spacing: 7,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final time in plan.times)
                    InputChip(
                      label: txt(time, 14, indigo, FontWeight.w700),
                      tooltip: '修改时间',
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: line),
                      onPressed: busy ? null : () => pick(context, time),
                      deleteIcon: const Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: muted,
                      ),
                      deleteButtonTooltipMessage: '删除 $time',
                      onDeleted: busy || plan.times.length == 1
                          ? null
                          : () {
                              plan.times.remove(time);
                              changed();
                            },
                    ),
                  if (plan.times.length < 24)
                    TextButton.icon(
                      onPressed: busy ? null : () => pick(context),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('添加时间'),
                    ),
                ],
              ),
            const Divider(color: line, height: 18),
            Text(
              at == null
                  ? plan.issue ?? '暂无可用时间'
                  : '下次执行   ${at.month}月${at.day}日  周${PlanSchedule.labels[at.weekday - 1]}   ${_digits(at.hour)}:${_digits(at.minute)}',
              style: type(
                13,
                color: at == null ? red : indigo,
                weight: FontWeight.w600,
              ),
            ),
            gap(4),
            gap(6),
            txt('错过计划时', 13),
            gap(6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in {0, 5, 15, 30, 60, plan.catchUp})
                  ChoiceChip(
                    label: Text(m == 0 ? '不补跑' : '$m 分钟内'),
                    selected: plan.catchUp == m,
                    showCheckmark: false,
                    onSelected: busy
                        ? null
                        : (_) {
                            plan.catchUp = m;
                            changed();
                          },
                  ),
              ],
            ),
            gap(6),
            Text(
              plan.catchUp == 0
                  ? '本机时间 · 需要托盘在线、桌面解锁，错过不补跑。'
                  : '仅补最近一次，超过时限或离开设定时段后跳过。已派发的任务不会重试。',
              style: type(12, color: muted),
            ),
            gap(7),
          ],
        ],
      ),
    );
  }
}

class _MinuteField extends StatefulWidget {
  const _MinuteField(this.value, this.busy, this.changed);
  final int value;
  final bool busy;
  final ValueChanged<int> changed;
  @override
  State<_MinuteField> createState() => _MinuteFieldState();
}

class _MinuteFieldState extends State<_MinuteField> {
  late final controller = TextEditingController(text: widget.value.toString());
  @override
  void didUpdateWidget(_MinuteField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value &&
        (int.tryParse(controller.text) ?? 0) != widget.value) {
      controller.text = widget.value.toString();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: !widget.busy,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(4),
    ],
    keyboardType: TextInputType.number,
    onChanged: (v) => widget.changed(int.tryParse(v) ?? 0),
    style: type(14, color: ink),
    decoration: const InputDecoration(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      labelText: '间隔（分钟）',
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    ),
  );
}

class _TimeDialog extends StatefulWidget {
  const _TimeDialog(this.minutes, this.taken);
  final int minutes;
  final Set<String> taken;
  @override
  State<_TimeDialog> createState() => _TimeDialogState();
}

class _TimeDialogState extends State<_TimeDialog> {
  late int hour = widget.minutes ~/ 60, minute = widget.minutes % 60;
  late final hours = ScrollController(
    initialScrollOffset: math.max(0, hour - 1) * 38.0,
  );
  late final minutes = ScrollController(
    initialScrollOffset: math.max(0, minute - 1) * 38.0,
  );
  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    super.dispose();
  }

  Widget column(bool h) {
    final controller = h ? hours : minutes;
    return Expanded(
      child: Scrollbar(
        controller: controller,
        thumbVisibility: true,
        child: ListView.builder(
          controller: controller,
          primary: false,
          itemCount: h ? 24 : 60,
          itemExtent: 38,
          itemBuilder: (_, i) {
            final selected = i == (h ? hour : minute);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: selected ? indigo : null,
                  foregroundColor: selected ? Colors.white : ink,
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => setState(() {
                  if (h) {
                    hour = i;
                  } else {
                    minute = i;
                  }
                }),
                child: Text(_digits(i)),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = '${_digits(hour)}:${_digits(minute)}';
    final duplicate = widget.taken.contains(value);
    return AlertDialog(
      backgroundColor: Colors.white,
      title: Text(
        duplicate ? '$value 已添加' : '执行时间   $value',
        style: type(18, weight: FontWeight.w700, color: duplicate ? red : ink),
      ),
      content: SizedBox(
        width: 260,
        height: 210,
        child: Column(
          children: [
            Row(
              children: [
                for (final label in ['小时', '分钟'])
                  Expanded(child: Center(child: txt(label, 12, muted))),
              ],
            ),
            gap(6),
            Expanded(
              child: Row(
                children: [
                  column(true),
                  const VerticalDivider(width: 1, color: line),
                  column(false),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: duplicate ? null : () => Navigator.pop(context, value),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

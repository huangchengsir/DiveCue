part of 'main.dart';

class PlanSchedule {
  PlanSchedule(RowData? task) {
    final rule = task?['schedule'];
    enabled = rule != null || task?['daily'] != null;
    days = rule == null
        ? {...every}
        : (rule['days'] as List).cast<int>().toSet();
    times =
        rule == null
              ? <String>[task?['daily'] ?? '09:00']
              : List<String>.from(rule['times'])
          ..sort();
  }
  static const every = {1, 2, 3, 4, 5, 6, 7}, weekdays = {1, 2, 3, 4, 5};
  static const labels = '一二三四五六日';
  late bool enabled;
  late Set<int> days;
  late List<String> times;
  bool get valid => !enabled || days.isNotEmpty;
  bool get work => days.length == 5 && days.containsAll(weekdays);
  String get frequency => days.length == 7
      ? '每天'
      : work
      ? '周一至周五'
      : '周${(days.toList()..sort()).map((n) => labels[n - 1]).join('、')}';
  String get summary => '$frequency  ${times.join("、")}';
  RowData get data {
    if (!enabled) return {};
    if (days.length == 7 && times.length == 1) return {'daily': times.single};
    return {
      'schedule': {
        'days': days.toList()..sort(),
        'times': [...times],
      },
    };
  }

  DateTime? next(DateTime now) {
    for (int delta = 0; delta <= 14; delta++) {
      for (final slot in times) {
        final h = int.parse(slot.substring(0, 2)),
            m = int.parse(slot.substring(3));
        final at = DateTime(now.year, now.month, now.day + delta, h, m);
        if (days.contains(at.weekday) &&
            at.hour == h &&
            at.minute == m &&
            at.isAfter(now)) {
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
            gap(13),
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
                  ? '请至少选择一天'
                  : '下次执行   ${at.month}月${at.day}日  周${PlanSchedule.labels[at.weekday - 1]}   ${_digits(at.hour)}:${_digits(at.minute)}',
              style: type(
                13,
                color: at == null ? red : indigo,
                weight: FontWeight.w600,
              ),
            ),
            gap(4),
            Text('本机时间 · 需要托盘在线、桌面解锁，错过不补跑。', style: type(12, color: muted)),
            gap(7),
          ],
        ],
      ),
    );
  }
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

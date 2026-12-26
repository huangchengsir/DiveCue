part of 'main.dart';

const parameterTypes = {'text': '文本', 'number': '数字', 'choice': '枚举'};
List<RowData> parameterCopy(dynamic task) => [
  for (final p in task?['parameters'] ?? []) Map<String, dynamic>.from(p),
];
String? paramIssue(RowData p, String v) {
  if (v.isEmpty) return p['required'] == true ? '请输入必填参数' : null;
  if (v.trim().isEmpty ||
      v.length > p['max'] ||
      RegExp(r'[\p{Cc}\p{Cf}]', unicode: true).hasMatch(v)) {
    return '请输入有效的单行值';
  }
  if (p['type'] == 'number' && double.tryParse(v)?.isFinite != true) {
    return '请输入有效数字';
  }
  if (p['type'] == 'choice' && !p['choices'].contains(v)) return '请选择允许的值';
  return null;
}

String? definitionsIssue(List<RowData> defs, bool scheduled) {
  final names = <String>{};
  for (final d in defs) {
    final k = d['name'];
    if (!RegExp(r'^[\p{L}_][\p{L}\p{N}_]{0,31}$', unicode: true).hasMatch(k) ||
        ['__proto__', 'constructor', 'prototype'].contains(k)) {
      return '名称限 32 个字符，以字母、汉字或下划线开头';
    }
    if (!names.add(k)) return '参数名称不能重复';
    final int max = d['max'];
    if (max < 1 || max > 240) return '长度限制为 1–240';
    if (d['type'] == 'choice') {
      final List c = d['choices'];
      if (c.isEmpty ||
          c.length > 32 ||
          c.toSet().length != c.length ||
          c.any((v) => v.length > max)) {
        return '请输入 1–32 个不同的有效选项';
      }
    }
    if (d.containsKey('default') && paramIssue(d, d['default']) != null) {
      return '$k 的默认值无效';
    }
    if (scheduled && d['required'] && d['default'] == null) {
      return '定时运行需要为 $k 提供默认值';
    }
  }
  return null;
}

Widget parameterEditor(
  List<RowData> defs,
  bool scheduled,
  bool busy,
  VoidCallback changed,
) {
  final issue = definitionsIssue(defs, scheduled);
  return ExpansionTile(
    tilePadding: EdgeInsets.zero,
    leading: const Icon(Icons.data_object, color: indigo, size: 19),
    title: txt('运行参数', 14, ink, FontWeight.w600),
    subtitle: Text(
      issue ??
          (defs.isEmpty
              ? '在指令中使用 {{联系人}} 等占位符'
              : defs.map((d) => d['name']).join('  ·  ')),
      style: type(12, color: issue == null ? muted : warm),
    ),
    children: [
      for (final p in defs)
        Padding(
          key: ObjectKey(p),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: p['name'],
                      enabled: !busy,
                      decoration: const InputDecoration(labelText: '参数名'),
                      onChanged: (v) {
                        p['name'] = v.trim();
                        changed();
                      },
                    ),
                  ),
                  gap(8),
                  Expanded(
                    child: StudioChoice(
                      label: '类型',
                      current: parameterTypes[p['type']]!,
                      options: parameterTypes.values.toList(),
                      select: busy
                          ? null
                          : (v) {
                              p['type'] = parameterTypes.keys.firstWhere(
                                (k) => parameterTypes[k] == v,
                              );
                              if (p['type'] == 'choice') {
                                p['choices'] = <String>[];
                              } else {
                                p.remove('choices');
                              }
                              changed();
                            },
                    ),
                  ),
                  IconButton(
                    tooltip: '删除参数',
                    onPressed: busy
                        ? null
                        : () {
                            defs.remove(p);
                            changed();
                          },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              gap(10),
              if (p['type'] == 'choice') ...[
                TextFormField(
                  key: const ValueKey('choices'),
                  initialValue: p['choices'].join('，'),
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: '选项 · 用逗号分隔'),
                  onChanged: (s) {
                    p['choices'] = s
                        .split(RegExp('[,，]'))
                        .map((v) => v.trim())
                        .where((v) => v.isNotEmpty)
                        .toList();
                    changed();
                  },
                ),
                gap(10),
              ],
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: p['default'],
                      enabled: !busy,
                      decoration: const InputDecoration(labelText: '默认值'),
                      onChanged: (v) {
                        if (v.isEmpty) {
                          p.remove('default');
                        } else {
                          p['default'] = v;
                        }
                        changed();
                      },
                    ),
                  ),
                  gap(8),
                  Expanded(
                    child: TextFormField(
                      initialValue: p['max'].toString(),
                      enabled: !busy,
                      decoration: const InputDecoration(labelText: '最大长度'),
                      onChanged: (v) {
                        p['max'] = int.tryParse(v) ?? 0;
                        changed();
                      },
                    ),
                  ),
                  Checkbox(
                    value: p['required'],
                    onChanged: busy
                        ? null
                        : (v) {
                            p['required'] = v;
                            changed();
                          },
                  ),
                  txt('必填', 12),
                ],
              ),
              const Divider(),
            ],
          ),
        ),
      TextButton.icon(
        onPressed: busy || defs.length >= 12
            ? null
            : () {
                defs.add({
                  'name': '',
                  'type': 'text',
                  'max': 80,
                  'required': true,
                });
                changed();
              },
        icon: const Icon(Icons.add, size: 16),
        label: const Text('添加参数'),
      ),
    ],
  );
}

Future<RowData?> askParams(BuildContext context, RowData task) async {
  final defs = parameterCopy(task);
  if (defs.isEmpty) return {};
  final values = <String, dynamic>{
    for (final d in defs) d['name']: d['default'] ?? '',
  };
  return showDialog<RowData>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (ctx, update) {
        bool valid = true;
        final fields = <Widget>[];
        for (final d in defs) {
          final String key = d['name'], v = values[key];
          final error = paramIssue(d, v);
          if (error != null) valid = false;
          final label = key + (d['required'] ? ' *' : '');
          void change(String s) => update(() => values[key] = s);
          fields.add(
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: d['type'] == 'choice'
                  ? StudioChoice(
                      label: label,
                      current: v.isEmpty ? '请选择' : v,
                      options: List<String>.from(d['choices']),
                      select: change,
                    )
                  : TextFormField(
                      initialValue: v,
                      maxLength: d['max'],
                      decoration: InputDecoration(
                        labelText: label,
                        errorText: v.isEmpty ? null : error,
                      ),
                      onChanged: change,
                    ),
            ),
          );
        }
        return AlertDialog(
          title: const Text('填写本次参数'),
          scrollable: true,
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: fields),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(c, values) : null,
              child: const Text('继续'),
            ),
          ],
        );
      },
    ),
  );
}

String? referenceIssue(
  Iterable<String> templates,
  List<RowData> definitions, {
  bool graph = false,
}) {
  final names = definitions.map((d) => d['name']).toSet();
  final token = RegExp(r'\{\{([^{}]+)\}\}');
  for (final s in templates) {
    if (s.replaceAll(token, '').contains('{{')) return '请补全占位符，例如 {{联系人}}';
    for (final match in token.allMatches(s)) {
      final name = match[1]!;
      if (graph && name.startsWith('#')) continue;
      if (!names.contains(name)) return '请在「运行参数」中添加 $name';
    }
  }
  return null;
}

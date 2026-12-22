part of 'main.dart';

class TaskModes extends StatelessWidget {
  const TaskModes({super.key, required this.desktop, required this.select});
  final bool desktop;
  final ValueChanged<bool>? select;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xffeff2f9),
      borderRadius: BorderRadius.circular(13),
    ),
    padding: const EdgeInsets.all(4),
    child: Stack(
      children: [
        AnimatedAlign(
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOutCubic,
          alignment: desktop ? Alignment.centerRight : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: .5,
            child: Container(
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x15243361),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (final flag in [false, true])
              Expanded(
                child: Semantics(
                  selected: desktop == flag,
                  child: TextButton.icon(
                    onPressed: select == null ? null : () => select!(flag),
                    style: TextButton.styleFrom(
                      foregroundColor: desktop == flag ? indigo : muted,
                      minimumSize: const Size(0, 38),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      flag
                          ? Icons.desktop_windows_rounded
                          : Icons.chat_bubble_outline_rounded,
                      size: 17,
                    ),
                    label: Text(flag ? '桌面执行' : '文字问答'),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class ScopeChoices extends StatelessWidget {
  const ScopeChoices({
    super.key,
    required this.automatic,
    required this.select,
  });
  final bool automatic;
  final ValueChanged<bool>? select;
  Widget choice(bool auto) {
    final selected = automatic == auto;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: select == null ? null : () => select!(auto),
          borderRadius: BorderRadius.circular(13),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? ice : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: selected ? indigo : line),
            ),
            child: Row(
              children: [
                Icon(
                  auto ? Icons.apps_rounded : Icons.language_rounded,
                  size: 21,
                  color: selected ? indigo : muted,
                ),
                gap(9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(
                        auto ? '自动选择应用' : '仅 Edge',
                        14,
                        selected ? indigo : ink,
                        FontWeight.w600,
                      ),
                      txt(auto ? '支持跨应用' : '可核对窗口文字', 12, muted),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 17,
                  color: selected ? indigo : line,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      txt('应用范围', 13, muted),
      gap(7),
      MediaQuery.sizeOf(context).width < 520
          ? Column(children: [choice(true), gap(6), choice(false)])
          : Row(
              children: [
                Expanded(child: choice(true)),
                gap(10),
                Expanded(child: choice(false)),
              ],
            ),
    ],
  );
}

// Keep the field and its label visible. Flutter positions the menu below the
// anchor, flips it when needed and scrolls longer lists within the viewport.
class StudioChoice extends StatelessWidget {
  const StudioChoice({
    super.key,
    required this.label,
    required this.current,
    required this.options,
    this.trigger,
    this.menuWidth,
    this.prefix = "",
    required this.select,
  });
  final String label, current;
  final List<String> options;
  final Widget? trigger;
  final double? menuWidth;
  final String prefix;
  final ValueChanged<String>? select;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) {
      final width = menuWidth ?? math.max(146.0, c.maxWidth);
      final enabled = select != null && options.isNotEmpty;
      return MenuAnchor(
        alignmentOffset: const Offset(0, 5),
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(9),
          shadowColor: const WidgetStatePropertyAll(Color(0x35405688)),
          backgroundColor: const WidgetStatePropertyAll(Colors.white),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
          minimumSize: WidgetStatePropertyAll(Size(width, 0)),
          maximumSize: WidgetStatePropertyAll(Size(width, 260)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: line),
            ),
          ),
        ),
        menuChildren: [
          for (final v in options)
            MenuItemButton(
              onPressed: enabled ? () => select!(v) : null,
              style: MenuItemButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 38),
                backgroundColor: v == current ? ice : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: SizedBox(
                width: width - 34,
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: v,
                        child: txt(prefix + v, 13, v == current ? indigo : ink),
                      ),
                    ),
                    if (v == current)
                      const Icon(Icons.check_rounded, size: 16, color: indigo),
                  ],
                ),
              ),
            ),
        ],
        builder: (_, controller, child) => trigger != null
            ? Tooltip(
                message: label,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: enabled
                        ? () {
                            if (controller.isOpen) {
                              controller.close();
                            } else {
                              controller.open();
                            }
                          }
                        : null,
                    child: trigger,
                  ),
                ),
              )
            : Material(
                color: controller.isOpen ? ice : const Color(0xfff3f5fa),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                  side: BorderSide(
                    color: controller.isOpen ? indigo : Colors.transparent,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: enabled
                      ? () {
                          if (controller.isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 7, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              txt(label, 11, muted),
                              txt(
                                options.contains(current) ? current : '请选择',
                                13,
                                enabled ? ink : muted,
                                FontWeight.w600,
                              ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: controller.isOpen ? 0.5 : 0,
                          duration: const Duration(milliseconds: 170),
                          child: const Icon(
                            Icons.expand_more_rounded,
                            size: 18,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

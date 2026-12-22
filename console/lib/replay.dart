part of 'main.dart';

bool validClip(Object? file) =>
    file is String && RegExp(r'^[0-9a-f]{32}\.mp4$').hasMatch(file);
Future<void> openReplay(BuildContext context, RowData row) => showDialog<void>(
  context: context,
  barrierColor: const Color(0xa6091020),
  useSafeArea: false,
  builder: (_) => ReplayView(file: row['video'], title: row['id'] ?? '任务录像'),
);

class ReplayView extends StatefulWidget {
  const ReplayView({
    super.key,
    required this.file,
    required this.title,
    this.standalone = false,
  });
  final String file, title;
  final bool standalone;
  @override
  State<ReplayView> createState() => _ReplayViewState();
}

class _ReplayViewState extends State<ReplayView> {
  static const channel = MethodChannel('divecue/replay');
  final clock = Stopwatch();
  Timer? timer;
  int? session;
  ui.Image? frame;
  final opening = Stopwatch()..start();
  String issue = '';
  int total = 0, base = 0, position = 0, decoded = -1;
  double ratio = 16 / 9, speed = 1;
  bool failed = false,
      playing = true,
      pending = false,
      dragging = false,
      large = false;
  bool get finished => total > 0 && position >= total;
  int get value =>
      (base + (clock.elapsedMilliseconds * speed).round()).clamp(0, total);
  @override
  void initState() {
    super.initState();
    large = widget.standalone;
    init();
  }

  Future<void> init() async {
    try {
      session = await channel.invokeMethod<int>('open', widget.file);
      if (!mounted) {
        release();
        return;
      }
      if (session == null) throw StateError('unavailable');
      timer = Timer.periodic(const Duration(milliseconds: 65), (_) => tick());
      tick();
    } catch (e) {
      fail(e);
    }
  }

  void fail(Object e) {
    issue = e is PlatformException ? e.code : e.runtimeType.toString();
    if (!mounted) return;
    timer?.cancel();
    clock.stop();
    setState(() => failed = true);
  }

  Future<void> tick() async {
    if (pending || failed || !mounted) return;
    final target = value;
    if (!playing &&
        decoded >= 0 &&
        target >= decoded &&
        (target - decoded < 200 ||
            (target == total && decoded >= total - 200))) {
      return;
    }
    pending = true;
    try {
      final result = (await channel.invokeListMethod<dynamic>('frame', [
        session,
        target,
      ]))!;
      if (!mounted) return;
      if (result.length == 6) {
        final ready = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          result[5],
          result[3],
          result[4],
          ui.PixelFormat.rgba8888,
          ready.complete,
        );
        final image = await ready.future;
        if (!mounted) {
          image.dispose();
          return;
        }
        final old = frame;
        frame = image;
        old?.dispose();
      }
      if (frame == null && opening.elapsed.inSeconds > 10) {
        throw TimeoutException('open');
      }
      if (result[0] >= 0 && frame != null) {
        setState(() {
          if (decoded < 0 && playing) clock.start();
          decoded = result[0];
          total = result[1];
          ratio = result[2];
          if (!dragging) position = target;
          if (finished && decoded >= total - 200) {
            playing = false;
            clock.stop();
          }
        });
      }
    } catch (e) {
      fail(e);
    } finally {
      pending = false;
    }
  }

  void move(int to) {
    base = position = to.clamp(0, total);
    clock.reset();
  }

  void toggle() {
    if (decoded < 0) return;
    setState(() {
      if (playing) {
        clock.stop();
        move(value);
      } else {
        if (finished) move(0);
        clock.start();
      }
      playing = !playing;
    });
    tick();
  }

  void jump(int offset) {
    setState(() => move(position + offset));
    tick();
  }

  void release() {
    if (session != null) {
      unawaited(
        channel.invokeMethod<void>('close', session).catchError((Object _) {}),
      );
    }
    session = null;
  }

  void dismiss() {
    if (widget.standalone) {
      SystemNavigator.pop();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    clock.stop();
    frame?.dispose();
    release();
    super.dispose();
  }

  String time(int t) {
    final sec = (t / 1000).floor();
    return "${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}";
  }

  Widget action(
    String label,
    IconData icon,
    VoidCallback run, {
    bool primary = false,
  }) => IconButton(
    style: IconButton.styleFrom(
      backgroundColor: primary ? const Color(0xffadbaff) : Colors.transparent,
      hoverColor: primary ? const Color(0xffc5cdff) : Colors.white12,
      minimumSize: Size.square(primary ? 38 : 34),
      maximumSize: Size.square(primary ? 38 : 34),
    ),
    tooltip: label,
    onPressed: run,
    icon: Icon(
      icon,
      color: primary ? const Color(0xff121735) : Colors.white,
      size: primary ? 24 : 20,
    ),
  );
  Widget progress(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context).copyWith(
      trackHeight: 4,
      activeTrackColor: const Color(0xff9fadff),
      inactiveTrackColor: const Color(0xff404558),
      thumbColor: Colors.white,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
    ),
    child: Slider(
      value: position.toDouble(),
      max: total.toDouble(),
      onChangeStart: (_) {
        dragging = true;
        clock.stop();
      },
      onChanged: (v) {
        setState(() => move(v.round()));
        tick();
      },
      onChangeEnd: (v) {
        dragging = false;
        move(v.round());
        if (playing) clock.start();
        tick();
      },
    ),
  );
  void zoom() => setState(() => large = !large);
  Widget controls(BuildContext context, bool small) {
    final numberStyle = type(
      13,
      color: const Color(0xffe9ebfb),
    ).copyWith(fontFeatures: [const ui.FontFeature.tabularFigures()]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xff20263d), Color(0xff151a2a)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (small) progress(context),
          Row(
            children: [
              action(
                finished
                    ? '重新播放'
                    : playing
                    ? '暂停'
                    : '播放',
                finished
                    ? Icons.replay_rounded
                    : playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                toggle,
                primary: true,
              ),
              gap(6),
              if (!small) ...[
                action('后退 5 秒', Icons.replay_5_rounded, () => jump(-5000)),
                action('前进 5 秒', Icons.forward_5_rounded, () => jump(5000)),
                gap(8),
              ],
              Text(time(position), style: numberStyle),
              if (!small)
                Expanded(child: progress(context))
              else
                const Text('  /  ', style: TextStyle(color: Colors.white38)),
              Text(
                time(total),
                style: numberStyle.copyWith(color: const Color(0xffb7c1db)),
              ),
              if (small) const Spacer() else gap(17),
              StudioChoice(
                label: '播放速度',
                menuWidth: 130,
                options: const ['0.5×', '1.0×', '1.5×', '2.0×'],
                current: '$speed×',
                select: (v) => setState(() {
                  move(value);
                  speed = double.parse(v.replaceAll('×', ''));
                }),
                trigger: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      txt('$speed×', 13, Colors.white, FontWeight.w600),
                      gap(4),
                      const Icon(
                        Icons.expand_less_rounded,
                        size: 15,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                ),
              ),
              gap(6),
              action(
                large ? '还原' : '放大',
                large
                    ? Icons.fullscreen_exit_rounded
                    : Icons.fullscreen_rounded,
                zoom,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final small = size.width < 620;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): toggle,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => jump(-5000),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => jump(5000),
        const SingleActivator(LogicalKeyboardKey.escape): dismiss,
        const SingleActivator(LogicalKeyboardKey.keyF): zoom,
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: large ? size.width : math.min(size.width - 32, 1280),
            height: large
                ? size.height
                : math.min(
                    size.height - 32,
                    math.min(1280.0, size.width - 32) / ratio + 112,
                  ),
            child: Material(
              color: const Color(0xff14192a),
              borderRadius: BorderRadius.circular(large ? 0 : 20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 7, 10, 7),
                    child: Row(
                      children: [
                        Image.asset('brand.png', width: 24, height: 24),
                        gap(10),
                        txt('录像回放', 15, Colors.white, FontWeight.bold),
                        gap(14),
                        Expanded(
                          child: txt(widget.title, 13, const Color(0xffabb7d1)),
                        ),
                        if (!small && decoded >= 0) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xff262e47),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: txt(
                              ratio > 1.7 ? '1080p  ·  桌面' : '面板录像',
                              12,
                              const Color(0xffc8d1ff),
                            ),
                          ),
                          gap(10),
                        ],
                        action('关闭回放', Icons.close_rounded, dismiss),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: const Color(0xff080a12),
                      child: SizedBox.expand(
                        child: Center(
                          child: failed
                              ? Text(
                                  '无法读取本地录像，请检查文件和系统视频解码器。 ($issue)',
                                  style: const TextStyle(color: Colors.white),
                                )
                              : decoded < 0
                              ? const CircularProgressIndicator()
                              : GestureDetector(
                                  onTap: toggle,
                                  onDoubleTap: zoom,
                                  child: AspectRatio(
                                    aspectRatio: ratio,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        RawImage(
                                          key: const ValueKey('replayImage'),
                                          image: frame,
                                          fit: BoxFit.contain,
                                          filterQuality: FilterQuality.low,
                                        ),
                                        IgnorePointer(
                                          child: AnimatedOpacity(
                                            opacity: playing || dragging
                                                ? 0
                                                : 1,
                                            duration: const Duration(
                                              milliseconds: 150,
                                            ),
                                            child: Center(
                                              child: Container(
                                                width: 62,
                                                height: 62,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: const Color(
                                                    0xbe161d37,
                                                  ),
                                                  border: Border.all(
                                                    color: Colors.white38,
                                                  ),
                                                  boxShadow: const [
                                                    BoxShadow(
                                                      blurRadius: 18,
                                                      color: Colors.black26,
                                                    ),
                                                  ],
                                                ),
                                                child: Icon(
                                                  finished
                                                      ? Icons.replay_rounded
                                                      : Icons
                                                            .play_arrow_rounded,
                                                  color: Colors.white,
                                                  size: 32,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  if (!failed && decoded >= 0) controls(context, small),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Optional playback diagnostic for an isolated --replay process. Exercises the
// same modal, engine channel and pixel upload as history. No user data logged.
class ReplayCheck extends StatefulWidget {
  const ReplayCheck({super.key, required this.file});
  final String file;
  @override
  State<ReplayCheck> createState() => _ReplayCheckState();
}

class _ReplayCheckState extends State<ReplayCheck> {
  final navigator = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      check();
    });
  }

  Future<void> check() async {
    try {
      for (int cycle = 0; cycle < 2; cycle++) {
        final key = GlobalKey<_ReplayViewState>();
        final overlay = navigator.currentState!.overlay!;
        if (!overlay.mounted) exit(26);
        final dialog = showDialog<void>(
          context: overlay.context,
          builder: (_) =>
              ReplayView(key: key, file: widget.file, title: 'Playback check'),
        );
        Future<void> waitFor(
          bool Function(_ReplayViewState) ready,
          int code,
        ) async {
          for (int i = 0; i < 200; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            final state = key.currentState;
            if (state == null) continue;
            if (state.failed) exit(10 + code);
            if (ready(state)) return;
          }
          exit(20 + code);
        }

        await waitFor(
          (s) => s.decoded >= 0 && s.frame != null && s.frame!.width > 0,
          1,
        );
        final view = key.currentState!;
        if (view.playing) view.toggle();
        final end = view.total;
        view.jump(end);
        await waitFor((s) => s.decoded >= end - 201, 2);
        view.jump(-end);
        await waitFor((s) => s.decoded == 0, 3);
        view.dismiss();
        await dialog;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (key.currentState != null) exit(24);
      }
      exit(0);
    } catch (_) {
      exit(25);
    }
  }

  @override
  Widget build(BuildContext context) =>
      MaterialApp(navigatorKey: navigator, home: const Scaffold());
}

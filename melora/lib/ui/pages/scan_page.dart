import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../import/link_reader.dart';
import '../../platform/bridge.dart';
import '../../share/code_reader.dart';
import '../../share/share_code.dart';
import '../app_scope.dart';
import '../panels/incoming_panel.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/disc.dart';

/// Opens the camera. What it finds is taken in like something that was shared.
Future<void> showScanner(BuildContext context) async {
  final found = await Navigator.of(context, rootNavigator: true).push<Object>(
    PageRouteBuilder(
      transitionDuration: context.motion(320),
      reverseTransitionDuration: context.motion(220),
      pageBuilder: (_, _, _) => const ScanPage(),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: animation, curve: MeloraCurves.enter)),
          child: child,
        ),
      ),
    ),
  );
  if (found == null || !context.mounted) return;
  await takeCode(context, found);
}

/// Acts on what was in a code: something from another Melora, or a link.
Future<void> takeCode(BuildContext context, Object found) async {
  final music = found is SharedMusic ? found : ShareCode.read(found as String);
  if (music != null) {
    await receiveMusic(context, music);
  } else if (found is String) {
    await receiveShared(context, found);
  }
}

/// Reads a code from a picture that was opened, dropped or shared.
Future<void> takePicture(BuildContext context, PickedFile file) async {
  final shell = context.shell;
  try {
    final text = await CodeReader.inPicture(file.bytes);
    if (!context.mounted) return;
    if (text == null || !_isForUs(text)) {
      shell.say(text == null ? 'There is no code in this picture' : 'The code in this picture is not for Melora');
    } else if (CodeStream.isFrame(text)) {
      shell.say('This is one part of a moving code. Scan it with the camera.');
    } else {
      await takeCode(context, text);
    }
  } on FormatException catch (error) {
    shell.say(error.message, isError: true);
  }
}

bool isPicture(PickedFile file) =>
    RegExp(r'\.(png|jpe?g|webp|gif|bmp|heic)$', caseSensitive: false).hasMatch(file.name);

/// What another Melora shares, or any link. Where that leads is found out next.
bool _isForUs(String text) => ShareCode.isOurs(text) || LinkReader.linkIn(text) != null;

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _collector = CodeCollector();
  bool _done = false;

  /// The last thing that was no use, not to complain about it again and again.
  String? _useless;
  String? _problem;

  void _see(String text) {
    if (_done) return;
    if (CodeStream.isFrame(text)) {
      final before = _collector.progress;
      final music = _collector.add(text);
      if (music != null) {
        _finish(music);
      } else if (_collector.progress != before) {
        setState(() => _useless = null);
      }
    } else if (_isForUs(text)) {
      _finish(text);
    } else if (_useless != text) {
      setState(() => _useless = text);
    }
  }

  void _finish(Object found) {
    _done = true;
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop(found);
  }

  Future<void> _open() async {
    final file = await context.app.bridge.openFile(
      kind: 'Pictures',
      extensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif'],
      mime: 'image/*',
    );
    if (file == null || !mounted) return;
    try {
      final text = await CodeReader.inPicture(file.bytes);
      if (!mounted) return;
      text == null ? setState(() => _useless = '') : _see(text);
    } on FormatException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xfff7f3ff);
    final padding = MediaQuery.paddingOf(context);
    final words =
        _problem ??
        switch (_useless) {
          null when _collector.pieces > 0 =>
            'Hold still. ${(_collector.progress * 100).round()}% of the library is here.',
          null => 'Point the camera at a code from Melora, or any code that links to a song, movie or TV show.',
          '' => 'There is no code in that picture.',
          _ => 'This code is not for Melora.',
        };
    return Theme(
      // The camera is a dark room whatever the theme.
      data: meloraTheme(Brightness.dark, context.app.settings.value.accent),
      child: Scaffold(
        backgroundColor: const Color(0xff0b0911),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (Platform.isAndroid)
              _PhoneCamera(onText: _see, onProblem: (problem) => setState(() => _problem = problem))
            else
              _Webcam(onText: _see, onProblem: (problem) => setState(() => _problem = problem)),
            IgnorePointer(child: _Frame(progress: _collector.progress)),
            Positioned(
              left: 14,
              top: padding.top + 14,
              child: MeloraIconButton(
                LucideIcons.x,
                tooltip: 'Close',
                size: 46,
                filled: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Positioned(
              left: 28,
              right: 28,
              bottom: padding.bottom + 30,
              child: Column(
                spacing: 16,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      words,
                      textAlign: TextAlign.center,
                      style: MeloraText.title.copyWith(color: ink, height: 1.4),
                    ),
                  ),
                  MeloraButton('Open a picture', icon: LucideIcons.image, onPressed: _open),
                  Text(
                    'Spotify’s own wave codes can only be read by Spotify. Share the song from there instead.',
                    textAlign: TextAlign.center,
                    style: MeloraText.meta.copyWith(color: ink.withValues(alpha: 0.62), height: 1.45),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _reasons = {
  'none': 'This device has no camera. Open a picture of the code instead.',
  'denied': 'Melora may not use the camera. Allow it in the system’s privacy settings, or open a picture.',
  'busy': 'Another app is using the camera. Close it, or open a picture of the code.',
};

const _failed = 'The camera can’t be used right now. Open a picture of the code instead.';

class _PhoneCamera extends StatefulWidget {
  const _PhoneCamera({required this.onText, required this.onProblem});
  final ValueChanged<String> onText, onProblem;

  @override
  State<_PhoneCamera> createState() => _PhoneCameraState();
}

class _PhoneCameraState extends State<_PhoneCamera> {
  // Every picture counts when a library comes in as moving codes.
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.unrestricted,
  );

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      MobileScanner(
        controller: _camera,
        placeholderBuilder: (_) => const _Opening(),
        errorBuilder: (_, error) {
          final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onProblem(denied ? _reasons['denied']! : _failed);
          });
          return const SizedBox.shrink();
        },
        onDetect: (capture) {
          for (final code in capture.barcodes) {
            if (code.rawValue case final text?) widget.onText(text);
          }
        },
      ),
      Positioned(
        right: 14,
        top: MediaQuery.paddingOf(context).top + 14,
        child: ValueListenableBuilder(
          valueListenable: _camera,
          builder: (context, state, _) => state.torchState == TorchState.unavailable
              ? const SizedBox.shrink()
              : MeloraIconButton(
                  state.torchState == TorchState.on ? LucideIcons.flashlightOff : LucideIcons.flashlight,
                  tooltip: state.torchState == TorchState.on ? 'Light off' : 'Light on',
                  size: 46,
                  filled: true,
                  onPressed: _camera.toggleTorch,
                ),
        ),
      ),
    ],
  );
}

/// The webcam of a Windows PC. Pictures come in one by one and are searched for
/// a code here.
class _Webcam extends StatefulWidget {
  const _Webcam({required this.onText, required this.onProblem});
  final ValueChanged<String> onText, onProblem;

  @override
  State<_Webcam> createState() => _WebcamState();
}

class _WebcamState extends State<_Webcam> {
  late final PlatformBridge _bridge = context.app.bridge;
  final _picture = ValueNotifier<ui.Image?>(null);
  bool _open = true, _searching = false;

  @override
  void initState() {
    super.initState();
    unawaited(_watch());
  }

  @override
  void dispose() {
    _open = false;
    unawaited(_bridge.closeCamera());
    _picture.value?.dispose();
    _picture.dispose();
    super.dispose();
  }

  Future<void> _watch() async {
    try {
      await _bridge.openCamera();
      while (_open) {
        final next = await _bridge.cameraPicture();
        if (!_open) return;
        if (next == null) {
          await Future<void>.delayed(const Duration(milliseconds: 12));
          continue;
        }
        if (!_searching) unawaited(_search(next));
        final image = await _toImage(next);
        if (!_open) return image.dispose();
        final last = _picture.value;
        _picture.value = image;
        // Still on screen until the next frame is drawn.
        WidgetsBinding.instance.addPostFrameCallback((_) => last?.dispose());
      }
    } on PlatformException catch (error) {
      if (_open && mounted) widget.onProblem(_reasons[error.code] ?? _failed);
    }
  }

  Future<void> _search(Pixels pixels) async {
    _searching = true;
    try {
      final text = await CodeReader.inFrame(pixels.bytes, pixels.width, pixels.height);
      if (_open && text != null) widget.onText(text);
    } finally {
      _searching = false;
    }
  }

  static Future<ui.Image> _toImage(Pixels pixels) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels.bytes, pixels.width, pixels.height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _picture,
    builder: (context, image, _) => image == null
        ? const _Opening()
        : Transform.flip(
            // People expect to see themselves as in a mirror.
            flipX: true,
            child: RawImage(image: image, fit: BoxFit.cover),
          ),
  );
}

/// Until the camera has a picture, a record turns in the middle of the frame.
class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) => const FractionallySizedBox(
    alignment: Alignment.topCenter,
    heightFactor: _middle * 2,
    child: Center(child: SpinningDisc(size: 72, message: 'Opening the camera')),
  );
}

/// How far down the middle of the frame is.
const _middle = 0.4;

/// Darkens everything but the place for the code. The edge fills up like the
/// groove of a record while a library comes in.
class _Frame extends StatelessWidget {
  const _Frame({required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(end: progress),
    duration: const Duration(milliseconds: 260),
    builder: (context, value, _) =>
        CustomPaint(painter: _FramePainter(value, context.colors.accent), size: Size.infinite),
  );
}

class _FramePainter extends CustomPainter {
  const _FramePainter(this.progress, this.accent);
  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(math.min(size.width - 56, size.height * 0.5), 460.0);
    final window = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(size.width / 2, size.height * _middle), width: side, height: side),
      const Radius.circular(34),
    );
    canvas.drawDRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.zero),
      window,
      Paint()..color = const Color(0xa60b0911),
    );
    final edge = window.inflate(5);
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: 0.28),
    );
    if (progress <= 0) return;
    final path = Path()..addRRect(edge);
    final line = path.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * progress.clamp(0, 1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = accent,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.progress != progress || old.accent != accent;
}

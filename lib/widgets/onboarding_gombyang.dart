import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'gombyang.dart';

/// Onboarding rig for the original, flat Gombyang PNG (360×360).
class OnboardingGombyang extends StatefulWidget {
  const OnboardingGombyang({
    super.key,
    required this.size,
    required this.active,
    required this.animate,
    required this.greeting,
    required this.invitation,
  });

  final double size;
  final bool active;
  final bool animate;
  final bool greeting;
  final bool invitation;

  @override
  State<OnboardingGombyang> createState() => _OnboardingGombyangState();
}

class _OnboardingGombyangState extends State<OnboardingGombyang>
    with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((elapsed) {
    _time.value = _elapsedBeforePause + elapsed.inMicroseconds / 1e6;
  });
  double _elapsedBeforePause = 0;
  ImageStream? _stream;
  ImageInfo? _image;
  ui.ImageShader? _texture;
  late final _listener = ImageStreamListener(
    _onImage,
    onError: (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = const AssetImage(
      gombyangAsset,
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key != _stream?.key) {
      _stream?.removeListener(_listener);
      _stream = stream..addListener(_listener);
    }
    _syncMotion();
  }

  void _onImage(ImageInfo image, bool synchronousCall) {
    _texture?.dispose();
    _image?.dispose();
    _image = image;
    final matrix = Float64List(16);
    matrix[0] = matrix[5] = image.image.width / _Rig.extent;
    matrix[10] = matrix[15] = 1;
    _texture = ui.ImageShader(
      image.image,
      TileMode.clamp,
      TileMode.clamp,
      matrix,
      filterQuality: FilterQuality.low,
    );
    if (!synchronousCall) setState(() {});
  }

  @override
  void didUpdateWidget(OnboardingGombyang oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _ticker.stop();
      _time.value = _elapsedBeforePause = 0;
    }
    _syncMotion();
  }

  void _syncMotion() {
    if (widget.active && widget.animate) {
      if (!_ticker.isActive) _ticker.start();
    } else if (_ticker.isActive) {
      _ticker.stop();
      _elapsedBeforePause = _time.value;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _stream?.removeListener(_listener);
    _texture?.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image?.image;
    final moving = widget.animate && widget.active;
    return Semantics(
      label: 'Gombyang',
      image: true,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _time,
          child: RepaintBoundary(
            child: image != null && moving
                ? CustomPaint(
                    painter: _Rig(
                      texture: _texture!,
                      time: _time,
                      greeting: widget.greeting,
                      invitation: widget.invitation,
                    ),
                  )
                : RawImage(image: image, fit: BoxFit.contain),
          ),
          builder: (context, child) {
            final t = _time.value;
            final cycle = t * 2 * math.pi / 2.8;
            final scale = widget.size / 280;
            final nod = widget.invitation ? _Rig.nod(t) : 0.0;
            return Transform.translate(
              offset: moving
                  ? Offset(
                      12 * scale * math.sin(cycle),
                      scale * (-14 * math.sin(cycle * 2) + 6 * nod),
                    )
                  : Offset.zero,
              child: Transform.rotate(
                angle: moving ? .095 * math.sin(cycle - .35) + .07 * nod : 0,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Rig extends CustomPainter {
  _Rig({
    required this.texture,
    required this.time,
    required this.greeting,
    required this.invitation,
  }) : super(repaint: time);

  static const extent = 360.0;
  static const _cells = 60;
  static const _stride = _cells + 1;
  static const _vertexCount = _stride * _stride;
  static final _uv = Float32List.fromList([
    for (var row = 0; row < _stride; row++)
      for (var col = 0; col < _stride; col++) ...[
        col * extent / _cells,
        row * extent / _cells,
      ],
  ]);
  static final _triangles = Uint16List.fromList([
    for (var row = 0; row < _cells; row++)
      for (var col = 0; col < _cells; col++) ...[
        row * _stride + col,
        row * _stride + col + 1,
        (row + 1) * _stride + col,
        row * _stride + col + 1,
        (row + 1) * _stride + col + 1,
        (row + 1) * _stride + col,
      ],
  ]);

  // Smooth local weights in source pixels. Roots stay pinned; bending the
  // shared surface instead of stacking cutouts avoids seams and double fins.
  static final _weights = List.generate(_vertexCount, (i) {
    final x = _uv[i * 2];
    final y = _uv[i * 2 + 1];
    return (
      left:
          _smooth((151 - x) / 36) *
          _smooth((y - 102) / 18) *
          _smooth((181 - y) / 15),
      right:
          _smooth((x - 206) / 37) *
          _smooth((y - 118) / 22) *
          _smooth((207 - y) / 25),
      body: _smooth((y - 175) / 120),
      tail: _smooth((y - 285) / 53),
      head: _smooth((120 - y) / 40),
      leftEye: _eyeWeight(x, y, 150, 73),
      rightEye: _eyeWeight(x, y, 205, 73),
    );
  }, growable: false);

  final ui.ImageShader texture;
  final ValueNotifier<double> time;
  final bool greeting;
  final bool invitation;
  final _positions = Float32List(_vertexCount * 2);

  static double _smooth(double progress) {
    final x = progress.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static double _eyeWeight(double x, double y, double cx, double cy) =>
      _smooth((28 - (x - cx).abs()) / 13) * _smooth((29 - (y - cy).abs()) / 13);

  static double _pulse(double time, double from, double duration) {
    final phase = (time - from) / duration;
    return phase <= 0 || phase >= 1
        ? 0
        : math.pow(math.sin(math.pi * phase), 2).toDouble();
  }

  static double nod(double t) => _pulse(t, .20, .65) + .7 * _pulse(t, .86, .46);

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final swim = 2 * math.pi * t / 1.4;
    final wave = greeting ? _smooth(t / .16) * _smooth((2.0 - t) / .38) : 0.0;
    final left =
        .17 * math.sin(swim) +
        wave * (.18 + .43 * math.sin(2 * math.pi * t / .55));
    final right = .20 * math.sin(swim - .8);
    final tail = .29 * math.sin(swim - 1.35);
    final sway = 11 * math.sin(swim - .75);
    final bow = invitation ? nod(t) : 0.0;
    final blink = .97 * _pulse(t % 4.6, 2.2, .23);
    for (var i = 0; i < _vertexCount; i++) {
      final j = i * 2;
      final x = _uv[j];
      final y = _uv[j + 1];
      final w = _weights[i];
      final a = left * w.left;
      final b = right * w.right;
      final c = tail * w.tail;
      // First-order rotation of each fin about its attachment, plus drag
      // along the lower body. All displacements taper smoothly into the PNG.
      _positions[j] =
          x - (y - 149) * a - (y - 139) * b - (y - 295) * c + sway * w.body;
      _positions[j + 1] =
          y +
          (x - 147) * a +
          (x - 202) * b +
          (x - 196) * c +
          (118 - y) * .17 * bow * w.head -
          (y - 73) * blink * (w.leftEye + w.rightEye);
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      textureCoordinates: _uv,
      indices: _triangles,
    );
    canvas.save();
    canvas.scale(size.width / extent);
    canvas.drawVertices(mesh, BlendMode.src, Paint()..shader = texture);
    mesh.dispose();
    _paintMouth(canvas, t, bow);
    canvas.restore();
  }

  static void _paintMouth(Canvas canvas, double t, double bow) {
    const poses = [0, 1, 2, 1, 0, 2, 1, 2, 0];
    final frame = (t * 10).floor();
    final pose = frame < poses.length ? poses[frame] : 0;
    if (pose == 0) return;
    canvas.save();
    // Follow the head deformation during the invitation nod.
    canvas.translate(0, (118 - 104) * .17 * bow * _smooth((120 - 104) / 40));
    canvas.clipPath(
      Path()
        ..moveTo(165, 102)
        ..quadraticBezierTo(176, 94, 186, 102)
        ..quadraticBezierTo(176, 122, 165, 102)
        ..close(),
    );
    canvas.drawOval(
      const Rect.fromLTWH(165, 98, 21, 14),
      Paint()..color = const Color(0xFF3A0B02),
    );
    canvas.drawOval(
      Rect.fromLTWH(169, pose == 1 ? 106 : 103, 14, pose == 1 ? 6 : 9),
      Paint()..color = const Color(0xFFFA7C55),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Rig oldDelegate) =>
      oldDelegate.texture != texture ||
      oldDelegate.time != time ||
      oldDelegate.greeting != greeting ||
      oldDelegate.invitation != invitation;
}

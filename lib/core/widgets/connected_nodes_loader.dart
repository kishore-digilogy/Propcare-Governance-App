import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Minimal enterprise connected-nodes loading indicator rendered via a
/// lightweight [CustomPainter] driven by a single repeating [AnimationController].
///
/// Designed for low CPU/GPU overhead:
/// - Passes the [AnimationController] directly to [CustomPainter.repaint] inside
///   a [RepaintBoundary] so animation ticks never rebuild surrounding widgets.
/// - Pauses automatically when the app moves to the background via
///   [WidgetsBindingObserver].
class ConnectedNodesLoader extends StatefulWidget {
  /// Optional status text displayed centered beneath the nodes.
  final String? message;

  /// Pure white surface background by default (`#FFFFFF`).
  final Color backgroundColor;

  /// Primary active node and connecting line color (`#0071BC`).
  final Color primaryColor;

  /// Tiny accent highlight on the currently active node (`#F5A81C`).
  final Color accentColor;

  /// Inactive node and track color (`#D9E2EA`).
  final Color inactiveColor;

  /// Optional text color for [message]. Defaults to `#475569`.
  final Color messageColor;

  /// Duration of one connect-and-reset cycle (~1.5s).
  final Duration duration;

  /// Total canvas width of the 5-node wave pattern.
  final double width;

  /// Total canvas height of the 5-node wave pattern.
  final double height;

  /// Number of circular nodes along the horizontal wave.
  final int nodeCount;

  /// When `true` (default), fills available space with [backgroundColor] and
  /// centers the loader; when `false`, renders compactly inline.
  final bool fullScreen;

  const ConnectedNodesLoader({
    super.key,
    this.message = 'Connecting your workspace...',
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.primaryColor = const Color(0xFF0071BC),
    this.accentColor = const Color(0xFFF5A81C),
    this.inactiveColor = const Color(0xFFD9E2EA),
    this.messageColor = const Color(0xFF475569),
    this.duration = const Duration(milliseconds: 1500),
    this.width = 168,
    this.height = 46,
    this.nodeCount = 5,
    this.fullScreen = true,
  });

  @override
  State<ConnectedNodesLoader> createState() => _ConnectedNodesLoaderState();
}

class _ConnectedNodesLoaderState extends State<ConnectedNodesLoader>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant ConnectedNodesLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
      if (_controller.isAnimating) {
        _controller.repeat();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _controller.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message?.trim();

    final loaderContent = LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.hasBoundedWidth && constraints.maxWidth.isFinite
            ? math.min(widget.width, math.max(96.0, constraints.maxWidth - 32))
            : widget.width;

        return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RepaintBoundary(
              child: SizedBox(
                width: maxW,
                height: widget.height,
                child: CustomPaint(
                  painter: _ConnectedNodesPainter(
                    progress: _controller,
                    primaryColor: widget.primaryColor,
                    accentColor: widget.accentColor,
                    inactiveColor: widget.inactiveColor,
                    nodeCount: math.max(2, widget.nodeCount),
                  ),
                ),
              ),
            ),
            if (msg != null && msg.isNotEmpty) ...[
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  msg,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.1,
                    color: widget.messageColor,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );

    if (!widget.fullScreen) {
      return ColoredBox(
        color: widget.backgroundColor,
        child: Center(child: loaderContent),
      );
    }

    return SizedBox.expand(
      child: ColoredBox(
        color: widget.backgroundColor,
        child: SafeArea(
          child: Center(child: loaderContent),
        ),
      ),
    );
  }
}

class _ConnectedNodesPainter extends CustomPainter {
  _ConnectedNodesPainter({
    required this.progress,
    required this.primaryColor,
    required this.accentColor,
    required this.inactiveColor,
    required this.nodeCount,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color primaryColor;
  final Color accentColor;
  final Color inactiveColor;
  final int nodeCount;

  // Timeline split within the 1.5s cycle:
  // - 0.00..0.72: Sequential left-to-right node & line activation
  // - 0.72..0.85: Brief settled connected hold
  // - 0.85..1.00: Smooth fade reset before repeating cleanly
  static const double _connectEnd = 0.72;
  static const double _fadeStart = 0.85;

  final Paint _trackPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;

  final Paint _activeLinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;

  final Paint _nodePaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  final Paint _glowPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final t = progress.value.clamp(0.0, 1.0);
    final nodeRadius = (size.height * 0.115).clamp(4.0, 6.0);
    final horizontalPad = math.max(nodeRadius * 2.4, 14.0);
    final usableWidth = math.max(1.0, size.width - horizontalPad * 2);
    final waveAmplitude = math.min(6.0, size.height * 0.16);
    final centerY = size.height / 2;

    // Gentle horizontal wave coordinates for the 5 nodes.
    final points = List<Offset>.generate(nodeCount, (i) {
      final frac = i / (nodeCount - 1);
      final x = horizontalPad + usableWidth * frac;
      final y = centerY - math.sin(frac * math.pi * 2) * waveAmplitude;
      return Offset(x, y);
    }, growable: false);

    // Overall visibility multiplier for smooth end-of-cycle fade reset.
    final cycleAlpha = t < _fadeStart
        ? 1.0
        : (1.0 - Curves.easeInOut.transform((t - _fadeStart) / (1.0 - _fadeStart)))
            .clamp(0.0, 1.0);

    // Normalized cursor across [0, nodeCount - 1].
    final connectT = Curves.easeInOutCubic.transform(
      (t / _connectEnd).clamp(0.0, 1.0),
    );
    final headPosition = connectT * (nodeCount - 1);

    // 1. Subtle inactive base line connecting all nodes.
    _trackPaint.color = inactiveColor.withValues(alpha: 0.72);
    for (var i = 0; i < nodeCount - 1; i++) {
      canvas.drawLine(points[i], points[i + 1], _trackPaint);
    }

    // 2. Active gradient connecting line up to the current head position.
    if (headPosition > 0.001 && cycleAlpha > 0.001) {
      final wholeSegments = headPosition.floor().clamp(0, nodeCount - 1);
      final partial = headPosition - wholeSegments;
      final headPoint = wholeSegments < nodeCount - 1
          ? Offset.lerp(points[wholeSegments], points[wholeSegments + 1], partial)!
          : points.last;

      final activePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i <= wholeSegments; i++) {
        activePath.lineTo(points[i].dx, points[i].dy);
      }
      if (wholeSegments < nodeCount - 1 && partial > 0) {
        activePath.lineTo(headPoint.dx, headPoint.dy);
      }

      _activeLinePaint.shader = ui.Gradient.linear(
        points.first,
        headPoint == points.first ? points.last : headPoint,
        [
          primaryColor.withValues(alpha: 0.35 * cycleAlpha),
          primaryColor.withValues(alpha: 0.95 * cycleAlpha),
        ],
      );
      canvas.drawPath(activePath, _activeLinePaint);
      _activeLinePaint.shader = null;
    }

    // 3. Draw nodes sequentially with subtle blue glow & tiny orange accent.
    final activeNodeIndex = headPosition.floor().clamp(0, nodeCount - 1);

    for (var i = 0; i < nodeCount; i++) {
      final p = points[i];
      // Node begins illuminating cleanly just as the line arrives at it.
      final rawActivation = ((headPosition - (i - 0.35)) / 0.45).clamp(0.0, 1.0);
      final activation = Curves.easeOut.transform(rawActivation) * cycleAlpha;

      // Subtle layered blue glow for active nodes.
      if (activation > 0.02) {
        _glowPaint.color = primaryColor.withValues(alpha: 0.14 * activation);
        canvas.drawCircle(p, nodeRadius * 2.15, _glowPaint);

        _glowPaint.color = primaryColor.withValues(alpha: 0.24 * activation);
        canvas.drawCircle(p, nodeRadius * 1.55, _glowPaint);
      }

      // Base node fill interpolating smoothly from light grey -> primary blue.
      final isCurrentHead = i == activeNodeIndex && t < _fadeStart;
      final scale = isCurrentHead ? 1.12 : (1.0 + 0.04 * activation);
      _nodePaint.color = Color.lerp(inactiveColor, primaryColor, activation)!;
      canvas.drawCircle(p, nodeRadius * scale, _nodePaint);

      // Tiny orange accent core on the currently illuminating node.
      if (isCurrentHead && activation > 0.1) {
        final headPulse = (1.0 - (headPosition - activeNodeIndex) * 0.35)
            .clamp(0.4, 1.0);
        _nodePaint.color = accentColor.withValues(
          alpha: (activation * headPulse).clamp(0.0, 1.0),
        );
        canvas.drawCircle(p, nodeRadius * 0.45, _nodePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ConnectedNodesPainter oldDelegate) {
    return oldDelegate.primaryColor != primaryColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.nodeCount != nodeCount;
  }
}

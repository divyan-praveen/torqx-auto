import 'dart:math' as math;

import 'package:flutter/material.dart';

enum SubmitButtonState { ready, loading, complete }

/// Native Flutter implementation of the Submit -> 3-Dot Loading -> Checkmark + Confetti
/// pill button.
class AnimatedSubmitButton extends StatefulWidget {
  final SubmitButtonState state;
  final VoidCallback? onPressed;
  final String label;
  final String successLabel;
  final double height;

  const AnimatedSubmitButton({
    super.key,
    required this.state,
    required this.onPressed,
    this.label = 'Confirm & Get Offers',
    this.successLabel = 'Success',
    this.height = 48,
  });

  @override
  State<AnimatedSubmitButton> createState() => _AnimatedSubmitButtonState();
}

class _AnimatedSubmitButtonState extends State<AnimatedSubmitButton>
    with TickerProviderStateMixin {
  late final AnimationController _dotsController;
  late final AnimationController _checkController;
  final GlobalKey _buttonKey = GlobalKey();
  OverlayEntry? _confettiOverlay;

  @override
  void initState() {
    super.initState();
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _checkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _syncAnimationsForState(null, widget.state);
  }

  @override
  void didUpdateWidget(covariant AnimatedSubmitButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _syncAnimationsForState(oldWidget.state, widget.state);
    }
  }

  void _syncAnimationsForState(
    SubmitButtonState? prev,
    SubmitButtonState next,
  ) {
    if (next == SubmitButtonState.loading) {
      _dotsController.repeat();
    } else {
      _dotsController.stop();
    }

    if (next == SubmitButtonState.complete && prev != SubmitButtonState.complete) {
      _checkController.forward(from: 0.0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _launchConfettiBurst();
      });
    } else if (next != SubmitButtonState.complete) {
      _checkController.reset();
      _removeConfettiOverlay();
    }
  }

  void _launchConfettiBurst() {
    _removeConfettiOverlay();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final renderBox =
        _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlay == null || renderBox == null || !renderBox.hasSize) return;

    final topLeft = renderBox.localToGlobal(Offset.zero);
    final origin = Offset(
      topLeft.dx + renderBox.size.width / 2,
      topLeft.dy + renderBox.size.height / 2,
    );

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ConfettiBurstOverlay(
        origin: origin,
        onComplete: () {
          if (_confettiOverlay == entry) {
            _removeConfettiOverlay();
          }
        },
      ),
    );
    _confettiOverlay = entry;
    overlay.insert(entry);
  }

  void _removeConfettiOverlay() {
    try {
      _confettiOverlay?.remove();
    } catch (_) {}
    _confettiOverlay = null;
  }

  @override
  void dispose() {
    _removeConfettiOverlay();
    _dotsController.dispose();
    _checkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isReady = widget.state == SubmitButtonState.ready;
    final isLoading = widget.state == SubmitButtonState.loading;
    final isComplete = widget.state == SubmitButtonState.complete;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.of(context).size.width - 40;
        final targetWidth = isLoading ? fullWidth * 0.80 : fullWidth;

        return Center(
          child: AnimatedContainer(
            key: _buttonKey,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            width: targetWidth,
            height: widget.height,
            decoration: BoxDecoration(
              color: isComplete
                  ? const Color(0xFF15803D)
                  : const Color(0xFF0038A8),
              borderRadius: BorderRadius.circular(50),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x330038A8),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
              border: Border.all(
                color: isComplete
                    ? const Color(0xFF16A34A)
                    : const Color(0xFF1D4ED8),
                width: 1,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(50),
              child: InkWell(
                borderRadius: BorderRadius.circular(50),
                onTap: isReady ? widget.onPressed : null,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: isLoading
                        ? _BouncingDots(
                            key: const ValueKey('dots'),
                            controller: _dotsController,
                          )
                        : isComplete
                            ? Row(
                                key: const ValueKey('complete'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedBuilder(
                                    animation: _checkController,
                                    builder: (_, _) => CustomPaint(
                                      size: const Size(20, 20),
                                      painter: _CheckmarkPainter(
                                        progress: _checkController.value,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    widget.successLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              )
                            : Row(
                                key: const ValueKey('ready'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    widget.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BouncingDots extends StatelessWidget {
  final AnimationController controller;

  const _BouncingDots({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            final phase = (controller.value - index * 0.16) % 1.0;
            final wave = phase < 0.5
                ? math.sin((phase / 0.5) * math.pi)
                : 0.0;
            final dy = -6.0 * wave;
            return Padding(
              padding: EdgeInsets.only(right: index < 2 ? 7 : 0),
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _CheckmarkPainter({
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.54)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.26);

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final extract = metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0));

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(extract, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _ConfettiParticle {
  double x;
  double y;
  double vx;
  double vy;
  final double width;
  final double height;
  final Color frontColor;
  final Color backColor;
  double rotation;
  final double rotationSpeed;
  double flipPhase;
  final double flipSpeed;
  final bool isSequin;

  _ConfettiParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.width,
    required this.height,
    required this.frontColor,
    required this.backColor,
    required this.rotation,
    required this.rotationSpeed,
    required this.flipPhase,
    required this.flipSpeed,
    required this.isSequin,
  });
}

class _ConfettiBurstOverlay extends StatefulWidget {
  final Offset origin;
  final VoidCallback onComplete;

  const _ConfettiBurstOverlay({
    required this.origin,
    required this.onComplete,
  });

  @override
  State<_ConfettiBurstOverlay> createState() => _ConfettiBurstOverlayState();
}

class _ConfettiBurstOverlayState extends State<_ConfettiBurstOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiParticle> _particles;

  static const _palette = [
    (Color(0xFF0038A8), Color(0xFF00297A)),
    (Color(0xFF2563EB), Color(0xFF1D4ED8)),
    (Color(0xFF60A5FA), Color(0xFF3B82F6)),
    (Color(0xFF16A34A), Color(0xFF15803D)),
    (Color(0xFFFFFFFF), Color(0xFFE2E8F0)),
  ];

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    _particles = List.generate(38, (i) {
      final isSequin = i >= 26;
      final colors = _palette[i % _palette.length];
      final angle = -math.pi + rng.nextDouble() * math.pi;
      final speed = isSequin
          ? (4.5 + rng.nextDouble() * 5.0)
          : (5.0 + rng.nextDouble() * 7.0);
      return _ConfettiParticle(
        x: widget.origin.dx + (rng.nextDouble() - 0.5) * 80,
        y: widget.origin.dy + (rng.nextDouble() - 0.5) * 12,
        vx: math.cos(angle) * speed * (0.8 + rng.nextDouble() * 0.5),
        vy: math.sin(angle) * speed - 2.0,
        width: isSequin ? 5.5 : (6.0 + rng.nextDouble() * 5.0),
        height: isSequin ? 5.5 : (4.0 + rng.nextDouble() * 4.0),
        frontColor: colors.$1,
        backColor: colors.$2,
        rotation: rng.nextDouble() * math.pi * 2,
        rotationSpeed: (rng.nextDouble() - 0.5) * 0.25,
        flipPhase: rng.nextDouble() * math.pi * 2,
        flipSpeed: 0.14 + rng.nextDouble() * 0.16,
        isSequin: isSequin,
      );
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    )
      ..addListener(_stepPhysics)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          if (!mounted) return;
          widget.onComplete();
        }
      })
      ..forward();
  }

  void _stepPhysics() {
    for (final p in _particles) {
      p.vx *= 0.975; // drag
      p.vy = p.vy * 0.985 + (p.isSequin ? 0.34 : 0.26); // gravity + drag
      p.x += p.vx;
      p.y += p.vy;
      p.rotation += p.rotationSpeed;
      p.flipPhase += p.flipSpeed;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final opacity = (1.0 - (_controller.value - 0.65).clamp(0.0, 0.35) / 0.35)
              .clamp(0.0, 1.0);
          return CustomPaint(
            size: MediaQuery.of(context).size,
            painter: _ConfettiPainter(
              particles: _particles,
              opacity: opacity,
            ),
          );
        },
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final List<_ConfettiParticle> particles;
  final double opacity;

  const _ConfettiPainter({
    required this.particles,
    required this.opacity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      final scaleY = math.cos(p.flipPhase);
      final color = (scaleY >= 0 ? p.frontColor : p.backColor)
          .withValues(alpha: opacity);
      paint.color = color;

      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rotation);
      canvas.scale(1.0, scaleY.abs().clamp(0.15, 1.0));
      if (p.isSequin) {
        canvas.drawCircle(Offset.zero, p.width / 2, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.width,
              height: p.height,
            ),
            const Radius.circular(1.5),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => true;
}

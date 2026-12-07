import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/room_model.dart';
import '../models/structure_model.dart';
import '../painters/iso_3d_painter.dart';

class Preview3DScreen extends StatefulWidget {
  final List<RoomModel> rooms;
  final List<StructureModel> structures;
  final double wallThickness;

  const Preview3DScreen({
    super.key,
    required this.rooms,
    required this.structures,
    required this.wallThickness,
  });

  @override
  State<Preview3DScreen> createState() => _Preview3DScreenState();
}

class _Preview3DScreenState extends State<Preview3DScreen>
    with TickerProviderStateMixin {
  static const double _defaultRotation = -0.48;
  static const double _defaultScale = 1.0;

  double rotation = _defaultRotation;
  double scale = _defaultScale;
  Offset pan = Offset.zero;

  bool showLabels = true;
  bool showStructures = true;
  bool showGrid = true;
  bool showRoomIcons = true;
  bool showPanels = true;

  double _r = 0;
  double _s = 1;
  Offset _p = Offset.zero;
  Offset _gestureStartFocalPoint = Offset.zero;
  Offset _lastFocalPoint = Offset.zero;
  DateTime? _lastGestureAt;
  double _rotationVelocity = 0;
  Offset _panVelocity = Offset.zero;
  Size _sceneViewport = Size.zero;
  bool _didAutoAngleIntro = false;
  late final AnimationController _entranceController;
  late final AnimationController _viewController;
  bool _isInteracting = false;
  Tween<double>? _rotationTween;
  Tween<double>? _scaleTween;
  Tween<double>? _panXTween;
  Tween<double>? _panYTween;

  int get _roomCount => widget.rooms.length;
  int get _structureCount => widget.structures.length;
  int get _activeFloor =>
      widget.rooms.isNotEmpty ? widget.rooms.first.floor : 0;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _viewController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 460),
        )..addListener(() {
          setState(() {
            rotation =
                _rotationTween?.transform(_viewController.value) ?? rotation;
            scale = _scaleTween?.transform(_viewController.value) ?? scale;
            pan = Offset(
              _panXTween?.transform(_viewController.value) ?? pan.dx,
              _panYTween?.transform(_viewController.value) ?? pan.dy,
            );
          });
        });
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _viewController.dispose();
    super.dispose();
  }

  void _animateViewTo({
    required double targetRotation,
    required double targetScale,
    required Offset targetPan,
  }) {
    _viewController.stop();
    _rotationTween = Tween(begin: rotation, end: targetRotation);
    _scaleTween = Tween(begin: scale, end: targetScale);
    _panXTween = Tween(begin: pan.dx, end: targetPan.dx);
    _panYTween = Tween(begin: pan.dy, end: targetPan.dy);
    _viewController.forward(from: 0);
  }

  void _resetView() {
    if (!_sceneViewport.isEmpty && widget.rooms.isNotEmpty) {
      _applyAutoAngle();
      return;
    }
    _animateViewTo(
      targetRotation: _defaultRotation,
      targetScale: _defaultScale,
      targetPan: Offset.zero,
    );
  }

  void _applyPreset(double nextRotation, double nextScale) {
    _animateViewTo(
      targetRotation: nextRotation,
      targetScale: nextScale,
      targetPan: Offset.zero,
    );
  }

  void _toggleLabels() => setState(() => showLabels = !showLabels);

  void _toggleStructures() => setState(() => showStructures = !showStructures);

  void _toggleGrid() => setState(() => showGrid = !showGrid);

  void _toggleRoomIcons() => setState(() => showRoomIcons = !showRoomIcons);

  void _togglePanels() {
    setState(() => showPanels = !showPanels);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sceneViewport.isEmpty || widget.rooms.isEmpty) return;
      _applyAutoAngle();
    });
  }

  double _normalizeRotation(double value) {
    while (value > math.pi) {
      value -= math.pi * 2;
    }
    while (value < -math.pi) {
      value += math.pi * 2;
    }
    return value;
  }

  Offset _projectPoint(
    Offset point, {
    required double atRotation,
    required double atScale,
  }) {
    final x = point.dx * atScale;
    final y = point.dy * atScale;
    final rx = x * math.cos(atRotation) - y * math.sin(atRotation);
    final ry = x * math.sin(atRotation) + y * math.cos(atRotation);
    return Offset(rx - ry, (rx + ry) / 2);
  }

  List<Offset> _sceneCornerPoints() {
    final points = <Offset>[];
    for (final room in widget.rooms) {
      points.addAll([
        Offset(room.x, room.y),
        Offset(room.x + room.width, room.y),
        Offset(room.x + room.width, room.y + room.height),
        Offset(room.x, room.y + room.height),
      ]);
    }
    return points;
  }

  Offset _sceneModelCenter() {
    if (widget.rooms.isEmpty) return Offset.zero;

    double minX = widget.rooms.first.x;
    double minY = widget.rooms.first.y;
    double maxX = widget.rooms.first.x + widget.rooms.first.width;
    double maxY = widget.rooms.first.y + widget.rooms.first.height;

    for (final room in widget.rooms) {
      minX = math.min(minX, room.x);
      minY = math.min(minY, room.y);
      maxX = math.max(maxX, room.x + room.width);
      maxY = math.max(maxY, room.y + room.height);
    }

    return Offset((minX + maxX) / 2, (minY + maxY) / 2);
  }

  Offset _panKeepingTargetStable({
    required Offset target,
    required double fromRotation,
    required double fromScale,
    required Offset fromPan,
    required double toRotation,
    required double toScale,
  }) {
    final oldProjection = _projectPoint(
      target,
      atRotation: fromRotation,
      atScale: fromScale,
    );
    final newProjection = _projectPoint(
      target,
      atRotation: toRotation,
      atScale: toScale,
    );

    return fromPan + (oldProjection - newProjection);
  }

  _CameraTarget _resolveAutoAngleTarget(Size viewport) {
    final points = _sceneCornerPoints();
    if (points.isEmpty) {
      return const _CameraTarget(
        rotation: _defaultRotation,
        scale: _defaultScale,
        pan: Offset.zero,
      );
    }

    const candidateAngles = [-1.12, -0.86, -0.52, -0.18, 0.28, 0.72, 1.04];
    double bestRotation = _defaultRotation;
    double bestScore = double.negativeInfinity;
    Rect? bestRect;

    for (final angle in candidateAngles) {
      final projected = points
          .map((point) => _projectPoint(point, atRotation: angle, atScale: 1))
          .toList();
      final rect = Rect.fromPoints(
        Offset(
          projected.map((p) => p.dx).reduce(math.min),
          projected.map((p) => p.dy).reduce(math.min),
        ),
        Offset(
          projected.map((p) => p.dx).reduce(math.max),
          projected.map((p) => p.dy).reduce(math.max),
        ),
      );
      final area = rect.width * rect.height;
      final aspect = rect.width / math.max(rect.height, 1);
      final score = area - (aspect - 1.18).abs() * area * 0.42;
      if (score > bestScore) {
        bestScore = score;
        bestRotation = angle;
        bestRect = rect;
      }
    }

    bestRect ??= const Rect.fromLTWH(-120, -120, 240, 240);
    final fitWidth = viewport.width * (showPanels ? 0.84 : 1.02);
    final fitHeight = viewport.height * (showPanels ? 0.78 : 1.02);
    final fittedScale = math
        .min(
          fitWidth / math.max(bestRect.width, 1),
          fitHeight / math.max(bestRect.height, 1),
        )
        .clamp(0.72, 1.95);

    final scaledPoints = points
        .map(
          (point) => _projectPoint(
            point,
            atRotation: bestRotation,
            atScale: fittedScale,
          ),
        )
        .toList();
    final center = Offset(
      (scaledPoints.map((p) => p.dx).reduce(math.min) +
              scaledPoints.map((p) => p.dx).reduce(math.max)) /
          2,
      (scaledPoints.map((p) => p.dy).reduce(math.min) +
              scaledPoints.map((p) => p.dy).reduce(math.max)) /
          2,
    );

    return _CameraTarget(
      rotation: bestRotation,
      scale: fittedScale,
      pan: Offset(-center.dx, -center.dy + (showPanels ? 4 : 26)),
    );
  }

  void _applyAutoAngle({bool animate = true}) {
    if (_sceneViewport.isEmpty) return;
    final target = _resolveAutoAngleTarget(_sceneViewport);
    if (animate) {
      _animateViewTo(
        targetRotation: target.rotation,
        targetScale: target.scale,
        targetPan: target.pan,
      );
    } else {
      setState(() {
        rotation = target.rotation;
        scale = target.scale;
        pan = target.pan;
      });
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _isInteracting = true;
    _viewController.stop();
    _r = rotation;
    _s = scale;
    _p = pan;
    _gestureStartFocalPoint = details.focalPoint;
    _lastFocalPoint = details.focalPoint;
    _lastGestureAt = DateTime.now();
    _rotationVelocity = 0;
    _panVelocity = Offset.zero;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    final now = DateTime.now();
    final elapsedMs = math.max(
      1,
      now.difference(_lastGestureAt ?? now).inMilliseconds,
    );
    final deltaSeconds = elapsedMs / 1000;
    final focalDelta = details.focalPoint - _lastFocalPoint;

    setState(() {
      final target = _sceneModelCenter();
      if (details.pointerCount == 1) {
        final dragFromStart =
            details.focalPoint.dx - _gestureStartFocalPoint.dx;
        final nextRotation = _normalizeRotation(_r - dragFromStart * 0.01);
        pan = _panKeepingTargetStable(
          target: target,
          fromRotation: _r,
          fromScale: _s,
          fromPan: _p,
          toRotation: nextRotation,
          toScale: _s,
        );
        rotation = nextRotation;
        _rotationVelocity = -(focalDelta.dx * 0.01 / deltaSeconds);
      } else {
        final dragFromStart = details.focalPoint - _gestureStartFocalPoint;
        final nextScale = (_s * details.scale).clamp(0.55, 2.45);
        final stabilizedPan = _panKeepingTargetStable(
          target: target,
          fromRotation: _r,
          fromScale: _s,
          fromPan: _p,
          toRotation: rotation,
          toScale: nextScale,
        );
        scale = nextScale;
        pan = stabilizedPan + dragFromStart;
        _panVelocity = Offset(
          focalDelta.dx / deltaSeconds,
          focalDelta.dy / deltaSeconds,
        );
      }
    });

    _lastFocalPoint = details.focalPoint;
    _lastGestureAt = now;
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _isInteracting = false;

    final momentumRotation = (_rotationVelocity * 0.18).clamp(-0.4, 0.4);
    final momentumPan = Offset(
      (_panVelocity.dx * 0.1).clamp(-42.0, 42.0),
      (_panVelocity.dy * 0.1).clamp(-32.0, 32.0),
    );
    final velocityPan = Offset(
      (details.velocity.pixelsPerSecond.dx * 0.03).clamp(-24.0, 24.0),
      (details.velocity.pixelsPerSecond.dy * 0.03).clamp(-24.0, 24.0),
    );

    if (momentumRotation.abs() > 0.008 || momentumPan.distance > 2) {
      _animateViewTo(
        targetRotation: _normalizeRotation(rotation + momentumRotation),
        targetScale: scale,
        targetPan: pan + momentumPan + velocityPan,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenHeight = media.size.height;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final captionColor = isDark
        ? const Color(0xFFADBACA)
        : const Color(0xFF5B697A);
    final cardFill = isDark
        ? const Color(0xFF111D2A).withValues(alpha: 0.9)
        : Colors.white.withValues(alpha: 0.9);
    final bottomPanelMaxHeight = math.min(screenHeight * 0.38, 340.0);

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF0C1420),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: showPanels ? 1 : 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Immersive 3D Preview'),
              Text(
                'Built for touch navigation on mobile',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: captionColor,
                ),
              ),
            ],
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton.filledTonal(
              tooltip: 'Reset View',
              onPressed: _resetView,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF09111A), Color(0xFF122233), Color(0xFF0B1622)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -80,
              right: -30,
              child: _BackdropOrb(
                diameter: 220,
                color: const Color(0xFFD7B56D).withValues(alpha: 0.13),
              ),
            ),
            Positioned(
              bottom: 110,
              left: -70,
              child: _BackdropOrb(
                diameter: 250,
                color: const Color(0xFF6FA7D8).withValues(alpha: 0.14),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return SizeTransition(
                        sizeFactor: animation,
                        axisAlignment: -1,
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    child: showPanels
                        ? FadeTransition(
                            key: const ValueKey('top-panel'),
                            opacity: _entranceController,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                10,
                                16,
                                12,
                              ),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  14,
                                ),
                                decoration: BoxDecoration(
                                  color: cardFill,
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: const Color(
                                      0xFFD7B56D,
                                    ).withValues(alpha: isDark ? 0.45 : 0.35),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.18,
                                      ),
                                      blurRadius: 22,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Your plan is now in a touch-friendly 3D scene.',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFF3E5C2),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Drag with one finger to orbit, pinch to zoom, and use two fingers to move the view.',
                                      style: TextStyle(
                                        fontSize: 12.8,
                                        height: 1.35,
                                        color: captionColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        _PreviewMetricChip(
                                          icon: Icons.meeting_room_rounded,
                                          label: 'Rooms',
                                          value: '$_roomCount',
                                        ),
                                        _PreviewMetricChip(
                                          icon: Icons.widgets_rounded,
                                          label: 'Elements',
                                          value: '$_structureCount',
                                        ),
                                        _PreviewMetricChip(
                                          icon: Icons.layers_rounded,
                                          label: 'Floor',
                                          value: _activeFloor == 0
                                              ? 'Ground'
                                              : '#$_activeFloor',
                                        ),
                                        _PreviewMetricChip(
                                          icon: Icons.zoom_in_rounded,
                                          label: 'Zoom',
                                          value: '${scale.toStringAsFixed(1)}x',
                                        ),
                                        _PreviewMetricChip(
                                          icon: Icons.pan_tool_alt_rounded,
                                          label: 'Control',
                                          value: 'Manual',
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('top-hidden')),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final viewport = constraints.biggest;
                        if (viewport.width > 0 &&
                            viewport.height > 0 &&
                            viewport != _sceneViewport) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _sceneViewport = viewport;
                            if (!mounted || widget.rooms.isEmpty) {
                              return;
                            }
                            if (!_didAutoAngleIntro) {
                              _didAutoAngleIntro = true;
                              _applyAutoAngle();
                              return;
                            }
                            if (!_isInteracting) {
                              _applyAutoAngle();
                            }
                          });
                        }

                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: showPanels ? 16 : 4,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                showPanels ? 30 : 20,
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  const Color(
                                    0xFF132435,
                                  ).withValues(alpha: 0.98),
                                  const Color(
                                    0xFF0C1723,
                                  ).withValues(alpha: 0.98),
                                ],
                              ),
                              border: Border.all(
                                color: const Color(
                                  0xFFD7B56D,
                                ).withValues(alpha: 0.32),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.25),
                                  blurRadius: 24,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                showPanels ? 30 : 20,
                              ),
                              child: Stack(
                                children: [
                                  GestureDetector(
                                    onDoubleTap: _resetView,
                                    onScaleStart: _handleScaleStart,
                                    onScaleUpdate: _handleScaleUpdate,
                                    onScaleEnd: _handleScaleEnd,
                                    child: CustomPaint(
                                      size: Size.infinite,
                                      painter: Iso3DPainter(
                                        rooms: widget.rooms,
                                        structures: widget.structures,
                                        rotation: rotation,
                                        scale: scale,
                                        pan: pan,
                                        wallThickness: widget.wallThickness,
                                        showLabels: showLabels,
                                        showStructures: showStructures,
                                        showGrid: showGrid,
                                        showRoomIcons: showRoomIcons,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 18,
                                    left: 18,
                                    child: AnimatedOpacity(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      opacity: showPanels ? 1 : 0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.28,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.08,
                                            ),
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.touch_app_rounded,
                                              size: 16,
                                              color: Color(0xFFF4D58F),
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Double tap to reset',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 18,
                                    top: 18,
                                    child: Column(
                                      children: [
                                        _MiniSceneAction(
                                          icon: showPanels
                                              ? Icons.fullscreen_rounded
                                              : Icons.fullscreen_exit_rounded,
                                          tooltip: showPanels
                                              ? 'Full Mobile View'
                                              : 'Show Controls',
                                          onTap: _togglePanels,
                                          selected: !showPanels,
                                        ),
                                        const SizedBox(height: 10),
                                        _MiniSceneAction(
                                          icon:
                                              Icons.auto_awesome_motion_rounded,
                                          tooltip: 'Auto Angle',
                                          onTap: _applyAutoAngle,
                                        ),
                                        const SizedBox(height: 10),
                                        _MiniSceneAction(
                                          icon:
                                              Icons.center_focus_strong_rounded,
                                          tooltip: 'Reset View',
                                          onTap: _resetView,
                                        ),
                                        const SizedBox(height: 10),
                                        _MiniSceneAction(
                                          icon: Icons.grid_4x4_rounded,
                                          tooltip: showGrid
                                              ? 'Hide Grid'
                                              : 'Show Grid',
                                          onTap: _toggleGrid,
                                          selected: showGrid,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return SizeTransition(
                        sizeFactor: animation,
                        axisAlignment: 1,
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    child: showPanels
                        ? FadeTransition(
                            key: const ValueKey('bottom-panel'),
                            opacity: _entranceController,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                16,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: bottomPanelMaxHeight,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    16,
                                    16,
                                    14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cardFill,
                                    borderRadius: BorderRadius.circular(26),
                                    border: Border.all(
                                      color: const Color(
                                        0xFFD7B56D,
                                      ).withValues(alpha: isDark ? 0.4 : 0.28),
                                    ),
                                  ),
                                  child: SingleChildScrollView(
                                    physics: const BouncingScrollPhysics(),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Quick Views',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFF3E5C2),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            children: [
                                              _ViewPresetChip(
                                                icon: Icons
                                                    .auto_awesome_motion_rounded,
                                                label: 'Auto',
                                                onTap: _applyAutoAngle,
                                              ),
                                              const SizedBox(width: 10),
                                              _ViewPresetChip(
                                                icon: Icons.landscape_rounded,
                                                label: 'Hero',
                                                onTap: () =>
                                                    _applyPreset(-0.48, 1.0),
                                              ),
                                              const SizedBox(width: 10),
                                              _ViewPresetChip(
                                                icon: Icons.turn_left_rounded,
                                                label: 'Left',
                                                onTap: () =>
                                                    _applyPreset(-1.05, 0.92),
                                              ),
                                              const SizedBox(width: 10),
                                              _ViewPresetChip(
                                                icon: Icons.straighten_rounded,
                                                label: 'Center',
                                                onTap: () =>
                                                    _applyPreset(0, 0.95),
                                              ),
                                              const SizedBox(width: 10),
                                              _ViewPresetChip(
                                                icon: Icons.turn_right_rounded,
                                                label: 'Right',
                                                onTap: () =>
                                                    _applyPreset(0.88, 0.92),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (widget.rooms.isNotEmpty) ...[
                                          const SizedBox(height: 14),
                                          SizedBox(
                                            height: 72,
                                            child: ListView.separated(
                                              scrollDirection: Axis.horizontal,
                                              itemCount: widget.rooms.length
                                                  .clamp(0, 6),
                                              separatorBuilder: (_, _) =>
                                                  const SizedBox(width: 10),
                                              itemBuilder: (_, index) =>
                                                  _RoomEntryCard(
                                                    room: widget.rooms[index],
                                                  ),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 16),
                                        Wrap(
                                          spacing: 10,
                                          runSpacing: 10,
                                          children: [
                                            FilterChip(
                                              selected: showLabels,
                                              onSelected: (_) =>
                                                  _toggleLabels(),
                                              avatar: const Icon(
                                                Icons.badge_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('Labels'),
                                            ),
                                            FilterChip(
                                              selected: showStructures,
                                              onSelected: (_) =>
                                                  _toggleStructures(),
                                              avatar: const Icon(
                                                Icons.window_rounded,
                                                size: 18,
                                              ),
                                              label: const Text(
                                                'Doors & Windows',
                                              ),
                                            ),
                                            FilterChip(
                                              selected: showGrid,
                                              onSelected: (_) => _toggleGrid(),
                                              avatar: const Icon(
                                                Icons.grid_4x4_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('Ground Grid'),
                                            ),
                                            FilterChip(
                                              selected: showRoomIcons,
                                              onSelected: (_) =>
                                                  _toggleRoomIcons(),
                                              avatar: const Icon(
                                                Icons.chair_alt_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('Room Icons'),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 16),
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.zoom_in_map_rounded,
                                              color: Color(0xFFD7B56D),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: SliderTheme(
                                                data: SliderTheme.of(context)
                                                    .copyWith(
                                                      activeTrackColor:
                                                          const Color(
                                                            0xFFD7B56D,
                                                          ),
                                                      thumbColor: const Color(
                                                        0xFFF1D494,
                                                      ),
                                                      inactiveTrackColor:
                                                          const Color(
                                                            0xFFD7B56D,
                                                          ).withValues(
                                                            alpha: 0.18,
                                                          ),
                                                    ),
                                                child: Slider(
                                                  value: scale,
                                                  min: 0.55,
                                                  max: 2.45,
                                                  onChanged: (value) {
                                                    setState(
                                                      () => scale = value,
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 52,
                                              child: Text(
                                                '${scale.toStringAsFixed(1)}x',
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFFF4E1B2),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.rotate_right_rounded,
                                              color: Color(0xFF7FB0D9),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: SliderTheme(
                                                data: SliderTheme.of(context)
                                                    .copyWith(
                                                      activeTrackColor:
                                                          const Color(
                                                            0xFF7FB0D9,
                                                          ),
                                                      thumbColor: const Color(
                                                        0xFFB8D6EE,
                                                      ),
                                                      inactiveTrackColor:
                                                          const Color(
                                                            0xFF7FB0D9,
                                                          ).withValues(
                                                            alpha: 0.18,
                                                          ),
                                                    ),
                                                child: Slider(
                                                  value: rotation,
                                                  min: -math.pi,
                                                  max: math.pi,
                                                  onChanged: (value) {
                                                    setState(
                                                      () => rotation = value,
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 70,
                                              child: Text(
                                                '${(rotation * 57.2958).round()} deg',
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFFDCEAF6),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('bottom-hidden')),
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

class _CameraTarget {
  final double rotation;
  final double scale;
  final Offset pan;

  const _CameraTarget({
    required this.rotation,
    required this.scale,
    required this.pan,
  });
}

class _RoomEntryCard extends StatelessWidget {
  const _RoomEntryCard({required this.room});

  final RoomModel room;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B2D41), Color(0xFF162433)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFD7B56D).withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              _roomIcon(room.type),
              size: 19,
              color: const Color(0xFFF4D48E),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  room.customName?.trim().isNotEmpty == true
                      ? room.customName!.trim()
                      : room.type.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFF7EDD7),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${room.width.toStringAsFixed(0)} x ${room.height.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFA8BBCD),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _roomIcon(RoomType type) {
    switch (type) {
      case RoomType.bedroom:
      case RoomType.guestRoom:
      case RoomType.kidsRoom:
        return Icons.bed_rounded;
      case RoomType.kitchen:
        return Icons.kitchen_rounded;
      case RoomType.bathroom:
        return Icons.bathtub_rounded;
      case RoomType.living:
        return Icons.weekend_rounded;
      case RoomType.dining:
        return Icons.table_restaurant_rounded;
      case RoomType.studyRoom:
      case RoomType.office:
        return Icons.work_rounded;
      case RoomType.poojaRoom:
        return Icons.auto_awesome_rounded;
      case RoomType.balcony:
        return Icons.deck_rounded;
      case RoomType.utility:
        return Icons.local_laundry_service_rounded;
      case RoomType.storeRoom:
        return Icons.inventory_2_rounded;
      case RoomType.garage:
        return Icons.garage_rounded;
      case RoomType.stairs:
        return Icons.stairs_rounded;
      case RoomType.other:
        return Icons.home_work_rounded;
    }
  }
}

class _BackdropOrb extends StatelessWidget {
  const _BackdropOrb({required this.diameter, required this.color});

  final double diameter;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}

class _PreviewMetricChip extends StatelessWidget {
  const _PreviewMetricChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: const Color(0xFFD7B56D)),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.8,
                  color: Color(0xFF90A1B2),
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12.6,
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ViewPresetChip extends StatelessWidget {
  const _ViewPresetChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1E3145), Color(0xFF162433)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFFD7B56D).withValues(alpha: 0.34),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: const Color(0xFFF0D18B)),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: Color(0xFFF6EDDA),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniSceneAction extends StatelessWidget {
  const _MiniSceneAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Ink(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0xFFD7B56D).withValues(alpha: 0.2)
                  : Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected
                    ? const Color(0xFFD7B56D)
                    : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Icon(
              icon,
              color: selected
                  ? const Color(0xFFF3D89E)
                  : const Color(0xFFDDE8F1),
            ),
          ),
        ),
      ),
    );
  }
}

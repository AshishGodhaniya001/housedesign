import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/room_model.dart';
import '../models/structure_model.dart';

class Iso3DPainter extends CustomPainter {
  static const Color _premiumWallBase = Color(0xFFC7B8A4);
  static const Color _premiumWallLight = Color(0xFFF4E8D4);
  static const Color _premiumWallShadow = Color(0xFF8A7762);
  static const Color _premiumWallDepth = Color(0xFF5F5246);
  static const Color _premiumFloorTrim = Color(0xFFF0E1BE);

  final List<RoomModel> rooms;
  final List<StructureModel> structures;
  final double rotation;
  final double scale;
  final Offset pan;
  final double wallThickness;
  final bool showLabels;
  final bool showStructures;
  final bool showGrid;
  final bool showRoomIcons;

  const Iso3DPainter({
    required this.rooms,
    required this.structures,
    required this.rotation,
    required this.scale,
    required this.pan,
    required this.wallThickness,
    required this.showLabels,
    required this.showStructures,
    required this.showGrid,
    required this.showRoomIcons,
  });

  Offset _iso(Offset point) {
    final x = point.dx * scale;
    final y = point.dy * scale;

    final rx = x * math.cos(rotation) - y * math.sin(rotation);
    final ry = x * math.sin(rotation) + y * math.cos(rotation);

    return Offset(rx - ry, (rx + ry) / 2);
  }

  double get _verticalScale => math.max(18, 20 * scale);

  static const Map<RoomType, (Color, Color)> _roomPalette = {
    RoomType.bedroom: (Color(0xFFD97C73), Color(0xFFFFD4CB)),
    RoomType.kitchen: (Color(0xFF8D98C8), Color(0xFFD8E2FF)),
    RoomType.bathroom: (Color(0xFF59C2E6), Color(0xFFD5F7FF)),
    RoomType.living: (Color(0xFF62B77F), Color(0xFFD8FFE3)),
    RoomType.dining: (Color(0xFFE09A4B), Color(0xFFFFE3BF)),
    RoomType.guestRoom: (Color(0xFFE36A8F), Color(0xFFFFD8E3)),
    RoomType.studyRoom: (Color(0xFF8D78E8), Color(0xFFE7DCFF)),
    RoomType.poojaRoom: (Color(0xFFF0C94E), Color(0xFFFFF0B3)),
    RoomType.balcony: (Color(0xFF51C2B0), Color(0xFFD2FFF5)),
    RoomType.utility: (Color(0xFF79B85A), Color(0xFFE1FFD3)),
    RoomType.storeRoom: (Color(0xFFC08E60), Color(0xFFFFE1C3)),
    RoomType.garage: (Color(0xFF6F8FA8), Color(0xFFD8EBF7)),
    RoomType.office: (Color(0xFF4790E9), Color(0xFFD3E7FF)),
    RoomType.kidsRoom: (Color(0xFFFF8D6D), Color(0xFFFFD9C9)),
    RoomType.stairs: (Color(0xFFA777F0), Color(0xFFE7D9FF)),
    RoomType.other: (Color(0xFF59A3C1), Color(0xFFD6F3FF)),
  };

  Color _roomColor(RoomType type) => _roomPalette[type]!.$1;

  Color _roomAccentColor(RoomType type) => _roomPalette[type]!.$2;

  static const List<Color> _otherRoomPalette = [
    Color(0xFF3FA7D6),
    Color(0xFFE76F51),
    Color(0xFF8D99AE),
    Color(0xFF43AA8B),
    Color(0xFFF4A261),
    Color(0xFFB388EB),
    Color(0xFFE56B9F),
    Color(0xFF4D96FF),
  ];

  String _roomDisplayName(RoomModel room) {
    final custom = room.customName?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final name = room.name.trim();
    if (name.isNotEmpty) return name;
    return room.type.label;
  }

  Color _roomBaseColor(RoomModel room) {
    if (room.type != RoomType.other) {
      return _roomColor(room.type);
    }

    final seed = _roomDisplayName(room).toLowerCase();
    final color =
        _otherRoomPalette[seed.codeUnits.fold(0, (a, b) => a + b) %
            _otherRoomPalette.length];
    return color;
  }

  Color _roomAccent(RoomModel room) {
    if (room.type != RoomType.other) {
      return _roomAccentColor(room.type);
    }
    return Color.lerp(_roomBaseColor(room), Colors.white, 0.68)!;
  }

  String _shortRoomLabel(RoomModel room) {
    final label = _roomDisplayName(room).trim();
    final compact = switch (label.toLowerCase()) {
      'living room' => 'Living',
      'dining room' => 'Dining',
      'store room' => 'Store',
      'guest room' => 'Guest',
      'study room' => 'Study',
      'kids room' => 'Kids',
      'pooja room' => 'Pooja',
      _ => label,
    };

    final words = compact
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    final short = words.length > 2 ? words.take(2).join(' ') : compact;
    return short.length > 14 ? '${short.substring(0, 14)}...' : short;
  }

  void _drawFloorTexture(
    Canvas canvas,
    Path clipPath,
    Rect bounds,
    Color baseColor,
    Color accentColor,
  ) {
    canvas.save();
    canvas.clipPath(clipPath);

    final tilePaint = Paint()
      ..color = Color.lerp(
        baseColor,
        Colors.white,
        0.16,
      )!.withValues(alpha: 0.22)
      ..strokeWidth = 0.9;
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.05)
      ..strokeWidth = 0.8;

    const step = 18.0;
    for (
      double x = bounds.left - bounds.height;
      x <= bounds.right + bounds.height;
      x += step
    ) {
      canvas.drawLine(
        Offset(x, bounds.top),
        Offset(x + bounds.height, bounds.bottom),
        tilePaint,
      );
      canvas.drawLine(
        Offset(x + 6, bounds.top),
        Offset(x + bounds.height + 6, bounds.bottom),
        shadowPaint,
      );
    }

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 1.1,
          colors: [accentColor.withValues(alpha: 0.18), Colors.transparent],
        ).createShader(bounds),
    );

    canvas.restore();
  }

  Offset _lerpOffset(Offset a, Offset b, double t) {
    return Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);
  }

  bool _isHorizontalSegment(_WallSegment segment) {
    return (segment.start.dy - segment.end.dy).abs() <
        (segment.start.dx - segment.end.dx).abs();
  }

  bool _isLongSideFace(_EdgeFace face, bool isHorizontal) {
    final pair = {face.start, face.end};
    if (isHorizontal) {
      return pair.contains(0) && pair.contains(1) ||
          pair.contains(2) && pair.contains(3);
    }
    return pair.contains(1) && pair.contains(2) ||
        pair.contains(0) && pair.contains(3);
  }

  void _drawGlossyWallFace(
    Canvas canvas,
    Path facePath, {
    required Color baseColor,
    required Color shadowColor,
    double highlightShift = 0,
  }) {
    final bounds = facePath.getBounds();
    canvas.drawPath(
      facePath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(baseColor, Colors.white, 0.24)!,
            Color.lerp(baseColor, shadowColor, 0.08)!,
            Color.lerp(shadowColor, const Color(0xFF121B26), 0.16)!,
          ],
          stops: const [0, 0.48, 1],
        ).createShader(bounds),
    );

    canvas.save();
    canvas.clipPath(facePath);

    final sheenRect = Rect.fromLTWH(
      bounds.left,
      bounds.top,
      bounds.width,
      bounds.height,
    );
    canvas.drawRect(
      sheenRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.2),
            Colors.white.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.08),
          ],
          stops: const [0, 0.36, 1],
        ).createShader(sheenRect),
    );

    final glossRect = Rect.fromLTWH(
      bounds.left + bounds.width * (0.12 + highlightShift),
      bounds.top,
      math.max(14, bounds.width * 0.16),
      bounds.height,
    );
    canvas.drawRect(
      glossRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.08),
            Colors.transparent,
          ],
        ).createShader(glossRect),
    );

    final groovePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..strokeWidth = 0.9;
    for (double x = bounds.left + 12; x <= bounds.right; x += 18) {
      canvas.drawLine(
        Offset(x, bounds.top + 4),
        Offset(x, bounds.bottom - 3),
        groovePaint,
      );
    }

    canvas.restore();
    canvas.drawPath(
      facePath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  List<_WallOpening> _openingsForSegment(_WallSegment segment) {
    if (!showStructures) return const [];

    final isHorizontal = _isHorizontalSegment(segment);
    final segmentMin = isHorizontal
        ? math.min(segment.start.dx, segment.end.dx)
        : math.min(segment.start.dy, segment.end.dy);
    final segmentMax = isHorizontal
        ? math.max(segment.start.dx, segment.end.dx)
        : math.max(segment.start.dy, segment.end.dy);
    final segmentLength = math.max(1.0, segmentMax - segmentMin);
    final centerline = isHorizontal ? segment.start.dy : segment.start.dx;

    final openings = <_WallOpening>[];
    for (final structure in structures) {
      if (structure.floor != segment.floor ||
          structure.type == StructureType.pillar) {
        continue;
      }

      final alongStart = isHorizontal ? structure.x : structure.y;
      final alongEnd = isHorizontal
          ? structure.x + structure.width
          : structure.y + structure.height;
      final crossCenter = isHorizontal
          ? structure.y + structure.height / 2
          : structure.x + structure.width / 2;
      final crossSize = math.min(structure.width, structure.height);
      final tolerance = math.max(wallThickness * 1.7, 10) + crossSize * 0.5;
      if ((crossCenter - centerline).abs() > tolerance) {
        continue;
      }

      double safeStart = math.max(segmentMin + 2, alongStart);
      double safeEnd = math.min(segmentMax - 2, alongEnd);
      if (safeEnd <= safeStart) {
        final midpoint = ((alongStart + alongEnd) / 2).clamp(
          segmentMin + 8,
          segmentMax - 8,
        );
        final fallbackWidth = structure.type == StructureType.door
            ? 30.0
            : 24.0;
        safeStart = math.max(segmentMin + 2, midpoint - fallbackWidth / 2);
        safeEnd = math.min(segmentMax - 2, midpoint + fallbackWidth / 2);
        if (safeEnd <= safeStart) {
          continue;
        }
      }

      final startT = ((safeStart - segmentMin) / segmentLength).clamp(
        0.05,
        0.92,
      );
      final endT = ((safeEnd - segmentMin) / segmentLength).clamp(0.08, 0.96);
      openings.add(
        _WallOpening(
          type: structure.type,
          startT: startT,
          endT: math.max(endT, startT + 0.06),
          bottomRatio: structure.type == StructureType.door ? 0.02 : 0.3,
          topRatio: structure.type == StructureType.door ? 0.84 : 0.6,
        ),
      );
    }

    openings.sort((a, b) => a.startT.compareTo(b.startT));
    return openings;
  }

  void _drawWallOpenings(
    Canvas canvas,
    Path facePath, {
    required Offset bottomStart,
    required Offset bottomEnd,
    required Offset topStart,
    required Offset topEnd,
    required List<_WallOpening> openings,
  }) {
    if (openings.isEmpty) return;

    canvas.save();
    canvas.clipPath(facePath);

    for (final opening in openings) {
      final lowerLeft = _lerpOffset(bottomStart, bottomEnd, opening.startT);
      final lowerRight = _lerpOffset(bottomStart, bottomEnd, opening.endT);
      final upperLeft = _lerpOffset(
        lowerLeft,
        _lerpOffset(topStart, topEnd, opening.startT),
        opening.topRatio,
      );
      final upperRight = _lerpOffset(
        lowerRight,
        _lerpOffset(topStart, topEnd, opening.endT),
        opening.topRatio,
      );
      final sillLeft = _lerpOffset(lowerLeft, upperLeft, opening.bottomRatio);
      final sillRight = _lerpOffset(
        lowerRight,
        upperRight,
        opening.bottomRatio,
      );

      final openingPath = Path()
        ..moveTo(sillLeft.dx, sillLeft.dy)
        ..lineTo(sillRight.dx, sillRight.dy)
        ..lineTo(upperRight.dx, upperRight.dy)
        ..lineTo(upperLeft.dx, upperLeft.dy)
        ..close();
      final openingBounds = openingPath.getBounds();

      canvas.drawPath(
        openingPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: opening.type == StructureType.window
                ? [
                    const Color(0xFFB9ECFF).withValues(alpha: 0.88),
                    const Color(0xFF3C7394).withValues(alpha: 0.92),
                  ]
                : [
                    const Color(0xFF6E4D34).withValues(alpha: 0.95),
                    const Color(0xFF2C1B11).withValues(alpha: 0.98),
                  ],
          ).createShader(openingBounds),
      );

      canvas.drawPath(
        openingPath,
        Paint()
          ..color = const Color(0xFFF2E0BE).withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15,
      );

      if (opening.type == StructureType.window) {
        canvas.drawPath(
          openingPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.26),
                Colors.transparent,
                Colors.white.withValues(alpha: 0.05),
              ],
            ).createShader(openingBounds),
        );
        final midTop = _lerpOffset(upperLeft, upperRight, 0.5);
        final midBottom = _lerpOffset(sillLeft, sillRight, 0.5);
        final midLeft = _lerpOffset(sillLeft, upperLeft, 0.5);
        final midRight = _lerpOffset(sillRight, upperRight, 0.5);
        final mullionPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.62)
          ..strokeWidth = 0.9;
        canvas.drawLine(midBottom, midTop, mullionPaint);
        canvas.drawLine(midLeft, midRight, mullionPaint);
      } else {
        final doorInset = Path()
          ..moveTo(
            _lerpOffset(sillLeft, sillRight, 0.08).dx,
            _lerpOffset(sillLeft, upperLeft, 0.02).dy,
          )
          ..lineTo(
            _lerpOffset(sillLeft, sillRight, 0.92).dx,
            _lerpOffset(sillRight, upperRight, 0.02).dy,
          )
          ..lineTo(
            _lerpOffset(upperLeft, upperRight, 0.92).dx,
            _lerpOffset(sillRight, upperRight, 0.92).dy,
          )
          ..lineTo(
            _lerpOffset(upperLeft, upperRight, 0.08).dx,
            _lerpOffset(sillLeft, upperLeft, 0.92).dy,
          )
          ..close();
        canvas.drawPath(
          doorInset,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFFB07B4F).withValues(alpha: 0.96),
                const Color(0xFF5E3A22).withValues(alpha: 0.98),
              ],
            ).createShader(doorInset.getBounds()),
        );
        canvas.drawLine(
          sillLeft,
          sillRight,
          Paint()
            ..color = const Color(0xFFE3C086).withValues(alpha: 0.72)
            ..strokeWidth = 1.2,
        );
      }
    }

    canvas.restore();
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

  Offset _moveToward(Offset from, Offset to, double distance) {
    final delta = to - from;
    final length = delta.distance;
    if (length == 0 || distance <= 0) return from;
    final factor = (distance / length).clamp(0.0, 0.9);
    return Offset(from.dx + delta.dx * factor, from.dy + delta.dy * factor);
  }

  _SceneBounds _measureBounds() {
    if (rooms.isEmpty) {
      return const _SceneBounds(minX: -120, maxX: 120, minY: -120, maxY: 120);
    }

    double minX = rooms.first.x;
    double minY = rooms.first.y;
    double maxX = rooms.first.x + rooms.first.width;
    double maxY = rooms.first.y + rooms.first.height;

    for (final room in rooms) {
      minX = math.min(minX, room.x);
      minY = math.min(minY, room.y);
      maxX = math.max(maxX, room.x + room.width);
      maxY = math.max(maxY, room.y + room.height);
    }

    final padding = math.max(60.0, wallThickness * 5);
    return _SceneBounds(
      minX: minX - padding,
      maxX: maxX + padding,
      minY: minY - padding,
      maxY: maxY + padding,
    );
  }

  double _roomDepth(RoomModel room) {
    final center = _iso(
      Offset(room.x + room.width / 2, room.y + room.height / 2),
    );
    return center.dy;
  }

  bool _containsStructure(RoomModel room, StructureModel structure) {
    return structure.floor == room.floor &&
        structure.x >= room.x &&
        structure.x <= room.x + room.width &&
        structure.y >= room.y &&
        structure.y <= room.y + room.height;
  }

  String _edgeKey(Offset a, Offset b) {
    final aKey = '${a.dx.toStringAsFixed(2)},${a.dy.toStringAsFixed(2)}';
    final bKey = '${b.dx.toStringAsFixed(2)},${b.dy.toStringAsFixed(2)}';
    return aKey.compareTo(bKey) <= 0 ? '$aKey|$bKey' : '$bKey|$aKey';
  }

  List<_WallSegment> _buildWallSegments() {
    final segments = <String, _WallSegment>{};

    void addEdge(RoomModel room, Offset start, Offset end) {
      final key = _edgeKey(start, end);
      final existing = segments[key];
      if (existing != null) {
        existing.height3D = math.max(existing.height3D, room.height3D);
        existing.shared = true;
        return;
      }

      segments[key] = _WallSegment(
        start: start,
        end: end,
        height3D: room.height3D,
        floor: room.floor,
      );
    }

    for (final room in rooms) {
      addEdge(
        room,
        Offset(room.x, room.y),
        Offset(room.x + room.width, room.y),
      );
      addEdge(
        room,
        Offset(room.x + room.width, room.y),
        Offset(room.x + room.width, room.y + room.height),
      );
      addEdge(
        room,
        Offset(room.x, room.y + room.height),
        Offset(room.x + room.width, room.y + room.height),
      );
      addEdge(
        room,
        Offset(room.x, room.y),
        Offset(room.x, room.y + room.height),
      );
    }

    final list = segments.values.toList()
      ..sort((a, b) => _wallDepth(a).compareTo(_wallDepth(b)));
    return list;
  }

  double _wallDepth(_WallSegment segment) {
    final center = _iso(
      Offset(
        (segment.start.dx + segment.end.dx) / 2,
        (segment.start.dy + segment.end.dy) / 2,
      ),
    );
    return center.dy;
  }

  void _drawSceneShadow(Canvas canvas, List<RoomModel> orderedRooms) {
    final footprint = Path();
    for (final room in orderedRooms) {
      final corners = [
        _iso(Offset(room.x, room.y)),
        _iso(Offset(room.x + room.width, room.y)),
        _iso(Offset(room.x + room.width, room.y + room.height)),
        _iso(Offset(room.x, room.y + room.height)),
      ];
      footprint.addPolygon(corners, true);
    }

    final offset = Offset(18 * scale, 26 * scale);
    canvas.drawPath(
      footprint.shift(offset),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (rooms.isEmpty) {
      _drawEmptyState(canvas, size);
      return;
    }

    final bounds = _measureBounds();
    canvas.save();
    canvas.translate(size.width / 2 + pan.dx, size.height * 0.37 + pan.dy);

    _drawGroundPlane(canvas, bounds);

    final orderedRooms = [...rooms]
      ..sort((a, b) => _roomDepth(a).compareTo(_roomDepth(b)));
    final wallSegments = _buildWallSegments();

    _drawSceneShadow(canvas, orderedRooms);

    final occupiedLabels = <Rect>[];

    for (final room in orderedRooms) {
      _drawRoom(canvas, room);
    }

    for (final segment in wallSegments) {
      _drawWallSegment(canvas, segment);
    }

    for (final room in orderedRooms) {
      final floorCorners = [
        _iso(Offset(room.x, room.y)),
        _iso(Offset(room.x + room.width, room.y)),
        _iso(Offset(room.x + room.width, room.y + room.height)),
        _iso(Offset(room.x, room.y + room.height)),
      ];
      final heightOffset = room.height3D * _verticalScale;
      final roofCorners = floorCorners
          .map((point) => point.translate(0, -heightOffset))
          .toList();
      final roofCenter = Offset(
        roofCorners.map((point) => point.dx).reduce((a, b) => a + b) /
            roofCorners.length,
        roofCorners.map((point) => point.dy).reduce((a, b) => a + b) /
            roofCorners.length,
      );

      if (showRoomIcons) {
        _drawRoomIcon(canvas, room, roofCenter, heightOffset);
      }
      if (showLabels) {
        final labelRect = _drawRoomLabel(
          canvas,
          room,
          roofCorners,
          occupiedLabels,
        );
        if (labelRect != null) {
          occupiedLabels.add(labelRect.inflate(6));
        }
      }
    }

    canvas.restore();
  }

  void _drawEmptyState(Canvas canvas, Size size) {
    final titlePainter = TextPainter(
      text: const TextSpan(
        text: 'No rooms to preview yet',
        style: TextStyle(
          color: Color(0xFFF4E7C9),
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final subtitlePainter = TextPainter(
      text: const TextSpan(
        text: 'Add rooms in the planner and reopen the 3D page.',
        style: TextStyle(
          color: Color(0xFF9BB0C2),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 260);

    final center = Offset(size.width / 2, size.height / 2 - 10);
    titlePainter.paint(
      canvas,
      Offset(center.dx - titlePainter.width / 2, center.dy - 24),
    );
    subtitlePainter.paint(
      canvas,
      Offset(center.dx - subtitlePainter.width / 2, center.dy + 8),
    );
  }

  void _drawGroundPlane(Canvas canvas, _SceneBounds bounds) {
    final corners = [
      _iso(Offset(bounds.minX, bounds.minY)),
      _iso(Offset(bounds.maxX, bounds.minY)),
      _iso(Offset(bounds.maxX, bounds.maxY)),
      _iso(Offset(bounds.minX, bounds.maxY)),
    ];

    final groundPath = Path()
      ..moveTo(corners[0].dx, corners[0].dy)
      ..lineTo(corners[1].dx, corners[1].dy)
      ..lineTo(corners[2].dx, corners[2].dy)
      ..lineTo(corners[3].dx, corners[3].dy)
      ..close();

    final groundBounds = groundPath.getBounds();
    final groundPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF284057), Color(0xFF172433)],
      ).createShader(groundBounds);

    canvas.drawShadow(
      groundPath,
      Colors.black.withValues(alpha: 0.5),
      20,
      false,
    );
    canvas.drawPath(groundPath, groundPaint);
    canvas.drawPath(
      groundPath,
      Paint()
        ..color = const Color(0xFFD7B56D).withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    if (!showGrid) return;

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..strokeWidth = 1;

    final gridStep = _gridStep(bounds);
    for (double x = bounds.minX; x <= bounds.maxX; x += gridStep) {
      final a = _iso(Offset(x, bounds.minY));
      final b = _iso(Offset(x, bounds.maxY));
      canvas.drawLine(a, b, gridPaint);
    }
    for (double y = bounds.minY; y <= bounds.maxY; y += gridStep) {
      final a = _iso(Offset(bounds.minX, y));
      final b = _iso(Offset(bounds.maxX, y));
      canvas.drawLine(a, b, gridPaint);
    }
  }

  double _gridStep(_SceneBounds bounds) {
    final span = math.max(bounds.maxX - bounds.minX, bounds.maxY - bounds.minY);
    if (span > 1200) return 120;
    if (span > 800) return 90;
    if (span > 500) return 60;
    return 40;
  }

  void _drawRoom(Canvas canvas, RoomModel room) {
    final floorCorners = [
      _iso(Offset(room.x, room.y)),
      _iso(Offset(room.x + room.width, room.y)),
      _iso(Offset(room.x + room.width, room.y + room.height)),
      _iso(Offset(room.x, room.y + room.height)),
    ];

    final heightOffset = room.height3D * _verticalScale;
    final roofCorners = floorCorners
        .map((point) => point.translate(0, -heightOffset))
        .toList();
    final roofCenter = Offset(
      roofCorners.map((point) => point.dx).reduce((a, b) => a + b) /
          roofCorners.length,
      roofCorners.map((point) => point.dy).reduce((a, b) => a + b) /
          roofCorners.length,
    );

    final shadowOffset = Offset(10 * scale, 14 * scale);
    final shadowPath = Path()
      ..moveTo(
        floorCorners[0].dx + shadowOffset.dx,
        floorCorners[0].dy + shadowOffset.dy,
      )
      ..lineTo(
        floorCorners[1].dx + shadowOffset.dx,
        floorCorners[1].dy + shadowOffset.dy,
      )
      ..lineTo(
        floorCorners[2].dx + shadowOffset.dx,
        floorCorners[2].dy + shadowOffset.dy,
      )
      ..lineTo(
        floorCorners[3].dx + shadowOffset.dx,
        floorCorners[3].dy + shadowOffset.dy,
      )
      ..close();

    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

    final baseColor = _roomBaseColor(room);
    final accentColor = _roomAccent(room);
    final wallColor = _premiumWallBase;
    final wallShadow = _premiumWallShadow;

    final faces = [
      _EdgeFace(0, 1, (floorCorners[0].dy + floorCorners[1].dy) / 2),
      _EdgeFace(1, 2, (floorCorners[1].dy + floorCorners[2].dy) / 2),
      _EdgeFace(2, 3, (floorCorners[2].dy + floorCorners[3].dy) / 2),
      _EdgeFace(3, 0, (floorCorners[3].dy + floorCorners[0].dy) / 2),
    ]..sort((a, b) => b.depth.compareTo(a.depth));

    final visibleFaces = faces.take(2).toList();
    for (int i = 0; i < visibleFaces.length; i++) {
      final face = visibleFaces[i];
      final facePath = Path()
        ..moveTo(floorCorners[face.start].dx, floorCorners[face.start].dy)
        ..lineTo(floorCorners[face.end].dx, floorCorners[face.end].dy)
        ..lineTo(roofCorners[face.end].dx, roofCorners[face.end].dy)
        ..lineTo(roofCorners[face.start].dx, roofCorners[face.start].dy)
        ..close();
      _drawGlossyWallFace(
        canvas,
        facePath,
        baseColor: i == 0 ? wallColor : Color.lerp(wallColor, wallShadow, 0.2)!,
        shadowColor: i == 0
            ? _premiumWallDepth
            : Color.lerp(wallShadow, const Color(0xFF0D1624), 0.22)!,
        highlightShift: i == 0 ? 0.0 : 0.08,
      );
    }

    final roofPath = Path()
      ..moveTo(roofCorners[0].dx, roofCorners[0].dy)
      ..lineTo(roofCorners[1].dx, roofCorners[1].dy)
      ..lineTo(roofCorners[2].dx, roofCorners[2].dy)
      ..lineTo(roofCorners[3].dx, roofCorners[3].dy)
      ..close();

    final wallBandInset = (wallThickness * scale * 0.18).clamp(4.0, 12.0);
    final innerRoofCorners = roofCorners
        .map((point) => _moveToward(point, roofCenter, wallBandInset))
        .toList();
    final innerRoofPath = Path()
      ..moveTo(innerRoofCorners[0].dx, innerRoofCorners[0].dy)
      ..lineTo(innerRoofCorners[1].dx, innerRoofCorners[1].dy)
      ..lineTo(innerRoofCorners[2].dx, innerRoofCorners[2].dy)
      ..lineTo(innerRoofCorners[3].dx, innerRoofCorners[3].dy)
      ..close();

    canvas.drawPath(
      roofPath,
      Paint()..color = _premiumFloorTrim.withValues(alpha: 0.96),
    );
    canvas.drawPath(
      roofPath,
      Paint()
        ..color = _premiumWallLight.withValues(alpha: 0.74)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, scale * 1.25),
    );
    canvas.drawPath(
      innerRoofPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accentColor.withValues(alpha: 0.95),
            baseColor.withValues(alpha: 0.92),
          ],
        ).createShader(innerRoofPath.getBounds()),
    );
    _drawFloorTexture(
      canvas,
      innerRoofPath,
      innerRoofPath.getBounds(),
      baseColor,
      accentColor,
    );
    canvas.drawPath(
      innerRoofPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.12),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.08),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(innerRoofPath.getBounds()),
    );
    canvas.drawPath(
      innerRoofPath,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, scale * 0.9),
    );
    final wallCapPath = Path.combine(
      PathOperation.difference,
      roofPath,
      innerRoofPath,
    );
    canvas.drawPath(
      wallCapPath,
      Paint()..color = _premiumWallLight.withValues(alpha: 0.86),
    );

    final outlinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.1, scale * 1.05);

    canvas.drawPath(roofPath, outlinePaint);
    for (int i = 0; i < floorCorners.length; i++) {
      canvas.drawLine(floorCorners[i], roofCorners[i], outlinePaint);
    }

    final baseOutline = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final floorPath = Path()
      ..moveTo(floorCorners[0].dx, floorCorners[0].dy)
      ..lineTo(floorCorners[1].dx, floorCorners[1].dy)
      ..lineTo(floorCorners[2].dx, floorCorners[2].dy)
      ..lineTo(floorCorners[3].dx, floorCorners[3].dy)
      ..close();
    canvas.drawPath(floorPath, baseOutline);

    final baseInset = (wallThickness * scale * 0.12).clamp(2.0, 8.0);
    final insetFloorCorners = floorCorners
        .map(
          (point) => _moveToward(
            point,
            roofCenter.translate(0, heightOffset),
            baseInset,
          ),
        )
        .toList();
    final insetFloorPath = Path()
      ..moveTo(insetFloorCorners[0].dx, insetFloorCorners[0].dy)
      ..lineTo(insetFloorCorners[1].dx, insetFloorCorners[1].dy)
      ..lineTo(insetFloorCorners[2].dx, insetFloorCorners[2].dy)
      ..lineTo(insetFloorCorners[3].dx, insetFloorCorners[3].dy)
      ..close();
    canvas.drawPath(
      insetFloorPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    if (showStructures) {
      for (final structure in structures.where(
        (s) => _containsStructure(room, s),
      )) {
        _drawStructureMarker(canvas, structure, heightOffset);
      }
    }
  }

  void _drawWallSegment(Canvas canvas, _WallSegment segment) {
    final thickness = math.max(wallThickness, 6.0);
    final isHorizontal = _isHorizontalSegment(segment);
    final openings = _openingsForSegment(segment);

    final rect = isHorizontal
        ? Rect.fromLTRB(
            math.min(segment.start.dx, segment.end.dx),
            segment.start.dy - thickness / 2,
            math.max(segment.start.dx, segment.end.dx),
            segment.start.dy + thickness / 2,
          )
        : Rect.fromLTRB(
            segment.start.dx - thickness / 2,
            math.min(segment.start.dy, segment.end.dy),
            segment.start.dx + thickness / 2,
            math.max(segment.start.dy, segment.end.dy),
          );

    final floorCorners = [
      _iso(Offset(rect.left, rect.top)),
      _iso(Offset(rect.right, rect.top)),
      _iso(Offset(rect.right, rect.bottom)),
      _iso(Offset(rect.left, rect.bottom)),
    ];

    final heightOffset = segment.height3D * _verticalScale + 6;
    final roofCorners = floorCorners
        .map((point) => point.translate(0, -heightOffset))
        .toList();
    final roofCenter = Offset(
      roofCorners.map((point) => point.dx).reduce((a, b) => a + b) /
          roofCorners.length,
      roofCorners.map((point) => point.dy).reduce((a, b) => a + b) /
          roofCorners.length,
    );

    final baseColor = segment.shared
        ? _premiumWallLight
        : const Color(0xFFE9D9C2);
    final sideColor = segment.shared
        ? _premiumWallBase
        : const Color(0xFFB7A38B);

    final faces = [
      _EdgeFace(0, 1, (floorCorners[0].dy + floorCorners[1].dy) / 2),
      _EdgeFace(1, 2, (floorCorners[1].dy + floorCorners[2].dy) / 2),
      _EdgeFace(2, 3, (floorCorners[2].dy + floorCorners[3].dy) / 2),
      _EdgeFace(3, 0, (floorCorners[3].dy + floorCorners[0].dy) / 2),
    ]..sort((a, b) => b.depth.compareTo(a.depth));

    for (int index = 0; index < 2; index++) {
      final face = faces[index];
      final facePath = Path()
        ..moveTo(floorCorners[face.start].dx, floorCorners[face.start].dy)
        ..lineTo(floorCorners[face.end].dx, floorCorners[face.end].dy)
        ..lineTo(roofCorners[face.end].dx, roofCorners[face.end].dy)
        ..lineTo(roofCorners[face.start].dx, roofCorners[face.start].dy)
        ..close();
      _drawGlossyWallFace(
        canvas,
        facePath,
        baseColor: Color.lerp(sideColor, baseColor, index == 0 ? 0.18 : 0.08)!,
        shadowColor: index == 0 ? _premiumWallDepth : const Color(0xFF3E352D),
        highlightShift: index == 0 ? 0.0 : 0.1,
      );

      if (_isLongSideFace(face, isHorizontal)) {
        _drawWallOpenings(
          canvas,
          facePath,
          bottomStart: floorCorners[face.start],
          bottomEnd: floorCorners[face.end],
          topStart: roofCorners[face.start],
          topEnd: roofCorners[face.end],
          openings: openings,
        );
      }
    }

    final roofPath = Path()
      ..moveTo(roofCorners[0].dx, roofCorners[0].dy)
      ..lineTo(roofCorners[1].dx, roofCorners[1].dy)
      ..lineTo(roofCorners[2].dx, roofCorners[2].dy)
      ..lineTo(roofCorners[3].dx, roofCorners[3].dy)
      ..close();
    canvas.drawPath(
      roofPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(baseColor, Colors.white, 0.2)!,
            Color.lerp(baseColor, const Color(0xFFD2C1A9), 0.18)!,
          ],
        ).createShader(roofPath.getBounds()),
    );
    canvas.drawPath(
      roofPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.08),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(roofPath.getBounds()),
    );

    final inset = (wallThickness * scale * 0.1).clamp(1.8, 5.5);
    final innerRoofCorners = roofCorners
        .map((point) => _moveToward(point, roofCenter, inset))
        .toList();
    final innerRoofPath = Path()
      ..moveTo(innerRoofCorners[0].dx, innerRoofCorners[0].dy)
      ..lineTo(innerRoofCorners[1].dx, innerRoofCorners[1].dy)
      ..lineTo(innerRoofCorners[2].dx, innerRoofCorners[2].dy)
      ..lineTo(innerRoofCorners[3].dx, innerRoofCorners[3].dy)
      ..close();
    canvas.drawPath(
      innerRoofPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.drawPath(
      roofPath,
      Paint()
        ..color = _premiumWallLight.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    for (int i = 0; i < floorCorners.length; i++) {
      canvas.drawLine(
        floorCorners[i],
        roofCorners[i],
        Paint()
          ..color = Colors.white.withValues(alpha: 0.2)
          ..strokeWidth = 1,
      );
    }
  }

  void _drawRoomIcon(
    Canvas canvas,
    RoomModel room,
    Offset roofCenter,
    double heightOffset,
  ) {
    final center = Offset(
      roofCenter.dx - 14,
      roofCenter.dy + heightOffset * 0.03 + 7,
    );
    final badgeRect = Rect.fromCenter(center: center, width: 16, height: 16);
    final badge = RRect.fromRectAndRadius(badgeRect, const Radius.circular(8));
    final accentColor = _roomAccent(room);
    canvas.drawShadow(
      Path()..addRRect(badge),
      Colors.black.withValues(alpha: 0.35),
      8,
      false,
    );
    canvas.drawRRect(
      badge,
      Paint()..color = const Color(0xFF112032).withValues(alpha: 0.9),
    );
    canvas.drawRRect(
      badge,
      Paint()
        ..color = accentColor.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final icon = _roomIcon(room.type);
    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 10,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: accentColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    iconPainter.paint(
      canvas,
      Offset(
        badgeRect.center.dx - iconPainter.width / 2,
        badgeRect.center.dy - iconPainter.height / 2,
      ),
    );
  }

  void _drawStructureMarker(
    Canvas canvas,
    StructureModel structure,
    double heightOffset,
  ) {
    if (structure.type != StructureType.pillar) {
      return;
    }

    final markerCenter = _iso(
      Offset(
        structure.x + structure.width / 2,
        structure.y + structure.height / 2,
      ),
    ).translate(0, -heightOffset + 4);

    switch (structure.type) {
      case StructureType.door:
      case StructureType.window:
        return;
      case StructureType.pillar:
        canvas.drawCircle(
          markerCenter.translate(0, 2),
          7.5,
          Paint()..color = Colors.black.withValues(alpha: 0.18),
        );
        canvas.drawCircle(
          markerCenter,
          7,
          Paint()..color = const Color(0xFFD3D7DD),
        );
        canvas.drawCircle(
          markerCenter,
          3,
          Paint()..color = const Color(0xFF798696),
        );
    }
  }

  Rect? _drawRoomLabel(
    Canvas canvas,
    RoomModel room,
    List<Offset> roofCorners,
    List<Rect> occupiedLabels,
  ) {
    final label = _shortRoomLabel(room);
    final accentColor = _roomAccent(room);

    final center = Offset(
      roofCorners.map((point) => point.dx).reduce((a, b) => a + b) /
          roofCorners.length,
      roofCorners.map((point) => point.dy).reduce((a, b) => a + b) /
          roofCorners.length,
    ).translate(16, 8);

    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: const Color(0xFF0F1824),
          fontSize: (8.8 * scale).clamp(8.2, 10.2),
          fontWeight: FontWeight.w800,
        ),
      ),
      maxLines: 1,
      ellipsis: '...',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(room.width * scale * 0.58, 52));

    if (room.width * room.height * scale < 2800) {
      return null;
    }

    final backgroundRect = Rect.fromCenter(
      center: center,
      width: textPainter.width + 13,
      height: textPainter.height + 6,
    );
    if (occupiedLabels.any(
      (rect) => rect.overlaps(backgroundRect.inflate(4)),
    )) {
      return null;
    }
    final background = RRect.fromRectAndRadius(
      backgroundRect,
      const Radius.circular(10),
    );

    canvas.drawRRect(
      background,
      Paint()..color = const Color(0xFFFFFBF1).withValues(alpha: 0.96),
    );
    canvas.drawRRect(
      background,
      Paint()
        ..color = accentColor.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawRRect(
      background,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white.withValues(alpha: 0.22), Colors.transparent],
        ).createShader(backgroundRect),
    );

    textPainter.paint(
      canvas,
      Offset(
        backgroundRect.center.dx - textPainter.width / 2,
        backgroundRect.center.dy - textPainter.height / 2,
      ),
    );
    return backgroundRect;
  }

  @override
  bool shouldRepaint(covariant Iso3DPainter oldDelegate) {
    return oldDelegate.rooms != rooms ||
        oldDelegate.structures != structures ||
        oldDelegate.rotation != rotation ||
        oldDelegate.scale != scale ||
        oldDelegate.pan != pan ||
        oldDelegate.wallThickness != wallThickness ||
        oldDelegate.showLabels != showLabels ||
        oldDelegate.showStructures != showStructures ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.showRoomIcons != showRoomIcons;
  }
}

class _SceneBounds {
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;

  const _SceneBounds({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });
}

class _EdgeFace {
  final int start;
  final int end;
  final double depth;

  const _EdgeFace(this.start, this.end, this.depth);
}

class _WallSegment {
  final Offset start;
  final Offset end;
  final int floor;
  double height3D;
  bool shared;

  _WallSegment({
    required this.start,
    required this.end,
    required this.height3D,
    required this.floor,
  }) : shared = false;
}

class _WallOpening {
  final StructureType type;
  final double startT;
  final double endT;
  final double bottomRatio;
  final double topRatio;

  const _WallOpening({
    required this.type,
    required this.startT,
    required this.endT,
    required this.bottomRatio,
    required this.topRatio,
  });
}

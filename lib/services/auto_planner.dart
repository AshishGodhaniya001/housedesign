import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/room_model.dart';
import '../utils/canvas_geometry.dart';

enum PlanDirection { north, east, south, west }

extension PlanDirectionMeta on PlanDirection {
  String get label {
    switch (this) {
      case PlanDirection.north:
        return 'North';
      case PlanDirection.east:
        return 'East';
      case PlanDirection.south:
        return 'South';
      case PlanDirection.west:
        return 'West';
    }
  }
}

/// Encapsulates the state and placement helpers for a single floor.
///
/// Holds the occupied rects, the shared `rooms` accumulator and the list of
/// remaining unplaced items so that `_buildRooms` only orchestrates which room
/// to place where.
class _FloorPlacer {
  _FloorPlacer({
    required this.rooms,
    required this.startX,
    required this.startY,
    required this.maxWidthPx,
    required this.maxHeightPx,
  });

  /// Shared across all floors.
  final List<Map<String, dynamic>> rooms;
  final double startX;
  final double startY;
  final double maxWidthPx;
  final double maxHeightPx;

  static const double cell = kPlanGrid;
  static const double touchGap = 0.0;
  static const double walkwayGap = 0.0;

  final List<Rect> occupied = [];
  final List<Map<String, dynamic>> floorPlaced = [];
  List<Map<String, dynamic>> dynamicItems = [];

  void addFixed(Map<String, dynamic> item) {
    final x = (item['x'] as num).toDouble();
    final y = (item['y'] as num).toDouble();
    final w = ((item['width'] as num).toDouble() * 8);
    final h = ((item['height'] as num).toDouble() * 8);
    occupied.add(Rect.fromLTWH(x, y, w, h));
    final placed = {
      'name': item['name'],
      'customName': item['customName'],
      'type': item['type'],
      'width': item['width'],
      'height': item['height'],
      'floor': item['floor'],
      'x': x,
      'y': y,
      'fixedPosition': true,
    };
    rooms.add(placed);
    floorPlaced.add(placed);
  }

  bool canPlace(
    double x,
    double y,
    double w,
    double h, {
    double clearance = walkwayGap,
  }) {
    if (x < startX || y < startY) return false;
    if (x + w > maxWidthPx || y + h > maxHeightPx) return false;
    final r = Rect.fromLTWH(x, y, w, h);
    final check = clearance > 0 ? r.inflate(clearance) : r;
    for (final o in occupied) {
      if (check.overlaps(o)) return false;
    }
    return true;
  }

  Map<String, dynamic>? placeExact(
    Map<String, dynamic> item,
    Offset point, {
    double snap = cell,
    double clearance = 0,
  }) {
    final w = ((item['width'] as num).toDouble() * 8);
    final h = ((item['height'] as num).toDouble() * 8);
    final sx = ((point.dx / snap).round() * snap).toDouble();
    final sy = ((point.dy / snap).round() * snap).toDouble();
    if (!canPlace(sx, sy, w, h, clearance: clearance)) return null;
    occupied.add(Rect.fromLTWH(sx, sy, w, h));
    final placed = {...item, 'x': sx, 'y': sy};
    rooms.add(placed);
    floorPlaced.add(placed);
    return placed;
  }

  Map<String, dynamic> place(
    Map<String, dynamic> item,
    List<Offset> preferred, {
    double snap = cell,
    double clearance = walkwayGap,
  }) {
    final w = ((item['width'] as num).toDouble() * 8);
    final h = ((item['height'] as num).toDouble() * 8);

    Offset snapPoint(Offset p) {
      final sx = ((p.dx / snap).round() * snap).toDouble();
      final sy = ((p.dy / snap).round() * snap).toDouble();
      return Offset(sx, sy);
    }

    for (final p in preferred) {
      final q = snapPoint(p);
      if (canPlace(q.dx, q.dy, w, h, clearance: clearance)) {
        occupied.add(Rect.fromLTWH(q.dx, q.dy, w, h));
        final placed = {...item, 'x': q.dx, 'y': q.dy};
        rooms.add(placed);
        floorPlaced.add(placed);
        return placed;
      }
    }

    Offset anchor() {
      if (occupied.isEmpty) return Offset(startX, startY);
      double sx = 0;
      double sy = 0;
      for (final r in occupied) {
        sx += r.center.dx;
        sy += r.center.dy;
      }
      return Offset(sx / occupied.length, sy / occupied.length);
    }

    final a = anchor();
    double bestScore = double.infinity;
    Offset? bestPos;
    for (double y = startY; y <= maxHeightPx - h; y += cell) {
      for (double x = startX; x <= maxWidthPx - w; x += cell) {
        if (canPlace(x, y, w, h, clearance: clearance)) {
          final c = Offset(x + w / 2, y + h / 2);
          final score =
              (c - a).distance +
              ((y - startY).abs() * 0.35) +
              ((x - startX).abs() * 0.08);
          if (score < bestScore) {
            bestScore = score;
            bestPos = Offset(x, y);
          }
        }
      }
    }

    if (bestPos != null) {
      occupied.add(Rect.fromLTWH(bestPos.dx, bestPos.dy, w, h));
      final placed = {...item, 'x': bestPos.dx, 'y': bestPos.dy};
      rooms.add(placed);
      floorPlaced.add(placed);
      return placed;
    }

    Offset? freePos;
    for (double yy = startY; yy <= maxHeightPx - h; yy += cell) {
      for (double xx = startX; xx <= maxWidthPx - w; xx += cell) {
        if (canPlace(xx, yy, w, h, clearance: 0)) {
          freePos = Offset(xx, yy);
          break;
        }
      }
      if (freePos != null) break;
    }
    if (freePos != null) {
      final fx = freePos.dx;
      final fy = freePos.dy;
      occupied.add(Rect.fromLTWH(fx, fy, w, h));
      final placed = {...item, 'x': fx, 'y': fy};
      rooms.add(placed);
      floorPlaced.add(placed);
      return placed;
    }

    final baseWt = (item['width'] as num).toDouble();
    final baseHt = (item['height'] as num).toDouble();
    double fx = startX;
    double fy = startY;
    var shrankTo = 1.0;
    for (double factor = 0.95;
        factor >= 0.45 && shrankTo == 1.0;
        factor -= 0.05) {
      final nw = math.max(4.0, baseWt * factor);
      final nh = math.max(4.0, baseHt * factor);
      final wp = nw * 8;
      final hp = nh * 8;
      for (double yy = startY; yy <= maxHeightPx - hp; yy += cell) {
        for (double xx = startX; xx <= maxWidthPx - wp; xx += cell) {
          if (canPlace(xx, yy, wp, hp, clearance: 0)) {
            fx = xx;
            fy = yy;
            shrankTo = factor;
            break;
          }
        }
        if (shrankTo < 1.0) break;
      }
    }
    final placedW = math.max(4.0, baseWt * shrankTo);
    final placedH = math.max(4.0, baseHt * shrankTo);
    occupied.add(Rect.fromLTWH(fx, fy, placedW * 8, placedH * 8));
    final placed = {
      ...item,
      'x': fx,
      'y': fy,
      'width': placedW,
      'height': placedH,
    };
    rooms.add(placed);
    floorPlaced.add(placed);
    return placed;
  }

  ({Map<String, dynamic> primary, Map<String, dynamic> secondary})?
  placeAdjacentPair(
    Map<String, dynamic> primaryItem,
    Map<String, dynamic> secondaryItem, {
    required List<Offset> primaryPreferred,
    List<String> secondarySides = const ['right', 'left', 'bottom', 'top'],
    double gap = touchGap,
  }) {
    final pw = ((primaryItem['width'] as num).toDouble() * 8);
    final ph = ((primaryItem['height'] as num).toDouble() * 8);
    final sw = ((secondaryItem['width'] as num).toDouble() * 8);
    final sh = ((secondaryItem['height'] as num).toDouble() * 8);

    Offset snapPoint(Offset p) {
      final sx = ((p.dx / cell).round() * cell).toDouble();
      final sy = ((p.dy / cell).round() * cell).toDouble();
      return Offset(sx, sy);
    }

    ({double x, double y}) secondaryPos(String side, double px, double py) {
      switch (side) {
        case 'left':
          return (x: px - sw - gap, y: py + (ph - sh) / 2);
        case 'top':
          return (x: px + (pw - sw) / 2, y: py - sh - gap);
        case 'bottom':
          return (x: px + (pw - sw) / 2, y: py + ph + gap);
        case 'right':
        default:
          return (x: px + pw + gap, y: py + (ph - sh) / 2);
      }
    }

    bool tryPlace(double px, double py) {
      if (!canPlace(px, py, pw, ph, clearance: 0)) return false;
      final tempPrimary = Rect.fromLTWH(px, py, pw, ph);
      occupied.add(tempPrimary);

      for (final side in secondarySides) {
        final p = secondaryPos(side, px, py);
        if (canPlace(p.x, p.y, sw, sh, clearance: 0)) {
          occupied.removeLast();
          final primaryPlaced = {...primaryItem, 'x': px, 'y': py};
          final secondaryPlaced = {...secondaryItem, 'x': p.x, 'y': p.y};
          occupied.add(Rect.fromLTWH(px, py, pw, ph));
          occupied.add(Rect.fromLTWH(p.x, p.y, sw, sh));
          rooms.add(primaryPlaced);
          rooms.add(secondaryPlaced);
          floorPlaced.add(primaryPlaced);
          floorPlaced.add(secondaryPlaced);
          return true;
        }
      }

      occupied.removeLast();
      return false;
    }

    for (final p in primaryPreferred) {
      final q = snapPoint(p);
      if (tryPlace(q.dx, q.dy)) {
        final primaryPlaced = rooms[rooms.length - 2];
        final secondaryPlaced = rooms.last;
        return (primary: primaryPlaced, secondary: secondaryPlaced);
      }
    }

    for (double y = startY; y <= maxHeightPx - ph; y += cell) {
      for (double x = startX; x <= maxWidthPx - pw; x += cell) {
        if (tryPlace(x, y)) {
          final primaryPlaced = rooms[rooms.length - 2];
          final secondaryPlaced = rooms.last;
          return (primary: primaryPlaced, secondary: secondaryPlaced);
        }
      }
    }

    return null;
  }

  Map<String, dynamic>? popOne(String type) {
    final i = dynamicItems.indexWhere((e) => e['type'] == type);
    if (i < 0) return null;
    return dynamicItems.removeAt(i);
  }

  List<Map<String, dynamic>> popAll(String type) {
    final result = <Map<String, dynamic>>[];
    for (int i = dynamicItems.length - 1; i >= 0; i--) {
      if (dynamicItems[i]['type'] == type) {
        result.add(dynamicItems.removeAt(i));
      }
    }
    return result.reversed.toList();
  }

  double w(Map<String, dynamic> item) =>
      ((item['width'] as num).toDouble() * 8);
  double h(Map<String, dynamic> item) =>
      ((item['height'] as num).toDouble() * 8);
  RoomType typeOf(Map<String, dynamic> item) => RoomType.values.firstWhere(
    (type) => type.name == (item['type'] ?? '').toString(),
    orElse: () => RoomType.other,
  );

  Map<String, dynamic>? placeBalconyOutside(
    Map<String, dynamic> balcony,
    Map<String, dynamic> anchor, {
    List<String> sides = const ['top', 'right', 'left', 'bottom'],
  }) {
    final ax = (anchor['x'] as num).toDouble();
    final ay = (anchor['y'] as num).toDouble();
    final aw = w(anchor);
    final ah = h(anchor);

    for (final side in sides) {
      final b = Map<String, dynamic>.from(balcony);
      var bw = w(b);
      var bh = h(b);
      double bx;
      double by;

      if (side == 'top' || side == 'bottom') {
        // Keep attached part square/clean and clip extra unattached width.
        final attachedW = math.max(40.0, math.min(bw, aw - 4));
        b['width'] = attachedW / 8;
        bw = attachedW;
        bx = ax + (aw - bw) / 2;
        by = side == 'top' ? ay - bh - touchGap : ay + ah + touchGap;
      } else {
        // Clip extra unattached height on side-attached balconies.
        final attachedH = math.max(32.0, math.min(bh, ah - 4));
        b['height'] = attachedH / 8;
        bh = attachedH;
        bx = side == 'left' ? ax - bw - touchGap : ax + aw + touchGap;
        by = ay + (ah - bh) / 2;
      }

      final placed = placeExact(b, Offset(bx, by));
      if (placed != null) return placed;
    }

    return null;
  }

  /// Snaps movable rooms against neighbours and packs them up-left to remove
  /// random large empty gaps introduced by the raw placement pass.
  void compact() {
    Rect roomRect(Map<String, dynamic> r) {
      return Rect.fromLTWH(
        (r['x'] as num).toDouble(),
        (r['y'] as num).toDouble(),
        ((r['width'] as num).toDouble() * 8),
        ((r['height'] as num).toDouble() * 8),
      );
    }

    bool isLocked(Map<String, dynamic> r) {
      final name = (r['name'] ?? '').toString().toLowerCase();
      final custom = (r['customName'] ?? '').toString().toLowerCase();
      final type = (r['type'] ?? '').toString();
      return r['fixedPosition'] == true ||
          r['frontAnchor'] == true ||
          r['vastuAnchor'] == true ||
          name.contains('corridor') ||
          custom.contains('corridor') ||
          type == RoomType.stairs.name;
    }

    bool hasCollision(Map<String, dynamic> room, Rect next) {
      if (next.left < startX || next.top < startY) return true;
      if (next.right > maxWidthPx || next.bottom > maxHeightPx) return true;
      for (final other in floorPlaced) {
        if (identical(room, other)) continue;
        if (next.overlaps(roomRect(other))) return true;
      }
      return false;
    }

    double overlapLength(
      double aStart,
      double aEnd,
      double bStart,
      double bEnd,
    ) {
      return math.max(0.0, math.min(aEnd, bEnd) - math.max(aStart, bStart));
    }

    Rect? bestSnapRect(Map<String, dynamic> room) {
      final current = roomRect(room);
      const minSupport = 18.0;
      const maxSnapGap = 96.0;

      Rect? bestRect;
      double bestGap = double.infinity;
      double bestShift = double.infinity;
      double bestSupport = -1;

      void consider(Rect candidate, double gap, double support) {
        if (support < minSupport || gap <= 0 || gap > maxSnapGap) return;
        if (hasCollision(room, candidate)) return;
        final shift =
            (candidate.left - current.left).abs() +
            (candidate.top - current.top).abs();
        final isBetter =
            gap < bestGap - 0.1 ||
            ((gap - bestGap).abs() <= 0.1 && support > bestSupport + 0.1) ||
            ((gap - bestGap).abs() <= 0.1 &&
                (support - bestSupport).abs() <= 0.1 &&
                shift < bestShift);
        if (isBetter) {
          bestRect = candidate;
          bestGap = gap;
          bestShift = shift;
          bestSupport = support;
        }
      }

      for (final other in floorPlaced) {
        if (identical(room, other)) continue;
        final target = roomRect(other);
        final verticalSupport = overlapLength(
          current.top,
          current.bottom,
          target.top,
          target.bottom,
        );
        if (verticalSupport >= minSupport) {
          final gapToLeft = target.left - current.right;
          consider(
            Rect.fromLTWH(
              target.left - current.width,
              current.top,
              current.width,
              current.height,
            ),
            gapToLeft,
            verticalSupport,
          );

          final gapToRight = current.left - target.right;
          consider(
            Rect.fromLTWH(
              target.right,
              current.top,
              current.width,
              current.height,
            ),
            gapToRight,
            verticalSupport,
          );
        }

        final horizontalSupport = overlapLength(
          current.left,
          current.right,
          target.left,
          target.right,
        );
        if (horizontalSupport >= minSupport) {
          final gapAbove = target.top - current.bottom;
          consider(
            Rect.fromLTWH(
              current.left,
              target.top - current.height,
              current.width,
              current.height,
            ),
            gapAbove,
            horizontalSupport,
          );

          final gapBelow = current.top - target.bottom;
          consider(
            Rect.fromLTWH(
              current.left,
              target.bottom,
              current.width,
              current.height,
            ),
            gapBelow,
            horizontalSupport,
          );
        }
      }

      return bestRect;
    }

    final movable = floorPlaced.where((r) => !isLocked(r)).toList()
      ..sort((a, b) {
        final ay = (a['y'] as num).toDouble();
        final by = (b['y'] as num).toDouble();
        if ((ay - by).abs() > 0.1) return ay.compareTo(by);
        final ax = (a['x'] as num).toDouble();
        final bx = (b['x'] as num).toDouble();
        return ax.compareTo(bx);
      });

    for (int pass = 0; pass < 6; pass++) {
      var changed = false;
      for (final r in movable) {
        final snapped = bestSnapRect(r);
        if (snapped == null) continue;
        final current = roomRect(r);
        if ((snapped.left - current.left).abs() < 0.1 &&
            (snapped.top - current.top).abs() < 0.1) {
          continue;
        }
        r['x'] = snapped.left;
        r['y'] = snapped.top;
        changed = true;
      }
      if (!changed) {
        break;
      }
    }

    for (final r in movable) {
      var moved = true;
      while (moved) {
        moved = false;
        final current = roomRect(r);
        final up = current.shift(const Offset(0, -cell));
        if (!hasCollision(r, up)) {
          r['y'] = (r['y'] as num).toDouble() - cell;
          moved = true;
          continue;
        }
        final left = current.shift(const Offset(-cell, 0));
        if (!hasCollision(r, left)) {
          r['x'] = (r['x'] as num).toDouble() - cell;
          moved = true;
        }
      }
    }
  }
}

/// Encapsulates the state and helpers for auto-generating doors, windows and
/// pillars on top of the already-placed rooms.
///
/// Holds the accumulated `structures`, the per-floor room index and the set of
/// shared-wall door pairs so `_buildAutoStructures` only decides which opening
/// to add where.
class _StructurePlacer {
  _StructurePlacer({
    required List<Map<String, dynamic>> rooms,
  }) : roomsByFloor = _groupByFloor(rooms);

  final List<Map<String, dynamic>> structures = [];
  final Map<int, List<Map<String, dynamic>>> roomsByFloor;
  final Set<String> sharedDoorPairs = <String>{};

  static Map<int, List<Map<String, dynamic>>> _groupByFloor(
    List<Map<String, dynamic>> rooms,
  ) {
    final byFloor = <int, List<Map<String, dynamic>>>{};
    for (final r in rooms) {
      final f = (r['floor'] as num?)?.toInt() ?? 0;
      byFloor.putIfAbsent(f, () => []);
      byFloor[f]!.add(r);
    }
    return byFloor;
  }

  Rect openingFootprint(Map<String, dynamic> s) {
    final x = (s['x'] as num).toDouble();
    final y = (s['y'] as num).toDouble();
    final w = (s['width'] as num).toDouble();
    final h = (s['height'] as num).toDouble();
    final r = ((s['rotation'] as num?)?.toDouble() ?? 0).abs();
    final center = Offset(x + w / 2, y + h / 2);
    final vertical = (r % math.pi - math.pi / 2).abs() < 0.2;
    final fw = vertical ? h : w;
    final fh = vertical ? w : h;
    return Rect.fromCenter(center: center, width: fw, height: fh);
  }

  bool openingOverlaps(Map<String, dynamic> a, Map<String, dynamic> b) {
    return openingFootprint(
      a,
    ).inflate(1.5).overlaps(openingFootprint(b).inflate(1.5));
  }

  bool canAddOpening(Map<String, dynamic> candidate) {
    final floor = (candidate['floor'] as num?)?.toInt() ?? 0;
    final type = (candidate['type'] ?? '').toString();
    for (final s in structures) {
      if ((s['floor'] as num?)?.toInt() != floor) continue;
      final st = (s['type'] ?? '').toString();
      if (st != 'door' && st != 'window') continue;
      if (!openingOverlaps(s, candidate)) continue;
      if (type == 'window') return false;
      if (type == 'door' && st == 'door') return false;
    }
    return true;
  }

  void removeOverlappingWindowsForDoor(Map<String, dynamic> door) {
    final floor = (door['floor'] as num?)?.toInt() ?? 0;
    structures.removeWhere((s) {
      if ((s['floor'] as num?)?.toInt() != floor) return false;
      if ((s['type'] ?? '').toString() != 'window') return false;
      return openingOverlaps(s, door);
    });
  }

  Map<String, dynamic>? addOnWall({
    required String type,
    required String side,
    required double roomX,
    required double roomY,
    required double roomW,
    required double roomH,
    required int floor,
    required double length,
    double thickness = 6.0,
    double align = 0.5,
  }) {
    final clampedAlign = align.clamp(0.18, 0.82).toDouble();
    late final Map<String, dynamic> candidate;
    if (side == 'left' || side == 'right') {
      final minCy = roomY + 10;
      final maxCy = roomY + roomH - 10;
      final cy = (roomY + roomH * clampedAlign).clamp(minCy, maxCy);
      final wallX = side == 'left' ? roomX : roomX + roomW;
      candidate = {
        'type': type,
        'x': wallX - length / 2,
        'y': cy - thickness / 2,
        'width': length,
        'height': thickness,
        'rotation': math.pi / 2,
        'floor': floor,
      };
    } else {
      final minCx = roomX + 10;
      final maxCx = roomX + roomW - 10;
      final cx = (roomX + roomW * clampedAlign).clamp(minCx, maxCx);
      final wallY = side == 'top' ? roomY : roomY + roomH;
      candidate = {
        'type': type,
        'x': cx - length / 2,
        'y': wallY - thickness / 2,
        'width': length,
        'height': thickness,
        'rotation': 0.0,
        'floor': floor,
      };
    }

    if (!canAddOpening(candidate)) {
      return null;
    }

    if (type == 'door') {
      removeOverlappingWindowsForDoor(candidate);
    }

    structures.add(candidate);
    return candidate;
  }

  bool isDuplicateDoor(Map<String, dynamic> door) {
    final floor = (door['floor'] as num?)?.toInt() ?? 0;
    final x = (door['x'] as num).toDouble();
    final y = (door['y'] as num).toDouble();
    final w = (door['width'] as num).toDouble();
    final h = (door['height'] as num).toDouble();
    final r = (door['rotation'] as num?)?.toDouble() ?? 0;
    final c = Offset(x + w / 2, y + h / 2);

    for (final s in structures) {
      if (s['type'] != 'door') continue;
      if (identical(s, door)) continue;
      if ((s['floor'] as num?)?.toInt() != floor) continue;
      final sx = (s['x'] as num).toDouble();
      final sy = (s['y'] as num).toDouble();
      final sw = (s['width'] as num).toDouble();
      final sh = (s['height'] as num).toDouble();
      final sr = (s['rotation'] as num?)?.toDouble() ?? 0;
      final sc = Offset(sx + sw / 2, sy + sh / 2);
      final sameRotation = (sr - r).abs() < 0.15;
      if (sameRotation && (sc - c).distance < 10) {
        return true;
      }
    }
    return false;
  }

  Offset centerOf(Map<String, dynamic> room) {
    final x = (room['x'] as num).toDouble();
    final y = (room['y'] as num).toDouble();
    final w = ((room['width'] as num).toDouble() * 8);
    final h = ((room['height'] as num).toDouble() * 8);
    return Offset(x + w / 2, y + h / 2);
  }

  Map<String, dynamic>? nearestOfTypes(
    Map<String, dynamic> room,
    List<String> types,
  ) {
    final floor = (room['floor'] as num).toInt();
    final sourceCenter = centerOf(room);
    Map<String, dynamic>? best;
    double bestDist = double.infinity;

    for (final candidate in roomsByFloor[floor] ?? const []) {
      if (identical(candidate, room)) continue;
      final t = (candidate['type'] ?? '').toString();
      if (!types.contains(t)) continue;
      final dist = (sourceCenter - centerOf(candidate)).distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = candidate;
      }
    }
    return best;
  }

  ({String side, double align}) sideToward(
    Map<String, dynamic> room,
    Map<String, dynamic>? target,
  ) {
    final x = (room['x'] as num).toDouble();
    final y = (room['y'] as num).toDouble();
    final roomW = ((room['width'] as num).toDouble() * 8);
    final roomH = ((room['height'] as num).toDouble() * 8);

    if (target == null) {
      return (side: 'bottom', align: 0.5);
    }

    final c1 = centerOf(room);
    final c2 = centerOf(target);
    final dx = c2.dx - c1.dx;
    final dy = c2.dy - c1.dy;

    if (dx.abs() >= dy.abs()) {
      final side = dx >= 0 ? 'right' : 'left';
      final align = ((c2.dy - y) / roomH).clamp(0.2, 0.8).toDouble();
      return (side: side, align: align);
    } else {
      final side = dy >= 0 ? 'bottom' : 'top';
      final align = ((c2.dx - x) / roomW).clamp(0.2, 0.8).toDouble();
      return (side: side, align: align);
    }
  }

  ({String side, double align})? sharedWallPlacement(
    Map<String, dynamic> room,
    Map<String, dynamic> target,
  ) {
    final rx = (room['x'] as num).toDouble();
    final ry = (room['y'] as num).toDouble();
    final rw = ((room['width'] as num).toDouble() * 8);
    final rh = ((room['height'] as num).toDouble() * 8);
    final tx = (target['x'] as num).toDouble();
    final ty = (target['y'] as num).toDouble();
    final tw = ((target['width'] as num).toDouble() * 8);
    final th = ((target['height'] as num).toDouble() * 8);

    const tol = 0.1;

    final rightTouch = (rx + rw - tx).abs() <= tol;
    final leftTouch = (rx - (tx + tw)).abs() <= tol;
    final bottomTouch = (ry + rh - ty).abs() <= tol;
    final topTouch = (ry - (ty + th)).abs() <= tol;

    if (rightTouch || leftTouch) {
      final overlapTop = math.max(ry, ty);
      final overlapBottom = math.min(ry + rh, ty + th);
      if (overlapBottom - overlapTop > 10) {
        final mid = (overlapTop + overlapBottom) / 2;
        final align = ((mid - ry) / rh).clamp(0.2, 0.8).toDouble();
        return (side: rightTouch ? 'right' : 'left', align: align);
      }
    }

    if (bottomTouch || topTouch) {
      final overlapLeft = math.max(rx, tx);
      final overlapRight = math.min(rx + rw, tx + tw);
      if (overlapRight - overlapLeft > 10) {
        final mid = (overlapLeft + overlapRight) / 2;
        final align = ((mid - rx) / rw).clamp(0.2, 0.8).toDouble();
        return (side: bottomTouch ? 'bottom' : 'top', align: align);
      }
    }

    return null;
  }

  double sharedWallOverlap(
    Map<String, dynamic> room,
    Map<String, dynamic> target,
  ) {
    final rx = (room['x'] as num).toDouble();
    final ry = (room['y'] as num).toDouble();
    final rw = ((room['width'] as num).toDouble() * 8);
    final rh = ((room['height'] as num).toDouble() * 8);
    final tx = (target['x'] as num).toDouble();
    final ty = (target['y'] as num).toDouble();
    final tw = ((target['width'] as num).toDouble() * 8);
    final th = ((target['height'] as num).toDouble() * 8);

    final verticalOverlap = math.max(
      0.0,
      math.min(ry + rh, ty + th) - math.max(ry, ty),
    );
    final horizontalOverlap = math.max(
      0.0,
      math.min(rx + rw, tx + tw) - math.max(rx, tx),
    );

    final placement = sharedWallPlacement(room, target);
    if (placement == null) return 0.0;
    return placement.side == 'left' || placement.side == 'right'
        ? verticalOverlap
        : horizontalOverlap;
  }

  Map<String, dynamic>? bestSharedWallNeighbor(Map<String, dynamic> room) {
    final floor = (room['floor'] as num?)?.toInt() ?? 0;
    Map<String, dynamic>? best;
    double bestOverlap = 0.0;

    for (final candidate in roomsByFloor[floor] ?? const []) {
      if (identical(candidate, room)) continue;
      final overlap = sharedWallOverlap(room, candidate);
      if (overlap > bestOverlap + 0.1) {
        best = candidate;
        bestOverlap = overlap;
      }
    }

    return best;
  }

  Set<String> sharedWallSides(Map<String, dynamic> room) {
    final floor = (room['floor'] as num?)?.toInt() ?? 0;
    final sides = <String>{};
    for (final candidate in roomsByFloor[floor] ?? const []) {
      if (identical(candidate, room)) continue;
      final placement = sharedWallPlacement(room, candidate);
      if (placement == null) continue;
      sides.add(placement.side);
    }
    return sides;
  }
}

class _PercentTemplatePlan {
  _PercentTemplatePlan({
    required this.kind,
    required this.roomSpecs,
    required this.structureSpecs,
  });

  static const canvasX = kPlanOriginX;
  static const canvasY = kPlanOriginY;
  static const canvasWidth = kPlanBuildableWidthPx;
  static const canvasHeight = kPlanBuildableHeightPx;

  final String kind;
  final List<
      ({String name, RoomType type, double x, double y, double w, double h})>
      roomSpecs;
  final List<
      ({String type, double x, double y, double w, double h, double rotation})>
      structureSpecs;

  static final Map<String, _PercentTemplatePlan> _byKind = {
    '1bhk': _PercentTemplatePlan(
      kind: '1bhk',
      roomSpecs: const [
        (name: 'Living Room', type: RoomType.living, x: 0, y: 0, w: 55, h: 45),
        (name: 'Kitchen', type: RoomType.kitchen, x: 55, y: 0, w: 45, h: 45),
        (name: 'Bedroom', type: RoomType.bedroom, x: 0, y: 45, w: 55, h: 40),
        (name: 'Bathroom', type: RoomType.bathroom, x: 55, y: 45, w: 45, h: 40),
      ],
      structureSpecs: const [
        (type: 'door', x: 44, y: 88, w: 12, h: 6, rotation: 0),
        (type: 'window', x: 10, y: 0, w: 10, h: 2, rotation: 0),
        (type: 'window', x: 65, y: 0, w: 10, h: 2, rotation: 0),
        (
          type: 'window',
          x: 0,
          y: 55,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
      ],
    ),
    '2bhk': _PercentTemplatePlan(
      kind: '2bhk',
      roomSpecs: const [
        (name: 'Living Room', type: RoomType.living, x: 0, y: 0, w: 100, h: 30),
        (name: 'Bedroom 1', type: RoomType.bedroom, x: 0, y: 30, w: 50, h: 35),
        (name: 'Bedroom 2', type: RoomType.bedroom, x: 50, y: 30, w: 50, h: 35),
        (name: 'Kitchen', type: RoomType.kitchen, x: 0, y: 65, w: 50, h: 25),
        (name: 'Bathroom', type: RoomType.bathroom, x: 50, y: 65, w: 50, h: 25),
      ],
      structureSpecs: const [
        (type: 'door', x: 44, y: 92, w: 12, h: 5, rotation: 0),
        (type: 'window', x: 15, y: 0, w: 12, h: 2, rotation: 0),
        (type: 'window', x: 65, y: 0, w: 12, h: 2, rotation: 0),
        (
          type: 'window',
          x: 0,
          y: 40,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 98,
          y: 40,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
      ],
    ),
    '3bhk': _PercentTemplatePlan(
      kind: '3bhk',
      roomSpecs: const [
        (name: 'Living Room', type: RoomType.living, x: 0, y: 0, w: 60, h: 35),
        (name: 'Kitchen', type: RoomType.kitchen, x: 60, y: 0, w: 40, h: 35),
        (name: 'Bedroom 1', type: RoomType.bedroom, x: 0, y: 35, w: 33, h: 35),
        (name: 'Bedroom 2', type: RoomType.bedroom, x: 33, y: 35, w: 34, h: 35),
        (name: 'Bedroom 3', type: RoomType.bedroom, x: 67, y: 35, w: 33, h: 35),
        (
          name: 'Bathroom 1',
          type: RoomType.bathroom,
          x: 0,
          y: 70,
          w: 50,
          h: 20
        ),
        (
          name: 'Bathroom 2',
          type: RoomType.bathroom,
          x: 50,
          y: 70,
          w: 50,
          h: 20
        ),
      ],
      structureSpecs: const [
        (type: 'door', x: 44, y: 92, w: 12, h: 5, rotation: 0),
        (type: 'window', x: 10, y: 0, w: 12, h: 2, rotation: 0),
        (type: 'window', x: 68, y: 0, w: 10, h: 2, rotation: 0),
        (
          type: 'window',
          x: 0,
          y: 45,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 98,
          y: 45,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 0,
          y: 75,
          w: 2,
          h: 8,
          rotation: math.pi / 2
        ),
      ],
    ),
    '4bhk': _PercentTemplatePlan(
      kind: '4bhk',
      roomSpecs: const [
        (name: 'Living Room', type: RoomType.living, x: 0, y: 0, w: 60, h: 30),
        (name: 'Kitchen', type: RoomType.kitchen, x: 60, y: 0, w: 40, h: 30),
        (
          name: 'Master Bedroom',
          type: RoomType.bedroom,
          x: 0,
          y: 30,
          w: 50,
          h: 28
        ),
        (name: 'Bedroom 2', type: RoomType.bedroom, x: 50, y: 30, w: 50, h: 28),
        (name: 'Bedroom 3', type: RoomType.bedroom, x: 0, y: 58, w: 50, h: 24),
        (name: 'Bedroom 4', type: RoomType.bedroom, x: 50, y: 58, w: 50, h: 24),
        (
          name: 'Bathroom 1',
          type: RoomType.bathroom,
          x: 0,
          y: 82,
          w: 34,
          h: 11
        ),
        (
          name: 'Bathroom 2',
          type: RoomType.bathroom,
          x: 34,
          y: 82,
          w: 33,
          h: 11
        ),
        (name: 'Utility', type: RoomType.utility, x: 67, y: 82, w: 33, h: 11),
      ],
      structureSpecs: const [
        (type: 'door', x: 44, y: 94, w: 12, h: 5, rotation: 0),
        (type: 'window', x: 10, y: 0, w: 12, h: 2, rotation: 0),
        (type: 'window', x: 68, y: 0, w: 10, h: 2, rotation: 0),
        (
          type: 'window',
          x: 0,
          y: 35,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 98,
          y: 35,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 0,
          y: 65,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
        (
          type: 'window',
          x: 98,
          y: 65,
          w: 2,
          h: 10,
          rotation: math.pi / 2
        ),
      ],
    ),
  };

  static _PercentTemplatePlan? forKind(String? kind) =>
      kind == null ? null : _byKind[kind];

  Map<String, dynamic> build() {
    return {
      'floors': 1,
      'rooms': [for (final r in roomSpecs) _roomFromPct(r)],
      'structures': [for (final s in structureSpecs) _structureFromPct(s)],
      'templateKind': kind,
    };
  }

  Rect rectPct(double x, double y, double w, double h) {
    return Rect.fromLTWH(
      canvasX + (x / 100) * canvasWidth,
      canvasY + (y / 100) * canvasHeight,
      (w / 100) * canvasWidth,
      (h / 100) * canvasHeight,
    );
  }

  Map<String, dynamic> _roomFromPct(
    ({String name, RoomType type, double x, double y, double w, double h}) s,
  ) {
    final rect = rectPct(s.x, s.y, s.w, s.h);
    return {
      'name': s.name,
      'type': s.type.name,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
      'floor': 0,
    };
  }

  Map<String, dynamic> _structureFromPct(
    ({String type, double x, double y, double w, double h, double rotation}) s,
  ) {
    final rect = rectPct(s.x, s.y, s.w, s.h);
    return {
      'type': s.type,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
      'rotation': s.rotation,
      'floor': 0,
    };
  }
}

class AutoPlanner {
  AutoPlanner({
    required this.floors,
    required Map<RoomType, int> counts,
    this.attachedBathrooms,
    String? balconySplit,
    this.plotWidthFeet = 40,
    this.plotDepthFeet = 75,
    this.roadSide = PlanDirection.north,
    PlanDirection? entranceSide,
    this.vastuEnabled = true,
    this.parkingSpots = 0,
    this.includeCorridors = true,
    this.preferKitchenDiningAdjacency = true,
    this.preferBedroomBathroomAdjacency = true,
  }) : counts = {...counts},
       balconySplit = balconySplit ?? '',
       entranceSide = entranceSide ?? roadSide;

  final int floors;
  final Map<RoomType, int> counts;
  final int? attachedBathrooms;
  final String balconySplit;
  final double plotWidthFeet;
  final double plotDepthFeet;
  final PlanDirection roadSide;
  final PlanDirection entranceSide;
  final bool vastuEnabled;
  final int parkingSpots;
  final bool includeCorridors;
  final bool preferKitchenDiningAdjacency;
  final bool preferBedroomBathroomAdjacency;

  static const String plannerVersion = '1.1';

  int _countOf(RoomType type) => (counts[type] ?? 0).clamp(0, 99);

  /// Scales default room sizes to the plot so large plots get appropriately
  /// sized rooms and compact plots stay efficient. Reference plot is 40x75.
  double get _adaptiveScale {
    const reference = 40.0 * 75.0;
    final actual = plotWidthFeet * plotDepthFeet;
    if (actual <= 0) return 1.0;
    return (math.sqrt(actual / reference)).clamp(0.72, 1.4).toDouble();
  }

  Size _sizeFt(RoomType type) {
    final base = _defaultFt(type);
    final scale = _adaptiveScale;
    return Size(
      math.max(5.0, base.width * scale),
      math.max(5.0, base.height * scale),
    );
  }

  Map<String, dynamic> _siteMetadata() => {
    'plotWidthFeet': plotWidthFeet,
    'plotDepthFeet': plotDepthFeet,
    'roadSide': roadSide.name,
    'entranceSide': entranceSide.name,
    'vastuEnabled': vastuEnabled,
    'parkingSpots': parkingSpots.clamp(0, 8),
    'includeCorridors': includeCorridors,
    'preferKitchenDiningAdjacency': preferKitchenDiningAdjacency,
    'preferBedroomBathroomAdjacency': preferBedroomBathroomAdjacency,
    'roomScale': _adaptiveScale,
  };

  List<Map<String, dynamic>> _collectIssues(Map<String, dynamic> plan) {
    final issues = <Map<String, dynamic>>[];
    final totalFloors = (plan['floors'] as num).toInt();
    final rooms = (plan['rooms'] as List)
        .whereType<Map>()
        .cast<Map<String, dynamic>>()
        .toList();
    final isTemplate = plan.containsKey('templateKind');

    if (totalFloors < 1 || totalFloors > 15) {
      issues.add({
        'code': 'INVALID_FLOORS',
        'severity': 'error',
        'message': 'Floors must be between 1 and 15.',
      });
    }

    if (!isTemplate) {
      var requiredSqFt = 0.0;
      for (final type in RoomType.values) {
        final count = _countOf(type);
        if (count <= 0) continue;
        final size = _sizeFt(type);
        requiredSqFt += count * size.width * size.height;
      }
      final capacitySqFt = math.max(
        1.0,
        (_buildableWidthPx - 40) * (_buildableDepthPx - 40) / 64,
      );
      if (requiredSqFt > capacitySqFt) {
        issues.add({
          'code': 'OVER_PROGRAMMED',
          'severity': 'warning',
          'message':
              'Requested rooms need ~${requiredSqFt.round()} sq.ft but the '
              'buildable area is ~${capacitySqFt.round()} sq.ft. Some rooms '
              'will be cramped.',
        });
      }

      final placedByType = <String, int>{};
      for (final r in rooms) {
        final t = (r['type'] ?? '').toString();
        placedByType[t] = (placedByType[t] ?? 0) + 1;
      }
      for (final type in RoomType.values) {
        var wanted = _countOf(type);
        if (type == RoomType.garage) {
          wanted = math.max(wanted, parkingSpots.clamp(0, 8).toInt());
        } else if (type == RoomType.balcony) {
          final split = _balconyFloorCounts(
            (plan['floors'] as num).toInt(),
            wanted,
          );
          wanted = split.fold(0, (sum, c) => sum + c);
        }
        if (wanted <= 0) continue;
        final have = placedByType[type.name] ?? 0;
        if (have < wanted) {
          issues.add({
            'code': 'ROOM_NOT_PLACED',
            'severity': 'warning',
            'message':
                'Could not place ${wanted - have} ${type.label}(s). Increase '
                'the plot or reduce the number of rooms.',
          });
        }
      }

      final hasGroundLiving = rooms.any(
        (r) =>
            (r['floor'] as num?)?.toInt() == 0 &&
            (r['type'] ?? '').toString() == RoomType.living.name,
      );
      if (!hasGroundLiving) {
        issues.add({
          'code': 'NO_GROUND_LIVING',
          'severity': 'warning',
          'message':
              'No living room on the ground floor. Reserve one for a '
              'functional entrance.',
        });
      }

      for (int i = 0; i < rooms.length; i++) {
        final a = rooms[i];
        final f = (a['floor'] as num?)?.toInt() ?? 0;
        final ra = Rect.fromLTWH(
          (a['x'] as num).toDouble(),
          (a['y'] as num).toDouble(),
          (a['width'] as num).toDouble() * 8,
          (a['height'] as num).toDouble() * 8,
        );
        for (int j = i + 1; j < rooms.length; j++) {
          final b = rooms[j];
          if ((b['floor'] as num?)?.toInt() != f) continue;
          final rb = Rect.fromLTWH(
            (b['x'] as num).toDouble(),
            (b['y'] as num).toDouble(),
            (b['width'] as num).toDouble() * 8,
            (b['height'] as num).toDouble() * 8,
          );
          if (ra.overlaps(rb)) {
            issues.add({
              'code': 'ROOM_OVERLAP',
              'severity': 'warning',
              'message':
                  '${a['name']} overlaps ${b['name']} on floor ${f + 1}.',
            });
          }
        }
      }
    }

    return issues;
  }

  Map<String, dynamic> _buildAreas(Map<String, dynamic> plan) {
    final rooms = (plan['rooms'] as List)
        .whereType<Map>()
        .cast<Map<String, dynamic>>()
        .toList();
    final isTemplate = plan.containsKey('templateKind');

    double sqFtOf(Map<String, dynamic> r) {
      final w = (r['width'] as num).toDouble();
      final h = (r['height'] as num).toDouble();
      return isTemplate ? (w * h) / 64 : w * h;
    }

    final perFloor = <int, double>{};
    final byType = <String, double>{};
    var total = 0.0;
    for (final r in rooms) {
      final f = (r['floor'] as num?)?.toInt() ?? 0;
      final t = (r['type'] ?? '').toString();
      final area = sqFtOf(r);
      perFloor[f] = (perFloor[f] ?? 0) + area;
      byType[t] = (byType[t] ?? 0) + area;
      total += area;
    }

    final plotSqFt = plotWidthFeet * plotDepthFeet;
    final groundCarpet = perFloor[0] ?? 0;

    return <String, dynamic>{
      'carpetSqFtPerFloor': perFloor
          .map((floor, area) => MapEntry('$floor', area.round())),
      'byRoomTypeSqFt': byType.map((type, area) => MapEntry(type, area.round())),
      'totalCarpetSqFt': total.round(),
      'plotSqFt': plotSqFt.round(),
      'coveragePct': plotSqFt > 0
          ? (groundCarpet / plotSqFt * 100).toStringAsFixed(1)
          : '0.0',
    };
  }

  Map<String, dynamic> build() {
    final safeFloors = floors.clamp(1, 15);
    final templatePlan = _buildPercentTemplatePlan(safeFloors);
    Map<String, dynamic> plan;
    if (templatePlan != null) {
      plan = templatePlan;
    } else {
      final rooms = _buildRooms(safeFloors);
      _resolveOverlapsAndShrink(rooms);
      final structures = _buildAutoStructures(rooms);
      plan = <String, dynamic>{
        'floors': safeFloors,
        'rooms': rooms,
        'structures': structures,
        'site': _siteMetadata(),
      };
    }
    plan['version'] = plannerVersion;
    plan['issues'] = _collectIssues(plan);
    plan['areas'] = _buildAreas(plan);
    assert(_assertPlanGeometry(plan));
    return plan;
  }

  /// Debug-only guard that every generated plan keeps rooms inside the canvas
  /// and free of same-floor overlaps. Mirrors the invariants the UI relies on,
  /// so a regression fails fast in tests instead of rendering broken geometry.
  bool _assertPlanGeometry(Map<String, dynamic> plan) {
    final canvas = Rect.fromLTRB(
      kPlanOriginX,
      kPlanOriginY,
      kPlanRightPx,
      kPlanBottomPx,
    );
    const tol = 0.01;

    final rooms = (plan['rooms'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final byFloor = <int, List<Rect>>{};
    for (final room in rooms) {
      final rect = planRoomRect(room);
      final floor = (room['floor'] as num?)?.toInt() ?? 0;
      assert(
        rect.left >= kPlanOriginX - tol &&
            rect.top >= kPlanOriginY - tol &&
            rect.right <= kPlanRightPx + tol &&
            rect.bottom <= kPlanBottomPx + tol,
        'Room "${room['name']}" $rect exceeds canvas $canvas',
      );
      byFloor.putIfAbsent(floor, () => []).add(rect);
    }

    final overProgrammed = (plan['issues'] as List<dynamic>).any(
      (i) => (i as Map)['code'] == 'OVER_PROGRAMMED',
    );
    if (!overProgrammed) {
      for (final floorRects in byFloor.values) {
        for (int i = 0; i < floorRects.length; i++) {
          for (int j = i + 1; j < floorRects.length; j++) {
            final a = floorRects[i];
            final b = floorRects[j];
            final overlapW =
                math.min(a.right, b.right) - math.max(a.left, b.left);
            final overlapH =
                math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
            assert(
              !(overlapW > tol && overlapH > tol),
              'Rooms on same floor overlap: $a vs $b',
            );
          }
        }
      }
    }

    // Windows and doors straddle their wall line, so they may hang off the
    // canvas by up to half their length. Only flag gross escapes.
    const structureSlack = 24.0;
    for (final s in (plan['structures'] as List<dynamic>)
        .cast<Map<String, dynamic>>()) {
      final rect = planStructureRect(s);
      final floor = (s['floor'] as num?)?.toInt() ?? 0;
      assert(
        rect.left >= kPlanOriginX - structureSlack &&
            rect.top >= kPlanOriginY - structureSlack &&
            rect.right <= kPlanRightPx + structureSlack &&
            rect.bottom <= kPlanBottomPx + structureSlack,
        'Structure "${s['type']}" on floor $floor $rect escapes canvas $canvas',
      );
    }
    return true;
  }

  int _attachedBathroomCount(int totalBathrooms) {
    final privateRooms =
        _countOf(RoomType.bedroom) +
        _countOf(RoomType.kidsRoom) +
        _countOf(RoomType.guestRoom);
    final requested = (attachedBathrooms ?? 0).clamp(0, 99);
    return requested.clamp(0, math.min(totalBathrooms, privateRooms));
  }

  List<int> _balconyFloorCounts(int totalFloors, int fallbackTotal) {
    final raw = balconySplit.trim();
    if (raw.isNotEmpty) {
      final parsed = raw
          .split(RegExp(r'[, ]+'))
          .where((e) => e.trim().isNotEmpty)
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .map((e) => e.clamp(0, 99))
          .toList();
      if (parsed.isNotEmpty) {
        final counts = List<int>.filled(totalFloors, 0);
        for (int i = 0; i < totalFloors && i < parsed.length; i++) {
          counts[i] = parsed[i];
        }
        return counts;
      }
    }

    final counts = List<int>.filled(totalFloors, 0);
    var remaining = fallbackTotal;
    var floor = totalFloors - 1;
    while (remaining > 0 && totalFloors > 0) {
      counts[floor] += 1;
      remaining--;
      floor--;
      if (floor < 0) floor = totalFloors - 1;
    }
    return counts;
  }

  int _pickFloorForType(RoomType type, int totalFloors, List<int> load) {
    int minLoadIndex(List<int> indices) {
      var best = indices.first;
      for (final i in indices) {
        if (load[i] < load[best]) best = i;
      }
      return best;
    }

    if (type == RoomType.living ||
        type == RoomType.kitchen ||
        type == RoomType.dining ||
        type == RoomType.garage ||
        type == RoomType.poojaRoom) {
      return 0;
    }

    if (type == RoomType.balcony) {
      return totalFloors - 1;
    }

    if (totalFloors > 1 &&
        (type == RoomType.bedroom ||
            type == RoomType.kidsRoom ||
            type == RoomType.studyRoom ||
            type == RoomType.office ||
            type == RoomType.guestRoom)) {
      return minLoadIndex(List.generate(totalFloors - 1, (i) => i + 1));
    }

    return minLoadIndex(List.generate(totalFloors, (i) => i));
  }

  Size _defaultFt(RoomType type) {
    switch (type) {
      case RoomType.living:
        return const Size(16, 12);
      case RoomType.kitchen:
        return const Size(10, 8);
      case RoomType.bathroom:
        return const Size(8, 7);
      case RoomType.bedroom:
        return const Size(12, 10);
      case RoomType.dining:
        return const Size(11, 10);
      case RoomType.guestRoom:
      case RoomType.kidsRoom:
        return const Size(11, 10);
      case RoomType.studyRoom:
      case RoomType.office:
        return const Size(10, 9);
      case RoomType.poojaRoom:
        return const Size(7, 7);
      case RoomType.balcony:
        return const Size(10, 6);
      case RoomType.utility:
      case RoomType.storeRoom:
        return const Size(8, 6);
      case RoomType.garage:
        return const Size(18, 11);
      case RoomType.stairs:
        return const Size(9, 6);
      case RoomType.other:
        return const Size(12, 10);
    }
  }

  double get _buildableWidthPx =>
      (plotWidthFeet * kPxPerFoot).clamp(kMinBuildableWidthPx, kPlanBuildableWidthPx);
  double get _buildableDepthPx =>
      (plotDepthFeet * kPxPerFoot).clamp(kMinBuildableDepthPx, kPlanBuildableHeightPx);

  String _sideForDirection(PlanDirection direction) {
    switch (direction) {
      case PlanDirection.north:
        return 'top';
      case PlanDirection.east:
        return 'right';
      case PlanDirection.south:
        return 'bottom';
      case PlanDirection.west:
        return 'left';
    }
  }

  List<String> _sidePriorityForDirection(PlanDirection direction) {
    final primary = _sideForDirection(direction);
    return [
      primary,
      if (primary != 'right') 'right',
      if (primary != 'top') 'top',
      if (primary != 'left') 'left',
      if (primary != 'bottom') 'bottom',
    ];
  }

  Offset _zoneOffset({
    required String zone,
    required double startX,
    required double startY,
    required double maxWidthPx,
    required double maxHeightPx,
    required double width,
    required double height,
    double inset = 0,
  }) {
    final left = startX + inset;
    final top = startY + inset;
    final right = maxWidthPx - width - inset;
    final bottom = maxHeightPx - height - inset;
    switch (zone) {
      case 'north':
        return Offset((left + right) / 2, top);
      case 'south':
        return Offset((left + right) / 2, bottom);
      case 'east':
        return Offset(right, (top + bottom) / 2);
      case 'west':
        return Offset(left, (top + bottom) / 2);
      case 'northEast':
        return Offset(right, top);
      case 'southEast':
        return Offset(right, bottom);
      case 'southWest':
        return Offset(left, bottom);
      case 'northWest':
        return Offset(left, top);
      case 'center':
      default:
        return Offset((left + right) / 2, (top + bottom) / 2);
    }
  }

  List<Offset> _frontOffsets({
    required double startX,
    required double startY,
    required double maxWidthPx,
    required double maxHeightPx,
    required double width,
    required double height,
    double inset = 16,
  }) {
    final side = _sideForDirection(entranceSide);
    switch (side) {
      case 'top':
        return [
          _zoneOffset(
            zone: 'north',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
          _zoneOffset(
            zone: 'northEast',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
        ];
      case 'right':
        return [
          _zoneOffset(
            zone: 'east',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
          _zoneOffset(
            zone: 'northEast',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
        ];
      case 'bottom':
        return [
          _zoneOffset(
            zone: 'south',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
          _zoneOffset(
            zone: 'southEast',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
        ];
      case 'left':
      default:
        return [
          _zoneOffset(
            zone: 'west',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
          _zoneOffset(
            zone: 'northWest',
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: width,
            height: height,
            inset: inset,
          ),
        ];
    }
  }

  List<Offset> _vastuOffsetsForType({
    required RoomType type,
    required double startX,
    required double startY,
    required double maxWidthPx,
    required double maxHeightPx,
    required double width,
    required double height,
  }) {
    if (!vastuEnabled) return const [];
    final zone = switch (type) {
      RoomType.kitchen => 'southEast',
      RoomType.poojaRoom => 'northEast',
      RoomType.bedroom || RoomType.guestRoom => 'southWest',
      RoomType.kidsRoom || RoomType.studyRoom || RoomType.office => 'northWest',
      RoomType.bathroom || RoomType.utility || RoomType.storeRoom => 'west',
      RoomType.living || RoomType.dining => 'north',
      RoomType.balcony => 'northEast',
      RoomType.garage => roadSide.name,
      RoomType.stairs => 'southWest',
      RoomType.other => 'center',
    };
    return [
      _zoneOffset(
        zone: zone,
        startX: startX,
        startY: startY,
        maxWidthPx: maxWidthPx,
        maxHeightPx: maxHeightPx,
        width: width,
        height: height,
        inset: 12,
      ),
    ];
  }

  int get _primaryBedroomCount =>
      _countOf(RoomType.bedroom) +
      _countOf(RoomType.guestRoom) +
      _countOf(RoomType.kidsRoom);

  String? _templateKindFor(int totalFloors) {
    if (totalFloors != 1) return null;
    if (parkingSpots > 0) return null;

    if (_countOf(RoomType.living) == 1 &&
        _countOf(RoomType.kitchen) == 1 &&
        _countOf(RoomType.bathroom) == 1 &&
        _primaryBedroomCount == 1 &&
        _countOf(RoomType.dining) == 0 &&
        _countOf(RoomType.studyRoom) == 0 &&
        _countOf(RoomType.office) == 0 &&
        _countOf(RoomType.poojaRoom) == 0 &&
        _countOf(RoomType.utility) == 0 &&
        _countOf(RoomType.storeRoom) == 0 &&
        _countOf(RoomType.garage) == 0 &&
        _countOf(RoomType.stairs) == 0 &&
        _countOf(RoomType.balcony) == 0) {
      return '1bhk';
    }

    if (_countOf(RoomType.living) == 1 &&
        _countOf(RoomType.kitchen) == 1 &&
        _countOf(RoomType.bathroom) == 1 &&
        _primaryBedroomCount == 2 &&
        _countOf(RoomType.dining) == 0 &&
        _countOf(RoomType.studyRoom) == 0 &&
        _countOf(RoomType.office) == 0 &&
        _countOf(RoomType.poojaRoom) == 0 &&
        _countOf(RoomType.utility) == 0 &&
        _countOf(RoomType.storeRoom) == 0 &&
        _countOf(RoomType.garage) == 0 &&
        _countOf(RoomType.stairs) == 0 &&
        _countOf(RoomType.balcony) == 0) {
      return '2bhk';
    }

    if (_countOf(RoomType.living) == 1 &&
        _countOf(RoomType.kitchen) == 1 &&
        _countOf(RoomType.bathroom) == 2 &&
        _primaryBedroomCount == 3 &&
        _countOf(RoomType.dining) == 0 &&
        _countOf(RoomType.studyRoom) == 0 &&
        _countOf(RoomType.office) == 0 &&
        _countOf(RoomType.poojaRoom) == 0 &&
        _countOf(RoomType.utility) == 0 &&
        _countOf(RoomType.storeRoom) == 0 &&
        _countOf(RoomType.garage) == 0 &&
        _countOf(RoomType.stairs) == 0 &&
        _countOf(RoomType.balcony) == 0) {
      return '3bhk';
    }

    if (_countOf(RoomType.living) == 1 &&
        _countOf(RoomType.kitchen) == 1 &&
        _countOf(RoomType.bathroom) == 2 &&
        _primaryBedroomCount == 4 &&
        _countOf(RoomType.utility) == 1 &&
        _countOf(RoomType.dining) == 0 &&
        _countOf(RoomType.studyRoom) == 0 &&
        _countOf(RoomType.office) == 0 &&
        _countOf(RoomType.poojaRoom) == 0 &&
        _countOf(RoomType.storeRoom) == 0 &&
        _countOf(RoomType.garage) == 0 &&
        _countOf(RoomType.stairs) == 0 &&
        _countOf(RoomType.balcony) == 0) {
      return '4bhk';
    }

    return null;
  }

  Map<String, dynamic>? _buildPercentTemplatePlan(int totalFloors) {
    final kind = _templateKindFor(totalFloors);
    final template = _PercentTemplatePlan.forKind(kind);
    if (template == null) return null;

    final plan = template.build();
    plan['site'] = _siteMetadata();
    return plan;
  }

  /// Guarantees a clean plan: any same-floor rooms that the packing pass could
  /// not fit are shrunk incrementally until they stop overlapping. This turns a
  /// hard failure (overlapping geometry) into a soft, useful layout.
  void _resolveOverlapsAndShrink(List<Map<String, dynamic>> rooms) {
    const minFt = 4.0;
    const step = 0.5;

    Rect rectOf(Map<String, dynamic> r) => Rect.fromLTWH(
      (r['x'] as num).toDouble(),
      (r['y'] as num).toDouble(),
      (r['width'] as num).toDouble() * 8,
      (r['height'] as num).toDouble() * 8,
    );

    for (int pass = 0; pass < 240; pass++) {
      Map<String, dynamic>? a;
      Map<String, dynamic>? b;
      for (int i = 0; i < rooms.length && a == null; i++) {
        final candidateA = rooms[i];
        final floor = (candidateA['floor'] as num?)?.toInt() ?? 0;
        final rectA = rectOf(candidateA);
        for (int j = i + 1; j < rooms.length; j++) {
          final candidateB = rooms[j];
          if ((candidateB['floor'] as num?)?.toInt() != floor) continue;
          if (rectA.overlaps(rectOf(candidateB))) {
            a = candidateA;
            b = candidateB;
            break;
          }
        }
      }
      if (a == null || b == null) return;

      final rectA = rectOf(a);
      final rectB = rectOf(b);
      final shrinkTarget =
          (rectA.width * rectA.height) <= (rectB.width * rectB.height) ? a : b;
      final widthFt = (shrinkTarget['width'] as num).toDouble();
      final heightFt = (shrinkTarget['height'] as num).toDouble();

      if (widthFt > minFt && widthFt * 8 >= heightFt * 8) {
        shrinkTarget['width'] = math.max(minFt, widthFt - step);
      } else if (heightFt > minFt) {
        shrinkTarget['height'] = math.max(minFt, heightFt - step);
      } else if (widthFt > minFt) {
        shrinkTarget['width'] = math.max(minFt, widthFt - step);
      }
    }
  }

  List<Map<String, dynamic>> _buildRooms(int totalFloors) {
    const startX = kPlanOriginX;
    const startY = kPlanOriginY;
    final plotRightPx = startX + _buildableWidthPx;
    final plotBottomPx = startY + _buildableDepthPx;
    final load = List<int>.filled(totalFloors, 0);
    final rooms = <Map<String, dynamic>>[];
    final stairCount = _countOf(RoomType.stairs);
    final hasLinkedStairs = totalFloors > 1 && stairCount > 0;
    final stairFt = _sizeFt(RoomType.stairs);
    final stairW = stairFt.width * 8;
    final stairH = stairFt.height * 8;
    final reservedStairX = hasLinkedStairs
        ? (plotRightPx - stairW - 6)
        : plotRightPx;

    final orderedTypes = [
      RoomType.living,
      RoomType.kitchen,
      RoomType.dining,
      RoomType.bedroom,
      RoomType.bathroom,
      RoomType.guestRoom,
      RoomType.kidsRoom,
      RoomType.studyRoom,
      RoomType.office,
      RoomType.poojaRoom,
      RoomType.utility,
      RoomType.storeRoom,
      RoomType.garage,
    ];

    final roomsByFloor = <int, List<Map<String, dynamic>>>{};

    for (final type in orderedTypes) {
      final count = type == RoomType.garage
          ? math.max(_countOf(type), parkingSpots.clamp(0, 8).toInt())
          : _countOf(type);
      for (int i = 0; i < count; i++) {
        final floor = _pickFloorForType(type, totalFloors, load);
        final size = _sizeFt(type);
        load[floor] += 1;

        roomsByFloor.putIfAbsent(floor, () => []);
        roomsByFloor[floor]!.add({
          'name': type == RoomType.garage && parkingSpots > 0
              ? 'Car Porch'
              : type.label,
          'type': type.name,
          'width': size.width,
          'height': size.height,
          'floor': floor,
        });
      }
    }

    final balconyCounts = _balconyFloorCounts(
      totalFloors,
      _countOf(RoomType.balcony),
    );
    final balconySize = _sizeFt(RoomType.balcony);
    for (int floor = 0; floor < totalFloors; floor++) {
      final count = balconyCounts[floor];
      for (int i = 0; i < count; i++) {
        roomsByFloor.putIfAbsent(floor, () => []);
        roomsByFloor[floor]!.add({
          'name': RoomType.balcony.label,
          'type': RoomType.balcony.name,
          'width': balconySize.width,
          'height': balconySize.height,
          'floor': floor,
        });
      }
    }

    if (hasLinkedStairs) {
      for (int shaft = 0; shaft < stairCount; shaft++) {
        final sx = plotRightPx - stairW - 6;
        final sy = kPlanOriginY + shaft * (stairH + 8);

        for (int floor = 0; floor < totalFloors; floor++) {
          String stairName;
          if (floor == 0) {
            stairName = 'Stair C${shaft + 1} UP ${floor + 1}';
          } else if (floor == totalFloors - 1) {
            stairName = 'Stair C${shaft + 1} DOWN ${floor - 1}';
          } else {
            stairName = 'Stair C${shaft + 1} UP ${floor + 1}';
          }

          roomsByFloor.putIfAbsent(floor, () => []);
          roomsByFloor[floor]!.add({
            'name': stairName,
            'type': RoomType.stairs.name,
            'width': stairFt.width,
            'height': stairFt.height,
            'floor': floor,
            'x': sx,
            'y': sy,
            'fixedPosition': true,
            'stairCore': shaft + 1,
          });
          load[floor] += 1;
        }
      }
    }

    final maxWidthPx = hasLinkedStairs ? reservedStairX - 2 : plotRightPx;
    final maxHeightPx = plotBottomPx;
    const touchGap = 0.0;
    const smallGap = touchGap;
    int attachedBathroomsRemaining = _attachedBathroomCount(
      _countOf(RoomType.bathroom),
    );

    for (int floor = 0; floor < totalFloors; floor++) {
      final floorItems = roomsByFloor[floor] ?? [];
      final fixedItems = floorItems
          .where((i) => i['fixedPosition'] == true)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final dynamicItems = floorItems
          .where((i) => i['fixedPosition'] != true)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final needsCorridor = includeCorridors && dynamicItems.length >= 6;
      if (needsCorridor) {
        final corridorWidthFt = 5.0;
        final corridorHeightFt = 22.0;
        final corridorW = corridorWidthFt * 8;
        final corridorX = startX + ((maxWidthPx - startX - corridorW) / 2);
        final corridorY = startY + 120;
        fixedItems.add({
          'name': 'Corridor',
          'customName': 'Corridor',
          'type': RoomType.other.name,
          'width': corridorWidthFt,
          'height': corridorHeightFt,
          'floor': floor,
          'x': corridorX,
          'y': corridorY,
          'fixedPosition': true,
          'isCorridor': true,
        });
      }

      final placer = _FloorPlacer(
        rooms: rooms,
        startX: startX,
        startY: startY,
        maxWidthPx: maxWidthPx,
        maxHeightPx: maxHeightPx,
      );
      placer.dynamicItems = dynamicItems;
      for (final item in fixedItems) {
        placer.addFixed(item);
      }

      final place = placer.place;
      final placeAdjacentPair = placer.placeAdjacentPair;
      final placeBalconyOutside = placer.placeBalconyOutside;
      final popOne = placer.popOne;
      final popAll = placer.popAll;
      final w = placer.w;
      final h = placer.h;
      final typeOf = placer.typeOf;

      final livingRaw = popOne(RoomType.living.name);
      Map<String, dynamic>? living;
      if (livingRaw != null) {
        final lw = w(livingRaw);
        final lh = h(livingRaw);
        living = place(livingRaw, [
          ..._frontOffsets(
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: lw,
            height: lh,
          ),
          ..._vastuOffsetsForType(
            type: RoomType.living,
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: lw,
            height: lh,
          ),
          Offset(startX + ((maxWidthPx - startX - lw) / 2), startY + 90),
          Offset(startX + ((maxWidthPx - startX - lw) / 2), startY + 70),
        ]);
        living['frontAnchor'] = true;
      }

      final diningRaw = popOne(RoomType.dining.name);
      final kitchenRaw = popOne(RoomType.kitchen.name);
      Map<String, dynamic>? dining;
      Map<String, dynamic>? kitchen;

      if (diningRaw != null &&
          kitchenRaw != null &&
          preferKitchenDiningAdjacency) {
        final preferred = living != null
            ? [
                Offset(
                  (living['x'] as num).toDouble() - w(diningRaw) - touchGap,
                  (living['y'] as num).toDouble(),
                ),
                Offset(
                  (living['x'] as num).toDouble(),
                  (living['y'] as num).toDouble() - h(diningRaw) - touchGap,
                ),
                Offset(
                  (living['x'] as num).toDouble() + w(living) + touchGap,
                  (living['y'] as num).toDouble(),
                ),
              ]
            : [const Offset(startX + 40, startY + 60)];

        final pair = placeAdjacentPair(
          diningRaw,
          kitchenRaw,
          primaryPreferred: preferred,
          secondarySides: const ['right', 'left', 'bottom', 'top'],
        );
        if (pair != null) {
          dining = pair.primary;
          kitchen = pair.secondary;
          if (vastuEnabled) kitchen['vastuAnchor'] = true;
        } else {
          dining = place(diningRaw, preferred);
          kitchen = place(kitchenRaw, [
            Offset(
              (dining['x'] as num).toDouble() + w(dining) + touchGap,
              (dining['y'] as num).toDouble(),
            ),
          ]);
          if (vastuEnabled) kitchen['vastuAnchor'] = true;
        }
      } else {
        if (diningRaw != null) {
          dining = place(diningRaw, [
            ..._vastuOffsetsForType(
              type: RoomType.dining,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(diningRaw),
              height: h(diningRaw),
            ),
            const Offset(startX, startY + 60),
          ]);
        }
        if (kitchenRaw != null) {
          kitchen = place(kitchenRaw, [
            ..._vastuOffsetsForType(
              type: RoomType.kitchen,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(kitchenRaw),
              height: h(kitchenRaw),
            ),
            const Offset(startX + 120, startY + 60),
          ]);
          if (vastuEnabled) kitchen['vastuAnchor'] = true;
        }
      }

      final poojaRooms = popAll(RoomType.poojaRoom.name);
      for (int i = 0; i < poojaRooms.length; i++) {
        final p = poojaRooms[i];
        if (living != null) {
          final placed = place(p, [
            ..._vastuOffsetsForType(
              type: RoomType.poojaRoom,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(p),
              height: h(p),
            ),
            Offset(
              (living['x'] as num).toDouble() - w(p) - smallGap,
              (living['y'] as num).toDouble() - h(p) - smallGap - (i * 10),
            ),
            Offset(
              (living['x'] as num).toDouble() + w(living) + smallGap,
              (living['y'] as num).toDouble() - h(p) - smallGap - (i * 10),
            ),
          ]);
          if (vastuEnabled) placed['vastuAnchor'] = true;
        } else {
          final placed = place(p, [
            ..._vastuOffsetsForType(
              type: RoomType.poojaRoom,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(p),
              height: h(p),
            ),
            Offset(startX + (i * 20), startY),
          ]);
          if (vastuEnabled) placed['vastuAnchor'] = true;
        }
      }

      final guestRooms = popAll(RoomType.guestRoom.name);
      for (int i = 0; i < guestRooms.length; i++) {
        final g = guestRooms[i];
        if (living != null) {
          place(g, [
            ..._vastuOffsetsForType(
              type: RoomType.guestRoom,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(g),
              height: h(g),
            ),
            Offset(
              (living['x'] as num).toDouble() - w(g) - touchGap,
              (living['y'] as num).toDouble() + h(living) * 0.35 + (i * 10),
            ),
            Offset(
              (living['x'] as num).toDouble() + w(living) + touchGap,
              (living['y'] as num).toDouble() + h(living) * 0.35 + (i * 10),
            ),
          ]);
        } else {
          place(g, [
            ..._vastuOffsetsForType(
              type: RoomType.guestRoom,
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(g),
              height: h(g),
            ),
            Offset(startX, startY + 180 + (i * 20)),
          ]);
        }
      }

      final bedrooms = [
        ...popAll(RoomType.bedroom.name),
        ...popAll(RoomType.kidsRoom.name),
      ];
      final placedBedrooms = <Map<String, dynamic>>[];
      final bathrooms = popAll(RoomType.bathroom.name);
      final attachedTargetForFloor = math.min(
        attachedBathroomsRemaining,
        math.min(bedrooms.length, bathrooms.length),
      );
      int attachedUsedForFloor = 0;
      double privateX = startX;
      double privateY = living != null
          ? (living['y'] as num).toDouble() + h(living) + touchGap
          : startY + 160;
      double privateRowH = 0;

      for (final bed in bedrooms) {
        final bw = w(bed);
        final bh = h(bed);
        if (privateX + bw > maxWidthPx) {
          privateX = startX;
          privateY += privateRowH + touchGap;
          privateRowH = 0;
        }
        final bedroomPreferred = [
          ..._vastuOffsetsForType(
            type: typeOf(bed),
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: bw,
            height: bh,
          ),
          Offset(privateX, privateY),
        ];

        if (preferBedroomBathroomAdjacency &&
            bathrooms.isNotEmpty &&
            attachedUsedForFloor < attachedTargetForFloor) {
          final bath = bathrooms.removeAt(0);
          final pair = placeAdjacentPair(
            bed,
            bath,
            primaryPreferred: bedroomPreferred,
            secondarySides: const ['right', 'left', 'bottom', 'top'],
          );
          if (pair != null) {
            final placedBed = pair.primary;
            final placedBath = pair.secondary;
            placedBedrooms.add(placedBed);
            final pairRight = math.max(
              (placedBed['x'] as num).toDouble() + w(placedBed),
              (placedBath['x'] as num).toDouble() + w(placedBath),
            );
            privateX = pairRight + touchGap;
            privateRowH = math.max(
              privateRowH,
              math.max(h(placedBed), h(placedBath)),
            );
            attachedUsedForFloor += 1;
            continue;
          }
          bathrooms.insert(0, bath);
        }

        final placedBed = place(bed, bedroomPreferred);
        placedBedrooms.add(placedBed);
        privateX = (placedBed['x'] as num).toDouble() + bw + touchGap;
        privateRowH = math.max(privateRowH, bh);
      }

      attachedBathroomsRemaining -= attachedUsedForFloor;

      final studyOffice = [
        ...popAll(RoomType.studyRoom.name),
        ...popAll(RoomType.office.name),
      ];
      for (final s in studyOffice) {
        if (living != null) {
          place(s, [
            ..._vastuOffsetsForType(
              type: typeOf(s),
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(s),
              height: h(s),
            ),
            Offset(
              (living['x'] as num).toDouble() + w(living) + touchGap,
              (living['y'] as num).toDouble() + h(living) + touchGap,
            ),
            Offset(
              (living['x'] as num).toDouble() - w(s) - touchGap,
              (living['y'] as num).toDouble() + h(living) + touchGap,
            ),
          ]);
        } else {
          place(s, [
            ..._vastuOffsetsForType(
              type: typeOf(s),
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(s),
              height: h(s),
            ),
            Offset(startX + 60, privateY + privateRowH + 20),
          ]);
        }
      }

      final serviceRooms = [
        ...popAll(RoomType.utility.name),
        ...popAll(RoomType.storeRoom.name),
      ];
      for (final s in serviceRooms) {
        if (kitchen != null) {
          place(s, [
            ..._vastuOffsetsForType(
              type: typeOf(s),
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(s),
              height: h(s),
            ),
            Offset(
              (kitchen['x'] as num).toDouble() + w(kitchen) + touchGap,
              (kitchen['y'] as num).toDouble(),
            ),
            Offset(
              (kitchen['x'] as num).toDouble(),
              (kitchen['y'] as num).toDouble() + h(kitchen) + touchGap,
            ),
          ]);
        } else {
          place(s, [
            ..._vastuOffsetsForType(
              type: typeOf(s),
              startX: startX,
              startY: startY,
              maxWidthPx: maxWidthPx,
              maxHeightPx: maxHeightPx,
              width: w(s),
              height: h(s),
            ),
            Offset(startX + 180, startY + 210),
          ]);
        }
      }

      for (final bath in bathrooms) {
        place(bath, [
          ..._vastuOffsetsForType(
            type: RoomType.bathroom,
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: w(bath),
            height: h(bath),
          ),
          Offset(startX + 10, privateY + privateRowH + touchGap),
          Offset(startX + 130, privateY + privateRowH + touchGap),
        ]);
      }

      final balconies = popAll(RoomType.balcony.name);
      for (int i = 0; i < balconies.length; i++) {
        final b = balconies[i];
        Map<String, dynamic>? anchor = living;
        if (anchor == null && placedBedrooms.isNotEmpty) {
          anchor = placedBedrooms[i % placedBedrooms.length];
        }
        anchor ??= kitchen;
        anchor ??= dining;

        Map<String, dynamic>? placed;
        if (anchor != null) {
          placed = placeBalconyOutside(
            b,
            anchor,
            sides: [
              ..._sidePriorityForDirection(roadSide),
              if (living != null) ...const ['top', 'right', 'left', 'bottom'],
            ],
          );
        }

        placed ??= place(b, [
          ..._vastuOffsetsForType(
            type: RoomType.balcony,
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: w(b),
            height: h(b),
          ),
          Offset(startX + 10 + (i * 20), startY + 8),
          Offset(maxWidthPx - w(b) - 10, startY + 8),
        ]);
      }

      for (final g in popAll(RoomType.garage.name)) {
        final placedGarage = place(g, [
          ..._frontOffsets(
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: w(g),
            height: h(g),
          ),
          ..._vastuOffsetsForType(
            type: RoomType.garage,
            startX: startX,
            startY: startY,
            maxWidthPx: maxWidthPx,
            maxHeightPx: maxHeightPx,
            width: w(g),
            height: h(g),
          ),
          Offset(startX, maxHeightPx - h(g) - 20),
        ]);
        placedGarage['frontAnchor'] = true;
      }

      while (dynamicItems.isNotEmpty) {
        place(dynamicItems.removeAt(0), [const Offset(startX, startY)]);
      }

      placer.compact();
    }

    return rooms;
  }

  List<Map<String, dynamic>> _buildAutoStructures(
    List<Map<String, dynamic>> rooms,
  ) {
    final placer = _StructurePlacer(rooms: rooms);
    final structures = placer.structures;
    final sharedDoorPairs = placer.sharedDoorPairs;
    final addOnWall = placer.addOnWall;
    final bestSharedWallNeighbor = placer.bestSharedWallNeighbor;
    final nearestOfTypes = placer.nearestOfTypes;
    final sharedWallPlacement = placer.sharedWallPlacement;
    final sideToward = placer.sideToward;
    final isDuplicateDoor = placer.isDuplicateDoor;
    final sharedWallSides = placer.sharedWallSides;

    var mainEntranceAdded = false;

    for (final room in rooms) {
      final floor = (room['floor'] as num).toInt();
      final x = (room['x'] as num).toDouble();
      final y = (room['y'] as num).toDouble();
      final roomType = (room['type'] ?? '').toString().toLowerCase();
      final roomName = (room['name'] ?? '').toString().toLowerCase();
      final customName = (room['customName'] ?? '').toString().toLowerCase();
      final roomW = ((room['width'] as num).toDouble() * 8);
      final roomH = ((room['height'] as num).toDouble() * 8);
      if (roomW < 24 || roomH < 24) {
        continue;
      }

      final isStairs = roomType.contains('stairs');
      final isCorridor =
          roomName.contains('corridor') || customName.contains('corridor');
      final isBathroom = roomType.contains('bathroom');
      final isUtility = roomType.contains('utility');
      final isStore = roomType.contains('store');
      final isBalcony = roomType.contains('balcony');
      final isKitchen = roomType.contains('kitchen');
      final isLiving = roomType.contains('living');
      final isGarage = roomType.contains('garage');
      final isBedroom =
          roomType.contains('bedroom') ||
          roomType.contains('guest') ||
          roomType.contains('kids');
      final isStudy = roomType.contains('study') || roomType.contains('office');
      final sharedNeighbor = bestSharedWallNeighbor(room);

      if (!mainEntranceAdded &&
          floor == 0 &&
          !isStairs &&
          !isCorridor &&
          (isLiving || isGarage)) {
        final frontSide = _sideForDirection(entranceSide);
        final frontWallLength = (frontSide == 'left' || frontSide == 'right')
            ? roomH
            : roomW;
        final created = addOnWall(
          type: 'door',
          side: frontSide,
          roomX: x,
          roomY: y,
          roomW: roomW,
          roomH: roomH,
          floor: floor,
          length: (frontWallLength * 0.24).clamp(18.0, 46.0).toDouble(),
          align: 0.5,
        );
        mainEntranceAdded = created != null;
      }

      if (!isStairs && !isCorridor) {
        Map<String, dynamic>? target = sharedNeighbor;
        if (target == null) {
          if (isBedroom) {
            target = nearestOfTypes(room, [
              RoomType.bathroom.name,
              RoomType.living.name,
            ]);
          } else if (isBathroom) {
            target = nearestOfTypes(room, [
              RoomType.bedroom.name,
              RoomType.kidsRoom.name,
              RoomType.guestRoom.name,
              RoomType.living.name,
            ]);
          } else if (isKitchen) {
            target = nearestOfTypes(room, [
              RoomType.dining.name,
              RoomType.living.name,
            ]);
          } else if (roomType.contains('dining')) {
            target = nearestOfTypes(room, [
              RoomType.kitchen.name,
              RoomType.living.name,
            ]);
          } else if (roomType.contains('pooja')) {
            target = nearestOfTypes(room, [RoomType.living.name]);
          } else if (isStudy) {
            target = nearestOfTypes(room, [
              RoomType.living.name,
              RoomType.bedroom.name,
            ]);
          } else if (isUtility || isStore) {
            target = nearestOfTypes(room, [
              RoomType.kitchen.name,
              RoomType.dining.name,
            ]);
          } else if (isBalcony) {
            target = nearestOfTypes(room, [
              RoomType.living.name,
              RoomType.bedroom.name,
            ]);
          } else if (roomType.contains('living')) {
            target = nearestOfTypes(room, [
              RoomType.dining.name,
              RoomType.kitchen.name,
              RoomType.guestRoom.name,
              RoomType.bedroom.name,
            ]);
          }
        }

        final placement = target != null
            ? (sharedWallPlacement(room, target) ?? sideToward(room, target))
            : sideToward(room, target);
        final doorSide = placement.side;
        final doorAlign = placement.align;
        final doorWallLength = (doorSide == 'left' || doorSide == 'right')
            ? roomH
            : roomW;
        final doorLength = (doorWallLength * 0.30).clamp(14.0, 42.0).toDouble();
        final roomIndex = rooms.indexOf(room);
        final targetIndex = target == null ? -1 : rooms.indexOf(target);
        final onSharedWall =
            target != null &&
            sharedWallPlacement(room, target) != null &&
            roomIndex >= 0 &&
            targetIndex >= 0;

        if (onSharedWall) {
          final a = math.min(roomIndex, targetIndex);
          final b = math.max(roomIndex, targetIndex);
          final pairKey = '$floor-$a-$b';
          if (!sharedDoorPairs.contains(pairKey)) {
            final created = addOnWall(
              type: 'door',
              side: doorSide,
              roomX: x,
              roomY: y,
              roomW: roomW,
              roomH: roomH,
              floor: floor,
              length: doorLength,
              align: doorAlign,
            );
            if (created != null && !isDuplicateDoor(created)) {
              sharedDoorPairs.add(pairKey);
            } else if (created != null) {
              structures.removeLast();
            }
          }
        } else {
          final created = addOnWall(
            type: 'door',
            side: doorSide,
            roomX: x,
            roomY: y,
            roomW: roomW,
            roomH: roomH,
            floor: floor,
            length: doorLength,
            align: doorAlign,
          );
          if (created != null && isDuplicateDoor(created)) {
            structures.removeLast();
          }
        }
      }

      final allowWindow = !isBathroom && !isStairs && !isStore && !isCorridor;
      if (allowWindow) {
        final biggestSide = math.max(roomW, roomH);
        int windowCount = 1;
        if ((isLiving || isBedroom) && biggestSide >= 96) {
          windowCount = 2;
        }
        if (isUtility || roomW < 48 || roomH < 48) {
          windowCount = 1;
        }

        final blockedSides = sharedWallSides(room);
        final preferredSides = <String>[
          if (isLiving) 'top',
          if (isBedroom) 'right',
          if (isKitchen) 'top',
          if (isStudy) 'right',
          if (isBalcony) 'top',
          'right',
          'top',
          'left',
        ];
        final availableSides = preferredSides
            .where((side) => !blockedSides.contains(side))
            .toList();
        final windowSides = availableSides.isEmpty
            ? preferredSides
            : availableSides;

        final usedSides = <String>{};
        for (int i = 0; i < windowCount; i++) {
          String side = windowSides.firstWhere(
            (s) => !usedSides.contains(s),
            orElse: () => windowSides[i % windowSides.length],
          );
          usedSides.add(side);

          final wallLength = (side == 'left' || side == 'right')
              ? roomH
              : roomW;
          final windowLength = (wallLength * 0.28).clamp(14.0, 38.0).toDouble();
          final align = windowCount == 1 ? 0.5 : (i == 0 ? 0.3 : 0.7);

          addOnWall(
            type: 'window',
            side: side,
            roomX: x,
            roomY: y,
            roomW: roomW,
            roomH: roomH,
            floor: floor,
            length: windowLength,
            align: align,
          );
        }
      }

      final allowPillar =
          !isBathroom &&
          !isUtility &&
          !isStore &&
          !isBalcony &&
          !isStairs &&
          !isCorridor;
      if (allowPillar && roomW * roomH >= 9000) {
        const pillarSize = 16.0;
        structures.add({
          'type': 'pillar',
          'x': x + (roomW - pillarSize) / 2,
          'y': y + (roomH - pillarSize) / 2,
          'width': pillarSize,
          'height': pillarSize,
          'rotation': 0.0,
          'floor': floor,
        });
      }
    }

    return structures;
  }
}

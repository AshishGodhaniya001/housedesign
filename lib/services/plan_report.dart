import 'dart:ui';

import '../models/material_model.dart';
import '../models/room_model.dart';

/// Single diagnostic produced when auditing a plan layout.
class PlanIssue {
  const PlanIssue({
    required this.code,
    required this.severity,
    required this.message,
  });

  final String code;

  /// Either `warning` or `error`.
  final String severity;
  final String message;

  bool get isError => severity == 'error';
}

/// Live analytic report computed from the current editor state.
class PlanReport {
  const PlanReport({
    required this.roomCount,
    required this.floorCount,
    required this.carpetSqFtPerFloor,
    required this.byRoomTypeSqFt,
    required this.totalCarpetSqFt,
    required this.builtUpSqFt,
    required this.constructionRatePerSqFt,
    required this.floorFinishRatePerSqFt,
    required this.estimatedConstructionCost,
    required this.estimatedFinishCost,
    required this.totalEstimatedCost,
    this.site,
    this.issues = const [],
    this.version = 'live',
    this.plotWidthFeet,
    this.plotDepthFeet,
  });

  final int roomCount;
  final int floorCount;
  final Map<int, int> carpetSqFtPerFloor;
  final Map<String, int> byRoomTypeSqFt;
  final int totalCarpetSqFt;

  /// Total carpet area across all floors, in square feet.
  final double builtUpSqFt;
  final double constructionRatePerSqFt;
  final double floorFinishRatePerSqFt;
  final int estimatedConstructionCost;
  final int estimatedFinishCost;
  final int totalEstimatedCost;
  final Map<String, dynamic>? site;
  final List<PlanIssue> issues;
  final String version;
  final double? plotWidthFeet;
  final double? plotDepthFeet;

  /// Reads numeric values from site data, including numeric strings.
  double? _siteDouble(String key) {
    final value = site?[key];

    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);

    return null;
  }

  /// Plot area in square feet.
  double? get plotArea {
    final w = plotWidthFeet ?? _siteDouble('plotWidthFeet');
    final d = plotDepthFeet ?? _siteDouble('plotDepthFeet');

    if (w != null && d != null && w > 0 && d > 0) {
      return w * d;
    }

    return null;
  }

  /// Plot coverage percentage based on ground-floor carpet area.
  String get coveragePct {
    final plot = plotArea;

    if (plot == null || plot <= 0) return '-';

    final groundCarpet = carpetSqFtPerFloor[0] ?? 0;

    return '${(groundCarpet / plot * 100).toStringAsFixed(1)}%';
  }

  String get constructionRateLabel =>
      'INR ${constructionRatePerSqFt.round()}/sq ft';

  String get finishRateLabel => 'INR ${floorFinishRatePerSqFt.round()}/sq ft';

  /// Plot area rounded to the nearest square foot.
  int? get plotSqFt {
    final plot = plotArea;

    if (plot == null || plot <= 0) return null;

    return plot.round();
  }

  /// Human-readable plot dimensions.
  String get plotLabel {
    final w = plotWidthFeet ?? _siteDouble('plotWidthFeet');
    final d = plotDepthFeet ?? _siteDouble('plotDepthFeet');

    if (w == null || d == null) return 'Plot not set';

    return '${w.round()} x ${d.round()} ft';
  }
}

/// Builds a fresh [PlanReport] from the on-screen rooms.
///
/// The editor stores room geometry in canvas pixels where one foot maps
/// to 8 pixels, so square footage is `(w * h) / 64`.
PlanReport computePlanReport({
  required List<RoomModel> rooms,
  Map<String, dynamic>? site,
  String version = 'live',
}) {
  final validRooms = rooms.where((r) => r.width > 0 && r.height > 0).toList();

  final carpetPerFloor = <int, double>{};
  final byType = <String, double>{};
  var total = 0.0;
  double builtUp = 0.0;

  final byFloorRects = <int, List<Rect>>{};

  for (final r in validRooms) {
    final areaSqFt = (r.width * r.height) / 64;

    carpetPerFloor[r.floor] = (carpetPerFloor[r.floor] ?? 0) + areaSqFt;

    byType[r.type.name] = (byType[r.type.name] ?? 0) + areaSqFt;

    total += areaSqFt;
    builtUp += areaSqFt;

    byFloorRects
        .putIfAbsent(r.floor, () => [])
        .add(Rect.fromLTWH(r.x, r.y, r.width, r.height));
  }

  final issues = <PlanIssue>[];

  double siteNumber(String key, double fallback) {
    final value = site?[key];

    if (value is num && value > 0) {
      return value.toDouble();
    }

    if (value is String) {
      final parsed = double.tryParse(value);

      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }

    return fallback;
  }

  final constructionRate = siteNumber('constructionRatePerSqFt', 1800);

  final finishRate = siteNumber(
    'floorFinishRatePerSqFt',
    PredefinedMaterials.defaultMaterial.price * 60,
  );

  final estimatedConstructionCost = (builtUp * constructionRate).round();

  final estimatedFinishCost = (total * finishRate).round();

  final totalEstimatedCost = estimatedConstructionCost + estimatedFinishCost;

  // Check for overlapping rooms on the same floor.
  for (final entry in byFloorRects.entries) {
    final rects = entry.value;

    for (int i = 0; i < rects.length; i++) {
      for (int j = i + 1; j < rects.length; j++) {
        if (rects[i].overlaps(rects[j])) {
          issues.add(
            PlanIssue(
              code: 'ROOM_OVERLAP',
              severity: 'warning',
              message: 'Two rooms overlap on floor ${entry.key + 1}.',
            ),
          );
        }
      }
    }
  }

  // Check whether the ground floor has a living room.
  final hasGroundLiving = validRooms.any(
    (r) => r.floor == 0 && r.type == RoomType.living,
  );

  if (!hasGroundLiving) {
    issues.add(
      const PlanIssue(
        code: 'NO_GROUND_LIVING',
        severity: 'warning',
        message:
            'No living room on the ground floor. Reserve one for a '
            'functional entrance.',
      ),
    );
  }

  // Calculate plot area for validation.
  double? plot;

  final w = site?['plotWidthFeet'];
  final d = site?['plotDepthFeet'];

  double? parseDimension(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  final plotWidth = parseDimension(w);
  final plotDepth = parseDimension(d);

  if (plotWidth != null &&
      plotDepth != null &&
      plotWidth > 0 &&
      plotDepth > 0) {
    plot = plotWidth * plotDepth;
  }

  if (plot != null && total > plot) {
    issues.add(
      PlanIssue(
        code: 'OVER_PROGRAMMED',
        severity: 'warning',
        message:
            'Rooms need ~${total.round()} sq.ft but the plot is only '
            '~${plot.round()} sq.ft.',
      ),
    );
  }

  // Check whether the estimated cost exceeds the target budget.
  final budget = site?['budget'];

  final budgetAmount = budget is num
      ? budget.toDouble()
      : budget is String
      ? double.tryParse(budget)
      : null;

  if (budgetAmount != null &&
      budgetAmount > 0 &&
      totalEstimatedCost > budgetAmount) {
    issues.add(
      PlanIssue(
        code: 'BUDGET_EXCEEDED',
        severity: 'warning',
        message:
            'Estimated budget is INR ${totalEstimatedCost.round()} '
            'while the target budget is INR ${budgetAmount.round()}.',
      ),
    );
  }

  final floorSet = validRooms.map((r) => r.floor).toSet();

  final floorCount = floorSet.isEmpty
      ? 0
      : floorSet.reduce((a, b) => a > b ? a : b) + 1;

  return PlanReport(
    roomCount: validRooms.length,
    floorCount: floorCount,
    carpetSqFtPerFloor: carpetPerFloor.map((k, v) => MapEntry(k, v.round())),
    byRoomTypeSqFt: byType.map((k, v) => MapEntry(k, v.round())),
    totalCarpetSqFt: total.round(),
    builtUpSqFt: builtUp,
    constructionRatePerSqFt: constructionRate,
    floorFinishRatePerSqFt: finishRate,
    estimatedConstructionCost: estimatedConstructionCost,
    estimatedFinishCost: estimatedFinishCost,
    totalEstimatedCost: totalEstimatedCost,
    site: site,
    issues: issues,
    version: version,
  );
}

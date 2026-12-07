import 'dart:ui';

/// Shared world-space geometry for plan generation and rendering.
///
/// The planner lays rooms out in a buildable area of
/// [kPlanBuildableWidthPx] x [kPlanBuildableHeightPx] starting at
/// [kPlanOriginX]/[kPlanOriginY], which yields a canvas of
/// [kPlanRightPx] x [kPlanBottomPx] overall.
const double kPlanOriginX = 20.0;
const double kPlanOriginY = 20.0;
const double kPlanBuildableWidthPx = 320.0;
const double kPlanBuildableHeightPx = 600.0;
const double kPlanRightPx = kPlanOriginX + kPlanBuildableWidthPx; // 340
const double kPlanBottomPx = kPlanOriginY + kPlanBuildableHeightPx; // 620

/// One plan foot maps to this many canvas pixels.
const double kPxPerFoot = 8.0;

/// Snap grid used by the planner and the editor.
const double kPlanGrid = 20.0;

/// Clamps applied to plot-derived buildable sizes (in px).
const double kMinBuildableWidthPx = 220.0;
const double kMinBuildableDepthPx = 320.0;

/// Converts a stored plan length to canvas pixels.
///
/// The planner stores generic rooms in feet and template rooms in px; the
/// renderer interprets any length <= 30 as feet. Keep that single
/// interpretation here so validation and rendering never disagree.
double planLengthToPx(double v) => v <= 30 ? v * kPxPerFoot : v;

/// Bounds rect of a plan room in canvas pixels.
Rect planRoomRect(Map<String, dynamic> room) => Rect.fromLTWH(
      (room['x'] as num?)?.toDouble() ?? 0,
      (room['y'] as num?)?.toDouble() ?? 0,
      planLengthToPx((room['width'] as num?)?.toDouble() ?? 0),
      planLengthToPx((room['height'] as num?)?.toDouble() ?? 0),
    );

/// Bounds rect of a plan structure in canvas pixels (structures are stored in px).
Rect planStructureRect(Map<String, dynamic> s) => Rect.fromLTWH(
      (s['x'] as num?)?.toDouble() ?? 0,
      (s['y'] as num?)?.toDouble() ?? 0,
      (s['width'] as num?)?.toDouble() ?? 0,
      (s['height'] as num?)?.toDouble() ?? 0,
    );

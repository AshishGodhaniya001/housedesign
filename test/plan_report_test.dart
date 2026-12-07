import 'package:flutter_test/flutter_test.dart';

import 'package:royalnest_planner/models/room_model.dart';
import 'package:royalnest_planner/services/plan_report.dart';

RoomModel room({
  required String name,
  required RoomType type,
  required double x,
  required double y,
  required double wPx,
  required double hPx,
  int floor = 0,
}) {
  return RoomModel(
    name: name,
    type: type,
    x: x,
    y: y,
    width: wPx,
    height: hPx,
    floor: floor,
  );
}

void main() {
  group('computePlanReport', () {
    test('computes carpet area in sq ft from px dimensions', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Kitchen',
            type: RoomType.kitchen,
            x: 20,
            y: 20,
            wPx: 80, // 10 ft
            hPx: 64, // 8 ft  -> 80 sq ft
          ),
          room(
            name: 'Bedroom',
            type: RoomType.bedroom,
            x: 110,
            y: 20,
            wPx: 96, // 12 ft
            hPx: 80, // 10 ft -> 120 sq ft
          ),
        ],
      );

      expect(report.totalCarpetSqFt, 200);
      expect(report.byRoomTypeSqFt[RoomType.kitchen.name], 80);
      expect(report.byRoomTypeSqFt[RoomType.bedroom.name], 120);
      expect(report.carpetSqFtPerFloor[0], 200);
      expect(report.roomCount, 2);
    });

    test('separates carpet area across floors', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Living',
            type: RoomType.living,
            x: 20,
            y: 20,
            wPx: 128,
            hPx: 96,
          ),
          room(
            name: 'Bedroom',
            type: RoomType.bedroom,
            x: 20,
            y: 20,
            wPx: 96,
            hPx: 80,
            floor: 1,
          ),
        ],
      );

      // Living 16x12 = 192, Bedroom 12x10 = 120
      expect(report.carpetSqFtPerFloor[0], 192);
      expect(report.carpetSqFtPerFloor[1], 120);
      expect(report.totalCarpetSqFt, 312);
      expect(report.floorCount, 2);
    });

    test('reports coverage against the site plot', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Studio',
            type: RoomType.living,
            x: 20,
            y: 20,
            wPx: 160,
            hPx: 120,
          ),
        ],
        site: {'plotWidthFeet': 40.0, 'plotDepthFeet': 60.0},
      );

      // 20x15 = 300 sqft on a 2400 sqft plot.
      expect(report.plotSqFt, 2400);
      expect(report.coveragePct, '12.5%');
      expect(report.plotLabel, '40 × 60 ft');
    });

    test('computes early construction and finish cost estimate', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Living',
            type: RoomType.living,
            x: 20,
            y: 20,
            wPx: 160,
            hPx: 120,
          ),
        ],
        site: {'constructionRatePerSqFt': 2000, 'floorFinishRatePerSqFt': 150},
      );

      // 20x15 = 300 sq ft.
      expect(report.estimatedConstructionCost, 600000);
      expect(report.estimatedFinishCost, 45000);
      expect(report.totalEstimatedCost, 645000);
    });

    test('flags overlapping rooms on the same floor', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Room A',
            type: RoomType.bedroom,
            x: 20,
            y: 20,
            wPx: 100,
            hPx: 80,
          ),
          room(
            name: 'Room B',
            type: RoomType.bathroom,
            x: 60,
            y: 40,
            wPx: 80,
            hPx: 60,
          ),
        ],
      );

      expect(report.issues, isNotEmpty);
      expect(report.issues.any((i) => i.code == 'ROOM_OVERLAP'), isTrue);
    });

    test('flags a plan with no ground-floor living room', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Kitchen',
            type: RoomType.kitchen,
            x: 20,
            y: 20,
            wPx: 80,
            hPx: 64,
          ),
          room(
            name: 'Bedroom',
            type: RoomType.bedroom,
            x: 20,
            y: 100,
            wPx: 96,
            hPx: 80,
          ),
        ],
      );

      expect(report.issues.any((i) => i.code == 'NO_GROUND_LIVING'), isTrue);
    });

    test('a clean ground-floor plan reports no issues', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Living',
            type: RoomType.living,
            x: 20,
            y: 20,
            wPx: 128,
            hPx: 96,
          ),
          room(
            name: 'Kitchen',
            type: RoomType.kitchen,
            x: 160,
            y: 20,
            wPx: 80,
            hPx: 64,
          ),
        ],
        site: {'plotWidthFeet': 40.0, 'plotDepthFeet': 60.0},
      );

      expect(report.issues, isEmpty);
    });

    test('ignores rooms with invalid zero dimensions', () {
      final report = computePlanReport(
        rooms: [
          room(
            name: 'Broken',
            type: RoomType.other,
            x: 0,
            y: 0,
            wPx: 0,
            hPx: 0,
          ),
          room(
            name: 'Living',
            type: RoomType.living,
            x: 20,
            y: 20,
            wPx: 128,
            hPx: 96,
          ),
        ],
      );

      expect(report.roomCount, 1);
      expect(report.totalCarpetSqFt, 192);
      expect(report.issues.any((i) => i.code == 'ROOM_OVERLAP'), isFalse);
    });
  });
}

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:royalnest_planner/models/room_model.dart';
import 'package:royalnest_planner/models/structure_model.dart';
import 'package:royalnest_planner/services/auto_planner.dart';
import 'package:royalnest_planner/services/layout_storage.dart';
import 'package:royalnest_planner/utils/canvas_geometry.dart';

Map<RoomType, int> blankCounts([Map<RoomType, int> override = const {}]) {
  final all = <RoomType, int>{for (final t in RoomType.values) t: 0};
  all.addAll(override);
  return all;
}

void main() {
  group('AutoPlanner 1BHK template', () {
    test('matches 1bhk template and places rooms on floor 0', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
        }),
      ).build();

      expect(plan['floors'], 1);
      expect(plan['templateKind'], '1bhk');
      final rooms = plan['rooms'] as List;
      expect(rooms, hasLength(4));
      for (final r in rooms) {
        expect((r as Map)['floor'], 0);
      }
      final structures = plan['structures'] as List;
      expect(structures, isNotEmpty);
    });

    test('returns null template for non-matching single-floor mix', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 2,
          RoomType.dining: 1,
        }),
      ).build();
      expect(plan.containsKey('templateKind'), isFalse);
    });

    test('2bhk, 3bhk and 4bhk templates match their room mixes', () {
      final cases = <String, Map<RoomType, int>>{
        '2bhk': {
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 2,
        },
        '3bhk': {
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 2,
          RoomType.bedroom: 3,
        },
        '4bhk': {
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 2,
          RoomType.bedroom: 4,
          RoomType.utility: 1,
        },
      };
      final expectedRoomCounts = {'2bhk': 5, '3bhk': 7, '4bhk': 9};

      for (final entry in cases.entries) {
        final plan = AutoPlanner(
          floors: 1,
          counts: blankCounts(entry.value),
        ).build();
        expect(plan['templateKind'], entry.key);
        expect(plan['floors'], 1);
        final rooms = plan['rooms'] as List;
        expect(rooms, hasLength(expectedRoomCounts[entry.key]));
        for (final r in rooms) {
          expect((r as Map)['floor'], 0);
        }
        expect(plan['structures'] as List, isNotEmpty);
      }
    });
  });

  group('AutoPlanner generic generation', () {
    test('places every requested room and stays inside the canvas', () {
      final counts = blankCounts({
        RoomType.bedroom: 3,
        RoomType.bathroom: 2,
        RoomType.kitchen: 1,
        RoomType.living: 1,
        RoomType.dining: 1,
        RoomType.balcony: 2,
      });
      final plan = AutoPlanner(
        floors: 2,
        counts: counts,
        attachedBathrooms: 2,
      ).build();

      final rooms = plan['rooms'] as List<dynamic>;

      final byType = <String, int>{};
      for (final r in rooms) {
        final map = r as Map<String, dynamic>;
        byType[map['type']] = (byType[map['type']] ?? 0) + 1;
        final x = map['x'] as num;
        final y = map['y'] as num;
        final w = (map['width'] as num) * 8;
        final h = (map['height'] as num) * 8;
        final f = map['floor'] as num;
        expect(f, greaterThanOrEqualTo(0));
        expect(f, lessThan(2));
        expect(x, greaterThanOrEqualTo(kPlanOriginX));
        expect(y, greaterThanOrEqualTo(kPlanOriginY));
        expect(x + w, lessThanOrEqualTo(kPlanRightPx + 0.01));
        expect(y + h, lessThanOrEqualTo(kPlanBottomPx + 0.01));
      }

      for (final type in counts.keys) {
        if (counts[type] == null || counts[type] == 0) continue;
        expect(
          byType[type.name],
          counts[type],
          reason: 'expected ${counts[type]} of ${type.name}',
        );
      }
    });

    test('generated rooms on the same floor do not overlap', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.bedroom: 2,
          RoomType.bathroom: 1,
          RoomType.kitchen: 1,
          RoomType.living: 1,
          RoomType.dining: 1,
          RoomType.studyRoom: 1,
        }),
        attachedBathrooms: 1,
      ).build();

      final rooms = plan['rooms'] as List<dynamic>;
      Rect rectOf(Map<String, dynamic> r) => Rect.fromLTWH(
        r['x'] as double,
        r['y'] as double,
        (r['width'] as num) * 8,
        (r['height'] as num) * 8,
      );
      for (int i = 0; i < rooms.length; i++) {
        final a = rooms[i] as Map<String, dynamic>;
        final ra = rectOf(a);
        for (int j = i + 1; j < rooms.length; j++) {
          final b = rooms[j] as Map<String, dynamic>;
          final rb = rectOf(b);
          if (a['floor'] != b['floor']) continue;
          expect(
            ra.overlaps(rb),
            isFalse,
            reason: '${a['name']} overlaps ${b['name']}',
          );
        }
      }
    });

    test('balcony split distributes balconies per floor', () {
      final plan = AutoPlanner(
        floors: 3,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
          RoomType.balcony: 0,
        }),
        balconySplit: '1,0,2',
      ).build();

      final rooms = plan['rooms'] as List<dynamic>;
      final perFloor = <int, int>{0: 0, 1: 0, 2: 0};
      for (final r in rooms) {
        if ((r as Map)['type'] == 'balcony') {
          perFloor[r['floor']] = perFloor[r['floor']]! + 1;
        }
      }
      expect(perFloor[0], 1);
      expect(perFloor[1], 0);
      expect(perFloor[2], 2);
    });

    test('multi-floor plans include a linked stair core on every floor', () {
      final plan = AutoPlanner(
        floors: 3,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 2,
          RoomType.bedroom: 3,
          RoomType.stairs: 1,
        }),
        attachedBathrooms: 1,
      ).build();

      final rooms = plan['rooms'] as List<dynamic>;
      final stairFloors = rooms
          .where((r) => (r as Map)['type'] == 'stairs')
          .map((r) => r['floor'] as int)
          .toSet();
      expect(stairFloors, {0, 1, 2});
    });

    test('site options add metadata, parking and suppress corridors', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
          RoomType.studyRoom: 1,
          RoomType.utility: 1,
          RoomType.storeRoom: 1,
        }),
        plotWidthFeet: 32,
        plotDepthFeet: 50,
        roadSide: PlanDirection.east,
        entranceSide: PlanDirection.east,
        parkingSpots: 1,
        includeCorridors: false,
      ).build();

      final site = plan['site'] as Map<String, dynamic>;
      expect(site['plotWidthFeet'], 32);
      expect(site['plotDepthFeet'], 50);
      expect(site['roadSide'], 'east');
      expect(site['entranceSide'], 'east');
      expect(site['parkingSpots'], 1);
      expect(site['includeCorridors'], false);

      final rooms = plan['rooms'] as List<dynamic>;
      expect(
        rooms.where((r) => (r as Map)['type'] == RoomType.garage.name),
        hasLength(1),
      );
      expect(
        rooms.where(
          (r) => ((r as Map)['customName'] ?? '').toString() == 'Corridor',
        ),
        isEmpty,
      );
    });

    test('disabled kitchen-dining adjacency still places both rooms', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.dining: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
        }),
        preferKitchenDiningAdjacency: false,
      ).build();

      final roomTypes = (plan['rooms'] as List<dynamic>)
          .map((r) => (r as Map)['type'])
          .toList();
      expect(roomTypes, contains(RoomType.kitchen.name));
      expect(roomTypes, contains(RoomType.dining.name));
    });
  });

  group('AutoPlanner industry features', () {
    Map<String, dynamic> kitchenRoom(Map<String, dynamic> plan) =>
        (plan['rooms'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .firstWhere((r) => r['type'] == RoomType.kitchen.name);

    test('build is deterministic for identical inputs', () {
      Map<String, dynamic> buildTwoFloor() => AutoPlanner(
        floors: 2,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.dining: 1,
          RoomType.bedroom: 3,
          RoomType.bathroom: 2,
          RoomType.balcony: 2,
          RoomType.stairs: 1,
        }),
        attachedBathrooms: 1,
      ).build();

      final first = buildTwoFloor();
      final second = buildTwoFloor();
      expect(second, equals(first));
    });

    test('plan exposes version, areas and issues metadata', () {
      final plan = AutoPlanner(
        floors: 2,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.dining: 1,
          RoomType.bedroom: 2,
          RoomType.bathroom: 1,
        }),
      ).build();

      expect(plan['version'], isNotEmpty);
      expect(plan['issues'], isA<List>());
      expect(plan['areas'], isA<Map<String, dynamic>>());

      final areas = plan['areas'] as Map<String, dynamic>;
      expect(areas['totalCarpetSqFt'], greaterThan(0));
      expect(areas['plotSqFt'], 40 * 75);
      expect(areas['byRoomTypeSqFt'], contains(RoomType.kitchen.name));
    });

    test('area totals match the sum of room areas per floor', () {
      final plan = AutoPlanner(
        floors: 2,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.dining: 1,
          RoomType.bedroom: 2,
          RoomType.bathroom: 1,
          RoomType.stairs: 1,
        }),
        attachedBathrooms: 1,
      ).build();

      final rooms = (plan['rooms'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final expectedPerFloor = <int, double>{};
      for (final r in rooms) {
        final f = r['floor'] as int;
        final area =
            (r['width'] as num).toDouble() * (r['height'] as num).toDouble();
        expectedPerFloor[f] = (expectedPerFloor[f] ?? 0) + area;
      }

      final areas = plan['areas'] as Map<String, dynamic>;
      final reported =
          areas['carpetSqFtPerFloor'] as Map<String, dynamic>;
      for (final f in expectedPerFloor.keys) {
        expect(reported['$f'], expectedPerFloor[f]!.round());
      }
    });

    test('larger plots produce larger room sizes via adaptive scale', () {
      final small = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
          RoomType.balcony: 1,
        }),
      ).build();
      final large = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 1,
          RoomType.balcony: 1,
        }),
        plotWidthFeet: 60,
        plotDepthFeet: 90,
      ).build();

      final smallScale =
          (small['site'] as Map<String, dynamic>)['roomScale'] as double;
      final largeScale =
          (large['site'] as Map<String, dynamic>)['roomScale'] as double;
      expect(largeScale, greaterThan(smallScale));

      final smallKitchen = kitchenRoom(small);
      final largeKitchen = kitchenRoom(large);
      expect(
        (largeKitchen['width'] as num).toDouble(),
        greaterThan((smallKitchen['width'] as num).toDouble()),
      );
    });

    test('over-programmed request reports a warning issue', () {
      final plan = AutoPlanner(
        floors: 1,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.bathroom: 1,
          RoomType.bedroom: 14,
        }),
        plotWidthFeet: 28,
        plotDepthFeet: 40,
      ).build();

      final issues = plan['issues'] as List<dynamic>;
      final codes = issues.map((i) => (i as Map)['code']).toList();
      expect(codes, contains('OVER_PROGRAMMED'));
    });

    test('stress generation stays overlap-free and inside the canvas', () {
      final plan = AutoPlanner(
        floors: 2,
        counts: blankCounts({
          RoomType.living: 1,
          RoomType.kitchen: 1,
          RoomType.dining: 1,
          RoomType.bedroom: 6,
          RoomType.bathroom: 2,
          RoomType.balcony: 1,
          RoomType.stairs: 1,
        }),
        plotWidthFeet: 28,
        plotDepthFeet: 40,
        attachedBathrooms: 1,
      ).build();

      final issues = plan['issues'] as List<dynamic>;
      final codes = issues.map((i) => (i as Map)['code']).toList();
      expect(codes, isNot(contains('ROOM_OVERLAP')));

      final rooms = (plan['rooms'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final byFloor = <int, List<Rect>>{};
      for (final r in rooms) {
        final f = r['floor'] as int;
        byFloor.putIfAbsent(f, () => []);
        final rect = Rect.fromLTWH(
          (r['x'] as num).toDouble(),
          (r['y'] as num).toDouble(),
          (r['width'] as num).toDouble() * 8,
          (r['height'] as num).toDouble() * 8,
        );
        expect(rect.right, lessThanOrEqualTo(kPlanRightPx + 0.01));
        expect(rect.bottom, lessThanOrEqualTo(kPlanBottomPx + 0.01));
        byFloor[f]!.add(rect);
      }
      for (final floorRects in byFloor.values) {
        for (int i = 0; i < floorRects.length; i++) {
          for (int j = i + 1; j < floorRects.length; j++) {
            expect(floorRects[i].overlaps(floorRects[j]), isFalse);
          }
        }
      }
    });
  });

  group('RoomModel JSON round-trip', () {
    test('toJson/fromJson preserves all fields', () {
      final room = RoomModel(
        name: 'Master Bedroom',
        type: RoomType.bedroom,
        x: 12.5,
        y: 30,
        width: 12,
        height: 10,
        floor: 1,
        customName: 'Parent Suite',
        height3D: 3.5,
      );
      final restored = RoomModel.fromJson(room.toJson());
      expect(restored.name, room.name);
      expect(restored.type, room.type);
      expect(restored.x, room.x);
      expect(restored.y, room.y);
      expect(restored.width, room.width);
      expect(restored.height, room.height);
      expect(restored.floor, room.floor);
      expect(restored.customName, room.customName);
      expect(restored.height3D, room.height3D);
    });

    test(
      'unknown type falls back to other and missing floor defaults to 0',
      () {
        final restored = RoomModel.fromJson({
          'name': 'X',
          'type': 'hyperdrive',
          'x': 0,
          'y': 0,
          'width': 4,
          'height': 4,
        });
        expect(restored.type, RoomType.other);
        expect(restored.floor, 0);
        expect(restored.height3D, 3.0);
      },
    );

    test('copy creates an independent instance', () {
      final room = RoomModel(
        name: 'Kitchen',
        type: RoomType.kitchen,
        x: 0,
        y: 0,
        width: 10,
        height: 8,
        floor: 0,
      );
      final copy = room.copy();
      copy.name = 'Changed';
      expect(room.name, 'Kitchen');
      expect(copy.name, 'Changed');
    });
  });

  group('LocalLayout JSON round-trip', () {
    test('preserves full offline layout state', () {
      final layout = LocalLayout(
        name: 'Offline Villa',
        rooms: [
          RoomModel(
            name: 'Living Room',
            type: RoomType.living,
            x: 20,
            y: 40,
            width: 120,
            height: 96,
            floor: 0,
            customName: 'Family Lounge',
            height3D: 3.4,
          ),
        ],
        structures: [
          StructureModel(
            type: StructureType.window,
            x: 40,
            y: 40,
            width: 48,
            height: 6,
            floor: 0,
            rotation: 1.57,
          ),
        ],
        floorLevels: [0, 1],
        currentFloor: 1,
        wallThickness: 8,
        useMeters: true,
        savedAt: DateTime.parse('2026-08-09T10:00:00.000Z'),
      );

      final restored = LocalLayout.fromJson(layout.toJson());
      expect(restored.name, 'Offline Villa');
      expect(restored.rooms, hasLength(1));
      expect(restored.rooms.first.customName, 'Family Lounge');
      expect(restored.structures, hasLength(1));
      expect(restored.structures.first.type, StructureType.window);
      expect(restored.floorLevels, [0, 1]);
      expect(restored.currentFloor, 1);
      expect(restored.wallThickness, 8);
      expect(restored.useMeters, true);
    });
  });

  group('AutoPlanner geometry smoke', () {
    test('every generation path keeps rooms inside the shared canvas bounds', () {
      final scenarios = <Map<String, dynamic>>[
        {
          'label': '1bhk template',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.bathroom: 1,
            RoomType.bedroom: 1,
          },
        },
        {
          'label': '2bhk template',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.bathroom: 1,
            RoomType.bedroom: 2,
          },
        },
        {
          'label': '3bhk template',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.bathroom: 2,
            RoomType.bedroom: 3,
          },
        },
        {
          'label': '4bhk template',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.bathroom: 2,
            RoomType.bedroom: 4,
            RoomType.utility: 1,
          },
        },
        {
          'label': 'generic compact single floor',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.dining: 1,
            RoomType.bedroom: 2,
            RoomType.bathroom: 1,
            RoomType.balcony: 1,
          },
          'plotWidthFeet': 28,
          'plotDepthFeet': 40,
        },
        {
          'label': 'generic multi-floor with stairs',
          'floors': 3,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.dining: 1,
            RoomType.bedroom: 4,
            RoomType.bathroom: 2,
            RoomType.balcony: 2,
            RoomType.stairs: 1,
          },
        },
        {
          'label': 'generic with parking',
          'floors': 1,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.dining: 1,
            RoomType.bedroom: 2,
            RoomType.bathroom: 1,
            RoomType.balcony: 1,
          },
          'parkingSpots': 2,
        },
        {
          'label': 'generic no corridors',
          'floors': 2,
          'counts': {
            RoomType.living: 1,
            RoomType.kitchen: 1,
            RoomType.bedroom: 3,
            RoomType.bathroom: 2,
          },
          'includeCorridors': false,
        },
      ];

      for (final scenario in scenarios) {
        final label = scenario['label'] as String;
        final plan = AutoPlanner(
          floors: scenario['floors'] as int,
          counts: blankCounts(
            (scenario['counts'] as Map<RoomType, int>),
          ),
          plotWidthFeet: (scenario['plotWidthFeet'] as num?)?.toDouble() ?? 40,
          plotDepthFeet: (scenario['plotDepthFeet'] as num?)?.toDouble() ?? 75,
          parkingSpots: (scenario['parkingSpots'] as int?) ?? 0,
          includeCorridors: (scenario['includeCorridors'] as bool?) ?? true,
        ).build();

        final rooms = (plan['rooms'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final byFloor = <int, List<Rect>>{};
        for (final room in rooms) {
          final rect = planRoomRect(room);
          final floor = (room['floor'] as num).toInt();
          byFloor.putIfAbsent(floor, () => []).add(rect);
          expect(
            rect.left,
            greaterThanOrEqualTo(kPlanOriginX - 0.01),
            reason: '$label: room left off canvas',
          );
          expect(
            rect.top,
            greaterThanOrEqualTo(kPlanOriginY - 0.01),
            reason: '$label: room top off canvas',
          );
          expect(
            rect.right,
            lessThanOrEqualTo(kPlanRightPx + 0.01),
            reason: '$label: room right off canvas',
          );
          expect(
            rect.bottom,
            lessThanOrEqualTo(kPlanBottomPx + 0.01),
            reason: '$label: room bottom off canvas',
          );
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
                expect(
                  overlapW > 0.01 && overlapH > 0.01,
                  isFalse,
                  reason: '$label: overlapping rooms on the same floor',
                );
              }
            }
          }
        }
      }
    });
  });
}

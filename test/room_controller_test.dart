import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:royalnest_planner/controllers/room_controller.dart';
import 'package:royalnest_planner/models/room_model.dart';
import 'package:royalnest_planner/models/structure_model.dart';

RoomModel _room({
  required String name,
  required double x,
  required double y,
  int floor = 0,
}) {
  return RoomModel(
    name: name,
    type: RoomType.bedroom,
    x: x,
    y: y,
    width: 80,
    height: 80,
    floor: floor,
  );
}

void main() {
  group('RoomController collision safety', () {
    test('moveRoomSafe blocks same-floor room overlap', () {
      final a = _room(name: 'A', x: 20, y: 20);
      final b = _room(name: 'B', x: 120, y: 20);
      final controller = RoomController([a, b], const []);

      final moved = controller.moveRoomSafe(
        a,
        80,
        0,
        const Size(360, 360),
        snap: false,
      );

      expect(moved, isFalse);
      expect(a.x, 20);
      expect(a.y, 20);
    });

    test('moveRoomSafe allows overlap on a different floor', () {
      final a = _room(name: 'A', x: 20, y: 20);
      final b = _room(name: 'B', x: 120, y: 20, floor: 1);
      final controller = RoomController([a, b], const []);

      final moved = controller.moveRoomSafe(
        a,
        100,
        0,
        const Size(360, 360),
        snap: false,
      );

      expect(moved, isTrue);
      expect(a.x, 120);
      expect(a.y, 20);
    });

    test('resizeRoomFromCornerSafe blocks expansion into another room', () {
      final a = _room(name: 'A', x: 20, y: 20);
      final b = _room(name: 'B', x: 120, y: 20);
      final controller = RoomController([a, b], const []);

      final resized = controller.resizeRoomFromCornerSafe(
        a,
        RoomResizeCorner.rightCenter,
        const Offset(40, 0),
        const Size(360, 360),
      );

      expect(resized, isFalse);
      expect(a.width, 80);
    });

    test('moveRoomSafe still blocks pillar overlap', () {
      final room = _room(name: 'A', x: 20, y: 20);
      final pillar = StructureModel(
        type: StructureType.pillar,
        x: 130,
        y: 30,
        width: 18,
        height: 18,
        floor: 0,
      );
      final controller = RoomController([room], [pillar]);

      final moved = controller.moveRoomSafe(
        room,
        100,
        0,
        const Size(360, 360),
        snap: false,
      );

      expect(moved, isFalse);
      expect(room.x, 20);
    });
  });
}

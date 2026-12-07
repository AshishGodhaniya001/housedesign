import 'dart:math';

import '../models/room_model.dart';
import '../models/wall_model.dart';
import 'dart:ui';

class WallGenerator {
  static List<WallModel> fromRooms(
    List<RoomModel> rooms,
    double thickness,
    int floor,
  ) {
    final edgeCounts = <String, int>{};
    final edgeToRoom = <String, List<Offset>>{};

    String edgeKey(Offset a, Offset b) {
      final aKey = Point(a.dx, a.dy);
      final bKey = Point(b.dx, b.dy);
      if (aKey.x < bKey.x || (aKey.x == bKey.x && aKey.y < bKey.y)) {
        return '${aKey.x},${aKey.y}-${bKey.x},${bKey.y}';
      } else {
        return '${bKey.x},${bKey.y}-${aKey.x},${aKey.y}';
      }
    }

    void addEdge(Offset a, Offset b) {
      final key = edgeKey(a, b);
      edgeCounts.update(key, (value) => value + 1, ifAbsent: () {
        edgeToRoom[key] = [a, b];
        return 1;
      });
    }

    for (final r in rooms.where((e) => e.floor == floor)) {
      addEdge(
        Offset(r.x, r.y),
        Offset(r.x + r.width, r.y),
      ); // top

      addEdge(
        Offset(r.x, r.y + r.height),
        Offset(r.x + r.width, r.y + r.height),
      ); // bottom

      addEdge(
        Offset(r.x, r.y),
        Offset(r.x, r.y + r.height),
      ); // left

      addEdge(
        Offset(r.x + r.width, r.y),
        Offset(r.x + r.width, r.y + r.height),
      ); // right
    }

    final walls = <WallModel>[];
    edgeCounts.forEach((key, count) {
      if (count == 1) {
        final points = edgeToRoom[key]!;
        walls.add(
          WallModel(
            start: points[0],
            end: points[1],
            thickness: thickness,
            floor: floor,
          ),
        );
      }
    });

    return walls;
  }
}
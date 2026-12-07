import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/room_model.dart';
import '../models/structure_model.dart';

class LayoutStorage {
  static const String _fileName = 'floor_layout.json';
  static const int _schemaVersion = 2;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<void> save(List<RoomModel> rooms) async {
    await saveLayout(
      LocalLayout(
        rooms: rooms,
        floorLevels: {...rooms.map((room) => room.floor)}.toList()..sort(),
      ),
    );
  }

  static Future<void> saveLayout(LocalLayout layout) async {
    final file = await _file();
    final jsonStr = jsonEncode(layout.toJson());
    await file.writeAsString(jsonStr);
  }

  static Future<List<RoomModel>> load() async {
    final layout = await loadLayout();
    return layout?.rooms ?? [];
  }

  static Future<LocalLayout?> loadLayout() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final jsonStr = await file.readAsString();
    final decoded = jsonDecode(jsonStr);
    if (decoded is List) {
      final rooms = decoded
          .whereType<Map>()
          .map(
            (e) =>
                RoomModel.fromJson(e.map((k, v) => MapEntry(k.toString(), v))),
          )
          .toList();
      return LocalLayout(
        rooms: rooms,
        floorLevels: {...rooms.map((room) => room.floor)}.toList()..sort(),
      );
    }
    if (decoded is Map) {
      return LocalLayout.fromJson(
        decoded.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    return null;
  }
}

class LocalLayout {
  LocalLayout({
    required this.rooms,
    this.structures = const [],
    List<int>? floorLevels,
    this.currentFloor = 0,
    this.name,
    this.wallThickness = 6.0,
    this.useMeters = false,
    this.savedAt,
  }) : floorLevels = (floorLevels == null || floorLevels.isEmpty)
           ? [0]
           : (List<int>.from(floorLevels)..sort());

  final List<RoomModel> rooms;
  final List<StructureModel> structures;
  final List<int> floorLevels;
  final int currentFloor;
  final String? name;
  final double wallThickness;
  final bool useMeters;
  final DateTime? savedAt;

  Map<String, dynamic> toJson() => {
    'schemaVersion': LayoutStorage._schemaVersion,
    'name': name,
    'rooms': rooms.map((room) => room.toJson()).toList(),
    'structures': structures.map((structure) => structure.toJson()).toList(),
    'floorLevels': floorLevels,
    'currentFloor': currentFloor,
    'wallThickness': wallThickness,
    'useMeters': useMeters,
    'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
  };

  factory LocalLayout.fromJson(Map<String, dynamic> json) {
    final rawRooms = json['rooms'];
    final rooms = rawRooms is List
        ? rawRooms
              .whereType<Map>()
              .map(
                (e) => RoomModel.fromJson(
                  e.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
              .toList()
        : <RoomModel>[];
    final rawStructures = json['structures'];
    final structures = rawStructures is List
        ? rawStructures
              .whereType<Map>()
              .map(
                (e) => StructureModel.fromJson(
                  e.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
              .toList()
        : <StructureModel>[];
    final rawFloors = json['floorLevels'];
    final floorLevels = rawFloors is List
        ? rawFloors.whereType<num>().map((e) => e.toInt()).toSet().toList()
        : {
            ...rooms.map((room) => room.floor),
            ...structures.map((structure) => structure.floor),
          }.toList();

    return LocalLayout(
      rooms: rooms,
      structures: structures,
      floorLevels: floorLevels..sort(),
      currentFloor: (json['currentFloor'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : null,
      wallThickness: (json['wallThickness'] as num?)?.toDouble() ?? 6.0,
      useMeters: json['useMeters'] == true,
      savedAt: DateTime.tryParse((json['savedAt'] ?? '').toString()),
    );
  }
}

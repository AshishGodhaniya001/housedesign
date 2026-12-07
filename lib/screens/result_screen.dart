import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import '../controllers/room_controller.dart';
import '../controllers/wall_generator.dart';
import '../models/room_model.dart';
import '../models/structure_model.dart';
import '../models/wall_model.dart';
import '../services/api_service.dart';
import '../services/auto_planner.dart';
import '../services/layout_storage.dart';
import '../services/plan_report.dart';
import '../services/scene_exporter.dart';
import '../services/session_storage.dart';
import '../theme/app_colors.dart';
import '../utils/pdf_exporter.dart';
import '../widgets/ai_edit_chat_sheet.dart';
import '../widgets/editable_floor_view.dart';
import '../widgets/plan_report_sheet.dart';
import 'preview_3d_screen.dart';

enum _TopAction {
  undo,
  redo,
  zoomIn,
  zoomOut,
  zoomReset,
  fitToScreen,
  togglePanMode,
  exportPdf,
  exportPng,
  save,
  saveAs,
  load,
  toggleUnit,
  export3d,
  preview3d,
  report,
  inspect,
  duplicate,
  tidy,
}

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen>
    with TickerProviderStateMixin {
  static const double _rulerStrip = 24.0;

  final GlobalKey _repaintKey = GlobalKey();
  final GlobalKey<EditableFloorViewState> _editorKey =
      GlobalKey<EditableFloorViewState>();
  final TransformationController _zoomController = TransformationController();
  TabController? _floorTabController;

  double wallThickness = 6.0;
  bool useMeters = false;

  List<RoomModel> rooms = [];
  List<WallModel> walls = [];
  List<StructureModel> structures = [];
  List<int> floorLevels = [0];
  int currentFloor = 0;
  bool _initialized = false;
  Size _canvasSize = const Size(360, 640);
  Size _viewportSize = Size.zero;
  double _zoomLevel = 1.0;
  bool _panMode = false;
  bool _didAutoFit = false;
  int? _currentLayoutId;
  String? _currentLayoutName;
  Map<String, dynamic>? _planSite;
  Map<String, dynamic>? _aiProgram;
  final List<_LayoutSnapshot> _undoHistory = [];
  final List<_LayoutSnapshot> _redoHistory = [];
  _LayoutSnapshot? _lastCommittedSnapshot;
  String? _lastSavedSignature;

  @override
  void dispose() {
    _floorTabController?.removeListener(_onFloorTabChanged);
    _floorTabController?.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  void _onFloorTabChanged() {
    final controller = _floorTabController;
    if (controller == null || controller.indexIsChanging) return;
    final tabs = floors;
    final index = controller.index;
    if (index < 0 || index >= tabs.length) return;
    if (currentFloor == tabs[index]) return;
    setState(() {
      currentFloor = tabs[index];
      _rebuildWalls();
    });
  }

  void _syncFloorTabController(List<int> tabs) {
    if (tabs.isEmpty) return;
    final desired = tabs.indexOf(currentFloor);
    final index = (desired < 0 ? 0 : desired).clamp(0, tabs.length - 1);

    final controller = _floorTabController;
    if (controller == null || controller.length != tabs.length) {
      final next = TabController(
        length: tabs.length,
        vsync: this,
        initialIndex: index,
      )..addListener(_onFloorTabChanged);
      _floorTabController = next;
      if (controller != null) {
        controller.removeListener(_onFloorTabChanged);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          controller.dispose();
        });
      }
      return;
    }

    if (controller.index != index && !controller.indexIsChanging) {
      controller.animateTo(index);
    }
  }

  List<int> get floors {
    final all = {
      ...floorLevels,
      ...rooms.map((r) => r.floor),
      ...structures.map((s) => s.floor),
    }.toList()..sort();
    return all.isEmpty ? [0] : all;
  }

  List<RoomModel> get roomsOfCurrentFloor =>
      rooms.where((r) => r.floor == currentFloor).toList();

  List<StructureModel> get structuresOfCurrentFloor =>
      structures.where((s) => s.floor == currentFloor).toList();

  List<WallModel> get wallsOfCurrentFloor =>
      WallGenerator.fromRooms(roomsOfCurrentFloor, wallThickness, currentFloor);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;

    final args = ModalRoute.of(context)?.settings.arguments;
    int requestedFloors = 1;
    bool autoOpen3d = false;
    int? requestedLayoutId;
    String? requestedLayoutName;
    Map<String, dynamic>? rawSite;
    final rawRooms = <Map<String, dynamic>>[];
    final rawStructures = <Map<String, dynamic>>[];

    if (args is Map) {
      final map = args.map((k, v) => MapEntry(k.toString(), v));
      requestedFloors = (map['floors'] as num?)?.toInt() ?? 1;
      autoOpen3d = map['open3d'] == true;
      requestedLayoutId = (map['layoutId'] as num?)?.toInt();
      final rawLayoutName = map['layoutName'];
      requestedLayoutName = rawLayoutName?.toString();
      if (map['site'] is Map) {
        rawSite = (map['site'] as Map).map((k, v) => MapEntry(k.toString(), v));
      }
      if (map['aiProgram'] is Map) {
        _aiProgram = (map['aiProgram'] as Map).map(
          (k, v) => MapEntry(k.toString(), v),
        );
      }
      final roomData = map['rooms'];
      final structureData = map['structures'];
      if (roomData is List) {
        for (final item in roomData) {
          if (item is Map) {
            rawRooms.add(item.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
      }
      if (structureData is List) {
        for (final item in structureData) {
          if (item is Map) {
            rawStructures.add(item.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
      }
    } else if (args is List) {
      for (final item in args) {
        if (item is Map) {
          rawRooms.add(item.map((k, v) => MapEntry(k.toString(), v)));
        }
      }
    }

    floorLevels = List.generate(math.max(requestedFloors, 1), (i) => i);

    final source = rawRooms.isEmpty
        ? [
            {'name': 'Living Room', 'width': 16.0, 'height': 12.0, 'floor': 0},
            {'name': 'Kitchen', 'width': 10.0, 'height': 8.0, 'floor': 0},
            {'name': 'Bedroom', 'width': 12.0, 'height': 10.0, 'floor': 0},
          ]
        : rawRooms;

    final placementCursor = <int, Offset>{};

    rooms = source.map((r) {
      final roomName = (r['name'] ?? 'Room').toString();
      final type = _roomTypeFromRaw(r, fallbackName: roomName);
      final floor = ((r['floor'] as num?)?.toInt() ?? 0).clamp(0, 100);

      final rawWidth = (r['width'] as num?)?.toDouble() ?? 12;
      final rawHeight = (r['height'] as num?)?.toDouble() ?? 10;

      final width = rawWidth <= 30 ? rawWidth * 8 : rawWidth;
      final height = rawHeight <= 30 ? rawHeight * 8 : rawHeight;

      final hasManualPosition = r.containsKey('x') && r.containsKey('y');
      late final double x;
      late final double y;

      if (hasManualPosition) {
        x = (r['x'] as num?)?.toDouble() ?? 20;
        y = (r['y'] as num?)?.toDouble() ?? 20;
      } else {
        final cursor = placementCursor[floor] ?? const Offset(20, 20);
        x = cursor.dx;
        y = cursor.dy;

        placementCursor[floor] = Offset(x + width + 6, y);
        if (placementCursor[floor]!.dx > 320) {
          placementCursor[floor] = Offset(20, y + height + 6);
        }
      }

      if (!floorLevels.contains(floor)) {
        floorLevels.add(floor);
      }

      return RoomModel(
        name: roomName,
        type: type,
        x: x,
        y: y,
        width: width,
        height: height,
        floor: floor,
        customName: (r['customName'] as String?)?.trim().isNotEmpty == true
            ? (r['customName'] as String).trim()
            : null,
      );
    }).toList();

    structures = rawStructures.map((s) {
      final typeName = (s['type'] ?? 'door').toString();
      final type = StructureType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => StructureType.door,
      );

      return StructureModel(
        type: type,
        x: (s['x'] as num?)?.toDouble() ?? 20,
        y: (s['y'] as num?)?.toDouble() ?? 20,
        width: (s['width'] as num?)?.toDouble() ?? 40,
        height: (s['height'] as num?)?.toDouble() ?? wallThickness,
        floor: (s['floor'] as num?)?.toInt() ?? 0,
        rotation: (s['rotation'] as num?)?.toDouble() ?? 0,
      );
    }).toList();

    floorLevels.sort();
    currentFloor = floorLevels.first;
    _currentLayoutId = requestedLayoutId;
    _currentLayoutName = requestedLayoutName;
    _planSite = rawSite;
    _initialized = true;
    _rebuildWalls();
    _lastCommittedSnapshot = _captureLayoutSnapshot();
    _lastSavedSignature = _lastCommittedSnapshot?.signature;

    if (autoOpen3d) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _open3DPreview();
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didAutoFit) return;
      _didAutoFit = true;
      _fitToScreen();
    });
  }

  RoomType _roomTypeFromRaw(
    Map<String, dynamic> raw, {
    required String fallbackName,
  }) {
    final rawType = raw['type'];
    if (rawType is String) {
      return RoomType.values.firstWhere(
        (e) => e.name.toLowerCase() == rawType.toLowerCase(),
        orElse: () => _roomTypeFromName(fallbackName),
      );
    }
    return _roomTypeFromName(fallbackName);
  }

  static const List<(String, RoomType)> _typeKeywords = [
    ('kitchen', RoomType.kitchen),
    ('bath', RoomType.bathroom),
    ('living', RoomType.living),
    ('hall', RoomType.living),
    ('dining', RoomType.dining),
    ('guest', RoomType.guestRoom),
    ('study', RoomType.studyRoom),
    ('pooja', RoomType.poojaRoom),
    ('mandir', RoomType.poojaRoom),
    ('balcony', RoomType.balcony),
    ('utility', RoomType.utility),
    ('store', RoomType.storeRoom),
    ('garage', RoomType.garage),
    ('office', RoomType.office),
    ('kids', RoomType.kidsRoom),
    ('stair', RoomType.stairs),
    ('bed', RoomType.bedroom),
  ];

  RoomType _roomTypeFromName(String name) {
    final n = name.toLowerCase();
    for (final (keyword, type) in _typeKeywords) {
      if (n.contains(keyword)) return type;
    }
    return RoomType.other;
  }

  Size _defaultRoomSize(RoomType type) {
    switch (type) {
      case RoomType.living:
        return const Size(160, 120);
      case RoomType.kitchen:
        return const Size(120, 96);
      case RoomType.bathroom:
        return const Size(96, 84);
      case RoomType.bedroom:
        return const Size(132, 108);
      case RoomType.dining:
        return const Size(128, 104);
      case RoomType.guestRoom:
      case RoomType.kidsRoom:
        return const Size(120, 100);
      case RoomType.studyRoom:
      case RoomType.office:
        return const Size(110, 92);
      case RoomType.poojaRoom:
        return const Size(80, 80);
      case RoomType.balcony:
        return const Size(110, 70);
      case RoomType.utility:
      case RoomType.storeRoom:
        return const Size(90, 72);
      case RoomType.garage:
        return const Size(170, 110);
      case RoomType.stairs:
        return const Size(100, 70);
      case RoomType.other:
        return const Size(120, 100);
    }
  }

  IconData _roomIcon(RoomType type) {
    switch (type) {
      case RoomType.bedroom:
      case RoomType.guestRoom:
      case RoomType.kidsRoom:
        return Icons.bed;
      case RoomType.kitchen:
        return Icons.kitchen;
      case RoomType.bathroom:
        return Icons.bathtub;
      case RoomType.living:
        return Icons.weekend;
      case RoomType.dining:
        return Icons.table_restaurant;
      case RoomType.studyRoom:
      case RoomType.office:
        return Icons.work;
      case RoomType.poojaRoom:
        return Icons.auto_awesome;
      case RoomType.balcony:
        return Icons.deck;
      case RoomType.utility:
        return Icons.local_laundry_service;
      case RoomType.storeRoom:
        return Icons.inventory_2;
      case RoomType.garage:
        return Icons.garage;
      case RoomType.stairs:
        return Icons.stairs;
      case RoomType.other:
        return Icons.home_work;
    }
  }

  String _floorLabel(int floor) {
    if (floor == 0) return 'Ground';
    if (floor == 1) return '1st';
    if (floor == 2) return '2nd';
    if (floor == 3) return '3rd';
    return '${floor}th';
  }

  PreferredSizeWidget _floorTabBar(List<int> tabs) {
    final controller = _floorTabController;
    return PreferredSize(
      preferredSize: const Size.fromHeight(44),
      child: controller == null
          ? const SizedBox(height: 44)
          : TabBar(
              controller: controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              indicatorSize: TabBarIndicatorSize.label,
              dividerColor: Colors.transparent,
              tabs: tabs.map((f) => _FloorTab(label: _floorLabel(f))).toList(),
            ),
    );
  }

  Future<void> _addFloor() async {
    final controller = TextEditingController(
      text: (floors.isEmpty ? 1 : floors.last + 1).toString(),
    );

    final floor = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Add Floor'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Floor Number',
            hintText: '0 = Ground, 1 = 1st',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = int.tryParse(controller.text.trim());
              Navigator.pop(context, value);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (floor == null) return;

    setState(() {
      if (!floorLevels.contains(floor)) {
        floorLevels.add(floor);
        floorLevels.sort();
      }
      currentFloor = floor;
      _rebuildWalls();
    });
    _recordLayoutChange();
  }

  Future<void> _addCustomRoomDirect() async {
    final widthCtrl = TextEditingController(text: '12');
    final heightCtrl = TextEditingController(text: '10');
    var selectedType = RoomType.other;

    final created = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Add Custom Room'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<RoomType>(
                initialValue: selectedType,
                decoration: const InputDecoration(labelText: 'Room Type'),
                items: RoomType.values
                    .map(
                      (e) => DropdownMenuItem(value: e, child: Text(e.label)),
                    )
                    .toList(),
                onChanged: (v) => selectedType = v ?? RoomType.other,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widthCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Width (ft)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: heightCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Height (ft)',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add Room'),
          ),
        ],
      ),
    );

    if (created != true) return;

    final w = (double.tryParse(widthCtrl.text.trim()) ?? 12) * 8;
    final h = (double.tryParse(heightCtrl.text.trim()) ?? 10) * 8;

    setState(() {
      final pos = RoomController.findAutoPosition(
        rooms: rooms,
        width: w,
        height: h,
        floor: currentFloor,
        canvas: _canvasSize,
      );

      rooms.add(
        RoomModel(
          name: selectedType.label,
          type: selectedType,
          x: pos.dx,
          y: pos.dy,
          width: w,
          height: h,
          floor: currentFloor,
        ),
      );
      _rebuildWalls();
    });
    _recordLayoutChange();
  }

  Future<void> _addRoom() async {
    final RoomType? selected = await showModalBottomSheet<RoomType>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: RoomType.values
              .map(
                (type) => ListTile(
                  leading: Icon(_roomIcon(type)),
                  title: Text(type.label),
                  subtitle: const Text('Tap to add room'),
                  onTap: () => Navigator.pop(context, type),
                ),
              )
              .toList(),
        ),
      ),
    );

    if (selected == null) return;

    setState(() {
      final size = _defaultRoomSize(selected);
      final pos = RoomController.findAutoPosition(
        rooms: rooms,
        width: size.width,
        height: size.height,
        floor: currentFloor,
        canvas: _canvasSize,
      );

      rooms.add(
        RoomModel(
          name: selected.label,
          type: selected,
          x: pos.dx,
          y: pos.dy,
          width: size.width,
          height: size.height,
          floor: currentFloor,
        ),
      );

      _rebuildWalls();
    });
    _recordLayoutChange();
  }

  void _addStructure(StructureType type) {
    setState(() {
      final baseX = roomsOfCurrentFloor.isEmpty
          ? 40.0
          : roomsOfCurrentFloor.first.x + 20;
      final baseY = roomsOfCurrentFloor.isEmpty
          ? 40.0
          : roomsOfCurrentFloor.first.y + 20;

      final dims = switch (type) {
        StructureType.door => Size(42, wallThickness),
        StructureType.window => Size(48, wallThickness),
        StructureType.pillar => const Size(18, 18),
      };

      structures.add(
        StructureModel(
          type: type,
          x: baseX,
          y: baseY,
          width: dims.width,
          height: dims.height,
          floor: currentFloor,
        ),
      );
    });
    _recordLayoutChange();
  }

  Future<void> _showAddMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.meeting_room),
              title: const Text('Add Room (Quick)'),
              subtitle: const Text('Bedroom, kitchen, bathroom, living + more'),
              onTap: () {
                Navigator.pop(context);
                _addRoom();
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: const Text('Add Custom Room'),
              subtitle: const Text('Set room type and size'),
              onTap: () {
                Navigator.pop(context);
                _addCustomRoomDirect();
              },
            ),
            ListTile(
              leading: const Icon(Icons.door_front_door),
              title: const Text('Add Door'),
              onTap: () {
                Navigator.pop(context);
                _addStructure(StructureType.door);
              },
            ),
            ListTile(
              leading: const Icon(Icons.window),
              title: const Text('Add Window'),
              onTap: () {
                Navigator.pop(context);
                _addStructure(StructureType.window);
              },
            ),
            ListTile(
              leading: const Icon(Icons.circle),
              title: const Text('Add Pillar'),
              onTap: () {
                Navigator.pop(context);
                _addStructure(StructureType.pillar);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _rebuildWalls() {
    walls = WallGenerator.fromRooms(
      roomsOfCurrentFloor,
      wallThickness,
      currentFloor,
    );
  }

  _LayoutSnapshot _captureLayoutSnapshot() {
    return _LayoutSnapshot(
      rooms: rooms.map((room) => room.copy()).toList(),
      structures: structures
          .map((structure) => StructureModel.fromJson(structure.toJson()))
          .toList(),
      floorLevels: List<int>.from(floorLevels),
      currentFloor: currentFloor,
      currentLayoutId: _currentLayoutId,
      currentLayoutName: _currentLayoutName,
      wallThickness: wallThickness,
      useMeters: useMeters,
    );
  }

  void _applyLayoutSnapshot(_LayoutSnapshot snapshot) {
    setState(() {
      rooms = snapshot.rooms.map((room) => room.copy()).toList();
      structures = snapshot.structures
          .map((structure) => StructureModel.fromJson(structure.toJson()))
          .toList();
      floorLevels = List<int>.from(snapshot.floorLevels);
      currentFloor = snapshot.currentFloor;
      _currentLayoutId = snapshot.currentLayoutId;
      _currentLayoutName = snapshot.currentLayoutName;
      wallThickness = snapshot.wallThickness;
      useMeters = snapshot.useMeters;
      _rebuildWalls();
    });
    _lastCommittedSnapshot = _captureLayoutSnapshot();
  }

  void _recordLayoutChange() {
    final currentSnapshot = _captureLayoutSnapshot();
    final baseline = _lastCommittedSnapshot;
    if (baseline != null && baseline.signature == currentSnapshot.signature) {
      return;
    }
    if (baseline != null) {
      _undoHistory.add(baseline);
    }
    _redoHistory.clear();
    _lastCommittedSnapshot = currentSnapshot;
  }

  void _markCurrentLayoutSaved() {
    _lastSavedSignature = _captureLayoutSnapshot().signature;
  }

  bool get _hasUnsavedChanges {
    final saved = _lastSavedSignature;
    if (saved == null) return false;
    return saved != _captureLayoutSnapshot().signature;
  }

  Future<bool> _confirmDiscardChanges() async {
    if (!_hasUnsavedChanges) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Leave editor?'),
        content: const Text(
          'You have unsaved changes. Save before leaving, or discard them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
          ElevatedButton(
            onPressed: () async {
              final navigator = Navigator.of(context);
              final saved = await _saveLayout();
              if (saved) navigator.pop(true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _handleBackNavigation() async {
    final canLeave = await _confirmDiscardChanges();
    if (!mounted || !canLeave) return;
    Navigator.of(context).pop();
  }

  bool get _canUndo => _undoHistory.isNotEmpty;
  bool get _canRedo => _redoHistory.isNotEmpty;

  void _undoLayout() {
    if (!_canUndo) {
      _showMessage('Nothing to undo');
      return;
    }

    final currentSnapshot = _captureLayoutSnapshot();
    final previous = _undoHistory.removeLast();
    _redoHistory.add(currentSnapshot);
    _applyLayoutSnapshot(previous);
  }

  void _redoLayout() {
    if (!_canRedo) {
      _showMessage('Nothing to redo');
      return;
    }

    final currentSnapshot = _captureLayoutSnapshot();
    final next = _redoHistory.removeLast();
    _undoHistory.add(currentSnapshot);
    _applyLayoutSnapshot(next);
  }

  void _applyZoom(double next) {
    _zoomLevel = next.clamp(0.4, 6.0);
    _zoomController.value = Matrix4.diagonal3Values(
      _zoomLevel,
      _zoomLevel,
      1.0,
    );
  }

  void _zoomIn() {
    setState(() => _applyZoom(_zoomLevel + 0.3));
  }

  void _zoomOut() {
    setState(() => _applyZoom(_zoomLevel - 0.3));
  }

  void _zoomReset() {
    setState(() => _applyZoom(1.0));
  }

  bool get _hasRoomSelection =>
      _editorKey.currentState?.inspectorHasSelection ?? false;

  void _fitToScreen() {
    final viewport = _viewportSize;
    if (viewport.width <= 0 || viewport.height <= 0) return;

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final r in roomsOfCurrentFloor) {
      minX = math.min(minX, r.x);
      minY = math.min(minY, r.y);
      maxX = math.max(maxX, r.x + r.width);
      maxY = math.max(maxY, r.y + r.height);
    }
    for (final s in structuresOfCurrentFloor) {
      minX = math.min(minX, s.x);
      minY = math.min(minY, s.y);
      maxX = math.max(maxX, s.x + s.width);
      maxY = math.max(maxY, s.y + s.height);
    }

    if (minX > maxX || minY > maxY) {
      _zoomReset();
      return;
    }

    const margin = 72.0;
    final safeRect = Rect.fromLTWH(
      18,
      18,
      math.max(120.0, viewport.width - 36),
      math.max(160.0, viewport.height - 84.0),
    );
    final contentWidth = maxX - minX + (margin * 2);
    final contentHeight = maxY - minY + (margin * 2);
    final scale = math
        .min(safeRect.width / contentWidth, safeRect.height / contentHeight)
        .clamp(0.4, 3.0);
    final centerX = minX + (maxX - minX) / 2;
    final centerY = minY + (maxY - minY) / 2;
    final tx = safeRect.center.dx - scale * centerX;
    final ty = safeRect.center.dy - scale * centerY;

    setState(() {
      _zoomLevel = scale;
      _zoomController.value = Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    });
  }

  void _duplicateSelectedRoom() {
    final state = _editorKey.currentState;
    if (state == null || !state.inspectorHasSelection) {
      _showMessage('Select a room to duplicate');
      return;
    }
    final source = state.inspectorRoom!;
    RoomModel? copy;
    setState(() {
      copy = source.copy()
        ..name = '${source.name} Copy'
        ..customName = '${source.customName ?? source.name} Copy';
      final position = RoomController.findAutoPosition(
        rooms: rooms,
        width: copy!.width,
        height: copy!.height,
        floor: currentFloor,
        canvas: _canvasSize,
      );
      copy!.x = position.dx;
      copy!.y = position.dy;
      rooms.add(copy!);
      _rebuildWalls();
    });
    _recordLayoutChange();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _editorKey.currentState?.selectRoom(copy!);
    });
  }

  void _tidyCurrentFloor() {
    if (roomsOfCurrentFloor.isEmpty) {
      _showMessage('Nothing to tidy on this floor');
      return;
    }
    setState(() {
      const gap = 24.0;
      const startX = 24.0;
      const startY = 24.0;
      var cursorX = startX;
      var cursorY = startY;
      var maxRowHeight = 0.0;
      final maxWidth = math.max(120.0, _canvasSize.width - startX * 2);

      for (final room in roomsOfCurrentFloor) {
        if (cursorX + room.width > maxWidth && cursorX > startX) {
          cursorX = startX;
          cursorY += maxRowHeight + gap;
          maxRowHeight = 0;
        }
        room
          ..x = cursorX
          ..y = cursorY;
        cursorX += room.width + gap;
        maxRowHeight = math.max(maxRowHeight, room.height);
      }
      _rebuildWalls();
    });
    _recordLayoutChange();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fitToScreen();
    });
  }

  Future<void> _openRoomInspector() async {
    final state = _editorKey.currentState;
    if (state == null || !state.inspectorHasSelection) {
      _showMessage('Select a room on the canvas first');
      return;
    }
    final room = state.inspectorRoom!;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121C28)
          : const Color(0xFFFBF6EA),
      builder: (_) => _RoomInspectorSheet(
        room: room,
        useMeters: useMeters,
        onChanged: () {
          final editor = _editorKey.currentState;
          if (editor != null) {
            editor.commitInspectorEdit();
          } else {
            setState(() => _rebuildWalls());
            _recordLayoutChange();
          }
        },
        onDelete: () {
          final editor = _editorKey.currentState;
          editor?.deleteInspectorSelection();
        },
        onDuplicate: () => _duplicateSelectedRoom(),
      ),
    );
  }

  Future<void> _export3DJson() async {
    final scene = SceneExporter.buildScene(
      rooms: roomsOfCurrentFloor,
      walls: wallsOfCurrentFloor,
      wallThickness: wallThickness,
    );

    final jsonString = const JsonEncoder.withIndent(
      '  ',
    ).convert(scene.toJson());
    debugPrint(jsonString);

    try {
      final directory = await getApplicationDocumentsDirectory();
      final exportDirectory = Directory(
        '${directory.path}${Platform.pathSeparator}exports',
      );

      if (!await exportDirectory.exists()) {
        await exportDirectory.create(recursive: true);
      }

      final file = File(
        '${exportDirectory.path}${Platform.pathSeparator}scene_floor_$currentFloor.json',
      );
      await file.writeAsString(jsonString);

      _showMessage('3D JSON exported to ${file.path}');
    } catch (_) {
      _showMessage('3D JSON exported to debug console');
    }
  }

  Map<String, dynamic> _programFromCurrentLayout() {
    final counts = <String, int>{};
    for (final type in RoomType.values) {
      if (type == RoomType.other) continue;
      counts[type.name] = rooms.where((r) => r.type == type).length;
    }

    final site = _planSite ?? const <String, dynamic>{};
    final base = _aiProgram == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(_aiProgram!);

    return {
      ...base,
      'floors': floors.length,
      'plotWidthFeet':
          (base['plotWidthFeet'] as num?)?.toDouble() ??
          (site['plotWidthFeet'] as num?)?.toDouble() ??
          40,
      'plotDepthFeet':
          (base['plotDepthFeet'] as num?)?.toDouble() ??
          (site['plotDepthFeet'] as num?)?.toDouble() ??
          75,
      'roadSide': (base['roadSide'] ?? site['roadSide'] ?? 'north').toString(),
      'entranceSide':
          (base['entranceSide'] ??
                  site['entranceSide'] ??
                  site['roadSide'] ??
                  'north')
              .toString(),
      'vastuEnabled': base.containsKey('vastuEnabled')
          ? base['vastuEnabled'] != false
          : site['vastuEnabled'] != false,
      'includeCorridors': base.containsKey('includeCorridors')
          ? base['includeCorridors'] != false
          : site['includeCorridors'] != false,
      'parkingSpots':
          (base['parkingSpots'] as num?)?.toInt() ??
          (site['parkingSpots'] as num?)?.toInt() ??
          0,
      'counts': counts,
      'name': (base['name'] ?? _currentLayoutName ?? 'My Design').toString(),
      'summary': (base['summary'] ?? '').toString(),
    };
  }

  PlanDirection _planDirectionFromName(String? name) {
    final key = (name ?? 'north').trim().toLowerCase();
    return PlanDirection.values.firstWhere(
      (d) => d.name == key,
      orElse: () => PlanDirection.north,
    );
  }

  List<RoomModel> _roomsFromPlanMaps(List<Map<String, dynamic>> rawRooms) {
    return rawRooms.map((r) {
      final roomName = (r['name'] ?? 'Room').toString();
      final type = _roomTypeFromRaw(r, fallbackName: roomName);
      final floor = ((r['floor'] as num?)?.toInt() ?? 0).clamp(0, 100);
      final rawWidth = (r['width'] as num?)?.toDouble() ?? 12;
      final rawHeight = (r['height'] as num?)?.toDouble() ?? 10;
      final width = rawWidth <= 30 ? rawWidth * 8 : rawWidth;
      final height = rawHeight <= 30 ? rawHeight * 8 : rawHeight;
      return RoomModel(
        name: roomName,
        type: type,
        x: (r['x'] as num?)?.toDouble() ?? 20,
        y: (r['y'] as num?)?.toDouble() ?? 20,
        width: width,
        height: height,
        floor: floor,
        customName: (r['customName'] as String?)?.trim().isNotEmpty == true
            ? (r['customName'] as String).trim()
            : null,
      );
    }).toList();
  }

  List<StructureModel> _structuresFromPlanMaps(
    List<Map<String, dynamic>> rawStructures,
  ) {
    return rawStructures.map((s) {
      final typeName = (s['type'] ?? 'door').toString();
      final type = StructureType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => StructureType.door,
      );
      return StructureModel(
        type: type,
        x: (s['x'] as num?)?.toDouble() ?? 20,
        y: (s['y'] as num?)?.toDouble() ?? 20,
        width: (s['width'] as num?)?.toDouble() ?? 40,
        height: (s['height'] as num?)?.toDouble() ?? wallThickness,
        floor: (s['floor'] as num?)?.toInt() ?? 0,
        rotation: (s['rotation'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  Future<String> _applyAiEditInstruction(String prompt) async {
    final currentProgram = _programFromCurrentLayout();
    final result = await ApiService.editPlanWithAI(
      prompt: prompt,
      currentProgram: currentProgram,
    );
    final programRaw = result['program'];
    if (programRaw is! Map) {
      throw Exception('Unexpected response from the AI edit service.');
    }
    final program = programRaw.map((k, v) => MapEntry(k.toString(), v));
    final editSummary =
        (result['editSummary'] ?? program['summary'] ?? 'Plan updated.')
            .toString();

    if (!mounted) return editSummary;
    _rebuildFromProgram(program);
    return editSummary;
  }

  void _rebuildFromProgram(Map<String, dynamic> program) {
    final counts = <RoomType, int>{};
    final rawCounts = program['counts'] is Map
        ? (program['counts'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    for (final type in RoomType.values) {
      if (type == RoomType.other) continue;
      final raw = rawCounts[type.name];
      counts[type] = raw is num ? raw.toInt().clamp(0, 99) : 0;
    }

    final planner = AutoPlanner(
      floors: (program['floors'] as num?)?.toInt() ?? floors.length,
      counts: counts,
      plotWidthFeet: (program['plotWidthFeet'] as num?)?.toDouble() ?? 40,
      plotDepthFeet: (program['plotDepthFeet'] as num?)?.toDouble() ?? 75,
      roadSide: _planDirectionFromName(program['roadSide']?.toString()),
      entranceSide: _planDirectionFromName(program['entranceSide']?.toString()),
      vastuEnabled: program['vastuEnabled'] != false,
      includeCorridors: program['includeCorridors'] != false,
      parkingSpots: (program['parkingSpots'] as num?)?.toInt() ?? 0,
    );
    final plan = planner.build();

    final rawRooms = <Map<String, dynamic>>[];
    final roomData = plan['rooms'];
    if (roomData is List) {
      for (final item in roomData) {
        if (item is Map) {
          rawRooms.add(item.map((k, v) => MapEntry(k.toString(), v)));
        }
      }
    }

    final rawStructures = <Map<String, dynamic>>[];
    final structureData = plan['structures'];
    if (structureData is List) {
      for (final item in structureData) {
        if (item is Map) {
          rawStructures.add(item.map((k, v) => MapEntry(k.toString(), v)));
        }
      }
    }

    final nextRooms = _roomsFromPlanMaps(rawRooms);
    final nextStructures = _structuresFromPlanMaps(rawStructures);
    final nextFloors = List.generate(
      math.max((plan['floors'] as num?)?.toInt() ?? 1, 1),
      (i) => i,
    );
    for (final room in nextRooms) {
      if (!nextFloors.contains(room.floor)) nextFloors.add(room.floor);
    }
    nextFloors.sort();

    Map<String, dynamic>? nextSite;
    if (plan['site'] is Map) {
      nextSite = (plan['site'] as Map).map((k, v) => MapEntry(k.toString(), v));
    }

    _undoHistory.add(_captureLayoutSnapshot());
    _redoHistory.clear();

    setState(() {
      rooms = nextRooms;
      structures = nextStructures;
      floorLevels = nextFloors;
      currentFloor = nextFloors.contains(currentFloor)
          ? currentFloor
          : nextFloors.first;
      _planSite = nextSite;
      _aiProgram = Map<String, dynamic>.from(program);
      if (program['name'] is String &&
          (program['name'] as String).trim().isNotEmpty) {
        _currentLayoutName = (program['name'] as String).trim();
      }
      _rebuildWalls();
    });
    _lastCommittedSnapshot = _captureLayoutSnapshot();
    _editorKey.currentState?.clearSelection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitToScreen();
    });
  }

  Future<void> _openAiEditChat() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiEditChatSheet(onSubmit: _applyAiEditInstruction),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _buildLayoutName() {
    final now = DateTime.now();
    String pad(int value) => value.toString().padLeft(2, '0');
    return 'Plan ${now.year}-${pad(now.month)}-${pad(now.day)} ${pad(now.hour)}:${pad(now.minute)}';
  }

  Future<String?> _askLayoutName({String? initial}) async {
    final controller = TextEditingController(
      text: initial ?? _buildLayoutName(),
    );
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Layout Name'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'Enter layout name',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isEmpty) return;
              Navigator.pop(context, value);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<String?> _cloudToken() async {
    return SessionStorage.getToken();
  }

  Future<bool> _loadLocalLayout() async {
    final loaded = await LayoutStorage.loadLayout();
    if (loaded == null || loaded.rooms.isEmpty) return false;

    setState(() {
      rooms = loaded.rooms;
      structures = loaded.structures;
      floorLevels = {
        ...loaded.floorLevels,
        ...rooms.map((e) => e.floor),
        ...structures.map((e) => e.floor),
      }.toList()..sort();
      if (floorLevels.isEmpty) {
        floorLevels = [0];
      }
      currentFloor = floorLevels.contains(loaded.currentFloor)
          ? loaded.currentFloor
          : floors.first;
      _currentLayoutId = null;
      _currentLayoutName = loaded.name;
      wallThickness = loaded.wallThickness;
      useMeters = loaded.useMeters;
      _rebuildWalls();
    });
    _recordLayoutChange();
    _markCurrentLayoutSaved();
    return true;
  }

  Future<void> _saveLocalLayout() async {
    await LayoutStorage.saveLayout(
      LocalLayout(
        rooms: rooms,
        structures: structures,
        floorLevels: floors,
        currentFloor: currentFloor,
        name: _currentLayoutName ?? _buildLayoutName(),
        wallThickness: wallThickness,
        useMeters: useMeters,
      ),
    );
  }

  Future<bool> _saveLayout({bool forceCreate = false}) async {
    final token = await _cloudToken();
    final roomsJson = rooms.map((e) => e.toJson()).toList();
    final structuresJson = structures.map((e) => e.toJson()).toList();

    if (token == null) {
      await _saveLocalLayout();
      _markCurrentLayoutSaved();
      _showMessage('Not logged in. Saved locally.');
      return true;
    }

    final initialName = _currentLayoutName ?? _buildLayoutName();
    final requestedName = forceCreate || _currentLayoutName == null
        ? await _askLayoutName(initial: initialName)
        : _currentLayoutName;

    if (requestedName == null || requestedName.trim().isEmpty) {
      return false;
    }

    try {
      if (!forceCreate && _currentLayoutId != null) {
        final updated = await ApiService.updateLayout(
          token: token,
          id: _currentLayoutId!,
          name: requestedName,
          floors: floors.length,
          rooms: roomsJson,
          structures: structuresJson,
        );
        setState(() {
          _currentLayoutId =
              (updated['id'] as num?)?.toInt() ?? _currentLayoutId;
          _currentLayoutName = (updated['name'] ?? requestedName).toString();
        });
        _markCurrentLayoutSaved();
        _showMessage('Updated layout #${updated['id']}');
      } else {
        final created = await ApiService.saveLayout(
          token: token,
          name: requestedName,
          floors: floors.length,
          rooms: roomsJson,
          structures: structuresJson,
        );
        setState(() {
          _currentLayoutId = (created['id'] as num?)?.toInt();
          _currentLayoutName = (created['name'] ?? requestedName).toString();
        });
        _markCurrentLayoutSaved();
        _showMessage('Saved to database (#${created['id']})');
      }
      return true;
    } catch (_) {
      await _saveLocalLayout();
      _markCurrentLayoutSaved();
      _showMessage('Cloud save failed. Saved locally.');
      return true;
    }
  }

  void _applyLoadedLayout({
    required List<dynamic> rawRooms,
    required List<dynamic> rawStructures,
    required int requestedFloors,
  }) {
    setState(() {
      rooms = rawRooms
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .map(RoomModel.fromJson)
          .toList();

      structures = rawStructures
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .map(StructureModel.fromJson)
          .toList();

      floorLevels = List.generate(math.max(requestedFloors, 1), (i) => i);
      floorLevels = {
        ...floorLevels,
        ...rooms.map((e) => e.floor),
        ...structures.map((e) => e.floor),
      }.toList()..sort();
      if (floorLevels.isEmpty) {
        floorLevels = [0];
      }
      currentFloor = floors.first;
      _rebuildWalls();
    });
    _recordLayoutChange();
  }

  Future<Map<String, dynamic>?> _openLayoutManager(
    List<Map<String, dynamic>> layouts,
  ) async {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cloud Layouts'),
        content: SizedBox(
          width: 580,
          child: layouts.isEmpty
              ? const Text('No layouts found.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: layouts.length,
                  itemBuilder: (_, index) {
                    final item = layouts[index];
                    final title = (item['name'] ?? 'Untitled Layout')
                        .toString();
                    final subtitle =
                        'ID ${item['id']} | Floors ${item['floors']} | Rooms ${item['roomsCount'] ?? 0}';
                    final id = (item['id'] as num?)?.toInt();

                    return ListTile(
                      title: Text(title),
                      subtitle: Text(subtitle),
                      onTap: id == null
                          ? null
                          : () => Navigator.pop(context, {
                              'action': 'load',
                              'id': id,
                              'name': title,
                            }),
                      trailing: id == null
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Rename',
                                  icon: const Icon(Icons.edit, size: 18),
                                  onPressed: () => Navigator.pop(context, {
                                    'action': 'rename',
                                    'id': id,
                                    'name': title,
                                  }),
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  icon: const Icon(Icons.delete, size: 18),
                                  onPressed: () => Navigator.pop(context, {
                                    'action': 'delete',
                                    'id': id,
                                    'name': title,
                                  }),
                                ),
                              ],
                            ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadSavedLayout() async {
    final token = await _cloudToken();
    if (token == null) {
      final hasLocal = await _loadLocalLayout();
      _showMessage(
        hasLocal ? 'Loaded local layout' : 'Please login to load cloud layouts',
      );
      return;
    }

    try {
      var layouts = await ApiService.fetchLayouts(token: token);
      if (layouts.isEmpty) {
        _showMessage('No cloud layouts found');
        return;
      }

      while (true) {
        final action = await _openLayoutManager(layouts);
        if (action == null) {
          return;
        }

        final selectedId = (action['id'] as num?)?.toInt();
        final selectedName = (action['name'] ?? 'Untitled Layout').toString();
        final kind = (action['action'] ?? '').toString();
        if (selectedId == null) {
          continue;
        }

        if (kind == 'load') {
          final payload = await ApiService.fetchLayoutById(
            selectedId,
            token: token,
          );
          final requestedFloors = (payload['floors'] as num?)?.toInt() ?? 1;
          _applyLoadedLayout(
            rawRooms: payload['rooms'] as List<dynamic>? ?? const [],
            rawStructures: payload['structures'] as List<dynamic>? ?? const [],
            requestedFloors: requestedFloors,
          );
          setState(() {
            _currentLayoutId = selectedId;
            _currentLayoutName = (payload['name'] ?? selectedName).toString();
          });
          _markCurrentLayoutSaved();
          _showMessage('Loaded layout #$selectedId');
          return;
        }

        if (kind == 'rename') {
          final renamed = await _askLayoutName(initial: selectedName);
          if (renamed == null || renamed.trim().isEmpty) {
            continue;
          }
          final payload = await ApiService.fetchLayoutById(
            selectedId,
            token: token,
          );
          await ApiService.updateLayout(
            token: token,
            id: selectedId,
            name: renamed,
            floors: (payload['floors'] as num?)?.toInt() ?? 1,
            rooms: (payload['rooms'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
                .toList(),
            structures: (payload['structures'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
                .toList(),
          );
          if (_currentLayoutId == selectedId) {
            setState(() => _currentLayoutName = renamed);
          }
          layouts = await ApiService.fetchLayouts(token: token);
          _showMessage('Layout renamed');
          continue;
        }

        if (kind == 'delete') {
          if (!mounted) return;
          final confirm = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Delete Layout'),
              content: Text('Delete "$selectedName"?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          if (confirm != true) {
            continue;
          }
          await ApiService.deleteLayout(selectedId, token: token);
          if (_currentLayoutId == selectedId) {
            setState(() {
              _currentLayoutId = null;
              _currentLayoutName = null;
            });
          }
          layouts = await ApiService.fetchLayouts(token: token);
          if (layouts.isEmpty) {
            _showMessage('Layout deleted. No cloud layouts left');
            return;
          }
          _showMessage('Layout deleted');
        }
      }
    } catch (_) {
      final hasLocal = await _loadLocalLayout();
      _showMessage(
        hasLocal
            ? 'Cloud unavailable. Loaded local layout.'
            : 'Cloud unavailable and no local layout found',
      );
      return;
    }
  }

  void _open3DPreview() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Preview3DScreen(
          rooms: roomsOfCurrentFloor,
          structures: structuresOfCurrentFloor,
          wallThickness: wallThickness,
        ),
      ),
    );
  }

  void _openPlanReport() {
    final report = computePlanReport(rooms: rooms, site: _planSite);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PlanReportSheet(report: report),
    );
  }

  List<PopupMenuEntry<_TopAction>> _buildOverflowMenuItems(ThemeData theme) {
    return [
      const PopupMenuItem<_TopAction>(
        enabled: false,
        height: 36,
        padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: _MenuSectionLabel('Canvas'),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.undo,
        enabled: _canUndo,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.undo_rounded,
          title: 'Undo',
          subtitle: 'Go back to the last layout change',
          accentColor: const Color(0xFF7EA3D1),
          trailingLabel: _canUndo ? 'STEP' : 'OFF',
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.redo,
        enabled: _canRedo,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.redo_rounded,
          title: 'Redo',
          subtitle: 'Bring back the undone change',
          accentColor: const Color(0xFF6FC1A5),
          trailingLabel: _canRedo ? 'STEP' : 'OFF',
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.zoomReset,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.center_focus_strong_rounded,
          title: 'Reset View',
          subtitle: 'Bring zoom and position back to default',
          accentColor: theme.colorScheme.secondary,
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.fitToScreen,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.fit_screen_rounded,
          title: 'Fit Plan to Screen',
          subtitle: 'Center and frame the whole floor',
          accentColor: const Color(0xFF7BC7A8),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.tidy,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.grid_view_rounded,
          title: 'Tidy Layout',
          subtitle: 'Re-arrange this floor into a neat grid',
          accentColor: kRoyalGold,
        ),
      ),
      const PopupMenuDivider(height: 10),
      const PopupMenuItem<_TopAction>(
        enabled: false,
        height: 36,
        padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: _MenuSectionLabel('Edit Selection'),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.inspect,
        enabled: _hasRoomSelection,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.tune,
          title: 'Inspect Room',
          subtitle: 'Name, type, and exact size controls',
          accentColor: const Color(0xFF7EA3D1),
          trailingLabel: _hasRoomSelection ? 'EDIT' : 'NONE',
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.duplicate,
        enabled: _hasRoomSelection,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.copy_rounded,
          title: 'Duplicate Room',
          subtitle: 'Add a copy of the selected room',
          accentColor: const Color(0xFFB58CFF),
          trailingLabel: _hasRoomSelection ? 'COPY' : 'NONE',
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.togglePanMode,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: _panMode ? Icons.edit_rounded : Icons.pan_tool_alt_rounded,
          title: _panMode ? 'Edit Objects' : 'Move Canvas',
          subtitle: _panMode
              ? 'Switch back to room editing controls'
              : 'Pan around the floor plan freely',
          accentColor: const Color(0xFF7EA3D1),
          trailingLabel: _panMode ? 'EDIT' : 'MOVE',
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.toggleUnit,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.straighten_rounded,
          title: useMeters ? 'Use Feet' : 'Use Meters',
          subtitle: useMeters
              ? 'Display dimensions in imperial units'
              : 'Display dimensions in metric units',
          accentColor: const Color(0xFF6FC1A5),
          trailingLabel: useMeters ? 'm' : 'ft',
        ),
      ),
      const PopupMenuDivider(height: 14),
      const PopupMenuItem<_TopAction>(
        enabled: false,
        height: 36,
        padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: _MenuSectionLabel('Save & Export'),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.save,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.cloud_upload_rounded,
          title: _currentLayoutId == null
              ? 'Save to Cloud'
              : 'Update Cloud Save',
          subtitle: _currentLayoutId == null
              ? 'Create a synced copy of this layout'
              : 'Overwrite the current synced layout',
          accentColor: const Color(0xFFD7B56D),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.saveAs,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.save_as_rounded,
          title: 'Save As',
          subtitle: 'Create another named cloud layout',
          accentColor: const Color(0xFFB58CFF),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.load,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.folder_open_rounded,
          title: 'Cloud Library',
          subtitle: 'Open, rename, duplicate, or delete saved plans',
          accentColor: const Color(0xFF6FA8DC),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.exportPdf,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.picture_as_pdf_rounded,
          title: 'Export PDF',
          subtitle: 'Share every floor as a printable document',
          accentColor: const Color(0xFFE37C6D),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.exportPng,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.image_rounded,
          title: 'Export PNG',
          subtitle: 'Save the current floor as an image',
          accentColor: const Color(0xFF7BC7A8),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.preview3d,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.threed_rotation_rounded,
          title: '3D Preview',
          subtitle: 'Inspect the generated structure in perspective',
          accentColor: const Color(0xFF84A9FF),
        ),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.export3d,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.data_object_rounded,
          title: 'Export 3D JSON',
          subtitle: 'Download scene data for external use',
          accentColor: kRoyalGold,
        ),
      ),
      const PopupMenuDivider(height: 14),
      const PopupMenuItem<_TopAction>(
        enabled: false,
        height: 36,
        padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: _MenuSectionLabel('Insights'),
      ),
      PopupMenuItem<_TopAction>(
        value: _TopAction.report,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: _MenuActionTile(
          icon: Icons.analytics_rounded,
          title: 'Plan Report',
          subtitle: 'Areas, coverage and live diagnostics',
          accentColor: const Color(0xFFB58CFF),
          trailingLabel: 'LIVE',
        ),
      ),
    ];
  }

  Future<void> _handleMenuAction(_TopAction action) async {
    switch (action) {
      case _TopAction.undo:
        _undoLayout();
        break;
      case _TopAction.redo:
        _redoLayout();
        break;
      case _TopAction.zoomIn:
        _zoomIn();
        break;
      case _TopAction.zoomOut:
        _zoomOut();
        break;
      case _TopAction.zoomReset:
        _zoomReset();
        break;
      case _TopAction.fitToScreen:
        _fitToScreen();
        break;
      case _TopAction.inspect:
        _openRoomInspector();
        break;
      case _TopAction.duplicate:
        _duplicateSelectedRoom();
        break;
      case _TopAction.tidy:
        _tidyCurrentFloor();
        break;
      case _TopAction.togglePanMode:
        setState(() => _panMode = !_panMode);
        break;
      case _TopAction.exportPdf:
        await _exportPDF();
        break;
      case _TopAction.exportPng:
        await _exportPNG();
        break;
      case _TopAction.save:
        await _saveLayout();
        break;
      case _TopAction.saveAs:
        await _saveLayout(forceCreate: true);
        break;
      case _TopAction.load:
        await _loadSavedLayout();
        break;
      case _TopAction.toggleUnit:
        setState(() => useMeters = !useMeters);
        break;
      case _TopAction.export3d:
        _export3DJson();
        break;
      case _TopAction.preview3d:
        _open3DPreview();
        break;
      case _TopAction.report:
        _openPlanReport();
        break;
    }
  }

  List<Widget> _buildAppBarActions(bool darkMode) {
    final compact = MediaQuery.sizeOf(context).width < 390;
    return [
      if (!compact)
        Padding(
          padding: const EdgeInsets.only(right: 2),
          child: _TopBarHistoryCluster(
            darkMode: darkMode,
            canUndo: _canUndo,
            canRedo: _canRedo,
            onUndo: _undoLayout,
            onRedo: _redoLayout,
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: _CompactMenuButton(
          darkMode: darkMode,
          onSelected: _handleMenuAction,
          itemBuilder: () => _buildOverflowMenuItems(Theme.of(context)),
        ),
      ),
    ];
  }

  Widget _buildEditorToolbar(ThemeData theme) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        children: [
          _ToolbarPrimaryAction(
            tooltip: 'Add Floor',
            icon: Icons.library_add_rounded,
            label: 'Floor',
            onPressed: _addFloor,
          ),
          _ToolbarIconAction(
            tooltip: 'Zoom Out',
            icon: Icons.zoom_out_rounded,
            onPressed: _zoomOut,
          ),
          _ToolbarIconAction(
            tooltip: 'Zoom In',
            icon: Icons.zoom_in_rounded,
            onPressed: _zoomIn,
          ),
          _ToolbarIconAction(
            tooltip: 'Fit View',
            icon: Icons.fit_screen_rounded,
            onPressed: _fitToScreen,
          ),
          _ToolbarIconAction(
            tooltip: 'Reset Zoom',
            icon: Icons.center_focus_strong_rounded,
            onPressed: _zoomReset,
          ),
          _ToolbarIconAction(
            tooltip: _panMode ? 'Switch to Edit Mode' : 'Switch to Pan Mode',
            icon: _panMode
                ? Icons.pan_tool_alt_rounded
                : Icons.pan_tool_outlined,
            highlighted: _panMode,
            onPressed: () => setState(() => _panMode = !_panMode),
          ),
          _ToolbarIconAction(
            tooltip: useMeters
                ? 'Units: meters (tap for feet)'
                : 'Units: feet (tap for meters)',
            icon: Icons.straighten_rounded,
            label: useMeters ? 'm' : 'ft',
            onPressed: () => setState(() => useMeters = !useMeters),
          ),
          _ToolbarIconAction(
            tooltip: 'Inspect Selection',
            icon: Icons.tune_rounded,
            highlighted: _hasRoomSelection,
            onPressed: _openRoomInspector,
          ),
          _ToolbarIconAction(
            tooltip: 'Duplicate Selection',
            icon: Icons.copy_rounded,
            onPressed: _duplicateSelectedRoom,
          ),
          _ToolbarIconAction(
            tooltip: 'Plan Report',
            icon: Icons.analytics_rounded,
            onPressed: _openPlanReport,
          ),
          _ToolbarIconAction(
            tooltip: '3D Preview',
            icon: Icons.threed_rotation_rounded,
            onPressed: _open3DPreview,
          ),
        ],
      ),
    );
  }

  Future<void> _exportPDF() async {
    final originalFloor = currentFloor;
    final pdfPages = <FloorPdfPage>[];

    Future<Uint8List> captureCurrentFloor() async {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _repaintKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }

    for (final floor in floors) {
      if (!mounted) return;
      setState(() {
        currentFloor = floor;
        _rebuildWalls();
      });

      final imageBytes = await captureCurrentFloor();
      pdfPages.add(
        FloorPdfPage(
          title: '${_floorLabel(floor)} Floor',
          imageBytes: imageBytes,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      currentFloor = originalFloor;
      _rebuildWalls();
    });

    final pdfBytes = await PdfExporter.buildFloorPlanPdf(
      title: '2D Floor Plan',
      pages: pdfPages,
    );

    await Printing.sharePdf(bytes: pdfBytes, filename: 'floor_plan.pdf');
  }

  Future<void> _exportPNG() async {
    final boundary =
        _repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;

    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/floor_plan.png');

    await file.writeAsBytes(data!.buffer.asUint8List());

    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved to ${file.path}')));
  }

  @override
  Widget build(BuildContext context) {
    final tabs = floors;
    _syncFloorTabController(tabs);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final layoutTitle = (_currentLayoutName ?? '').trim();
    final appBarTitle = layoutTitle.isEmpty ? '2D Floor Editor' : layoutTitle;
    final compactChrome = MediaQuery.sizeOf(context).width < 390;

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _handleBackNavigation,
          ),
          title: Text(
            appBarTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: compactChrome
                ? const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)
                : null,
          ),
          titleSpacing: 8,
          actions: _buildAppBarActions(isDark),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(96),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildEditorToolbar(Theme.of(context)),
                _floorTabBar(tabs),
              ],
            ),
          ),
        ),
        body: LayoutBuilder(
          builder: (_, constraints) {
            final editorViewport = Size(
              math.max(1.0, constraints.maxWidth - _rulerStrip),
              math.max(1.0, constraints.maxHeight - _rulerStrip),
            );
            final workspaceSize = Size(
              editorViewport.width * 1.8,
              editorViewport.height * 1.8,
            );
            _canvasSize = workspaceSize;
            _viewportSize = editorViewport;

            return Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [
                          Color(0xFF0B1119),
                          Color(0xFF131D28),
                          Color(0xFF0E151F),
                        ]
                      : const [
                          Color(0xFFF7F1E4),
                          Color(0xFFEFE5D1),
                          Color(0xFFF6EEDF),
                        ],
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                    child: Row(
                      children: [
                        Icon(
                          _panMode
                              ? Icons.pan_tool_alt_rounded
                              : Icons.edit_rounded,
                          size: 16,
                          color: isDark
                              ? const Color(0xFFE8D0A1)
                              : const Color(0xFF253448),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _panMode
                                ? 'Pan mode - drag the canvas'
                                : 'Edit mode - drag rooms',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: isDark
                                  ? const Color(0xFFD7E0EB)
                                  : const Color(0xFF223447),
                            ),
                          ),
                        ),
                        Text(
                          '${_zoomLevel.toStringAsFixed(1)}x',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: isDark
                                ? const Color(0xFFF1D7A0)
                                : const Color(0xFF243447),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(
                          left: _rulerStrip,
                          top: _rulerStrip,
                          child: RepaintBoundary(
                            key: _repaintKey,
                            child: InteractiveViewer(
                              transformationController: _zoomController,
                              minScale: 0.4,
                              maxScale: 6.0,
                              constrained: false,
                              boundaryMargin: const EdgeInsets.all(800),
                              clipBehavior: Clip.hardEdge,
                              panEnabled: _panMode,
                              scaleEnabled: true,
                              child: SizedBox(
                                width: workspaceSize.width,
                                height: workspaceSize.height,
                                child: Stack(
                                  children: [
                                    IgnorePointer(
                                      ignoring: _panMode,
                                      child: EditableFloorView(
                                        key: _editorKey,
                                        rooms: roomsOfCurrentFloor,
                                        structures: structuresOfCurrentFloor,
                                        walls: wallsOfCurrentFloor,
                                        canvasSize: _canvasSize,
                                        darkMode: isDark,
                                        onDeleteRoom: (room) {
                                          setState(() {
                                            rooms.remove(room);
                                            _rebuildWalls();
                                          });
                                          _recordLayoutChange();
                                        },
                                        onDeleteStructure: (structure) {
                                          setState(() {
                                            structures.remove(structure);
                                            _rebuildWalls();
                                          });
                                          _recordLayoutChange();
                                        },
                                        onLayoutChanged: () {
                                          setState(() {
                                            _rebuildWalls();
                                          });
                                          _recordLayoutChange();
                                        },
                                        useMeters: useMeters,
                                        wallThickness: wallThickness,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ListenableBuilder(
                              listenable: _zoomController,
                              builder: (_, _) => CustomPaint(
                                painter: _PlanRulerPainter(
                                  controller: _zoomController,
                                  useMeters: useMeters,
                                  darkMode: isDark,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: _rulerStrip + 10,
                          bottom: 14,
                          child: _PlanHudChip(
                            controller: _zoomController,
                            useMeters: useMeters,
                            darkMode: isDark,
                            onFit: _fitToScreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        bottomNavigationBar: _EditorBottomActionBar(
          darkMode: isDark,
          onAiEdit: _openAiEditChat,
          onAdd: _showAddMenu,
        ),
      ),
    );
  }
}

class _EditorBottomActionBar extends StatelessWidget {
  const _EditorBottomActionBar({
    required this.darkMode,
    required this.onAiEdit,
    required this.onAdd,
  });

  final bool darkMode;
  final VoidCallback onAiEdit;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final background = darkMode
        ? const Color(0xFF0D1420)
        : const Color(0xFFFFFBF4);
    final border = darkMode ? const Color(0xFF2A3A4F) : const Color(0xFFE4D6BA);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        border: Border(top: BorderSide(color: border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onAiEdit,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 19),
                  label: const Text('AI Edit'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE2C170),
                    foregroundColor: const Color(0xFF141007),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Add Room'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarPrimaryAction extends StatelessWidget {
  const _ToolbarPrimaryAction({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Ink(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? const [Color(0xFF25364A), Color(0xFF1A2838)]
                      : const [Color(0xFF22344A), Color(0xFF17283B)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFD7B56D)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: const Color(0xFFE8C77E)),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFF7EFD8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBarHistoryCluster extends StatelessWidget {
  const _TopBarHistoryCluster({
    required this.darkMode,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
  });

  final bool darkMode;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TopBarMiniAction(
          tooltip: 'Undo',
          icon: Icons.undo_rounded,
          onPressed: onUndo,
          darkMode: darkMode,
          enabled: canUndo,
        ),
        const SizedBox(width: 4),
        _TopBarMiniAction(
          tooltip: 'Redo',
          icon: Icons.redo_rounded,
          onPressed: onRedo,
          darkMode: darkMode,
          enabled: canRedo,
        ),
      ],
    );
  }
}

class _TopBarMiniAction extends StatelessWidget {
  const _TopBarMiniAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    required this.darkMode,
    this.enabled = true,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool darkMode;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final fillColor = !enabled
        ? (darkMode ? const Color(0xFF111B27) : const Color(0xFFF5EFE4))
        : (darkMode
              ? const Color(0xFF172433)
              : Colors.white.withValues(alpha: 0.92));
    final borderColor = !enabled
        ? (darkMode ? const Color(0xFF334355) : const Color(0xFFE2D6BD))
        : (darkMode ? const Color(0xFF4A5B70) : const Color(0xFFD8C39D));
    final iconColor = !enabled
        ? (darkMode ? const Color(0xFF6A788A) : const Color(0xFFAF9F82))
        : (darkMode ? const Color(0xFFF0E4CF) : const Color(0xFF203247));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onPressed : null,
          child: Ink(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconAction extends StatelessWidget {
  const _ToolbarIconAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.highlighted = false,
    this.label,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool highlighted;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = highlighted
        ? const Color(0xFFE8C77E)
        : (isDark ? const Color(0xFFF0E4CF) : const Color(0xFF203247));

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Ink(
              height: 40,
              width: label == null ? 40 : null,
              padding: label == null
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: highlighted
                    ? const Color(0xFFD7B56D).withValues(alpha: 0.16)
                    : (isDark
                          ? const Color(0xFF172433)
                          : Colors.white.withValues(alpha: 0.92)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: highlighted
                      ? const Color(0xFFD7B56D)
                      : (isDark
                            ? const Color(0xFF4A5B70)
                            : const Color(0xFFD8C39D)),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: iconColor),
                  if (label != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      label!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: iconColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactMenuButton extends StatelessWidget {
  const _CompactMenuButton({
    required this.darkMode,
    required this.onSelected,
    required this.itemBuilder,
  });

  final bool darkMode;
  final ValueChanged<_TopAction> onSelected;
  final List<PopupMenuEntry<_TopAction>> Function() itemBuilder;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_TopAction>(
      tooltip: 'More',
      offset: const Offset(0, 12),
      elevation: 18,
      menuPadding: const EdgeInsets.symmetric(vertical: 8),
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 340),
      color: darkMode ? const Color(0xFF162230) : const Color(0xFFFFFBF4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: darkMode ? const Color(0xFF715732) : const Color(0xFFD8C39D),
        ),
      ),
      onSelected: onSelected,
      itemBuilder: (_) => itemBuilder(),
      child: Container(
        height: 42,
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: darkMode ? const Color(0xFF1A2A3A) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: darkMode ? const Color(0xFF6B5432) : const Color(0xFFD8C39D),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: darkMode
                  ? const Color(0xFFE8C77E)
                  : const Color(0xFF203247),
            ),
            const SizedBox(width: 4),
            Text(
              'Menu',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: darkMode
                    ? const Color(0xFFF7EFD8)
                    : const Color(0xFF203247),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloorTab extends StatelessWidget {
  const _FloorTab({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.layers_outlined, size: 14),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuSectionLabel extends StatelessWidget {
  const _MenuSectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        color: isDark ? const Color(0xFFD7B56D) : const Color(0xFF7A5A24),
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
      ),
    );
  }
}

class _MenuActionTile extends StatelessWidget {
  const _MenuActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    this.trailingLabel,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.035)
            : const Color(0xFFFFFEFA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE6D8BE),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.18 : 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: accentColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.8,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFF4E7CE)
                        : const Color(0xFF1E2A38),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.7,
                    height: 1.2,
                    color: isDark
                        ? const Color(0xFFA9B6C5)
                        : const Color(0xFF66727F),
                  ),
                ),
              ],
            ),
          ),
          if (trailingLabel != null) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                trailingLabel!,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: accentColor,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LayoutSnapshot {
  const _LayoutSnapshot({
    required this.rooms,
    required this.structures,
    required this.floorLevels,
    required this.currentFloor,
    required this.currentLayoutId,
    required this.currentLayoutName,
    required this.wallThickness,
    required this.useMeters,
  });

  final List<RoomModel> rooms;
  final List<StructureModel> structures;
  final List<int> floorLevels;
  final int currentFloor;
  final int? currentLayoutId;
  final String? currentLayoutName;
  final double wallThickness;
  final bool useMeters;

  String get signature => jsonEncode({
    'rooms': rooms.map((room) => room.toJson()).toList(),
    'structures': structures.map((structure) => structure.toJson()).toList(),
    'floorLevels': floorLevels,
    'currentFloor': currentFloor,
    'currentLayoutId': currentLayoutId,
    'currentLayoutName': currentLayoutName,
    'wallThickness': wallThickness,
    'useMeters': useMeters,
  });
}

/// CAD-style rulers drawn on top of the canvas, aligned to the live
/// zoom/pan transform so ticks always correspond to plan coordinates.
class _PlanRulerPainter extends CustomPainter {
  _PlanRulerPainter({
    required this.controller,
    required this.useMeters,
    required this.darkMode,
  }) : super(repaint: controller);

  final TransformationController controller;
  final bool useMeters;
  final bool darkMode;

  static const double _worldPxPerFt = 20.0;
  static const double _strip = 24.0;
  static const int _majorEvery = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final m = controller.value;
    final scale = (m.entry(0, 0).abs() + m.entry(1, 1).abs()) / 2;
    if (scale <= 0) return;
    final tx = m.entry(0, 3);
    final ty = m.entry(1, 3);

    final strip = Paint()
      ..color = darkMode ? const Color(0xFF141E2A) : const Color(0xFFF1ECDF);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, _strip), strip);
    canvas.drawRect(Rect.fromLTWH(0, 0, _strip, size.height), strip);

    final divider = Paint()
      ..color = darkMode
          ? const Color(0xFFD9B869).withValues(alpha: 0.7)
          : const Color(0xFF5C4A24).withValues(alpha: 0.6)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(_strip, 0), Offset(_strip, size.height), divider);
    canvas.drawLine(Offset(0, _strip), Offset(size.width, _strip), divider);

    final area = size.width - _strip;
    final leftSpace = 0.0 + _strip;
    _drawTicks(canvas, ScaleAxis.horizontal, scale, tx, ty, area, leftSpace);

    final depth = size.height - _strip;
    _drawTicks(canvas, ScaleAxis.vertical, scale, tx, ty, depth, _strip);
  }

  void _drawTicks(
    Canvas canvas,
    ScaleAxis axis,
    double scale,
    double tx,
    double ty,
    double length,
    double offset,
  ) {
    final minorColor = darkMode
        ? const Color(0xFF74869B).withValues(alpha: 0.8)
        : const Color(0xFF9A8A63).withValues(alpha: 0.85);
    final majorColor = darkMode
        ? const Color(0xFFE3C980)
        : const Color(0xFF5C4A24);
    final labelColor = darkMode
        ? const Color(0xFFC3D0DE)
        : const Color(0xFF4A3E28);

    final travel = axis == ScaleAxis.horizontal ? tx : ty;
    final footStepPx = scale * _worldPxPerFt;
    final kStart = ((0 - travel) / footStepPx).floor();
    final kEnd = ((length - travel) / footStepPx).ceil();

    double lastLabel = double.negativeInfinity;

    for (int k = kStart; k <= kEnd; k++) {
      final pos = k * footStepPx + travel;
      if (pos < 0 || pos > length) continue;
      final isMajor = k % _majorEvery == 0;
      final tickPixels = isMajor ? 9.0 : 4.5;

      final paint = Paint()
        ..color = isMajor ? majorColor : minorColor
        ..strokeWidth = isMajor ? 1.2 : 0.8;

      if (axis == ScaleAxis.horizontal) {
        canvas.drawLine(
          Offset(_strip + pos, 0),
          Offset(_strip + pos, tickPixels),
          paint,
        );
      } else {
        canvas.drawLine(
          Offset(0, _strip + pos),
          Offset(tickPixels, _strip + pos),
          paint,
        );
      }

      if (isMajor) {
        final labelAnchor = axis == ScaleAxis.horizontal
            ? _strip + pos
            : _strip + pos;
        if (labelAnchor - lastLabel < 28) continue;
        lastLabel = labelAnchor;

        final ftValue = (k * _worldPxPerFt) / _worldPxPerFt;
        final shown = useMeters ? ftValue * 0.3048 : ftValue;
        final label = useMeters ? shown.toStringAsFixed(1) : k.toString();

        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: labelColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        if (axis == ScaleAxis.horizontal) {
          painter.paint(canvas, Offset(_strip + pos + 3, 6));
        } else {
          painter.paint(canvas, Offset(5, _strip + pos - painter.height - 3));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PlanRulerPainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.useMeters != useMeters ||
      oldDelegate.darkMode != darkMode;
}

enum ScaleAxis { horizontal, vertical }

/// Floating read-out that shows the plan coordinate of the top-left corner
/// and the current zoom. Includes a one-tap "fit" action.
class _PlanHudChip extends StatelessWidget {
  const _PlanHudChip({
    required this.controller,
    required this.useMeters,
    required this.darkMode,
    required this.onFit,
  });

  final TransformationController controller;
  final bool useMeters;
  final bool darkMode;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final m = controller.value;
        final scale = (m.entry(0, 0).abs() + m.entry(1, 1).abs()) / 2;
        final tx = m.entry(0, 3);
        final ty = m.entry(1, 3);

        double originX = scale > 0 ? -tx / scale / 20 : 0;
        double originY = scale > 0 ? -ty / scale / 20 : 0;
        var unit = 'ft';
        if (useMeters) {
          originX *= 0.3048;
          originY *= 0.3048;
          unit = 'm';
        }

        final text =
            '(${originX.toStringAsFixed(1)}, ${originY.toStringAsFixed(1)}) $unit  -  ${scale.toStringAsFixed(1)}x';

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 250),
          child: Material(
            color: darkMode ? const Color(0xD9121B26) : const Color(0xE6FFFBF2),
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      text,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: darkMode
                            ? const Color(0xFFD9C08A)
                            : const Color(0xFF2B3A4C),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onFit,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.fit_screen_rounded,
                        size: 16,
                        color: darkMode
                            ? const Color(0xFFE3C980)
                            : const Color(0xFF4A3E28),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Bottom-sheet properties inspector for the selected room.
class _RoomInspectorSheet extends StatefulWidget {
  const _RoomInspectorSheet({
    required this.room,
    required this.useMeters,
    required this.onChanged,
    required this.onDelete,
    required this.onDuplicate,
  });

  final RoomModel room;
  final bool useMeters;
  final VoidCallback onChanged;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;

  @override
  State<_RoomInspectorSheet> createState() => _RoomInspectorSheetState();
}

class _RoomInspectorSheetState extends State<_RoomInspectorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _widthCtrl;
  late final TextEditingController _heightCtrl;
  double _step = 1;

  double _displayFromPx(double px) =>
      widget.useMeters ? (px / 20) * 0.3048 : px / 20;

  double _pxFromDisplay(double v) => (widget.useMeters ? v / 0.3048 : v) * 20;

  String _displayText(double px) {
    final value = _displayFromPx(px);
    return widget.useMeters
        ? value.toStringAsFixed(2)
        : value.toStringAsFixed(1);
  }

  @override
  void initState() {
    super.initState();
    _step = widget.useMeters ? 0.3 : 1.0;
    _nameCtrl = TextEditingController(
      text: widget.room.customName ?? widget.room.name,
    );
    _widthCtrl = TextEditingController(text: _displayText(widget.room.width));
    _heightCtrl = TextEditingController(text: _displayText(widget.room.height));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  void _applyName(String value) {
    final trimmed = value.trim();
    widget.room
      ..name = trimmed.isEmpty ? widget.room.type.label : trimmed
      ..customName = trimmed.isEmpty ? null : trimmed;
    widget.onChanged();
  }

  void _applyType(RoomType type) {
    setState(() {
      widget.room.type = type;
      if (widget.room.customName == null) {
        widget.room.name = type.label;
      }
    });
    widget.onChanged();
  }

  void _applyWidthText(String value) {
    final parsed = double.tryParse(value);
    if (parsed == null || parsed <= 0) return;
    widget.room.width = math.max(24, _pxFromDisplay(parsed));
    setState(() => _widthCtrl.text = _displayText(widget.room.width));
    widget.onChanged();
  }

  void _applyHeightText(String value) {
    final parsed = double.tryParse(value);
    if (parsed == null || parsed <= 0) return;
    widget.room.height = math.max(24, _pxFromDisplay(parsed));
    setState(() => _heightCtrl.text = _displayText(widget.room.height));
    widget.onChanged();
  }

  void _stepWidth(double delta) {
    final feet =
        widget.room.width / 20 + (widget.useMeters ? delta / 0.3048 : delta);
    widget.room.width = math.max(24, feet * 20);
    setState(() => _widthCtrl.text = _displayText(widget.room.width));
    widget.onChanged();
  }

  void _stepHeight(double delta) {
    final feet =
        widget.room.height / 20 + (widget.useMeters ? delta / 0.3048 : delta);
    widget.room.height = math.max(24, feet * 20);
    setState(() => _heightCtrl.text = _displayText(widget.room.height));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = Theme.of(context).colorScheme.secondary;
    final labelColor = isDark
        ? const Color(0xFFA9B6C5)
        : const Color(0xFF5B697A);

    final areaSqFt = widget.room.area / 400;
    final areaLabel = widget.useMeters
        ? 'Area: ${(areaSqFt * 0.092903).toStringAsFixed(1)} sq m'
        : 'Area: ${areaSqFt.toStringAsFixed(1)} sq ft';

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.tune, size: 20),
                const SizedBox(width: 10),
                Text(
                  'Room Properties',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? const Color(0xFFF4E7CE)
                        : const Color(0xFF1E2A38),
                  ),
                ),
                const Spacer(),
                Text(
                  areaLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: gold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Room Name',
                prefixIcon: Icon(Icons.label_outline, size: 18),
                border: OutlineInputBorder(),
              ),
              onChanged: _applyName,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RoomType>(
              initialValue: widget.room.type,
              decoration: const InputDecoration(
                labelText: 'Room Type',
                prefixIcon: Icon(Icons.category_outlined, size: 18),
                border: OutlineInputBorder(),
              ),
              items: RoomType.values
                  .map((e) => DropdownMenuItem(value: e, child: Text(e.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _applyType(v);
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _InspectorStepper(
                    label: 'Width (${widget.useMeters ? 'm' : 'ft'})',
                    controller: _widthCtrl,
                    onChanged: _applyWidthText,
                    onIncrement: () => _stepWidth(_step),
                    onDecrement: () => _stepWidth(-_step),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _InspectorStepper(
                    label: 'Height (${widget.useMeters ? 'm' : 'ft'})',
                    controller: _heightCtrl,
                    onChanged: _applyHeightText,
                    onIncrement: () => _stepHeight(_step),
                    onDecrement: () => _stepHeight(-_step),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Tip: drag the corner handles on the canvas, or type exact sizes here.',
              style: TextStyle(fontSize: 11.5, color: labelColor),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onDelete();
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Delete'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD04A3A),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onDuplicate();
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Duplicate'),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.done, size: 18),
                  label: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InspectorStepper extends StatelessWidget {
  const _InspectorStepper({
    required this.label,
    required this.controller,
    required this.onChanged,
    required this.onIncrement,
    required this.onDecrement,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isDark ? const Color(0xFFA9B6C5) : const Color(0xFF5B697A),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 46,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F1822) : const Color(0xFFF1EBDD),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF3A4B5E) : const Color(0xFFD8C39D),
            ),
          ),
          child: Row(
            children: [
              _iconButton(Icons.remove_rounded, onDecrement, isDark),
              Expanded(
                child: TextField(
                  controller: controller,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  onChanged: onChanged,
                ),
              ),
              _iconButton(Icons.add_rounded, onIncrement, isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _iconButton(IconData icon, VoidCallback onTap, bool isDark) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: 42,
        height: 46,
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 19,
          color: isDark ? const Color(0xFFE3C980) : const Color(0xFF4A3E28),
        ),
      ),
    );
  }
}

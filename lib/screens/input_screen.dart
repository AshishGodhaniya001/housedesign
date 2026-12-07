import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/room_model.dart';
import '../services/api_service.dart';
import '../services/auto_planner.dart';
import '../services/layout_storage.dart';
import '../services/session_storage.dart';
import '../services/theme_controller.dart';
import '../theme/app_colors.dart';
import '../widgets/auth_dialog.dart';
import '../widgets/input_landing_cards.dart';
import '../widgets/server_settings_dialog.dart';

class InputScreen extends StatefulWidget {
  const InputScreen({super.key});

  @override
  State<InputScreen> createState() => _InputScreenState();
}

class _InputScreenState extends State<InputScreen> {
  String? _authToken;
  Map<String, dynamic>? _authUser;
  bool _sessionReady = false;

  int _tabIndex = 0;
  List<PlannerDesignInfo> _recentDesigns = const [];

  final TextEditingController _aiPromptCtrl = TextEditingController();
  bool _aiLoading = false;
  String? _aiError;

  static const List<String> _aiExamples = [
    '3 BHK modern villa on a 40x60 plot with car parking and a balcony',
    '2 storey house, 2 bedrooms upstairs, living and kitchen downstairs',
    'Compact 1 BHK flat layout with open kitchen for a 30x50 site',
    'Vastu-friendly single storey home with pooja room and big living hall',
  ];

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _aiPromptCtrl.dispose();
    super.dispose();
  }

  Future<void> _restoreSession() async {
    final token = await SessionStorage.getToken();
    final user = await SessionStorage.getUser();
    if (!mounted) return;
    setState(() {
      _authToken = token;
      _authUser = user;
      _sessionReady = true;
    });
    _refreshRecentDesigns();
  }

  Future<void> _refreshRecentDesigns() async {
    final token = _authToken;
    try {
      List<PlannerDesignInfo> designs = [];
      if (token != null && token.isNotEmpty) {
        final layouts = await ApiService.fetchLayouts(token: token);
        designs = layouts
            .take(8)
            .map(
              (item) => PlannerDesignInfo(
                id: (item['id'] as num?)?.toInt(),
                name: (item['name'] ?? 'Untitled').toString(),
                detail:
                    'Floors ${item['floors'] ?? 1} - Rooms ${item['roomsCount'] ?? 0}',
              ),
            )
            .toList();
      } else {
        final local = await LayoutStorage.loadLayout();
        if (local != null) {
          designs = [
            PlannerDesignInfo(
              id: null,
              name: local.name ?? 'Local draft',
              detail: '${local.rooms.length} rooms - Last edited locally',
            ),
          ];
        }
      }
      if (!mounted) return;
      setState(() => _recentDesigns = designs);
    } catch (_) {
      // Non-fatal: recents just stay empty.
    }
  }

  void _openEditor(Object args) {
    Navigator.pushNamed(context, '/result', arguments: args);
  }

  Future<void> _openCustomPlanner() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _AutoPlanDialog(),
    );

    if (result != null) {
      _openEditor(result);
    }
  }

  Future<void> _openAiPlanner() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _AiPlanDialog(),
    );
    if (result == null || !mounted) return;

    final program = result['program'];
    if (program is! Map) return;
    _buildPlanFromProgram(program);
  }

  void _buildPlanFromProgram(Map<dynamic, dynamic> program) {
    final counts = <RoomType, int>{};
    final rawCounts = program['counts'] is Map
        ? (program['counts'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    for (final type in RoomType.values) {
      final raw = rawCounts[type.name];
      counts[type] = raw is num ? raw.toInt().clamp(0, 99) : 0;
    }

    final planner = AutoPlanner(
      floors: (program['floors'] as num?)?.toInt() ?? 1,
      counts: counts,
      plotWidthFeet: (program['plotWidthFeet'] as num?)?.toDouble() ?? 40,
      plotDepthFeet: (program['plotDepthFeet'] as num?)?.toDouble() ?? 75,
      roadSide: _directionFromName(program['roadSide']?.toString()),
      entranceSide: _directionFromName(program['entranceSide']?.toString()),
      vastuEnabled: program['vastuEnabled'] != false,
      includeCorridors: program['includeCorridors'] != false,
      parkingSpots: (program['parkingSpots'] as num?)?.toInt() ?? 0,
    );
    final plan = planner.build();
    plan['layoutName'] = program['name']?.toString() ?? 'AI Design';
    plan['aiSummary'] = program['summary']?.toString() ?? '';
    plan['aiProgram'] = Map<String, dynamic>.from(
      program.map((k, v) => MapEntry(k.toString(), v)),
    );
    _openEditor(plan);
  }

  PlanDirection _directionFromName(String? name) {
    return PlanDirection.values.firstWhere(
      (d) => d.name == name,
      orElse: () => PlanDirection.north,
    );
  }

  Future<void> _openAuthDialog({required bool registerMode}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => AuthDialog(registerMode: registerMode),
    );

    if (result == null) return;

    final token = (result['token'] ?? '').toString();
    final userRaw = result['user'];
    final user = userRaw is Map
        ? userRaw.map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    final persistSession = (result['persistSession'] as bool?) ?? true;

    if (token.isEmpty) return;

    if (persistSession) {
      await SessionStorage.saveSession(token: token, user: user);
    } else {
      await SessionStorage.clearSession();
    }
    if (!mounted) return;

    setState(() {
      _authToken = token;
      _authUser = user;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          persistSession
              ? 'Logged in as ${(user['email'] ?? user['name'] ?? 'User').toString()}'
              : 'Logged in for this session only',
        ),
      ),
    );

    await _showPlansAfterLogin(token);
  }

  Future<Map<String, dynamic>?> _pickCloudPlan(
    List<Map<String, dynamic>> layouts,
  ) {
    final media = MediaQuery.of(context);
    final dialogWidth = math.min(520.0, media.size.width - 48);
    final listHeight = math.min(420.0, media.size.height * 0.56);
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('My Plans'),
        content: SizedBox(
          width: dialogWidth,
          child: layouts.isEmpty
              ? const Text('No cloud plans found.')
              : SizedBox(
                  height: listHeight,
                  child: ListView.separated(
                    itemCount: layouts.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = layouts[index];
                      final id = (item['id'] as num?)?.toInt() ?? 0;
                      final name = (item['name'] ?? 'Untitled Plan').toString();
                      final updatedAt = (item['updatedAt'] ?? '')
                          .toString()
                          .replaceFirst('T', ' ')
                          .replaceFirst('Z', '');

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                            ),
                            if (updatedAt.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Updated: $updatedAt',
                                style: const TextStyle(fontSize: 12.2),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => Navigator.pop(context, {
                                    'id': id,
                                    'name': name,
                                    'open3d': false,
                                  }),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Open 2D'),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.icon(
                                  onPressed: () => Navigator.pop(context, {
                                    'id': id,
                                    'name': name,
                                    'open3d': true,
                                  }),
                                  icon: const Icon(
                                    Icons.threed_rotation,
                                    size: 16,
                                  ),
                                  label: const Text('Open 3D'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Skip'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPlansAfterLogin(String token) async {
    try {
      final layouts = await ApiService.fetchLayouts(token: token);
      if (!mounted || layouts.isEmpty) {
        return;
      }

      final picked = await _pickCloudPlan(layouts);
      if (!mounted || picked == null) return;

      final selectedId = (picked['id'] as num?)?.toInt();
      if (selectedId == null || selectedId <= 0) return;

      final open3d = picked['open3d'] == true;
      final payload = await ApiService.fetchLayoutById(
        selectedId,
        token: token,
      );
      if (!mounted) return;

      Navigator.pushNamed(
        context,
        '/result',
        arguments: {
          'floors': (payload['floors'] as num?)?.toInt() ?? 1,
          'rooms': payload['rooms'] as List<dynamic>? ?? const [],
          'structures': payload['structures'] as List<dynamic>? ?? const [],
          'open3d': open3d,
          'layoutId': selectedId,
          'layoutName': (payload['name'] ?? picked['name'] ?? 'Untitled')
              .toString(),
        },
      );
    } catch (_) {
      // Silent fallback: login should still succeed even if cloud is unreachable.
    }
  }

  Future<void> _logout() async {
    final token = _authToken;
    if (token != null && token.isNotEmpty) {
      try {
        await ApiService.logout(token: token);
      } catch (_) {
        // Session may already be invalid on backend.
      }
    }

    await SessionStorage.clearSession();
    if (!mounted) return;
    setState(() {
      _authToken = null;
      _authUser = null;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Logged out')));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final userLabel = (_authUser?['email'] ?? _authUser?['name'] ?? 'Guest')
        .toString();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [
                    Color(0xFF0A1018),
                    Color(0xFF121A25),
                    Color(0xFF0D141D),
                  ]
                : const [
                    Color(0xFFF6F1E5),
                    Color(0xFFF1E8D6),
                    Color(0xFFF7F0E2),
                  ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: switch (_tabIndex) {
            0 => _buildHomeTab(context, isDark, userLabel),
            1 => _buildDesignsTab(context, isDark, userLabel),
            2 => _buildAiTab(context, isDark, userLabel),
            _ => _buildProfileTab(context, isDark, userLabel),
          },
        ),
      ),
      bottomNavigationBar: PlannerBottomNav(
        darkMode: isDark,
        selectedIndex: _tabIndex,
        onSelect: (index) {
          setState(() => _tabIndex = index);
          if (index == 1) _refreshRecentDesigns();
        },
      ),
    );
  }

  Widget _buildHomeTab(BuildContext context, bool isDark, String userLabel) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: PlannerHeader(
              darkMode: isDark,
              loading: !_sessionReady,
              signedIn: _authToken != null,
              userLabel: userLabel,
              onToggleTheme: () => context.read<ThemeController>().toggle(),
              onAccount: () {
                if (_authToken == null) {
                  _openAuthDialog(registerMode: false);
                } else {
                  _logout();
                }
              },
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(
            children: [
              PlannerHeroCard(
                darkMode: isDark,
                connected: _authToken != null,
                onGenerateAI: () => _openAiPlanner(),
                onPickMode: (mode) {
                  switch (mode) {
                    case 'manual':
                      _openEditor({
                        'floors': 1,
                        'rooms': <Map<String, dynamic>>[],
                      });
                    case 'smart':
                      _openCustomPlanner();
                    case '3d':
                      _openEditor({
                        'floors': 1,
                        'rooms': <Map<String, dynamic>>[],
                        'open3d': true,
                      });
                  }
                },
              ),
              const SizedBox(height: 16),
              if (_authToken == null)
                TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  tween: Tween(begin: 0.96, end: 1),
                  builder: (_, value, child) => Opacity(
                    opacity: value.clamp(0, 1),
                    child: Transform.scale(scale: value, child: child),
                  ),
                  child: AuthAccessCard(
                    darkMode: isDark,
                    loading: !_sessionReady,
                    onSignIn: () => _openAuthDialog(registerMode: false),
                    onSignUp: () => _openAuthDialog(registerMode: true),
                  ),
                )
              else
                PlannerStatusCard(
                  darkMode: isDark,
                  connected: true,
                  userLabel: userLabel,
                ),
              const SizedBox(height: 22),
              RecentDesignsRow(
                darkMode: isDark,
                designs: _recentDesigns,
                onOpen: _openRecentDesign,
                onNew: () => _openEditor({
                  'floors': 1,
                  'rooms': <Map<String, dynamic>>[],
                }),
                onViewAll: () => setState(() => _tabIndex = 1),
              ),
              const SizedBox(height: 30),
              SectionTitle(
                title: 'Start your design',
                subtitle: 'Choose the mode that fits your style',
                darkMode: isDark,
              ),
              const SizedBox(height: 14),
              PlannerActionCard(
                icon: Icons.edit_square,
                title: 'Blank Canvas',
                subtitle: 'Draw it your way, room by room.',
                tag: 'MANUAL',
                step: '01',
                actionLabel: 'Open',
                darkMode: isDark,
                points: const ['Free edit', '1 floor', 'Custom'],
                onTap: () => _openEditor({
                  'floors': 1,
                  'rooms': <Map<String, dynamic>>[],
                }),
              ),
              const SizedBox(height: 14),
              PlannerActionCard(
                icon: Icons.auto_awesome,
                title: 'Auto Planner',
                subtitle: 'Balanced draft in three quick steps.',
                tag: 'SMART',
                step: '02',
                actionLabel: 'Start',
                darkMode: isDark,
                points: const ['3 steps', 'Fast draft', 'Easy start'],
                onTap: _openCustomPlanner,
                highlighted: true,
              ),
              const SizedBox(height: 14),
              PlannerActionCard(
                icon: Icons.auto_fix_high,
                title: 'AI Designer',
                subtitle: 'Describe your dream home in words.',
                tag: 'AI',
                step: '03',
                actionLabel: 'Generate',
                darkMode: isDark,
                points: const ['Type a prompt', 'Gemini AI', 'Instant plan'],
                onTap: _openAiPlanner,
                highlighted: true,
                premium: true,
              ),
              const SizedBox(height: 22),
              QuickStartSection(darkMode: isDark, onPick: _quickStartPreset),
              const SizedBox(height: 22),
              PlannerFeatureDeck(darkMode: isDark),
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 96,
          ),
          sliver: const SliverToBoxAdapter(child: SizedBox.shrink()),
        ),
      ],
    );
  }

  Future<void> _openRecentDesign(int index) async {
    if (index < 0 || index >= _recentDesigns.length) return;
    final design = _recentDesigns[index];
    if (design.id != null) {
      final token = _authToken;
      if (token == null) return;
      try {
        final payload = await ApiService.fetchLayoutById(
          design.id!,
          token: token,
        );
        if (!mounted) return;
        _openEditor({
          'floors': (payload['floors'] as num?)?.toInt() ?? 1,
          'rooms': payload['rooms'] as List<dynamic>? ?? const [],
          'structures': payload['structures'] as List<dynamic>? ?? const [],
          'layoutId': design.id,
          'layoutName': (payload['name'] ?? design.name).toString(),
        });
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load that design.')),
        );
      }
    } else {
      final local = await LayoutStorage.loadLayout();
      if (local == null || !mounted) return;
      var maxFloor = 1;
      for (final floor in local.floorLevels) {
        if (floor > maxFloor) maxFloor = floor;
      }
      _openEditor({
        'floors': maxFloor,
        'rooms': local.rooms.map((room) => room.toJson()).toList(),
        'structures': local.structures
            .map((structure) => structure.toJson())
            .toList(),
        'layoutName': local.name ?? 'Local draft',
        'open3d': false,
      });
    }
  }

  void _quickStartPreset(String label) {
    final counts = <RoomType, int>{
      RoomType.bedroom: 3,
      RoomType.bathroom: 2,
      RoomType.kitchen: 1,
      RoomType.living: 1,
      RoomType.dining: 1,
      RoomType.studyRoom: 1,
      RoomType.utility: 1,
      RoomType.balcony: 1,
      RoomType.stairs: 1,
      RoomType.poojaRoom: 1,
    };
    var floors = 1;
    var width = 40.0;
    var depth = 75.0;
    final vastu = label.contains('Vastu');

    switch (label) {
      case '2 BHK':
        counts
          ..[RoomType.bedroom] = 2
          ..[RoomType.kitchen] = 1
          ..[RoomType.bathroom] = 2
          ..[RoomType.living] = 1
          ..[RoomType.dining] = 1
          ..[RoomType.balcony] = 1;
        width = 32;
        depth = 55;
      case '3 BHK':
        counts
          ..[RoomType.bedroom] = 3
          ..[RoomType.kidsRoom] = 1
          ..[RoomType.bathroom] = 2
          ..[RoomType.kitchen] = 1
          ..[RoomType.living] = 1
          ..[RoomType.dining] = 1
          ..[RoomType.studyRoom] = 1
          ..[RoomType.balcony] = 1;
        width = 40;
        depth = 75;
      case 'Villa':
        counts
          ..[RoomType.bedroom] = 3
          ..[RoomType.guestRoom] = 1
          ..[RoomType.bathroom] = 3
          ..[RoomType.living] = 1
          ..[RoomType.kitchen] = 1
          ..[RoomType.dining] = 1
          ..[RoomType.balcony] = 2
          ..[RoomType.utility] = 1
          ..[RoomType.storeRoom] = 1
          ..[RoomType.garage] = 1;
        floors = 2;
        width = 50;
        depth = 80;
      case 'Modern':
        counts
          ..[RoomType.bedroom] = 3
          ..[RoomType.bathroom] = 3
          ..[RoomType.living] = 1
          ..[RoomType.kitchen] = 1
          ..[RoomType.dining] = 1
          ..[RoomType.office] = 1
          ..[RoomType.balcony] = 1
          ..[RoomType.utility] = 1
          ..[RoomType.garage] = 1;
        floors = 2;
        width = 45;
        depth = 70;
      case 'Duplex':
        counts
          ..[RoomType.bedroom] = 4
          ..[RoomType.bathroom] = 3
          ..[RoomType.living] = 1
          ..[RoomType.kitchen] = 1
          ..[RoomType.dining] = 1
          ..[RoomType.balcony] = 2
          ..[RoomType.stairs] = 1;
        floors = 2;
        width = 50;
        depth = 80;
    }

    final planner = AutoPlanner(
      floors: floors,
      counts: counts,
      plotWidthFeet: width,
      plotDepthFeet: depth,
      vastuEnabled: vastu,
      includeCorridors: true,
      parkingSpots: counts[RoomType.garage] ?? 0,
    );
    final plan = planner.build();
    plan['layoutName'] = label;
    _openEditor(plan);
  }

  Widget _buildDesignsTab(BuildContext context, bool isDark, String userLabel) {
    final designs = _recentDesigns;
    final titleColor = isDark ? kTitleDark : kTitleLight;
    final subColor = isDark ? kSubDark : kSubLight;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        Text(
          'My Designs',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: titleColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Your saved layouts, ready to reopen.',
          style: TextStyle(fontSize: 13, color: subColor),
        ),
        const SizedBox(height: 20),
        if (designs.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: isDark
                  ? kCardSurfaceDark.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isDark ? kCardBorderDark : kCardBorderLight,
              ),
            ),
            child: Column(
              children: [
                const Icon(Icons.folder_open_outlined, size: 44),
                const SizedBox(height: 12),
                Text(
                  'No designs yet',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create a plan and it will show up here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.6, color: subColor),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _openEditor({
                    'floors': 1,
                    'rooms': <Map<String, dynamic>>[],
                  }),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New design'),
                ),
              ],
            ),
          )
        else
          ...designs.asMap().entries.map(
            (entry) => _DesignListTile(
              darkMode: isDark,
              design: entry.value,
              index: entry.key,
              onOpen: () => _openRecentDesign(entry.key),
            ),
          ),
        const SizedBox(height: 16),
        if (_authToken == null)
          OutlinedButton.icon(
            onPressed: () => _openAuthDialog(registerMode: false),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('Sign in to sync to the cloud'),
          ),
      ],
    );
  }

  Widget _buildAiTab(BuildContext context, bool isDark, String userLabel) {
    final titleColor = isDark ? kTitleDark : kTitleLight;
    final subColor = isDark ? kSubDark : kSubLight;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        Text(
          'AI Designer',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: titleColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Powered by Google Gemini',
          style: TextStyle(fontSize: 13, color: subColor),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1D2C3E), Color(0xFF0D141D)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF3D4F68)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Design the\nhome you imagine.',
                style: TextStyle(
                  fontSize: 26,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Type what you need and let AI draft a complete floor plan.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFFC5D1E1),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _aiPromptCtrl,
                enabled: !_aiLoading,
                maxLines: 3,
                minLines: 2,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText:
                      'Example: 3 BHK modern villa on a 40x60 plot '
                      'with car parking and a balcony',
                  hintStyle: const TextStyle(color: Color(0xFF8fa0b5)),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.07),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF3C4E66)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF3C4E66)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _aiExamples
                    .map(
                      (example) => ActionChip(
                        label: Text(
                          example,
                          style: const TextStyle(fontSize: 11.4),
                        ),
                        onPressed: _aiLoading
                            ? null
                            : () {
                                _aiPromptCtrl.text = example;
                                setState(() => _aiError = null);
                              },
                      ),
                    )
                    .toList(),
              ),
              if (_aiError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _aiError!,
                  style: const TextStyle(
                    color: Color(0xFFF28B82),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _aiLoading ? null : _generateAiPrompt,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE2C170),
                    foregroundColor: const Color(0xFF141007),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon: _aiLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_rounded, size: 19),
                  label: Text(_aiLoading ? 'Generating...' : 'Generate design'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _generateAiPrompt() async {
    final prompt = _aiPromptCtrl.text.trim();
    if (prompt.isEmpty) {
      setState(() => _aiError = 'Describe your dream home first.');
      return;
    }
    setState(() {
      _aiLoading = true;
      _aiError = null;
    });
    try {
      final result = await ApiService.generatePlanWithAI(prompt);
      if (!mounted) return;
      final program = result['program'];
      if (program is! Map) {
        setState(() {
          _aiLoading = false;
          _aiError = 'Unexpected response from the AI service.';
        });
        return;
      }
      setState(() => _aiLoading = false);
      _buildPlanFromProgram(program);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _aiError = error.toString();
      });
    }
  }

  Widget _buildProfileTab(BuildContext context, bool isDark, String userLabel) {
    final titleColor = isDark ? kTitleDark : kTitleLight;
    final subColor = isDark ? kSubDark : kSubLight;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        Text(
          'Profile',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: titleColor,
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: isDark
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [kCardSurfaceDark, Color(0xFF151E29)],
                  )
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white, Color(0xFFFDF7EC)],
                  ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? kCardBorderDark : const Color(0xFFC7B088),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFE2C170), kRoyalGold],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      _authToken == null
                          ? Icons.person_outline
                          : Icons.person_rounded,
                      color: const Color(0xFF141007),
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _authToken == null ? 'Guest' : userLabel,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _authToken == null
                              ? 'Sign in to sync designs across devices.'
                              : 'Cloud sync enabled',
                          style: TextStyle(fontSize: 12.4, color: subColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (_authToken == null)
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _openAuthDialog(registerMode: false),
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Sign In'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openAuthDialog(registerMode: true),
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('Sign Up'),
                      ),
                    ),
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _logout,
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Logout'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _ProfileMenuTile(
          icon: Icons.dark_mode_outlined,
          title: 'Theme',
          subtitle: 'Light - Dark - System',
          darkMode: isDark,
          onTap: () => context.read<ThemeController>().toggle(),
        ),
        _ProfileMenuTile(
          icon: Icons.dns_outlined,
          title: 'Server settings',
          subtitle: ApiService.runtimeBaseUrl.trim().isEmpty
              ? ApiService.baseUrl
              : ApiService.runtimeBaseUrl,
          darkMode: isDark,
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => const ServerSettingsDialog(),
          ),
        ),
        _ProfileMenuTile(
          icon: Icons.info_outline,
          title: 'About',
          subtitle: 'RoyalNest Planner v1.0',
          darkMode: isDark,
          onTap: () {},
        ),
      ],
    );
  }
}

class _AutoPlanDialog extends StatefulWidget {
  const _AutoPlanDialog();

  @override
  State<_AutoPlanDialog> createState() => _AutoPlanDialogState();
}

class _AutoPlanDialogState extends State<_AutoPlanDialog> {
  final TextEditingController _floorsCtrl = TextEditingController(text: '2');
  final TextEditingController _attachedBathCtrl = TextEditingController(
    text: '1',
  );
  final TextEditingController _balconyPerFloorCtrl = TextEditingController(
    text: '1,1',
  );
  final TextEditingController _plotWidthCtrl = TextEditingController(
    text: '40',
  );
  final TextEditingController _plotDepthCtrl = TextEditingController(
    text: '75',
  );
  final TextEditingController _parkingCtrl = TextEditingController(text: '1');

  PlanDirection _roadSide = PlanDirection.north;
  PlanDirection _entranceSide = PlanDirection.north;
  bool _vastuEnabled = true;
  bool _includeCorridors = true;
  bool _preferKitchenDiningAdjacency = true;
  bool _preferBedroomBathroomAdjacency = true;

  late final Map<RoomType, TextEditingController> _countCtrls = {
    RoomType.bedroom: TextEditingController(text: '3'),
    RoomType.bathroom: TextEditingController(text: '2'),
    RoomType.kitchen: TextEditingController(text: '1'),
    RoomType.living: TextEditingController(text: '1'),
    RoomType.dining: TextEditingController(text: '1'),
    RoomType.guestRoom: TextEditingController(text: '1'),
    RoomType.studyRoom: TextEditingController(text: '1'),
    RoomType.poojaRoom: TextEditingController(text: '0'),
    RoomType.balcony: TextEditingController(text: '1'),
    RoomType.utility: TextEditingController(text: '1'),
    RoomType.storeRoom: TextEditingController(text: '1'),
    RoomType.office: TextEditingController(text: '0'),
    RoomType.kidsRoom: TextEditingController(text: '1'),
    RoomType.stairs: TextEditingController(text: '1'),
    RoomType.garage: TextEditingController(text: '0'),
  };

  @override
  void dispose() {
    _floorsCtrl.dispose();
    _attachedBathCtrl.dispose();
    _balconyPerFloorCtrl.dispose();
    _plotWidthCtrl.dispose();
    _plotDepthCtrl.dispose();
    _parkingCtrl.dispose();
    for (final c in _countCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  int _countOf(RoomType type) {
    return (int.tryParse(_countCtrls[type]!.text.trim()) ?? 0).clamp(0, 99);
  }

  void _applyRecommendedCounts() {
    final floors = (int.tryParse(_floorsCtrl.text.trim()) ?? 1).clamp(1, 15);
    final upper = floors > 1;

    _countCtrls[RoomType.living]!.text = '1';
    _countCtrls[RoomType.kitchen]!.text = '1';
    _countCtrls[RoomType.dining]!.text = upper ? '1' : '0';
    _countCtrls[RoomType.bedroom]!.text = upper ? '${floors + 1}' : '2';
    _countCtrls[RoomType.bathroom]!.text = upper ? '$floors' : '1';
    _attachedBathCtrl.text = upper ? '2' : '1';
    _countCtrls[RoomType.guestRoom]!.text = upper ? '1' : '0';
    _countCtrls[RoomType.kidsRoom]!.text = upper ? '1' : '0';
    _countCtrls[RoomType.studyRoom]!.text = upper ? '1' : '0';
    _countCtrls[RoomType.office]!.text = floors >= 3 ? '1' : '0';
    _countCtrls[RoomType.poojaRoom]!.text = floors >= 2 ? '1' : '0';
    _countCtrls[RoomType.utility]!.text = '1';
    _countCtrls[RoomType.storeRoom]!.text = '1';
    _countCtrls[RoomType.stairs]!.text = upper ? '1' : '0';
    _countCtrls[RoomType.balcony]!.text = upper ? '$floors' : '0';
    _balconyPerFloorCtrl.text = upper ? '1,1' : '1';
    _countCtrls[RoomType.garage]!.text = '0';
    _plotWidthCtrl.text = '40';
    _plotDepthCtrl.text = upper ? '75' : '60';
    _parkingCtrl.text = upper ? '1' : '0';
    _roadSide = PlanDirection.north;
    _entranceSide = PlanDirection.north;
    _vastuEnabled = true;
    _includeCorridors = true;
    _preferKitchenDiningAdjacency = true;
    _preferBedroomBathroomAdjacency = true;
  }

  List<RoomType> get _plannerRoomTypes => const [
    RoomType.bedroom,
    RoomType.bathroom,
    RoomType.kitchen,
    RoomType.living,
    RoomType.dining,
    RoomType.guestRoom,
    RoomType.kidsRoom,
    RoomType.studyRoom,
    RoomType.office,
    RoomType.poojaRoom,
    RoomType.utility,
    RoomType.storeRoom,
    RoomType.stairs,
    RoomType.balcony,
    RoomType.garage,
  ];

  int _ctrlInt(
    TextEditingController ctrl, {
    int fallback = 0,
    int min = 0,
    int max = 99,
  }) {
    final parsed = int.tryParse(ctrl.text.trim()) ?? fallback;
    return parsed.clamp(min, max);
  }

  double _ctrlDouble(
    TextEditingController ctrl, {
    double fallback = 0,
    double min = 0,
    double max = 999,
  }) {
    final parsed = double.tryParse(ctrl.text.trim()) ?? fallback;
    return parsed.clamp(min, max).toDouble();
  }

  void _setCtrlInt(
    TextEditingController ctrl,
    int value, {
    int min = 0,
    int max = 99,
  }) {
    ctrl.text = value.clamp(min, max).toString();
  }

  IconData _iconForRoomType(RoomType type) {
    switch (type) {
      case RoomType.bedroom:
        return Icons.bed_outlined;
      case RoomType.bathroom:
        return Icons.bathtub_outlined;
      case RoomType.kitchen:
        return Icons.kitchen_outlined;
      case RoomType.living:
        return Icons.weekend_outlined;
      case RoomType.dining:
        return Icons.table_restaurant_outlined;
      case RoomType.guestRoom:
        return Icons.king_bed_outlined;
      case RoomType.kidsRoom:
        return Icons.child_friendly_outlined;
      case RoomType.studyRoom:
        return Icons.menu_book_outlined;
      case RoomType.office:
        return Icons.work_outline;
      case RoomType.poojaRoom:
        return Icons.temple_hindu_outlined;
      case RoomType.utility:
        return Icons.local_laundry_service_outlined;
      case RoomType.storeRoom:
        return Icons.inventory_2_outlined;
      case RoomType.stairs:
        return Icons.stairs_outlined;
      case RoomType.balcony:
        return Icons.deck_outlined;
      case RoomType.garage:
        return Icons.garage_outlined;
      case RoomType.other:
        return Icons.meeting_room_outlined;
    }
  }

  void _changeRoomCount(RoomType type, int delta) {
    final ctrl = _countCtrls[type]!;
    _setCtrlInt(ctrl, _ctrlInt(ctrl) + delta);
    setState(() {});
  }

  void _changeFloors(int delta) {
    _setCtrlInt(
      _floorsCtrl,
      _ctrlInt(_floorsCtrl, fallback: 1, min: 1, max: 15) + delta,
      min: 1,
      max: 15,
    );
    setState(() {});
  }

  void _changeAttachedBath(int delta) {
    final maxAttached = math.min(
      _countOf(RoomType.bathroom),
      _countOf(RoomType.bedroom) +
          _countOf(RoomType.kidsRoom) +
          _countOf(RoomType.guestRoom),
    );
    _setCtrlInt(
      _attachedBathCtrl,
      _ctrlInt(_attachedBathCtrl, max: maxAttached) + delta,
      max: maxAttached,
    );
    setState(() {});
  }

  void _changeParking(int delta) {
    _setCtrlInt(
      _parkingCtrl,
      _ctrlInt(_parkingCtrl, min: 0, max: 8) + delta,
      min: 0,
      max: 8,
    );
    setState(() {});
  }

  int _totalRoomInputCount() {
    return _plannerRoomTypes.fold(0, (sum, type) => sum + _countOf(type));
  }

  Widget _metricChip({
    required String label,
    required String value,
    required bool darkMode,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: darkMode
            ? const Color(0xFF101924).withValues(alpha: 0.85)
            : const Color(0xFFFAF4E7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: darkMode ? const Color(0xFF5A4A33) : const Color(0xFFD8C49E),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.2,
              color: darkMode
                  ? const Color(0xFFAFC0D8)
                  : const Color(0xFF6A7788),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: darkMode
                  ? const Color(0xFFF3E3BE)
                  : const Color(0xFF20354F),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required Widget child,
    required bool darkMode,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: darkMode
            ? const Color(0xFF17202B).withValues(alpha: 0.86)
            : Colors.white.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: darkMode ? const Color(0xFF5E4B2F) : const Color(0xFFD8C39B),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: darkMode
                  ? const Color(0xFFF0DFC0)
                  : const Color(0xFF1B2F47),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.4,
                color: darkMode
                    ? const Color(0xFFB8C7D9)
                    : const Color(0xFF5B6B80),
              ),
            ),
          ],
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _numberStepper({
    required String label,
    required String helper,
    required int value,
    required int min,
    required int max,
    required IconData icon,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFCF6).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD6C19B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(helper, style: const TextStyle(fontSize: 11.5)),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                onPressed: value > min ? onMinus : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '$value',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: value < max ? onPlus : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _directionPicker({
    required String label,
    required PlanDirection value,
    required ValueChanged<PlanDirection> onChanged,
    required IconData icon,
  }) {
    return DropdownButtonFormField<PlanDirection>(
      initialValue: value,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: PlanDirection.values
          .map(
            (direction) => DropdownMenuItem(
              value: direction,
              child: Text(direction.label),
            ),
          )
          .toList(),
      onChanged: (direction) {
        if (direction == null) return;
        setState(() => onChanged(direction));
      },
    );
  }

  Widget _ruleSwitch({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    required IconData icon,
  }) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      secondary: Icon(icon, size: 20),
      title: Text(
        title,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      value: value,
      onChanged: (next) => setState(() => onChanged(next)),
    );
  }

  Widget _roomCountTile(RoomType type, bool darkMode) {
    final count = _countOf(type);
    final name = type.label.replaceAll(' Room', '');

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: darkMode
            ? const Color(0xFF111A25).withValues(alpha: 0.88)
            : const Color(0xFFFFFCF6),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: darkMode ? const Color(0xFF5C6F88) : const Color(0xFFDCC8A4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _iconForRoomType(type),
                size: 16,
                color: darkMode
                    ? const Color(0xFFE5D2AA)
                    : const Color(0xFF223A55),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.8,
                    color: darkMode
                        ? const Color(0xFFE8EDF6)
                        : const Color(0xFF20364F),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              InkResponse(
                onTap: () => _changeRoomCount(type, -1),
                radius: 18,
                child: const Icon(Icons.remove_circle_outline, size: 20),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              InkResponse(
                onTap: () => _changeRoomCount(type, 1),
                radius: 18,
                child: const Icon(Icons.add_circle_outline, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _createAutoPlan() {
    final totalFloors = _ctrlInt(_floorsCtrl, fallback: 1, min: 1, max: 15);
    final planner = AutoPlanner(
      floors: totalFloors,
      counts: {for (final type in _plannerRoomTypes) type: _countOf(type)},
      attachedBathrooms: _ctrlInt(_attachedBathCtrl),
      balconySplit: _balconyPerFloorCtrl.text.trim(),
      plotWidthFeet: _ctrlDouble(
        _plotWidthCtrl,
        fallback: 40,
        min: 28,
        max: 80,
      ),
      plotDepthFeet: _ctrlDouble(
        _plotDepthCtrl,
        fallback: 75,
        min: 40,
        max: 120,
      ),
      roadSide: _roadSide,
      entranceSide: _entranceSide,
      vastuEnabled: _vastuEnabled,
      parkingSpots: _ctrlInt(_parkingCtrl, min: 0, max: 8),
      includeCorridors: _includeCorridors,
      preferKitchenDiningAdjacency: _preferKitchenDiningAdjacency,
      preferBedroomBathroomAdjacency: _preferBedroomBathroomAdjacency,
    );
    Navigator.pop(context, planner.build());
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = media.size.width;
    final keyboardInset = media.viewInsets.bottom;
    final dialogWidth = math.min(760.0, screenWidth - 40);
    final maxContentHeight = math.max(
      260.0,
      math.min(620.0, media.size.height - keyboardInset - 150),
    );
    final floors = _ctrlInt(_floorsCtrl, fallback: 1, min: 1, max: 15);
    final attachedMax = math.min(
      _countOf(RoomType.bathroom),
      _countOf(RoomType.bedroom) +
          _countOf(RoomType.kidsRoom) +
          _countOf(RoomType.guestRoom),
    );
    final attachedBath = _ctrlInt(_attachedBathCtrl, max: attachedMax);
    final totalRooms = _totalRoomInputCount();
    final plotWidth = _ctrlDouble(
      _plotWidthCtrl,
      fallback: 40,
      min: 28,
      max: 80,
    );
    final plotDepth = _ctrlDouble(
      _plotDepthCtrl,
      fallback: 75,
      min: 40,
      max: 120,
    );
    final parking = _ctrlInt(_parkingCtrl, min: 0, max: 8);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Smart Planner'),
          SizedBox(height: 4),
          Text(
            'Modern auto-layout wizard',
            style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w500),
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionCard(
                    title: 'Recommended Setup',
                    subtitle: 'Use balanced defaults for quick planning',
                    darkMode: isDark,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: () => setState(_applyRecommendedCounts),
                        icon: const Icon(Icons.lightbulb_outline, size: 17),
                        label: const Text('Recommended'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _sectionCard(
                    title: 'Project Setup',
                    subtitle: 'Define floors and vertical distribution',
                    darkMode: isDark,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 470;
                        final floorStepper = _numberStepper(
                          label: 'Floors',
                          helper: 'Total levels (1-15)',
                          value: floors,
                          min: 1,
                          max: 15,
                          icon: Icons.layers_outlined,
                          onMinus: () => _changeFloors(-1),
                          onPlus: () => _changeFloors(1),
                        );
                        final attachedStepper = _numberStepper(
                          label: 'Attached Baths',
                          helper: 'Max $attachedMax based on rooms',
                          value: attachedBath,
                          min: 0,
                          max: attachedMax,
                          icon: Icons.shower_outlined,
                          onMinus: () => _changeAttachedBath(-1),
                          onPlus: () => _changeAttachedBath(1),
                        );

                        return Column(
                          children: [
                            if (compact) ...[
                              floorStepper,
                              const SizedBox(height: 10),
                              attachedStepper,
                            ] else
                              Row(
                                children: [
                                  Expanded(child: floorStepper),
                                  const SizedBox(width: 10),
                                  Expanded(child: attachedStepper),
                                ],
                              ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _balconyPerFloorCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Balcony split by floor',
                                hintText: 'Example: 1,0,2 (Ground,1st,2nd)',
                                prefixIcon: Icon(Icons.deck_outlined),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  _sectionCard(
                    title: 'Site Rules',
                    subtitle: 'Set plot, frontage, access and planning logic',
                    darkMode: isDark,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 520;
                        final plotFields = [
                          TextField(
                            controller: _plotWidthCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Plot width (ft)',
                              prefixIcon: Icon(Icons.swap_horiz_outlined),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          TextField(
                            controller: _plotDepthCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Plot depth (ft)',
                              prefixIcon: Icon(Icons.swap_vert_outlined),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ];
                        final directionFields = [
                          _directionPicker(
                            label: 'Road side',
                            value: _roadSide,
                            icon: Icons.add_road_outlined,
                            onChanged: (direction) => _roadSide = direction,
                          ),
                          _directionPicker(
                            label: 'Entrance side',
                            value: _entranceSide,
                            icon: Icons.door_front_door_outlined,
                            onChanged: (direction) => _entranceSide = direction,
                          ),
                        ];
                        final parkingStepper = _numberStepper(
                          label: 'Parking',
                          helper: 'Car porch spaces',
                          value: parking,
                          min: 0,
                          max: 8,
                          icon: Icons.local_parking_outlined,
                          onMinus: () => _changeParking(-1),
                          onPlus: () => _changeParking(1),
                        );

                        Widget pair(List<Widget> children) {
                          if (compact) {
                            return Column(
                              children: [
                                children[0],
                                const SizedBox(height: 10),
                                children[1],
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: children[0]),
                              const SizedBox(width: 10),
                              Expanded(child: children[1]),
                            ],
                          );
                        }

                        return Column(
                          children: [
                            pair(plotFields),
                            const SizedBox(height: 10),
                            pair(directionFields),
                            const SizedBox(height: 10),
                            parkingStepper,
                            const SizedBox(height: 4),
                            _ruleSwitch(
                              title: 'Vastu-biased room zones',
                              value: _vastuEnabled,
                              icon: Icons.explore_outlined,
                              onChanged: (next) => _vastuEnabled = next,
                            ),
                            _ruleSwitch(
                              title: 'Add circulation corridor',
                              value: _includeCorridors,
                              icon: Icons.linear_scale_outlined,
                              onChanged: (next) => _includeCorridors = next,
                            ),
                            _ruleSwitch(
                              title: 'Keep kitchen and dining adjacent',
                              value: _preferKitchenDiningAdjacency,
                              icon: Icons.table_restaurant_outlined,
                              onChanged: (next) =>
                                  _preferKitchenDiningAdjacency = next,
                            ),
                            _ruleSwitch(
                              title: 'Prefer attached/private bathrooms',
                              value: _preferBedroomBathroomAdjacency,
                              icon: Icons.bathtub_outlined,
                              onChanged: (next) =>
                                  _preferBedroomBathroomAdjacency = next,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  _sectionCard(
                    title: 'Room Mix',
                    subtitle: 'Adjust room counts with +/- controls',
                    darkMode: isDark,
                    child: LayoutBuilder(
                      builder: (_, constraints) {
                        final width = constraints.maxWidth;
                        final columns = width >= 700
                            ? 4
                            : (width >= 520 ? 3 : 2);
                        final tileWidth = (width - (columns - 1) * 8) / columns;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _plannerRoomTypes
                              .map(
                                (type) => SizedBox(
                                  width: tileWidth,
                                  child: _roomCountTile(type, isDark),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  _sectionCard(
                    title: 'Live Summary',
                    subtitle: 'Quick overview before generating the plan',
                    darkMode: isDark,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _metricChip(
                          label: 'Floors',
                          value: '$floors',
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Input Rooms',
                          value: '$totalRooms',
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Bathrooms',
                          value: '${_countOf(RoomType.bathroom)}',
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Attached',
                          value: '$attachedBath',
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Plot',
                          value:
                              '${plotWidth.toStringAsFixed(0)} x ${plotDepth.toStringAsFixed(0)} ft',
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Front',
                          value: _entranceSide.label,
                          darkMode: isDark,
                        ),
                        _metricChip(
                          label: 'Parking',
                          value: '$parking',
                          darkMode: isDark,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _createAutoPlan,
          icon: const Icon(Icons.auto_fix_high_outlined),
          label: const Text('Generate Plan'),
        ),
      ],
    );
  }
}

class _AiPlanDialog extends StatefulWidget {
  const _AiPlanDialog();

  @override
  State<_AiPlanDialog> createState() => _AiPlanDialogState();
}

class _AiPlanDialogState extends State<_AiPlanDialog> {
  final TextEditingController _promptCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  static const List<String> _examples = [
    '3 BHK modern villa on a 40x60 plot with car parking and a balcony',
    '2 storey house, 2 bedrooms upstairs, living and kitchen downstairs',
    'Compact 1 BHK flat layout with open kitchen for a 30x50 site',
    'Vastu-friendly single storey home with pooja room and big living hall',
  ];

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty) {
      setState(() => _error = 'Describe your dream home first.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiService.generatePlanWithAI(prompt);
      if (!mounted) return;
      final program = result['program'];
      if (program is! Map) {
        setState(() {
          _loading = false;
          _error = 'Unexpected response from the AI service.';
        });
        return;
      }
      Navigator.pop(context, {'program': program});
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = media.size.width;
    final dialogWidth = math.min(620.0, screenWidth - 40);
    final cardColor = isDark
        ? const Color(0xFF17202B).withValues(alpha: 0.86)
        : Colors.white.withValues(alpha: 0.9);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('AI Designer'),
          SizedBox(height: 4),
          Text(
            'Powered by Google Gemini',
            style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w500),
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _promptCtrl,
                enabled: !_loading,
                maxLines: 3,
                minLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Describe your house',
                  hintText:
                      'Example: 2 BHK house with parking on a 40x60 plot, '
                      'balcony, guest room and pooja room',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Try an example:',
                style: TextStyle(
                  fontSize: 12.4,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFFC7D3E4)
                      : const Color(0xFF556273),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _examples
                    .map(
                      (example) => ActionChip(
                        label: Text(example),
                        labelStyle: const TextStyle(fontSize: 11.5),
                        onPressed: _loading
                            ? null
                            : () {
                                _promptCtrl.text = example;
                                setState(() => _error = null);
                              },
                      ),
                    )
                    .toList(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB3261E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFB3261E).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 18,
                        color: Color(0xFFB3261E),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(fontSize: 12.6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF5E4B2F)
                        : const Color(0xFFD8C39B),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.psychology_alt_outlined,
                      size: 18,
                      color: isDark
                          ? const Color(0xFFE5D2AA)
                          : const Color(0xFF223A55),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'The AI plans rooms fit for your plot and you can '
                        'still edit everything after generation.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: isDark
                              ? const Color(0xFFB8C7D9)
                              : const Color(0xFF5B6B80),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _loading ? null : _generate,
          icon: _loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_fix_high_outlined),
          label: Text(_loading ? 'Designing...' : 'Generate Plan'),
        ),
      ],
    );
  }
}

class _DesignListTile extends StatelessWidget {
  const _DesignListTile({
    required this.darkMode,
    required this.design,
    required this.index,
    required this.onOpen,
  });

  final bool darkMode;
  final PlannerDesignInfo design;
  final int index;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final surface = darkMode ? kCardSurfaceDark : Colors.white;
    final borderColor = darkMode ? kCardBorderDark : kCardBorderLight;
    final titleColor = darkMode ? kTitleDark : kTitleLight;
    final subColor = darkMode
        ? const Color(0xFFA9B8CC)
        : const Color(0xFF45515E);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF27384E), Color(0xFF1C2C41)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  design.id != null
                      ? Icons.cottage_outlined
                      : Icons.brush_outlined,
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      design.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      design.detail,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: subColor),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: darkMode
                    ? const Color(0xFF8090A5)
                    : const Color(0xFF9AA6B4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileMenuTile extends StatelessWidget {
  const _ProfileMenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.darkMode,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool darkMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? kTitleDark : kTitleLight;
    final subColor = darkMode
        ? const Color(0xFFA9B8CC)
        : const Color(0xFF45515E);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: darkMode ? kCardSurfaceDark : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: darkMode ? kCardBorderDark : kCardBorderLight,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: kRoyalGold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: kRoyalGold, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.8, color: subColor),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

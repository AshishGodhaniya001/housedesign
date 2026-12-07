import 'package:flutter/material.dart';

import '../models/room_model.dart';
import '../services/plan_report.dart';

class PlanReportSheet extends StatelessWidget {
  const PlanReportSheet({super.key, required this.report});

  final PlanReport report;

  static const double _sqFtPerSqM = 0.092903;

  String _sqm(int sqft) => (sqft * _sqFtPerSqM).round().toString();

  String _money(int amount) {
    if (amount >= 10000000) {
      return '${(amount / 10000000).toStringAsFixed(2)} Cr';
    }
    if (amount >= 100000) {
      return '${(amount / 100000).toStringAsFixed(2)} L';
    }
    return amount.toString();
  }

  String _roomLabel(String typeName) {
    final type = RoomType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => RoomType.other,
    );
    return type.label;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final caption = isDark ? const Color(0xFFADB7C4) : const Color(0xFF5B697A);
    final cardFill = isDark ? const Color(0xFF1A2634) : const Color(0xFFFFFBF3);
    final gold = theme.colorScheme.secondary;

    final sortedTypes = report.byRoomTypeSqFt.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedFloors = report.carpetSqFtPerFloor.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF101A26) : const Color(0xFFF4ECDC),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.black.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: gold.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.analytics_rounded, color: gold),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Plan Report',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${report.roomCount} rooms - ${report.floorCount} '
                          'floor${report.floorCount == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: caption,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: gold.withValues(alpha: 0.5)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'LIVE',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: gold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SectionTitle('Area Summary'),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _MetricCard(
                          label: 'Carpet',
                          value: '${report.totalCarpetSqFt}',
                          unit: 'sq ft',
                          sub: '${_sqm(report.totalCarpetSqFt)} sq m',
                          icon: Icons.crop_free_rounded,
                          color: gold,
                          fill: cardFill,
                        ),
                        const SizedBox(width: 10),
                        _MetricCard(
                          label: 'Plot',
                          value: report.plotSqFt?.toString() ?? '-',
                          unit: 'sq ft',
                          sub: report.plotLabel,
                          icon: Icons.landscape_rounded,
                          color: const Color(0xFF7EA3D1),
                          fill: cardFill,
                        ),
                        const SizedBox(width: 10),
                        _MetricCard(
                          label: 'Coverage',
                          value: report.coveragePct,
                          unit: 'ground',
                          sub: 'of plot',
                          icon: Icons.grid_3x3_rounded,
                          color: const Color(0xFF6FC1A5),
                          fill: cardFill,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _SectionTitle('Indicative Cost Estimate'),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _MetricCard(
                          label: 'Build',
                          value: _money(report.estimatedConstructionCost),
                          unit: 'INR',
                          sub: report.constructionRateLabel,
                          icon: Icons.foundation_rounded,
                          color: const Color(0xFFB48A4A),
                          fill: cardFill,
                        ),
                        const SizedBox(width: 10),
                        _MetricCard(
                          label: 'Finish',
                          value: _money(report.estimatedFinishCost),
                          unit: 'INR',
                          sub: report.finishRateLabel,
                          icon: Icons.format_paint_rounded,
                          color: const Color(0xFF7EA3D1),
                          fill: cardFill,
                        ),
                        const SizedBox(width: 10),
                        _MetricCard(
                          label: 'Total',
                          value: _money(report.totalEstimatedCost),
                          unit: 'INR',
                          sub: 'early estimate',
                          icon: Icons.account_balance_wallet_rounded,
                          color: const Color(0xFF6FC1A5),
                          fill: cardFill,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _SectionTitle('Carpet Area by Floor'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final f in sortedFloors)
                          _FloorChip(
                            floor: f.key,
                            sqft: f.value,
                            label: f.key == 0 ? 'Ground' : 'Floor ${f.key + 1}',
                            color: gold,
                          ),
                      ],
                    ),
                    if (sortedTypes.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _SectionTitle('Breakdown by Room Type'),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cardFill,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: gold.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          children: [
                            for (int i = 0; i < sortedTypes.length; i++)
                              _TypeRow(
                                label: _roomLabel(sortedTypes[i].key),
                                sqft: sortedTypes[i].value,
                                gold: gold,
                                caption: caption,
                                isLast: i == sortedTypes.length - 1,
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    _SectionTitle('Diagnostics'),
                    const SizedBox(height: 10),
                    if (report.issues.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E3928),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(
                              0xFF4CBE8B,
                            ).withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF6BD7A4),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'No issues detected - the plan is clean and '
                                'ready.',
                                style: TextStyle(
                                  color: Color(0xFFD9F5E6),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final issue in report.issues)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: issue.isError
                                ? const Color(0xFF3A2424)
                                : const Color(0xFF3A3320),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: issue.isError
                                  ? const Color(
                                      0xFFE37C6D,
                                    ).withValues(alpha: 0.5)
                                  : const Color(
                                      0xFFE0B75D,
                                    ).withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                issue.isError
                                    ? Icons.error_rounded
                                    : Icons.warning_amber_rounded,
                                size: 20,
                                color: issue.isError
                                    ? const Color(0xFFF09C8F)
                                    : const Color(0xFFEDC878),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  issue.message,
                                  style: const TextStyle(
                                    fontSize: 12.8,
                                    height: 1.35,
                                    color: Color(0xFFF4EAD6),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 6),
                    Text(
                      'Live analysis - updates as you edit the plan.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: caption,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
        color: isDark ? const Color(0xFFD7B56D) : const Color(0xFF7A5A24),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.sub,
    required this.icon,
    required this.color,
    required this.fill,
  });

  final String label;
  final String value;
  final String unit;
  final String sub;
  final IconData icon;
  final Color color;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFB9C4D0)
                        : const Color(0xFF5F6C7B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              unit,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: isDark
                    ? const Color(0xFF96A2AE)
                    : const Color(0xFF6C7885),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloorChip extends StatelessWidget {
  const _FloorChip({
    required this.floor,
    required this.sqft,
    required this.label,
    required this.color,
  });

  final int floor;
  final int sqft;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B2735) : const Color(0xFFFAF3E4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$sqft sq ft',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.label,
    required this.sqft,
    required this.gold,
    required this.caption,
    required this.isLast,
  });

  final String label;
  final int sqft;
  final Color gold;
  final Color caption;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(top: 10, bottom: isLast ? 10 : 10),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(
                bottom: BorderSide(
                  color: gold.withValues(alpha: 0.18),
                  width: 1,
                ),
              ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '$sqft sq ft',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
          ),
          const SizedBox(width: 8),
          Text(
            '- ${(sqft * 0.092903).round()} sq m',
            style: TextStyle(fontSize: 11.5, color: caption),
          ),
        ],
      ),
    );
  }
}

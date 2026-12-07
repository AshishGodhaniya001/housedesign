import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

const _kGold = kRoyalGold;
const _kGoldLight = Color(0xFFE2C170);
const _kInkLight = Color(0xFF1A2331);
const _kNavyDeep = Color(0xFF0D141D);

Widget _goldDivider(double width) {
  return Container(
    width: width,
    height: 3,
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [_kGoldLight, _kGold]),
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

class PlannerHeader extends StatelessWidget {
  const PlannerHeader({
    super.key,
    required this.darkMode,
    required this.loading,
    required this.signedIn,
    required this.userLabel,
    required this.onToggleTheme,
    required this.onAccount,
  });

  final bool darkMode;
  final bool loading;
  final bool signedIn;
  final String userLabel;
  final VoidCallback onToggleTheme;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_kGoldLight, _kGold],
            ),
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFC89E52).withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: const Icon(
            Icons.cottage_rounded,
            size: 24,
            color: Color(0xFF141007),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RoyalNest Planner',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: darkMode ? const Color(0xFFF0E5CF) : _kInkLight,
                ),
              ),
              Text(
                'AI HOME DESIGN STUDIO',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.2,
                  color: _kGold,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Theme',
          onPressed: onToggleTheme,
          icon: Icon(
            darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            color: darkMode ? const Color(0xFFE2C170) : _kGold,
          ),
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          PopupMenuButton<String>(
            tooltip: 'Account',
            onSelected: (value) {
              if (value == 'account') onAccount();
            },
            itemBuilder: (_) => [
              if (signedIn)
                PopupMenuItem(
                  enabled: false,
                  value: 'user',
                  child: Text(userLabel),
                ),
              PopupMenuItem(
                value: 'account',
                child: Text(signedIn ? 'Logout' : 'Sign In / Sign Up'),
              ),
            ],
            color: darkMode ? const Color(0xFF1C2633) : const Color(0xFFFFFBF4),
            icon: Icon(
              signedIn
                  ? Icons.verified_user_rounded
                  : Icons.account_circle_outlined,
              color: signedIn
                  ? const Color(0xFF6EC6A8)
                  : (darkMode ? const Color(0xFFE2C170) : _kGold),
              size: 26,
            ),
          ),
      ],
    );
  }
}

class PlannerHeroCard extends StatelessWidget {
  const PlannerHeroCard({
    super.key,
    required this.darkMode,
    required this.connected,
    this.onGenerateAI,
    this.onPickMode,
  });

  final bool darkMode;
  final bool connected;
  final VoidCallback? onGenerateAI;
  final ValueChanged<String>? onPickMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1D2C3E), _kNavyDeep],
        ),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: const Color(0xFF3D4F68), width: 1),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF0D2233,
            ).withValues(alpha: darkMode ? 0.55 : 0.28),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -46,
            right: -30,
            child: _GlowBlob(
              size: 170,
              color: const Color(0xFFD9B567).withValues(alpha: 0.22),
            ),
          ),
          Positioned(
            bottom: -56,
            left: -38,
            child: _GlowBlob(
              size: 190,
              color: const Color(0xFF4E7BA8).withValues(alpha: 0.2),
            ),
          ),
          Positioned(
            top: 16,
            right: 18,
            left: 18,
            child: Row(
              children: [
                Container(width: 34, height: 2, color: _kGold),
                const SizedBox(width: 10),
                Icon(
                  connected ? Icons.cloud_done_rounded : Icons.bolt_rounded,
                  size: 13,
                  color: connected
                      ? const Color(0xFF6EC6A8)
                      : const Color(0xFFE0BD72),
                ),
                const SizedBox(width: 6),
                Text(
                  connected ? 'Cloud' : 'Local',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 22),
              const Text(
                'Design the\nhome you imagine.',
                style: TextStyle(
                  fontSize: 32,
                  height: 1.08,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Sketch it, plan it, or describe it to AI.\n'
                'Preview in 2D and 3D, then save your masterpiece.',
                style: TextStyle(
                  fontSize: 13.2,
                  height: 1.5,
                  color: Color(0xFFC5D1E1),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 18),
              if (onGenerateAI != null) ...[
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: onGenerateAI,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD8B769),
                      foregroundColor: const Color(0xFF141007),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                      shadowColor: const Color(
                        0xFF9A7A2F,
                      ).withValues(alpha: 0.5),
                      elevation: 5,
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 19),
                    label: const Text('Generate with AI'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _HeroModeButton(
                    icon: Icons.edit_square,
                    label: 'Manual',
                    onTap: onPickMode == null
                        ? null
                        : () => onPickMode!('manual'),
                  ),
                  _HeroModeButton(
                    icon: Icons.auto_awesome_rounded,
                    label: 'Smart',
                    onTap: onPickMode == null
                        ? null
                        : () => onPickMode!('smart'),
                  ),
                  _HeroModeButton(
                    icon: Icons.view_in_ar_rounded,
                    label: '3D',
                    onTap: onPickMode == null ? null : () => onPickMode!('3d'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                height: 1,
                width: double.infinity,
                color: const Color(0xFF3C4E66).withValues(alpha: 0.7),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({
    super.key,
    required this.title,
    required this.subtitle,
    required this.darkMode,
  });

  final String title;
  final String subtitle;
  final bool darkMode;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _goldDivider(18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: darkMode ? kTitleDark : _kInkLight,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12.4,
                  height: 1.3,
                  color: darkMode
                      ? const Color(0xFFA9B8CC)
                      : const Color(0xFF46535F),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AuthAccessCard extends StatelessWidget {
  const AuthAccessCard({
    super.key,
    required this.darkMode,
    required this.loading,
    required this.onSignIn,
    required this.onSignUp,
  });

  final bool darkMode;
  final bool loading;
  final VoidCallback onSignIn;
  final VoidCallback onSignUp;

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? const Color(0xFFF0E2C5) : _kInkLight;
    final subtitleColor = darkMode
        ? const Color(0xFFC5D2E4)
        : const Color(0xFF333F4E);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        gradient: darkMode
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
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: darkMode ? kCardBorderDark : const Color(0xFFC7B088),
        ),
        boxShadow: [
          BoxShadow(
            color: darkMode
                ? Colors.black.withValues(alpha: 0.24)
                : const Color(0xFF6D5835).withValues(alpha: 0.1),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_kGoldLight, _kGold],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: Color(0xFF141007),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your plans, your cloud',
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sign in to save and sync layouts',
                      style: TextStyle(
                        color: subtitleColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: loading ? null : onSignIn,
                  icon: loading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login, size: 18),
                  label: const Text('Sign In'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: loading ? null : onSignUp,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Sign Up'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PlannerStatusCard extends StatelessWidget {
  const PlannerStatusCard({
    super.key,
    required this.darkMode,
    required this.connected,
    required this.userLabel,
  });

  final bool darkMode;
  final bool connected;
  final String userLabel;

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? const Color(0xFFF0E3C9) : _kInkLight;
    final subColor = darkMode
        ? const Color(0xFFC7D3E4)
        : const Color(0xFF394654);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: darkMode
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
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: darkMode ? kCardBorderDark : const Color(0xFFC7B088),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: connected
                      ? const Color(0xFF4FA786).withValues(alpha: 0.16)
                      : const Color(0xFFC89E52).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  connected ? Icons.cloud_done_rounded : Icons.storage_rounded,
                  color: connected ? const Color(0xFF3E9B78) : _kGold,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected ? 'Cloud ready' : 'Local ready',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? 'Connected as $userLabel'
                          : 'You can still save on this device',
                      style: TextStyle(
                        fontSize: 12.2,
                        height: 1.25,
                        color: subColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatusStat(
                  icon: Icons.layers_outlined,
                  label: '3 Modes',
                  darkMode: darkMode,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatusStat(
                  icon: Icons.save_outlined,
                  label: connected ? 'Cloud Save' : 'Local Save',
                  darkMode: darkMode,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatusStat(
                  icon: Icons.view_in_ar_outlined,
                  label: '2D + 3D',
                  darkMode: darkMode,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PlannerActionCard extends StatelessWidget {
  const PlannerActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.onTap,
    required this.darkMode,
    required this.points,
    required this.step,
    required this.actionLabel,
    this.highlighted = false,
    this.premium = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String tag;
  final VoidCallback onTap;
  final bool darkMode;
  final List<String> points;
  final String step;
  final String actionLabel;
  final bool highlighted;
  final bool premium;

  static LinearGradient _cardBackground({
    required bool highlighted,
    required bool darkMode,
    required bool premium,
  }) {
    if (highlighted) {
      if (darkMode) {
        return LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: premium
              ? const [Color(0xFF3E3522), Color(0xFF2C2516)]
              : const [Color(0xFF23334A), Color(0xFF1B2A3D)],
        );
      }
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: premium
            ? const [Color(0xFFE7CB82), Color(0xFFC99B4E)]
            : const [Color(0xFFDDBE72), Color(0xFFC59A4B)],
      );
    }
    return LinearGradient(
      colors: darkMode
          ? const [Color(0xFF182230), Color(0xFF141D28)]
          : const [Colors.white, Color(0xFFFDF8EE)],
    );
  }

  @override
  Widget build(BuildContext context) {
    const goldTop = Color(0xFFD7B56D);
    const goldBottom = Color(0xFFC0893F);
    const navyTop = Color(0xFF2C4058);
    const navyBottom = Color(0xFF1B2B3F);

    final background = _cardBackground(
      highlighted: highlighted,
      darkMode: darkMode,
      premium: premium,
    );

    final titleColor = highlighted
        ? (darkMode ? Colors.white : const Color(0xFF141007))
        : (darkMode ? const Color(0xFFE7EEF9) : const Color(0xFF172334));
    final subtitleColor = highlighted
        ? (darkMode
              ? Colors.white.withValues(alpha: 0.85)
              : const Color(0xFF2E2613))
        : (darkMode ? const Color(0xFFBFCADA) : const Color(0xFF3B4754));

    final accent = highlighted
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [goldTop, goldBottom],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [navyTop, navyBottom],
          );

    final accentOnColor = highlighted ? const Color(0xFF141007) : Colors.white;

    final stepBigColor = darkMode
        ? Colors.white.withValues(alpha: highlighted ? 0.09 : 0.05)
        : (highlighted
              ? const Color(0xFF2E2613).withValues(alpha: 0.12)
              : const Color(0xFF2C4058).withValues(alpha: 0.1));

    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Ink(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: background,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: highlighted
                ? (darkMode ? const Color(0xFFD7B56D) : const Color(0xFF8A6A2A))
                : (darkMode ? kCardBorderDark : kCardBorderLight),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: darkMode
                  ? Colors.black.withValues(alpha: 0.34)
                  : (premium
                        ? const Color(0xFF8A6A2A).withValues(alpha: 0.34)
                        : (highlighted
                              ? const Color(0xFF9A7A2F).withValues(alpha: 0.28)
                              : const Color(
                                  0xFF6D5835,
                                ).withValues(alpha: 0.1))),
              blurRadius: premium ? 22 : 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: 2,
              bottom: -16,
              child: Text(
                step,
                style: TextStyle(
                  fontSize: 52,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  letterSpacing: 0.5,
                  color: stepBigColor,
                ),
              ),
            ),
            Positioned(
              right: -28,
              top: -34,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: highlighted
                        ? (darkMode
                              ? const [Color(0xFFD7B56D), Color(0x00D7B56D)]
                              : const [Color(0xFFFFFFFF), Color(0x00FFFFFF)])
                        : (darkMode
                              ? const [Color(0xFF2C4058), Color(0x002C4058)]
                              : const [Color(0xFFE7D8BA), Color(0x00E7D8BA)]),
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: accent,
                    borderRadius: BorderRadius.circular(17),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: accentOnColor, size: 27),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: highlighted
                              ? (darkMode
                                    ? const Color(
                                        0xFFDAB96C,
                                      ).withValues(alpha: 0.18)
                                    : const Color(
                                        0xFF143040,
                                      ).withValues(alpha: 0.12))
                              : (darkMode
                                    ? const Color(0xFF26384E)
                                    : const Color(0xFFF0E6D4)),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: highlighted
                                ? (darkMode
                                      ? const Color(0xFFE6C980)
                                      : const Color(0xFFC8A24C))
                                : (darkMode
                                      ? const Color(0xFF4D6482)
                                      : const Color(0xFFCDB88F)),
                          ),
                        ),
                        child: premium
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.workspace_premium_rounded,
                                    size: 12,
                                    color: highlighted
                                        ? (darkMode
                                              ? const Color(0xFFF3D9A2)
                                              : const Color(0xFF7A5A1E))
                                        : (darkMode
                                              ? const Color(0xFFD6E1F0)
                                              : const Color(0xFF2E3D4F)),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.2,
                                      color: highlighted
                                          ? (darkMode
                                                ? const Color(0xFFF3D9A2)
                                                : const Color(0xFF7A5A1E))
                                          : (darkMode
                                                ? const Color(0xFFD6E1F0)
                                                : const Color(0xFF2E3D4F)),
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                tag,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                  color: highlighted
                                      ? (darkMode
                                            ? const Color(0xFFF3D9A2)
                                            : const Color(0xFF7A5A1E))
                                      : (darkMode
                                            ? const Color(0xFFD6E1F0)
                                            : const Color(0xFF2E3D4F)),
                                ),
                              ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          letterSpacing: 0.2,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: subtitleColor,
                          fontSize: 12.6,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 11),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: points
                            .map(
                              (point) => _PointChip(
                                label: point,
                                darkMode: darkMode,
                                highlighted: highlighted,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  fit: FlexFit.loose,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          gradient: accent,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              actionLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: accentOnColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 17,
                              color: accentOnColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PlannerFeatureDeck extends StatelessWidget {
  const PlannerFeatureDeck({super.key, required this.darkMode});

  final bool darkMode;

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? kTitleDark : _kInkLight;
    final subColor = darkMode ? const Color(0xFFC3D1E3) : kSubLight;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: darkMode
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF131C28), Color(0xFF101722)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white, Color(0xFFFDF8EE)],
              ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: darkMode ? kCardBorderDark : const Color(0xFFC7B088),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _goldDivider(18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Your design journey',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Text(
              'Everything you need to design, generate and visualize your home.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: subColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _FeatureRow(
            step: '01',
            icon: Icons.edit_outlined,
            title: 'Design freely',
            subtitle: 'Full manual control',
          ),
          const SizedBox(height: 10),
          const _FeatureRow(
            step: '02',
            icon: Icons.auto_awesome_outlined,
            title: 'Generate fast',
            subtitle: 'Smart & AI first drafts',
          ),
          const SizedBox(height: 10),
          const _FeatureRow(
            step: '03',
            icon: Icons.view_in_ar_outlined,
            title: 'Visualize & share',
            subtitle: '2D, 3D and PDF export',
          ),
        ],
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  const _GlowBlob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0.05), Colors.transparent],
        ),
      ),
    );
  }
}

class _HeroModeButton extends StatelessWidget {
  const _HeroModeButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFF3C4E66)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: const Color(0xFFE4C885)),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusStat extends StatelessWidget {
  const _StatusStat({
    required this.icon,
    required this.label,
    required this.darkMode,
  });

  final IconData icon;
  final String label;
  final bool darkMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: darkMode
            ? Colors.white.withValues(alpha: 0.05)
            : const Color(0xFFFFFBF3),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 17,
            color: darkMode ? const Color(0xFFE4C885) : const Color(0xFFB8860B),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.8,
              fontWeight: FontWeight.w700,
              color: darkMode
                  ? const Color(0xFFDCE5F0)
                  : const Color(0xFF22303F),
            ),
          ),
        ],
      ),
    );
  }
}

class _PointChip extends StatelessWidget {
  const _PointChip({
    required this.label,
    required this.darkMode,
    required this.highlighted,
  });

  final String label;
  final bool darkMode;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final textColor = highlighted
        ? (darkMode ? const Color(0xFFF3E0B0) : const Color(0xFF141007))
        : (darkMode ? const Color(0xFFD5E1F1) : const Color(0xFF2E3D4F));
    final bgColor = highlighted
        ? (darkMode
              ? const Color(0xFFD7B56D).withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.28))
        : (darkMode ? const Color(0xFF223247) : const Color(0xFFF2E7D1));
    final borderColor = highlighted
        ? (darkMode
              ? const Color(0xFFE5C980)
              : Colors.white.withValues(alpha: 0.5))
        : (darkMode ? const Color(0xFF4D6482) : kCardBorderLight);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.2,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.step,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final String step;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? kTitleDark : const Color(0xFF1D2B3D);
    final subColor = isDark ? const Color(0xFFC2D0E1) : kSubLight;

    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_kGoldLight, _kGold],
            ),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: const Color(0xFF141007), size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '$step - ',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _kGold,
                      letterSpacing: 0.6,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.4,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.8,
                  height: 1.25,
                  color: subColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class PlannerDesignInfo {
  const PlannerDesignInfo({
    required this.id,
    required this.name,
    this.detail = '',
  });

  final String? id;
  final String name;
  final String detail;
}

class RecentDesignsRow extends StatelessWidget {
  const RecentDesignsRow({
    super.key,
    required this.darkMode,
    required this.designs,
    this.onOpen,
    this.onNew,
    this.onViewAll,
  });

  final bool darkMode;
  final List<PlannerDesignInfo> designs;
  final ValueChanged<int>? onOpen;
  final VoidCallback? onNew;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? kTitleDark : _kInkLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _goldDivider(18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Recent designs',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (onViewAll != null && designs.isNotEmpty)
              InkWell(
                onTap: onViewAll,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View all',
                        style: TextStyle(
                          fontSize: 12.4,
                          fontWeight: FontWeight.w800,
                          color: _kGold,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: _kGold,
                      ),
                    ],
                  ),
                ),
              )
            else if (onNew != null && designs.isEmpty)
              InkWell(
                onTap: onNew,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _kGold.withValues(alpha: 0.14),
                    border: Border.all(color: _kGold.withValues(alpha: 0.55)),
                  ),
                  child: const Icon(Icons.add_rounded, color: _kGold, size: 20),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (designs.isEmpty && onNew != null)
          _NewDesignCard(darkMode: darkMode, onTap: onNew!)
        else
          SizedBox(
            height: 124,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: designs.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                if (index == designs.length) {
                  return _NewDesignCard(darkMode: darkMode, onTap: onNew);
                }
                final design = designs[index];
                return _DesignCard(
                  darkMode: darkMode,
                  icon: design.id != null
                      ? Icons.cottage_outlined
                      : Icons.brush_outlined,
                  name: design.name,
                  detail: design.detail,
                  onTap: onOpen == null ? null : () => onOpen!(index),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _NewDesignCard extends StatelessWidget {
  const _NewDesignCard({required this.darkMode, required this.onTap});

  final bool darkMode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = darkMode ? kCardSurfaceDark : Colors.white;
    final borderColor = darkMode ? kCardBorderDark : kCardBorderLight;
    final titleColor = darkMode ? kTitleDark : _kInkLight;
    final subColor = darkMode
        ? const Color(0xFFA9B8CC)
        : const Color(0xFF45515E);

    return SizedBox(
      width: 150,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _kGold.withValues(alpha: darkMode ? 0.18 : 0.14),
                  shape: BoxShape.circle,
                  border: Border.all(color: _kGold.withValues(alpha: 0.55)),
                ),
                child: const Icon(Icons.add_rounded, color: _kGold, size: 22),
              ),
              const SizedBox(height: 8),
              Text(
                'New Design',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Create a home',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: subColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesignCard extends StatelessWidget {
  const _DesignCard({
    required this.darkMode,
    required this.icon,
    required this.name,
    required this.detail,
    required this.onTap,
  });

  final bool darkMode;
  final IconData icon;
  final String name;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = darkMode ? kCardSurfaceDark : Colors.white;
    final borderColor = darkMode ? kCardBorderDark : kCardBorderLight;
    final titleColor = darkMode ? kTitleDark : _kInkLight;
    final subColor = darkMode
        ? const Color(0xFFA9B8CC)
        : const Color(0xFF45515E);

    return SizedBox(
      width: 150,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF27384E), Color(0xFF1C2C41)],
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(height: 10),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.8,
                  fontWeight: FontWeight.w600,
                  color: subColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuickStartSection extends StatelessWidget {
  const QuickStartSection({
    super.key,
    required this.darkMode,
    required this.onPick,
  });

  final bool darkMode;
  final ValueChanged<String> onPick;

  static const List<(String, IconData)> _presets = [
    ('2 BHK', Icons.bed_outlined),
    ('3 BHK', Icons.hotel_outlined),
    ('Villa', Icons.cottage_outlined),
    ('Modern', Icons.star_rounded),
    ('Vastu Home', Icons.diamond_outlined),
    ('Duplex', Icons.stairs_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final titleColor = darkMode ? kTitleDark : _kInkLight;
    final subColor = darkMode ? const Color(0xFFC2D0E1) : kSubLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _goldDivider(18),
            const SizedBox(width: 10),
            Text(
              'Quick start',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: titleColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 28),
          child: Text(
            'Instant floor plans, no setup.',
            style: TextStyle(
              fontSize: 12.4,
              height: 1.3,
              color: subColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 9,
          runSpacing: 9,
          children: _presets
              .map(
                (preset) => _QuickStartChip(
                  label: preset.$1,
                  icon: preset.$2,
                  darkMode: darkMode,
                  onTap: () => onPick(preset.$1),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _QuickStartChip extends StatelessWidget {
  const _QuickStartChip({
    required this.label,
    required this.icon,
    required this.darkMode,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool darkMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gradient = darkMode
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E2C3D), Color(0xFF18232F)],
          )
        : const LinearGradient(colors: [Colors.white, Color(0xFFFDF6E9)]);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: darkMode ? kCardBorderDark : kCardBorderLight,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: _kGold),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: darkMode ? kTitleDark : _kInkLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlannerBottomNav extends StatelessWidget {
  const PlannerBottomNav({
    super.key,
    required this.darkMode,
    required this.selectedIndex,
    required this.onSelect,
  });

  final bool darkMode;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final bg = darkMode ? const Color(0xFF0D1420) : const Color(0xFFFDFAF3);
    final borderTop = darkMode
        ? const Color(0xFF2A3A4F)
        : const Color(0xFFE4D6BA);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderTop)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Row(
            children: [
              _NavItem(
                darkMode: darkMode,
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: 'Home',
                selected: selectedIndex == 0,
                onTap: () => onSelect(0),
              ),
              _NavItem(
                darkMode: darkMode,
                icon: Icons.folder_outlined,
                selectedIcon: Icons.folder_rounded,
                label: 'Designs',
                selected: selectedIndex == 1,
                onTap: () => onSelect(1),
              ),
              _NavItem(
                darkMode: darkMode,
                icon: Icons.auto_awesome_outlined,
                selectedIcon: Icons.auto_awesome_rounded,
                label: 'AI',
                selected: selectedIndex == 2,
                premium: true,
                onTap: () => onSelect(2),
              ),
              _NavItem(
                darkMode: darkMode,
                icon: Icons.person_outline,
                selectedIcon: Icons.person_rounded,
                label: 'Profile',
                selected: selectedIndex == 3,
                onTap: () => onSelect(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.darkMode,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.premium = false,
  });

  final bool darkMode;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final bool premium;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final idColor = premium && selected
        ? const Color(0xFFE2C170)
        : (selected
              ? _kGold
              : (darkMode ? const Color(0xFF8CA0B8) : const Color(0xFF93A0B0)));
    final labelColor = selected
        ? (premium ? const Color(0xFFE8C87D) : _kGold)
        : (darkMode ? const Color(0xFF8CA0B8) : const Color(0xFF93A0B0));
    final bgColor = selected
        ? (premium
              ? const Color(0xFFE2C170).withValues(alpha: 0.24)
              : _kGold.withValues(alpha: 0.2))
        : (premium
              ? const Color(0xFFE2C170).withValues(alpha: 0.1)
              : Colors.transparent);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 26,
              height: 2,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: selected ? _kGold : Colors.transparent,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                selected ? selectedIcon : icon,
                size: 22,
                color: idColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// RustDesk Gold visual tokens aligned with DeskIn-inspired mobile ergonomics.
/// Restrained warm metallic gold accent paired with clean neutral surfaces.
class GoldTheme {
  GoldTheme._();

  // Brand metallic gold
  static const Color goldPrimary = Color(0xFFD4952A);
  static const Color goldPrimaryDark = Color(0xFFB47816);
  static const Color goldBright = Color(0xFFF6D782);
  static const Color goldTintLight = Color(0xFFFEF7E6);
  static const Color goldTintDark = Color(0xFF2A2315);

  // Light surfaces
  static const Color lightBg = Color(0xFFF6F7F9);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFE5E7EB);
  static const Color lightInk = Color(0xFF111827);
  static const Color lightMuted = Color(0xFF6B7280);

  // Dark surfaces
  static const Color darkBg = Color(0xFF0E1015);
  static const Color darkSurface = Color(0xFF161920);
  static const Color darkElevated = Color(0xFF1E232D);
  static const Color darkBorder = Color(0xFF262B36);
  static const Color darkInk = Color(0xFFF3F4F6);
  static const Color darkMuted = Color(0xFF9CA3AF);

  // Semantic
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerTint = Color(0xFFFEE2E2);
  static const Color success = Color(0xFF16A34A);
  static const Color recording = Color(0xFFEF4444);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color surface(BuildContext context) =>
      isDark(context) ? darkSurface : lightSurface;

  static Color elevated(BuildContext context) =>
      isDark(context) ? darkElevated : lightBg;

  static Color border(BuildContext context) =>
      isDark(context) ? darkBorder : lightBorder;

  static Color ink(BuildContext context) =>
      isDark(context) ? darkInk : lightInk;

  static Color muted(BuildContext context) =>
      isDark(context) ? darkMuted : lightMuted;

  static Color accent(BuildContext context) =>
      isDark(context) ? goldPrimary : goldPrimaryDark;

  static Color accentTint(BuildContext context) =>
      isDark(context) ? goldTintDark : goldTintLight;

  /// Frosted floating HUD surface adapting cleanly to dark and light canvases.
  static BoxDecoration hudPillDecoration({bool active = false}) {
    return BoxDecoration(
      color: const Color(0xE8161920),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: active ? goldPrimary : const Color(0x33FFFFFF),
        width: active ? 1.4 : 1.0,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x66000000),
          blurRadius: 14,
          offset: Offset(0, 4),
        ),
      ],
    );
  }
}

/// Clean sheet/dialog header with title, optional subtitle, and close control.
class GoldSheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onClose;
  final Widget? trailing;

  const GoldSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onClose,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final fg = GoldTheme.ink(context);
    final sub = GoldTheme.muted(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 20,
            decoration: BoxDecoration(
              color: GoldTheme.goldPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: fg,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        color: sub,
                        fontSize: 12.0,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
          if (onClose != null)
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: Icon(Icons.close_rounded, color: sub, size: 21),
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}

/// Understated hairline-bordered section container.
class GoldSectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const GoldSectionCard({
    super.key,
    this.title,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
            child: Text(
              title!.toUpperCase(),
              style: TextStyle(
                color: GoldTheme.muted(context),
                fontSize: 11.0,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
        Material(
          color: GoldTheme.surface(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: GoldTheme.border(context), width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: padding!, child: child),
        ),
      ],
    );
  }
}

/// Switch row with 44pt+ touch target and accessible contrast.
class GoldSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const GoldSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final fg = GoldTheme.ink(context);
    final sub = GoldTheme.muted(context);
    final accent = GoldTheme.accent(context);
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 19, color: sub),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: onChanged == null ? sub : fg,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(color: sub, fontSize: 11.5),
                    ),
                ],
              ),
            ),
            Transform.scale(
              scale: 0.85,
              child: Switch(
                value: value,
                activeThumbColor: Colors.white,
                activeTrackColor: accent,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thumb-friendly rectangular action tile for the mobile Actions grid.
class GoldActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool destructive;
  final bool showBadge;

  const GoldActionTile({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.destructive = false,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = GoldTheme.ink(context);
    final sub = GoldTheme.muted(context);
    final accent = GoldTheme.accent(context);
    final iconColor = destructive
        ? GoldTheme.danger
        : (active ? accent : (onTap == null ? sub : fg));
    return Material(
      color: active
          ? GoldTheme.accentTint(context)
          : GoldTheme.elevated(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: active ? accent.withOpacity(0.55) : GoldTheme.border(context),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 74),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: iconColor, size: 22),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onTap == null ? sub : fg,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (showBadge)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: GoldTheme.recording,
                      shape: BoxShape.circle,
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

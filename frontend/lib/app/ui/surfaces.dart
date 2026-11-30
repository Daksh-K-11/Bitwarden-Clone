import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'tokens.dart';

/// Rounded layered surface with a hairline border. `glass` adds a blurred
/// translucent fill for elements floating over the aurora background.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = Radii.lg,
    this.glass = false,
    this.gradient,
    this.color,
    this.onTap,
    this.onLongPress,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool glass;
  final Gradient? gradient;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? (glass ? c.surface2.withValues(alpha: 0.62) : c.surface1)) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: highlight ? c.accent.withValues(alpha: 0.55) : c.hairline),
        boxShadow: highlight ? [BoxShadow(color: c.glow, blurRadius: 24, spreadRadius: -6)] : null,
      ),
      child: child,
    );
    if (glass) {
      body = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: body),
      );
    }
    if (onTap != null || onLongPress != null) body = Pressable(onTap: onTap, onLongPress: onLongPress, child: body);
    return body;
  }
}

/// Small rounded square holding a tinted icon (settings rows, metrics).
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.color, this.size = 38});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final col = color ?? context.c.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: col.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(size * 0.32)),
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.52, color: col),
    );
  }
}

/// Grouped list section (inset-grouped style).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children, this.footer});
  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
              child: Text(
                title!.toUpperCase(),
                style: context.t.labelSmall?.copyWith(
                  color: c.textFaint,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 66, color: c.hairline),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(footer!, style: context.t.bodySmall?.copyWith(color: c.textFaint)),
            ),
        ],
      ),
    );
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = destructive ? c.danger : (color ?? c.accent);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              IconBadge(icon, color: tint),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.t.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: destructive ? c.danger : c.text,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: context.t.bodySmall?.copyWith(color: c.textMuted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  (onTap != null ? Icon(Icons.chevron_right_rounded, color: c.textFaint) : const SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) => SettingsTile(
    icon: icon,
    title: title,
    subtitle: subtitle,
    color: color,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    trailing: Switch(value: value, onChanged: onChanged),
  );
}

/// Pill label (status chips like "End-to-end encrypted").
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.icon, required this.label, this.color});
  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final col = color ?? context.c.secure;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: col.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: col.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: col),
          const SizedBox(width: 6),
          Text(
            label,
            style: context.t.labelSmall?.copyWith(color: col, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Primary call-to-action with the accent gradient and a soft glow.
class GradientButton extends StatelessWidget {
  const GradientButton({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onPressed != null && !busy;
    return Pressable(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        duration: Motion.fast,
        opacity: enabled || busy ? 1 : 0.45,
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            gradient: c.accentGradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: c.glow, blurRadius: 28, offset: const Offset(0, 10), spreadRadius: -8)],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: Motion.medium,
            child: busy
                ? const SizedBox.square(
                    key: ValueKey('busy'),
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  )
                : Row(
                    key: const ValueKey('label'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 10)],
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

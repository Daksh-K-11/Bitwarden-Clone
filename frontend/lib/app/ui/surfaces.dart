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

/// Small uppercase label above a group (shared by every grouped section).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, Space.sm, 2, Space.sm + 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: context.t.labelSmall?.copyWith(
              color: context.c.textFaint,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Titled panel holding form fields with even vertical rhythm.
class FieldGroup extends StatelessWidget {
  const FieldGroup({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.padding = const EdgeInsets.all(Space.lg),
    this.footer,
  });

  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final String? footer;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) SectionLabel(title!, trailing: trailing),
        Panel(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: Space.md), children[i]],
            ],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, Space.sm, 6, 0),
            child: Text(footer!, style: context.t.bodySmall?.copyWith(color: context.c.textFaint)),
          ),
      ],
    ),
  );
}

/// Tinted inline notice (warnings, tips, status).
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.icon, required this.text, this.color, this.action});
  final IconData icon;
  final String text;
  final Color? color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final col = color ?? context.c.accent;
    return Container(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.sm, Space.md),
      decoration: BoxDecoration(
        color: col.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: col.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: col),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(text, style: context.t.bodySmall?.copyWith(color: context.c.text)),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Title block at the top of a bottom sheet.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xl - 2, 0, Space.lg, Space.md),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.t.titleLarge),
              if (subtitle != null) ...[const SizedBox(height: Space.xxs), Text(subtitle!, style: context.t.bodySmall)],
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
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
      padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) SectionLabel(title!),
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: destructive ? c.danger : c.text,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.bodySmall?.copyWith(color: c.textMuted),
                      ),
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
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.titleMedium?.copyWith(color: Colors.white, letterSpacing: 0.2),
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

/// One selectable row in a picker sheet.
class PickRow extends StatelessWidget {
  const PickRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.dot,
    this.selected = false,
    this.multi = false,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? dot;
  final bool selected;
  final bool multi;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = accent ? c.accent : (selected ? c.accent : c.textMuted);
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.10) : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
          child: Row(
            children: [
              if (dot != null)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.all(Space.xs + 1),
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                )
              else
                Icon(icon, color: tint, size: 24),
              const SizedBox(width: Space.md + 2),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: accent ? c.accent : c.text),
                ),
              ),
              if (multi)
                AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    key: ValueKey(selected),
                    color: selected ? c.accent : c.textFaint,
                  ),
                )
              else if (selected)
                Icon(Icons.check_rounded, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

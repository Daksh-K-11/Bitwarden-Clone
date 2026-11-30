import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'tokens.dart';

/// Flat card: surface fill, hairline border, no shadow. The basic container
/// for grouped content everywhere in the app.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.radius = Radii.lg,
    this.color,
    this.borderColor,
    this.onTap,
    this.onLongPress,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Accent outline for the one element that needs attention.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.surface1,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: highlight ? c.accent.withValues(alpha: 0.6) : (borderColor ?? c.hairline)),
      ),
      child: child,
    );
    if (onTap != null || onLongPress != null) body = Pressable(onTap: onTap, onLongPress: onLongPress, child: body);
    return body;
  }
}

/// Small rounded square holding an icon. Neutral by default; pass [color]
/// only when the colour means something (secure, danger, a category).
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.color, this.size = 34});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = color;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: col == null ? c.surface2 : c.tint(col),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: col == null ? Border.all(color: c.hairline) : null,
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.52, color: col ?? c.textMuted),
    );
  }
}

/// Small label above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Space.sm, 2, Space.sm),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: context.t.labelMedium?.copyWith(color: context.c.textMuted, fontWeight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Titled card holding form fields with even vertical rhythm.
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
            padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
            child: Text(footer!, style: context.t.bodySmall?.copyWith(color: context.c.textFaint)),
          ),
      ],
    ),
  );
}

/// Inline notice. Neutral unless [color] marks it as warning / danger etc.
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.icon, required this.text, this.color, this.action});
  final IconData icon;
  final String text;
  final Color? color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = color ?? c.textMuted;
    return Container(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.sm, Space.md),
      decoration: BoxDecoration(
        color: color == null ? c.surface2 : c.tint(col, 0.8),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: color == null ? c.hairline : col.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: col),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(text, style: context.t.bodySmall?.copyWith(color: c.text)),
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
    padding: const EdgeInsets.fromLTRB(Space.xl - 4, 0, Space.md, Space.md),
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
      padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) SectionLabel(title!),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 62, color: c.hairline),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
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

  /// Only for meaningful colour (category, status). Neutral otherwise.
  final Color? color;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = destructive ? c.danger : color;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                IconBadge(icon, color: tint),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: destructive ? c.danger : c.text,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.bodySmall),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                trailing ??
                    (onTap != null
                        ? Icon(Icons.chevron_right_rounded, size: 20, color: c.textFaint)
                        : const SizedBox.shrink()),
              ],
            ),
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

/// Compact status label (e.g. "End-to-end encrypted", "This device").
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.icon, required this.label, this.color});
  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = color ?? c.secure;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: c.tint(col, 0.9), borderRadius: BorderRadius.circular(Radii.sm - 2)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: col),
          const SizedBox(width: 5),
          Text(label, style: context.t.labelSmall?.copyWith(color: col)),
        ],
      ),
    );
  }
}

/// The primary call to action: solid accent, one per screen.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});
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
      child: AnimatedContainer(
        duration: Motion.fast,
        height: 52,
        decoration: BoxDecoration(
          color: enabled || busy ? c.accentFill : c.surface3,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: Motion.fast,
          child: busy
              ? SizedBox.square(
                  key: const ValueKey('busy'),
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: c.onAccent),
                )
              : Row(
                  key: const ValueKey('label'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: enabled ? c.onAccent : c.textFaint, size: 18),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.labelLarge?.copyWith(color: enabled ? c.onAccent : c.textFaint),
                      ),
                    ),
                  ],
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
    final tint = accent || selected ? c.accent : c.textMuted;
    return Material(
      color: selected && !multi ? c.tint(c.accent, 0.8) : Colors.transparent,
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
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.all(5),
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                )
              else
                Icon(icon, color: tint, size: 22),
              const SizedBox(width: Space.md + 2),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: accent ? c.accent : c.text),
                ),
              ),
              if (multi)
                Checkbox(value: selected, onChanged: (_) => onTap())
              else if (selected)
                Icon(Icons.check_rounded, color: c.accent, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

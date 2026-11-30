import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
import '../domain/generators.dart';

enum GeneratorKind { password, passphrase, username }

class GeneratorState {
  const GeneratorState({
    this.kind = GeneratorKind.password,
    this.password = const PasswordOptions(),
    this.passphrase = const PassphraseOptions(),
    this.username = const UsernameOptions(),
    this.value = '',
    this.history = const [],
  });
  final GeneratorKind kind;
  final PasswordOptions password;
  final PassphraseOptions passphrase;
  final UsernameOptions username;
  final String value;

  /// Session-only history (memory, cleared on lock/restart).
  final List<String> history;

  GeneratorState copyWith({
    GeneratorKind? kind,
    PasswordOptions? password,
    PassphraseOptions? passphrase,
    UsernameOptions? username,
    String? value,
    List<String>? history,
  }) => GeneratorState(
    kind: kind ?? this.kind,
    password: password ?? this.password,
    passphrase: passphrase ?? this.passphrase,
    username: username ?? this.username,
    value: value ?? this.value,
    history: history ?? this.history,
  );
}

final generatorProvider = NotifierProvider<GeneratorController, GeneratorState>(GeneratorController.new);

class GeneratorController extends Notifier<GeneratorState> {
  String? error;

  @override
  GeneratorState build() {
    Future.microtask(regenerate);
    return const GeneratorState();
  }

  void regenerate() {
    final rng = ref.read(secureRandomProvider);
    final words = ref.read(wordListProvider);
    try {
      final v = switch (state.kind) {
        GeneratorKind.password => PasswordGenerator(rng).generate(state.password),
        GeneratorKind.passphrase => PassphraseGenerator(rng, words).generate(state.passphrase),
        GeneratorKind.username => UsernameGenerator(rng, words).generate(state.username),
      };
      error = null;
      state = state.copyWith(value: v, history: [v, ...state.history].take(10).toList());
    } on GeneratorException catch (e) {
      error = e.message;
      state = state.copyWith(value: '');
    }
  }

  void update(GeneratorState Function(GeneratorState) fn) {
    state = fn(state);
    regenerate();
  }

  double entropy() => switch (state.kind) {
    GeneratorKind.password => PasswordGenerator.entropyBits(state.password),
    GeneratorKind.passphrase => PassphraseGenerator(
      ref.read(secureRandomProvider),
      ref.read(wordListProvider),
    ).entropyBits(state.passphrase),
    GeneratorKind.username => 0,
  };
}

/// Bottom sheet used from item forms; returns the chosen value.
Future<String?> showGeneratorSheet(BuildContext context, {GeneratorKind kind = GeneratorKind.password}) =>
    showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (c, scroll) => GeneratorBody(scrollController: scroll, onUse: (v) => Navigator.pop(c, v)),
      ),
    );

class GeneratorScreen extends StatelessWidget {
  const GeneratorScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text('Generator', style: context.t.headlineSmall),
          ),
          const Expanded(child: GeneratorBody()),
        ],
      ),
    ),
  );
}

class GeneratorBody extends ConsumerWidget {
  const GeneratorBody({super.key, this.onUse, this.scrollController});
  final void Function(String)? onUse;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(generatorProvider);
    final ctrl = ref.read(generatorProvider.notifier);
    final bits = ctrl.entropy();

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 150),
      physics: const BouncingScrollPhysics(),
      children: [
        SegmentedButton<GeneratorKind>(
          segments: const [
            ButtonSegment(value: GeneratorKind.password, label: Text('Password')),
            ButtonSegment(value: GeneratorKind.passphrase, label: Text('Passphrase')),
            ButtonSegment(value: GeneratorKind.username, label: Text('Username')),
          ],
          selected: {st.kind},
          showSelectedIcon: false,
          onSelectionChanged: (k) => ctrl.update((x) => x.copyWith(kind: k.first)),
        ),
        const SizedBox(height: Space.lg),
        _GeneratorDisplay(
          value: st.value,
          error: ctrl.error,
          bits: bits,
          showStrength: st.kind != GeneratorKind.username,
          onRegenerate: () {
            HapticFeedback.lightImpact();
            ctrl.regenerate();
          },
          onCopy: () => copySecret(
            context,
            ref,
            st.value,
            st.kind == GeneratorKind.username ? 'Username' : 'Password',
            sensitive: st.kind != GeneratorKind.username,
          ),
          trailing: onUse == null
              ? TextButton.icon(
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save as login'),
                  onPressed: st.value.isEmpty
                      ? null
                      : () => context.push(
                          '/item/new?type=login',
                          // Secrets travel in `extra`, never in the URL.
                          extra: {st.kind == GeneratorKind.username ? 'username' : 'password': st.value},
                        ),
                )
              : SizedBox(
                  width: 110,
                  child: PrimaryButton(label: 'Use', onPressed: st.value.isEmpty ? null : () => onUse!(st.value)),
                ),
        ).enter(1),
        const SizedBox(height: Space.md),
        ...switch (st.kind) {
          GeneratorKind.password => _passwordOptions(
            context,
            st.password,
            (o) => ctrl.update((x) => x.copyWith(password: o)),
          ),
          GeneratorKind.passphrase => _passphraseOptions(
            st.passphrase,
            (o) => ctrl.update((x) => x.copyWith(passphrase: o)),
          ),
          GeneratorKind.username => _usernameOptions(st.username, (o) => ctrl.update((x) => x.copyWith(username: o))),
        },
        if (st.history.length > 1 && onUse == null) ...[
          const SizedBox(height: Space.sm),
          const SectionLabel('Recent · this session only'),
          _OptionsPanel(
            children: [
              for (final h in st.history.skip(1).take(8))
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, Space.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          h,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.mono(context.t.bodyMedium),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        icon: Icon(Icons.content_copy_rounded, size: 18, color: context.c.textMuted),
                        onPressed: () => copySecret(context, ref, h, 'Value'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _passwordOptions(BuildContext context, PasswordOptions o, void Function(PasswordOptions) set) => [
    _SliderCard(
      label: 'Length',
      value: o.length.clamp(8, 128),
      min: 8,
      max: 128,
      onChanged: (v) => set(o.copyWith(length: v)),
    ),
    const SizedBox(height: Space.md),
    Row(
      children: [
        Expanded(
          child: _CharsetToggle(
            glyph: 'A-Z',
            label: 'Upper',
            on: o.uppercase,
            onTap: () => set(o.copyWith(uppercase: !o.uppercase)),
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: _CharsetToggle(
            glyph: 'a-z',
            label: 'Lower',
            on: o.lowercase,
            onTap: () => set(o.copyWith(lowercase: !o.lowercase)),
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: _CharsetToggle(
            glyph: '0-9',
            label: 'Digits',
            on: o.digits,
            onTap: () => set(o.copyWith(digits: !o.digits)),
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: _CharsetToggle(
            glyph: r'!#$',
            label: 'Symbols',
            on: o.symbols,
            onTap: () => set(o.copyWith(symbols: !o.symbols)),
          ),
        ),
      ],
    ),
    const SizedBox(height: Space.lg),
    const SectionLabel('Advanced'),
    _OptionsPanel(
      children: [
        SettingsSwitch(
          icon: Icons.code_off_rounded,
          title: 'Skip ambiguous symbols',
          subtitle: r'{ } [ ] ( ) / \ ~ , ; : . < >',
          value: o.excludeAmbiguous,
          onChanged: (v) => set(o.copyWith(excludeAmbiguous: v)),
        ),
        SettingsSwitch(
          icon: Icons.visibility_rounded,
          title: 'Avoid look-alikes',
          subtitle: 'i l 1 L o 0 O I',
          value: o.avoidSimilar,
          onChanged: (v) => set(o.copyWith(avoidSimilar: v)),
        ),
        SettingsSwitch(
          icon: Icons.repeat_one_rounded,
          title: 'No repeated characters',
          value: o.avoidRepeating,
          onChanged: (v) => set(o.copyWith(avoidRepeating: v)),
        ),
        Padding(
          padding: const EdgeInsets.all(Space.md),
          child: TextFormField(
            initialValue: o.customCharset,
            autocorrect: false,
            enableSuggestions: false,
            style: context.mono(),
            decoration: const InputDecoration(
              labelText: 'Custom characters',
              helperText: 'Overrides the sets above',
              isDense: true,
            ),
            onChanged: (v) => set(o.copyWith(customCharset: v)),
          ),
        ),
      ],
    ),
  ];

  List<Widget> _passphraseOptions(PassphraseOptions o, void Function(PassphraseOptions) set) => [
    _SliderCard(
      label: 'Words',
      value: o.words,
      min: 3,
      max: 12,
      onChanged: (v) => set(o.copyWith(words: v)),
    ),
    const SizedBox(height: Space.lg),
    const SectionLabel('Options'),
    _OptionsPanel(
      children: [
        SettingsSwitch(
          icon: Icons.text_fields_rounded,
          title: 'Capitalize',
          value: o.capitalize,
          onChanged: (v) => set(o.copyWith(capitalize: v)),
        ),
        SettingsSwitch(
          icon: Icons.pin_rounded,
          title: 'Include a number',
          value: o.includeNumber,
          onChanged: (v) => set(o.copyWith(includeNumber: v)),
        ),
        SettingsSwitch(
          icon: Icons.tag_rounded,
          title: 'Include a symbol',
          value: o.includeSymbol,
          onChanged: (v) => set(o.copyWith(includeSymbol: v)),
        ),
        Padding(
          padding: const EdgeInsets.all(Space.md),
          child: TextFormField(
            initialValue: o.separator,
            maxLength: 3,
            decoration: const InputDecoration(labelText: 'Separator', isDense: true, counterText: ''),
            onChanged: (v) => set(o.copyWith(separator: v)),
          ),
        ),
      ],
    ),
    const SizedBox(height: Space.sm),
    const _Caption('EFF wordlist · 7,776 words · ~12.9 bits per word'),
  ];

  List<Widget> _usernameOptions(UsernameOptions o, void Function(UsernameOptions) set) => [
    SegmentedButton<UsernameStyle>(
      segments: const [
        ButtonSegment(value: UsernameStyle.adjectiveNoun, label: Text('Adj + noun')),
        ButtonSegment(value: UsernameStyle.randomWord, label: Text('Word')),
        ButtonSegment(value: UsernameStyle.randomCharacters, label: Text('Random')),
      ],
      selected: {o.style},
      showSelectedIcon: false,
      onSelectionChanged: (v) => set(o.copyWith(style: v.first)),
    ),
    const SizedBox(height: Space.md),
    if (o.style != UsernameStyle.randomCharacters) ...[
      _SliderCard(
        label: 'Digits',
        value: o.appendDigits,
        min: 0,
        max: 6,
        onChanged: (v) => set(o.copyWith(appendDigits: v)),
      ),
      const SizedBox(height: Space.lg),
      const SectionLabel('Options'),
      _OptionsPanel(
        children: [
          SettingsSwitch(
            icon: Icons.text_fields_rounded,
            title: 'Capitalize',
            value: o.capitalize,
            onChanged: (v) => set(o.copyWith(capitalize: v)),
          ),
          Padding(
            padding: const EdgeInsets.all(Space.md),
            child: TextFormField(
              initialValue: o.separator,
              maxLength: 2,
              decoration: const InputDecoration(labelText: 'Separator', isDense: true, counterText: ''),
              onChanged: (v) => set(o.copyWith(separator: v)),
            ),
          ),
        ],
      ),
    ] else
      _SliderCard(
        label: 'Length',
        value: o.length,
        min: 4,
        max: 32,
        onChanged: (v) => set(o.copyWith(length: v)),
      ),
  ];
}

/// Labelled slider with the current value shown large.
class _SliderCard extends StatelessWidget {
  const _SliderCard({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.xs),
      child: Column(
        children: [
          Row(
            children: [
              Text(label, style: context.t.titleSmall),
              const Spacer(),
              AnimatedSwitcher(
                duration: Motion.fast,
                transitionBuilder: (w, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: w),
                ),
                child: Text(
                  '$value',
                  key: ValueKey(value),
                  style: context.mono(context.t.headlineSmall).copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: Space.sm),
            ],
          ),
          Slider(
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            value: value.toDouble(),
            onChanged: (v) {
              if (v.round() != value) HapticFeedback.selectionClick();
              onChanged(v.round());
            },
          ),
        ],
      ),
    );
  }
}

/// Square toggle tile for one character set.
class _CharsetToggle extends StatelessWidget {
  const _CharsetToggle({required this.glyph, required this.label, required this.on, required this.onTap});
  final String glyph;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: Motion.medium,
        curve: Motion.out,
        height: 64,
        decoration: BoxDecoration(
          color: on ? c.tint(c.accent) : c.surface1,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: on ? c.accent.withValues(alpha: 0.55) : c.hairlineStrong),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              glyph,
              style: context
                  .mono(context.t.titleMedium)
                  .copyWith(color: on ? c.accent : c.textMuted, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: Space.xxs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.t.labelSmall?.copyWith(color: on ? c.text : c.textFaint),
            ),
          ],
        ),
      ),
    );
  }
}

/// Panel of option rows separated by hairlines (no outer page padding).
class _OptionsPanel extends StatelessWidget {
  const _OptionsPanel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 62, color: context.c.hairline),
          children[i],
        ],
      ],
    ),
  );
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Text(text, style: context.t.bodySmall?.copyWith(color: context.c.textFaint)),
  );
}

/// Display of the generated value. Digits and symbols are tinted so a
/// password can be read back or typed by hand without ambiguity.
class _GeneratorDisplay extends StatefulWidget {
  const _GeneratorDisplay({
    required this.value,
    required this.error,
    required this.bits,
    required this.showStrength,
    required this.onRegenerate,
    required this.onCopy,
    required this.trailing,
  });
  final String value;
  final String? error;
  final double bits;
  final bool showStrength;
  final VoidCallback onRegenerate;
  final VoidCallback onCopy;
  final Widget trailing;

  @override
  State<_GeneratorDisplay> createState() => _GeneratorDisplayState();
}

class _GeneratorDisplayState extends State<_GeneratorDisplay> {
  double _turns = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg + 2, Space.lg + 2, Space.lg, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: widget.error != null
                ? Text(
                    widget.error!,
                    style: TextStyle(color: c.danger, fontWeight: FontWeight.w600),
                  )
                : AnimatedSwitcher(
                    duration: Motion.fast,
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
                    child: Text.rich(
                      key: ValueKey(widget.value),
                      _colorize(
                        widget.value,
                        context
                            .mono(widget.value.length > 28 ? context.t.titleMedium : context.t.headlineSmall)
                            .copyWith(fontWeight: FontWeight.w500, height: 1.45, letterSpacing: 0.3),
                        c,
                      ),
                    ),
                  ),
          ),
          if (widget.showStrength) ...[
            const SizedBox(height: Space.sm),
            StrengthMeter(password: widget.value, showFeedback: false),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _RoundButton(
                tooltip: 'Regenerate',
                filled: true,
                onTap: () {
                  setState(() => _turns += 1);
                  widget.onRegenerate();
                },
                child: AnimatedRotation(
                  turns: _turns,
                  duration: const Duration(milliseconds: 380),
                  curve: Motion.emphasized,
                  child: Icon(Icons.refresh_rounded, color: c.onAccent, size: 22),
                ),
              ),
              const SizedBox(width: 10),
              _RoundButton(
                tooltip: 'Copy',
                onTap: widget.onCopy,
                child: Icon(Icons.content_copy_outlined, color: c.text, size: 20),
              ),
              const Spacer(),
              widget.trailing,
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.tooltip, required this.onTap, required this.child, this.filled = false});
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: filled ? c.accentFill : c.surface1,
            borderRadius: BorderRadius.circular(Radii.md),
            border: filled ? null : Border.all(color: c.hairlineStrong),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}

TextSpan _colorize(String value, TextStyle base, AppColors c) {
  final spans = <TextSpan>[];
  Color? kind(String ch) {
    final u = ch.codeUnitAt(0);
    if (u >= 48 && u <= 57) return c.accent;
    final letter = (u >= 65 && u <= 90) || (u >= 97 && u <= 122);
    if (letter || ch == ' ') return null;
    return c.warn;
  }

  var buf = StringBuffer();
  Color? cur;
  for (final ch in value.split('')) {
    final k = kind(ch);
    if (k != cur && buf.isNotEmpty) {
      spans.add(
        TextSpan(
          text: buf.toString(),
          style: cur == null ? null : TextStyle(color: cur),
        ),
      );
      buf = StringBuffer();
    }
    cur = k;
    buf.write(ch);
  }
  if (buf.isNotEmpty) {
    spans.add(
      TextSpan(
        text: buf.toString(),
        style: cur == null ? null : TextStyle(color: cur),
      ),
    );
  }
  return TextSpan(
    style: base.copyWith(color: c.text),
    children: spans,
  );
}

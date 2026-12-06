import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'surfaces.dart';
import 'tokens.dart';

/// Bottom-sheet building blocks for every prompt in the app: text entry,
/// choices, PINs and one-time codes. Sheets rise with the keyboard, keep the
/// primary action under the thumb, and share one visual structure:
/// badge + title + explanation, content, full-width action.

/// Keyboard-aware modal sheet used by every prompt.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (c) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
    child: SafeArea(top: false, child: builder(c)),
  ),
);

/// Header used by all sheets.
class SheetTitle extends StatelessWidget {
  const SheetTitle({super.key, required this.title, this.message, this.icon, this.tone});
  final String title;
  final String? message;
  final IconData? icon;
  final Color? tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xl - 4, 0, Space.xl - 4, Space.lg),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[IconBadge(icon!, color: tone, size: 40), const SizedBox(width: Space.md + 2)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: icon == null ? 0 : 2),
                child: Text(title, style: context.t.titleLarge),
              ),
              if (message != null) ...[
                const SizedBox(height: Space.xs),
                Text(message!, style: context.t.bodyMedium?.copyWith(color: context.c.textMuted)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------- text

/// Text prompt as a sheet. Returns null when dismissed.
Future<String?> showTextSheet(
  BuildContext context, {
  required String title,
  String? message,
  IconData? icon,
  String? initial,
  String label = 'Name',
  String? hint,
  bool obscure = false,
  String confirm = 'Save',
  TextInputType? keyboard,
  bool allowEmpty = false,
}) => showAppSheet<String>(
  context,
  (_) => _TextSheet(
    title: title,
    message: message,
    icon: icon,
    initial: initial,
    label: label,
    hint: hint,
    obscure: obscure,
    confirm: confirm,
    keyboard: keyboard,
    allowEmpty: allowEmpty,
  ),
);

class _TextSheet extends StatefulWidget {
  const _TextSheet({
    required this.title,
    required this.label,
    required this.obscure,
    required this.confirm,
    required this.allowEmpty,
    this.message,
    this.icon,
    this.initial,
    this.hint,
    this.keyboard,
  });
  final String title;
  final String? message;
  final IconData? icon;
  final String? initial;
  final String label;
  final String? hint;
  final bool obscure;
  final String confirm;
  final TextInputType? keyboard;
  final bool allowEmpty;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _ctrl = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial?.length ?? 0);
  late bool _hidden = widget.obscure;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  bool get _ok => widget.allowEmpty || _ctrl.text.trim().isNotEmpty;

  void _submit() {
    if (_ok) Navigator.pop(context, _ctrl.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(title: widget.title, message: widget.message, icon: widget.icon),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl - 4, 0, Space.xl - 4, Space.lg),
        child: TextField(
          controller: _ctrl,
          autofocus: true,
          obscureText: _hidden,
          keyboardType: widget.keyboard,
          enableSuggestions: !widget.obscure,
          autocorrect: false,
          textCapitalization: widget.obscure ? TextCapitalization.none : TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          style: widget.obscure ? context.mono() : context.t.bodyLarge,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            suffixIcon: widget.obscure
                ? IconButton(
                    tooltip: _hidden ? 'Show' : 'Hide',
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                    onPressed: () => setState(() => _hidden = !_hidden),
                  )
                : (_ctrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.cancel_rounded, size: 18),
                          onPressed: () => setState(_ctrl.clear),
                        )),
          ),
        ),
      ),
      SheetActions(confirm: widget.confirm, onConfirm: _ok ? _submit : null),
    ],
  );
}

/// Cancel + primary, side by side.
class SheetActions extends StatelessWidget {
  const SheetActions({super.key, required this.confirm, required this.onConfirm, this.destructive = false});
  final String confirm;
  final VoidCallback? onConfirm;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl - 4, 0, Space.xl - 4, Space.lg),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white)
                  : null,
              onPressed: onConfirm,
              child: Text(confirm),
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- choice

class ChoiceOption<T> {
  const ChoiceOption(this.value, this.label, {this.detail, this.icon});
  final T value;
  final String label;
  final String? detail;
  final IconData? icon;
}

/// Single choice from a list, as a sheet. Returns null when dismissed.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<ChoiceOption<T>> options,
  T? selected,
}) => showAppSheet<T>(
  context,
  (c) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title: title, message: message),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
            itemCount: options.length,
            itemBuilder: (_, i) {
              final o = options[i];
              final on = o.value == selected;
              return _ChoiceRow(option: o, selected: on, onTap: () => Navigator.pop(c, o.value));
            },
          ),
        ),
      ],
    ),
  ),
);

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({required this.option, required this.selected, required this.onTap});
  final ChoiceOption<T> option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: selected ? c.tint(c.accent, 0.8) : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
          child: Row(
            children: [
              if (option.icon != null) ...[
                Icon(option.icon, size: 20, color: selected ? c.accent : c.textMuted),
                const SizedBox(width: Space.md + 2),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: context.t.bodyLarge?.copyWith(
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? c.text : c.text,
                      ),
                    ),
                    if (option.detail != null) Text(option.detail!, style: context.t.bodySmall),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: Motion.fast,
                child: selected
                    ? Icon(Icons.check_rounded, key: const ValueKey(1), color: c.accent, size: 20)
                    : const SizedBox(key: ValueKey(0), width: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Form field that shows the current choice and opens [showChoiceSheet].
/// Replaces stock dropdowns.
class PickerField<T> extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.sheetTitle,
    this.placeholder = 'Choose',
  });

  final String label;
  final List<ChoiceOption<T>> options;
  final T? value;
  final ValueChanged<T> onChanged;
  final String? sheetTitle;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final current = options.where((o) => o.value == value).firstOrNull;
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: () async {
        FocusScope.of(context).unfocus();
        final v = await showChoiceSheet<T>(context, title: sheetTitle ?? label, options: options, selected: value);
        if (v != null) onChanged(v);
      },
      child: InputDecorator(
        isEmpty: current == null,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(Icons.unfold_more_rounded, size: 20, color: c.textMuted),
        ),
        child: Text(current?.label ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodyLarge),
      ),
    );
  }
}

// -------------------------------------------------------------------- PIN

/// PIN entry with dots and a built-in keypad (no system keyboard, so the
/// digits never pass through a third-party keyboard app).
Future<String?> showPinSheet(
  BuildContext context, {
  required String title,
  String? message,
  int minLength = 6,
  int maxLength = 12,
  String confirm = 'Continue',
}) => showAppSheet<String>(
  context,
  (_) => _PinSheet(title: title, message: message, minLength: minLength, maxLength: maxLength, confirm: confirm),
);

class _PinSheet extends StatefulWidget {
  const _PinSheet({
    required this.title,
    required this.minLength,
    required this.maxLength,
    required this.confirm,
    this.message,
  });
  final String title;
  final String? message;
  final int minLength;
  final int maxLength;
  final String confirm;

  @override
  State<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends State<_PinSheet> {
  String _pin = '';

  void _tap(String d) {
    if (_pin.length >= widget.maxLength) {
      HapticFeedback.heavyImpact();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
  }

  void _back() {
    if (_pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final slots = _pin.length < widget.minLength ? widget.minLength : _pin.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title: widget.title, message: widget.message, icon: Icons.dialpad_rounded),
        SizedBox(
          height: 28,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < slots; i++)
                AnimatedContainer(
                  duration: Motion.fast,
                  curve: Motion.out,
                  margin: const EdgeInsets.symmetric(horizontal: 7),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? c.text : Colors.transparent,
                    border: Border.all(color: i < _pin.length ? c.text : c.hairlineStrong, width: 1.5),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          '${widget.minLength}-${widget.maxLength} digits',
          textAlign: TextAlign.center,
          style: context.t.labelMedium?.copyWith(color: c.textFaint),
        ),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
          child: Column(
            children: [
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
                ['', '0', '<'],
              ])
                Row(
                  children: [
                    for (final k in row)
                      Expanded(
                        child: k.isEmpty
                            ? const SizedBox(height: 64)
                            : _Key(
                                label: k,
                                onTap: k == '<' ? _back : () => _tap(k),
                                onLongPress: k == '<' ? () => setState(() => _pin = '') : null,
                              ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        SheetActions(
          confirm: widget.confirm,
          onConfirm: _pin.length >= widget.minLength ? () => Navigator.pop(context, _pin) : null,
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap, this.onLongPress});
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Material(
        color: label == '<' ? Colors.transparent : c.surface2,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.lg),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(
            height: 54,
            child: Center(
              child: label == '<'
                  ? Icon(Icons.backspace_outlined, size: 22, color: c.textMuted)
                  : Text(label, style: context.t.headlineSmall?.copyWith(fontWeight: FontWeight.w500)),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- code

/// One-time code entry (e.g. the 6-digit email code) as a sheet; submits
/// automatically when complete and supports SMS / email autofill.
Future<String?> showCodeSheet(
  BuildContext context, {
  required String title,
  String? message,
  int length = 6,
  String confirm = 'Verify',
  bool destructive = false,
}) => showAppSheet<String>(
  context,
  (_) => _CodeSheet(title: title, message: message, length: length, confirm: confirm, destructive: destructive),
);

class _CodeSheet extends StatefulWidget {
  const _CodeSheet({
    required this.title,
    required this.length,
    required this.confirm,
    required this.destructive,
    this.message,
  });
  final String title;
  final String? message;
  final int length;
  final String confirm;
  final bool destructive;

  @override
  State<_CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends State<_CodeSheet> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _complete => _ctrl.text.length == widget.length;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(
        title: widget.title,
        message: widget.message,
        icon: Icons.mark_email_read_outlined,
        tone: widget.destructive ? context.c.danger : null,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl - 4, 0, Space.xl - 4, Space.xl),
        child: OtpBoxes(
          controller: _ctrl,
          focus: _focus,
          length: widget.length,
          onComplete: () => Navigator.pop(context, _ctrl.text),
        ),
      ),
      SheetActions(
        confirm: widget.confirm,
        destructive: widget.destructive,
        onConfirm: _complete ? () => Navigator.pop(context, _ctrl.text) : null,
      ),
    ],
  );
}

/// Row of digit boxes backed by one hidden field (paste + autofill work).
class OtpBoxes extends StatelessWidget {
  const OtpBoxes({
    super.key,
    required this.controller,
    required this.focus,
    required this.onComplete,
    this.length = 6,
    this.busy = false,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onComplete;
  final int length;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Stack(
      children: [
        Opacity(
          opacity: 0,
          child: TextField(
            controller: controller,
            focusNode: focus,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            enableInteractiveSelection: false,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(length)],
            onChanged: (v) {
              if (v.length == length) onComplete();
            },
          ),
        ),
        GestureDetector(
          onTap: () {
            if (focus.hasFocus) {
              SystemChannels.textInput.invokeMethod<void>('TextInput.show');
            } else {
              focus.requestFocus();
            }
          },
          child: ListenableBuilder(
            listenable: Listenable.merge([controller, focus]),
            builder: (context, _) {
              final text = controller.text;
              return Row(
                children: [
                  for (var i = 0; i < length; i++) ...[
                    if (i == length ~/ 2) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 56,
                        decoration: BoxDecoration(
                          color: c.field,
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(
                            color: focus.hasFocus && i == text.length.clamp(0, length - 1)
                                ? c.accent
                                : (i < text.length ? c.textFaint : c.hairlineStrong),
                            width: focus.hasFocus && i == text.length.clamp(0, length - 1) ? 1.5 : 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: AnimatedSwitcher(
                          duration: Motion.fast,
                          transitionBuilder: (w, a) => FadeTransition(opacity: a, child: w),
                          child: Text(
                            i < text.length ? text[i] : '',
                            key: ValueKey('$i${i < text.length ? text[i] : ''}'),
                            style: context
                                .mono(context.t.headlineSmall)
                                .copyWith(fontWeight: FontWeight.w500, color: busy ? c.textMuted : c.text),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

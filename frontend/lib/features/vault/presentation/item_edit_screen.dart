import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/common_widgets.dart';
import '../../../app/lock_guard.dart';
import '../../attachments/attachment_service.dart';
import '../../generator/presentation/generator_screen.dart';
import '../../settings/settings_controller.dart';
import '../../totp/domain/totp.dart';
import '../../totp/presentation/totp_widgets.dart';
import '../application/vault_controller.dart';
import '../domain/item_type.dart';
import '../domain/vault_models.dart';
import 'item_widgets.dart';
import 'vault_screen.dart' show folderPath;

class ItemEditScreen extends ConsumerStatefulWidget {
  const ItemEditScreen({super.key, this.itemId, this.newType, this.folderId, this.prefill = const {}});
  final String? itemId;
  final ItemType? newType;
  final String? folderId;

  /// Pre-filled values for new items: `totp` (from the QR scanner),
  /// `password` / `username` (from the generator).
  final Map<String, String> prefill;

  String? get totpUri => prefill['totp'];

  @override
  ConsumerState<ItemEditScreen> createState() => _ItemEditScreenState();
}

class _ItemEditScreenState extends ConsumerState<ItemEditScreen> {
  late VaultItem _item;
  late final bool _isNew;
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _fields = <String, TextEditingController>{};
  final _uris = <TextEditingController>[];
  final _cfName = <String, TextEditingController>{};
  final _cfValue = <String, TextEditingController>{};
  final _obscured = <String>{};
  final _addedAttachments = <AttachmentMeta>[];
  final _removedAttachments = <AttachmentMeta>[];
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final vault = ref.read(vaultProvider);
    final existing = widget.itemId == null ? null : vault.items[widget.itemId];
    _isNew = existing == null;
    _item =
        existing ?? ref.read(vaultProvider.notifier).draft(widget.newType ?? ItemType.login, folderId: widget.folderId);
    if (widget.totpUri != null) {
      _item = _item.copyWith(totp: widget.totpUri);
      final cfg = TotpConfig.parse(widget.totpUri!);
      if (_item.name.isEmpty) _item = _item.copyWith(name: cfg.issuer ?? cfg.account ?? '');
      if (cfg.account != null && (_item.fields['username'] ?? '').isEmpty) {
        _item = _item.copyWith(fields: {..._item.fields, 'username': cfg.account!});
      }
    }
    if (_isNew) {
      final extra = {
        for (final k in ['password', 'username'])
          if (widget.prefill[k] != null) k: widget.prefill[k]!,
      };
      if (extra.isNotEmpty) _item = _item.copyWith(fields: {..._item.fields, ...extra});
    }
    _name.text = _item.name;
    _notes.text = _item.notes;
    for (final spec in _item.type.template.fields) {
      _fields[spec.key] = TextEditingController(text: _item.fields[spec.key] ?? '');
      if (spec.isSensitive) _obscured.add(spec.key);
    }
    for (final u in _item.uris) {
      _uris.add(TextEditingController(text: u));
    }
    if (_item.type.template.supportsUris && _uris.isEmpty) _uris.add(TextEditingController());
    for (final f in _item.customFields) {
      _cfName[f.id] = TextEditingController(text: f.name);
      _cfValue[f.id] = TextEditingController(text: f.value);
      if (f.isSensitive) _obscured.add(f.id);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _notes, ..._fields.values, ..._uris, ..._cfName.values, ..._cfValue.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch() {
    if (!_dirty) setState(() => _dirty = true);
  }

  VaultItem _collect() {
    final fields = <String, String>{};
    _fields.forEach((k, c) {
      var v = c.text;
      if (_item.type.template.spec(k)?.kind == FieldKind.cardNumber) v = v.replaceAll(RegExp(r'\D'), '');
      if (v.trim().isNotEmpty) fields[k] = v;
    });
    return _item.copyWith(
      name: _name.text.trim(),
      notes: _notes.text,
      fields: fields,
      uris: [
        for (final u in _uris)
          if (u.text.trim().isNotEmpty) u.text.trim(),
      ],
      customFields: [
        for (final f in _item.customFields)
          f.copyWith(
            name: _cfName[f.id]!.text.trim(),
            value: f.type == CustomFieldType.boolean ? f.value : _cfValue[f.id]!.text,
          ),
      ],
    );
  }

  Future<void> _save() async {
    final item = _collect();
    if (item.name.isEmpty) {
      showError(context, 'Give this item a name.');
      return;
    }
    if ((item.totp ?? '').isNotEmpty && !TotpConfig.isValid(item.totp!)) {
      showError(context, 'The authenticator key is invalid.');
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = await ref.read(vaultProvider.notifier).saveItem(item);
      final svc = ref.read(attachmentServiceProvider);
      for (final a in _removedAttachments) {
        await svc.delete(a);
      }
      // Saved: the new attachments now belong to the item. Without this the
      // pop handler below would treat them as discarded and delete them.
      _addedAttachments.clear();
      _removedAttachments.clear();
      if (mounted) setState(() => _dirty = false);
      if (!mounted) return;
      showActionSnack(context, _isNew ? 'Saved to your vault' : 'Changes saved', icon: Icons.lock_outline_rounded);
      if (_isNew) {
        context.pushReplacement('/item/${saved.id}');
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _discardAdded() async {
    final svc = ref.read(attachmentServiceProvider);
    for (final a in _addedAttachments) {
      await svc.delete(a);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _item.type.template;
    final settings = ref.watch(settingsProvider);
    final vault = ref.watch(vaultProvider);
    final c = context.c;

    final detailFields = <Widget>[
      for (final spec in t.fields)
        if (spec.requiresSetting == null ||
            settings.isEnabled(spec.requiresSetting!) ||
            _fields[spec.key]!.text.isNotEmpty)
          _field(spec),
      if (_item.type == ItemType.card && !settings.allowCvvStorage)
        const InfoBanner(icon: Icons.lock_outline_rounded, text: 'CVV storage is off (Settings > Security).'),
    ];
    final tagNames = [
      for (final id in _item.tagIds)
        if (vault.tags[id] case final tag?) tag.name,
    ];

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          await _discardAdded();
          return;
        }
        final leave = await confirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Your edits will be lost.',
          confirm: 'Discard',
          destructive: true,
        );
        if (leave && context.mounted) {
          await _discardAdded();
          _dirty = false;
          if (context.mounted) context.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New ${t.label.toLowerCase()}' : 'Edit ${t.label.toLowerCase()}'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: Space.md),
              child: _SaveButton(busy: _saving, onPressed: _save),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: Space.xs, bottom: Space.navClearance),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            _header(t).enter(0),
            if (detailFields.isNotEmpty) FieldGroup(title: 'Details', children: detailFields).enter(1),
            if (t.supportsUris) FieldGroup(title: 'Websites', children: _uriEditors()).enter(2),
            if (t.supportsTotp) FieldGroup(title: 'Authenticator', children: [_totpEditor()]).enter(3),
            FieldGroup(
              title: 'Notes',
              children: [
                TextField(
                  controller: _notes,
                  minLines: _item.type == ItemType.secureNote ? 8 : 3,
                  maxLines: null,
                  onChanged: (_) => _touch(),
                  decoration: const InputDecoration(hintText: 'Anything else worth keeping'),
                ),
              ],
            ),
            FieldGroup(title: 'Custom fields', children: [_customFieldsEditor()]),
            SettingsGroup(
              title: 'Organize',
              children: [
                SettingsTile(
                  icon: Icons.folder_rounded,
                  color: c.warn,
                  title: 'Folder',
                  subtitle: _item.folderId == null ? 'None' : folderPath(_item.folderId!, vault),
                  onTap: _pickFolder,
                ),
                SettingsTile(
                  icon: Icons.sell_rounded,
                  title: 'Tags',
                  subtitle: tagNames.isEmpty ? 'None' : tagNames.join(', '),
                  onTap: _pickTags,
                ),
                SettingsSwitch(
                  icon: Icons.star_rounded,
                  title: 'Favorite',
                  value: _item.favorite,
                  onChanged: (v) => setState(() {
                    _item = _item.copyWith(favorite: v);
                    _dirty = true;
                  }),
                ),
                SettingsSwitch(
                  icon: Icons.verified_user_rounded,
                  color: c.secure,
                  title: 'Verify to reveal',
                  subtitle: 'Ask for fingerprint before showing secrets',
                  value: _item.reprompt,
                  onChanged: (v) => setState(() {
                    _item = _item.copyWith(reprompt: v);
                    _dirty = true;
                  }),
                ),
              ],
            ),
            _attachmentsGroup(),
          ],
        ),
      ),
    );
  }

  /// Live avatar + large borderless name field.
  Widget _header(ItemTemplate t) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.lg),
    child: Row(
      children: [
        ItemAvatar(name: _name.text.isEmpty ? t.label : _name.text, icon: t.icon, size: 56),
        const SizedBox(width: Space.lg),
        Expanded(
          child: TextField(
            controller: _name,
            autofocus: _isNew && widget.totpUri == null,
            textCapitalization: TextCapitalization.sentences,
            style: context.t.headlineSmall,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: InputDecoration(
              hintText: 'Name',
              hintStyle: context.t.headlineSmall?.copyWith(color: context.c.textFaint),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isDense: true,
            ),
          ),
        ),
      ],
    ),
  );

  // ------------------------------------------------------------ fields

  Widget _field(FieldSpec spec) {
    final c = _fields[spec.key]!;
    final obscured = _obscured.contains(spec.key);
    final helper = spec.warning;

    switch (spec.kind) {
      case FieldKind.select:
        final options = [...spec.options];
        if (c.text.isNotEmpty && !options.contains(c.text)) options.add(c.text);
        return PickerField<String>(
          label: spec.label,
          value: c.text.isEmpty ? null : c.text,
          options: [const ChoiceOption('', 'None'), for (final o in options) ChoiceOption(o, o)],
          onChanged: (v) => setState(() {
            c.text = v;
            _dirty = true;
          }),
        );
      case FieldKind.month:
        const months = [
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December',
        ];
        return PickerField<String>(
          label: spec.label,
          sheetTitle: 'Expiry month',
          value: c.text.isEmpty ? null : c.text.padLeft(2, '0'),
          options: [
            for (var m = 1; m <= 12; m++)
              ChoiceOption('$m'.padLeft(2, '0'), '${'$m'.padLeft(2, '0')} · ${months[m - 1]}'),
          ],
          onChanged: (v) => setState(() {
            c.text = v;
            _dirty = true;
          }),
        );
      case FieldKind.year:
        final now = DateTime.now().year;
        final years = [for (var y = now - 10; y <= now + 20; y++) '$y'];
        if (c.text.isNotEmpty && !years.contains(c.text)) years.insert(0, c.text);
        return PickerField<String>(
          label: spec.label,
          sheetTitle: 'Expiry year',
          value: c.text.isEmpty ? null : c.text,
          options: [for (final y in years) ChoiceOption(y, y, detail: int.tryParse(y)! < now ? 'Expired' : null)],
          onChanged: (v) => setState(() {
            c.text = v;
            _dirty = true;
          }),
        );
      case FieldKind.date:
        return TextField(
          controller: c,
          readOnly: true,
          decoration: InputDecoration(
            labelText: spec.label,
            suffixIcon: c.text.isEmpty
                ? const Icon(Icons.calendar_today_rounded)
                : IconButton(
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () => setState(() {
                      c.clear();
                      _dirty = true;
                    }),
                  ),
          ),
          onTap: () async {
            final initial = DateTime.tryParse(c.text) ?? DateTime.now();
            final d = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: DateTime(1900),
              lastDate: DateTime(2100),
            );
            if (d != null) {
              setState(() {
                c.text = DateFormat('yyyy-MM-dd').format(d);
                _dirty = true;
              });
            }
          },
        );
      default:
        final isPassword = spec.kind == FieldKind.password;
        final multiline = spec.isMultiline;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: c,
              obscureText: obscured && !multiline,
              enableSuggestions: !spec.isSensitive,
              autocorrect: !spec.isSensitive,
              minLines: multiline ? (obscured ? 1 : 3) : 1,
              maxLines: multiline ? (obscured ? 1 : null) : 1,
              style: spec.isSensitive && !obscured ? context.mono() : null,
              keyboardType: switch (spec.kind) {
                FieldKind.email => TextInputType.emailAddress,
                FieldKind.url => TextInputType.url,
                FieldKind.phone => TextInputType.phone,
                FieldKind.number || FieldKind.cardNumber => TextInputType.number,
                _ => multiline ? TextInputType.multiline : TextInputType.text,
              },
              inputFormatters: spec.kind == FieldKind.cardNumber
                  ? [FilteringTextInputFormatter.allow(RegExp(r'[\d ]')), LengthLimitingTextInputFormatter(23)]
                  : null,
              onChanged: (v) {
                if (spec.kind == FieldKind.cardNumber) {
                  final brand = detectCardBrand(v);
                  if (brand != null && (_fields['brand']?.text.isEmpty ?? false)) {
                    setState(() => _fields['brand']!.text = brand);
                  }
                }
                if (isPassword) setState(() {});
                _touch();
              },
              decoration: InputDecoration(
                labelText: spec.label,
                hintText: spec.hint,
                helperText: helper,
                helperMaxLines: 5,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (spec.isSensitive)
                      IconButton(
                        icon: Icon(obscured ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () =>
                            setState(() => obscured ? _obscured.remove(spec.key) : _obscured.add(spec.key)),
                      ),
                    if (isPassword)
                      IconButton(
                        tooltip: 'Generate',
                        icon: const Icon(Icons.auto_awesome_rounded),
                        onPressed: () async {
                          final v = await showGeneratorSheet(context);
                          if (v != null) {
                            setState(() {
                              c.text = v;
                              _dirty = true;
                            });
                          }
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (isPassword) StrengthMeter(password: c.text),
          ],
        );
    }
  }

  List<Widget> _uriEditors() => [
    for (var i = 0; i < _uris.length; i++)
      TextField(
        controller: _uris[i],
        keyboardType: TextInputType.url,
        autocorrect: false,
        onChanged: (_) => _touch(),
        decoration: InputDecoration(
          labelText: 'Website',
          hintText: 'https://example.com',
          prefixIcon: const Icon(Icons.language_rounded),
          suffixIcon: IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.remove_circle_outline_rounded),
            onPressed: () => setState(() {
              _uris.removeAt(i).dispose();
              _dirty = true;
            }),
          ),
        ),
      ),
    _AddRowButton(
      icon: Icons.add_link_rounded,
      label: 'Add website',
      onTap: () => setState(() => _uris.add(TextEditingController())),
    ),
  ];

  Widget _totpEditor() {
    final totp = _item.totp;
    final valid = totp != null && TotpConfig.isValid(totp);
    if (valid) {
      final cfg = TotpConfig.parse(totp);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: TotpCodeView(config: cfg, compact: true)),
              IconButton(
                tooltip: 'Remove',
                icon: Icon(Icons.delete_outline_rounded, color: context.c.danger),
                onPressed: () => setState(() {
                  _item = _item.copyWith(totp: null);
                  _dirty = true;
                }),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(_describeTotp(cfg), style: context.t.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
            label: const Text('Scan QR'),
            onPressed: () async {
              final uri = await LockGuard.run(ref, () async => context.push<String>('/scan', extra: 'return'));
              if (uri != null) {
                setState(() {
                  _item = _item.copyWith(totp: uri);
                  _dirty = true;
                });
              }
            },
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.keyboard_rounded, size: 20),
            label: const Text('Enter key'),
            onPressed: () async {
              final v = await showTotpEntryDialog(context);
              if (v != null) {
                setState(() {
                  _item = _item.copyWith(totp: v);
                  _dirty = true;
                });
              }
            },
          ),
        ),
      ],
    );
  }

  static String _describeTotp(TotpConfig c) => [
    c.algorithm.name.toUpperCase(),
    '${c.digits} digits',
    '${c.period}s',
    if (c.issuer != null) c.issuer!,
    if (c.account != null) c.account!,
  ].join(' · ');

  Widget _customFieldsEditor() {
    final fields = _item.customFields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fields.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Text('Extra values like PINs, security answers or IDs.', style: context.t.bodySmall),
          ),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (a, b) => setState(() {
            final list = [...fields];
            final f = list.removeAt(a);
            list.insert(b, f);
            _item = _item.copyWith(customFields: list);
            _dirty = true;
          }),
          children: [
            for (var i = 0; i < fields.length; i++)
              Padding(
                key: ValueKey(fields[i].id),
                padding: const EdgeInsets.only(bottom: Space.md),
                child: _customFieldRow(fields[i], i),
              ),
          ],
        ),
        PopupMenuButton<CustomFieldType>(
          onSelected: (type) => setState(() {
            final f = CustomField(
              id: newId(),
              name: '',
              type: type,
              value: type == CustomFieldType.boolean ? 'false' : '',
            );
            _cfName[f.id] = TextEditingController();
            _cfValue[f.id] = TextEditingController(text: f.value);
            if (f.isSensitive) _obscured.add(f.id);
            _item = _item.copyWith(customFields: [...fields, f]);
            _dirty = true;
          }),
          itemBuilder: (_) => [
            for (final t in CustomFieldType.values) PopupMenuItem(value: t, child: Text(_cfLabel(t))),
          ],
          child: const _AddRowButton(icon: Icons.add_rounded, label: 'Add field'),
        ),
      ],
    );
  }

  static String _cfLabel(CustomFieldType t) => switch (t) {
    CustomFieldType.text => 'Text',
    CustomFieldType.hidden => 'Hidden',
    CustomFieldType.boolean => 'Checkbox',
    CustomFieldType.url => 'URL',
    CustomFieldType.email => 'Email',
    CustomFieldType.date => 'Date',
    CustomFieldType.number => 'Number',
    CustomFieldType.multiline => 'Multiline text',
  };

  Widget _customFieldRow(CustomField f, int index) {
    final obscured = _obscured.contains(f.id);
    final c = context.c;
    void remove() => setState(() {
      _item = _item.copyWith(customFields: _item.customFields.where((x) => x.id != f.id).toList());
      _dirty = true;
    });
    return Container(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.md),
      decoration: BoxDecoration(
        color: c.surface2.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.all(Space.sm),
                  child: Icon(Icons.drag_indicator_rounded, color: c.textFaint),
                ),
              ),
              Expanded(
                child: Text(
                  _cfLabel(f.type).toUpperCase(),
                  style: context.t.labelSmall?.copyWith(color: c.textFaint, letterSpacing: 1.2),
                ),
              ),
              IconButton(
                tooltip: 'Remove field',
                icon: Icon(Icons.close_rounded, color: c.textMuted, size: 20),
                onPressed: remove,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
            child: Column(
              children: [
                TextField(
                  controller: _cfName[f.id],
                  onChanged: (_) => _touch(),
                  decoration: const InputDecoration(labelText: 'Name', isDense: true),
                ),
                const SizedBox(height: Space.sm),
                if (f.type == CustomFieldType.boolean)
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: Space.xs),
                    title: const Text('Checked'),
                    value: f.value == 'true',
                    onChanged: (v) => setState(() {
                      _item = _item.copyWith(
                        customFields: [for (final x in _item.customFields) x.id == f.id ? x.copyWith(value: '$v') : x],
                      );
                      _dirty = true;
                    }),
                  )
                else
                  TextField(
                    controller: _cfValue[f.id],
                    obscureText: obscured,
                    enableSuggestions: f.type != CustomFieldType.hidden,
                    autocorrect: f.type != CustomFieldType.hidden,
                    minLines: f.type == CustomFieldType.multiline ? 3 : 1,
                    maxLines: f.type == CustomFieldType.multiline ? null : 1,
                    style: f.isSensitive && !obscured ? context.mono() : null,
                    keyboardType: switch (f.type) {
                      CustomFieldType.email => TextInputType.emailAddress,
                      CustomFieldType.url => TextInputType.url,
                      CustomFieldType.number => TextInputType.number,
                      CustomFieldType.date => TextInputType.datetime,
                      CustomFieldType.multiline => TextInputType.multiline,
                      _ => TextInputType.text,
                    },
                    onChanged: (_) => _touch(),
                    decoration: InputDecoration(
                      labelText: 'Value',
                      isDense: true,
                      suffixIcon: f.isSensitive
                          ? IconButton(
                              icon: Icon(obscured ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                              onPressed: () => setState(() => obscured ? _obscured.remove(f.id) : _obscured.add(f.id)),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _attachmentsGroup() {
    final max = ref.watch(settingsProvider).attachmentMaxMb;
    final c = context.c;
    return SettingsGroup(
      title: 'Attachments',
      footer: 'Encrypted on this device · up to $max MB each.',
      children: [
        for (final a in _item.attachments)
          SettingsTile(
            icon: _fileIcon(a.mimeType),
            title: a.fileName,
            subtitle: _formatSize(a.size),
            onTap: () => _renameAttachment(a),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Rename',
                  icon: Icon(Icons.drive_file_rename_outline_rounded, color: c.textMuted),
                  onPressed: () => _renameAttachment(a),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                  onPressed: () => setState(() {
                    _item = _item.copyWith(attachments: _item.attachments.where((x) => x.id != a.id).toList());
                    if (_addedAttachments.remove(a)) {
                      ref.read(attachmentServiceProvider).delete(a);
                    } else {
                      _removedAttachments.add(a);
                    }
                    _dirty = true;
                  }),
                ),
              ],
            ),
          ),
        SettingsTile(
          icon: Icons.attach_file_rounded,
          title: 'Add files',
          onTap: () => _addAttachments(max),
          trailing: Icon(Icons.add_rounded, color: c.accent),
        ),
      ],
    );
  }

  Future<void> _addAttachments(int max) async {
    try {
      final files = await LockGuard.run(ref, () => FilePicker.pickFiles(dialogTitle: 'Attach files'));
      for (final (i, f) in files.indexed) {
        final size = await f.length() ?? 0;
        if (size > max * 1024 * 1024) throw AttachmentException('${f.name} exceeds the $max MB limit');
        if (!mounted) return;
        // Name it before it is encrypted (dismissing the sheet skips the file).
        final name = await _askFileName(f.name, position: files.length > 1 ? (i + 1, files.length) : null);
        if (name == null) continue;
        final bytes = await f.readAsBytes();
        if (!mounted) return;
        final meta = await runBusy(
          context,
          files.length > 1 ? 'Encrypting $name…' : 'Encrypting file…',
          () => ref.read(attachmentServiceProvider).add(itemId: _item.id, fileName: name, bytes: bytes),
        );
        bytes.fillRange(0, bytes.length, 0);
        if (!mounted) return;
        setState(() {
          _addedAttachments.add(meta);
          _item = _item.copyWith(attachments: [..._item.attachments, meta]);
          _dirty = true;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Asks for an attachment's name. Returns null when dismissed. The
  /// extension is kept; [position] is (n, total) when naming several files.
  Future<String?> _askFileName(String current, {(int, int)? position, bool rename = false}) async {
    final (stem, ext) = splitFileName(current);
    final keep = ext.isEmpty ? null : 'The $ext extension is kept so the file opens correctly.';
    final input = await showTextSheet(
      context,
      title: rename ? 'Rename file' : 'Name this file',
      message: [if (position != null) 'File ${position.$1} of ${position.$2}', ?keep].join(' · '),
      icon: Icons.drive_file_rename_outline_rounded,
      initial: stem,
      label: 'File name',
      confirm: rename ? 'Rename' : 'Attach',
    );
    return input == null ? null : renamedFileName(input, current);
  }

  Future<void> _renameAttachment(AttachmentMeta a) async {
    final name = await _askFileName(a.fileName, rename: true);
    if (name == null || name == a.fileName || !mounted) return;
    final renamed = a.copyWith(fileName: name);
    setState(() {
      _item = _item.copyWith(attachments: [for (final x in _item.attachments) x.id == a.id ? renamed : x]);
      final i = _addedAttachments.indexWhere((x) => x.id == a.id);
      if (i >= 0) _addedAttachments[i] = renamed;
      _dirty = true;
    });
  }

  static IconData _fileIcon(String mime) => mime.startsWith('image/')
      ? Icons.image_rounded
      : mime == 'application/pdf'
      ? Icons.picture_as_pdf_rounded
      : mime.startsWith('video/')
      ? Icons.movie_rounded
      : mime.startsWith('audio/')
      ? Icons.audiotrack_rounded
      : Icons.insert_drive_file_rounded;

  static String _formatSize(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} KB';

  Future<void> _pickFolder() async {
    final vault = ref.read(vaultProvider);
    final folders = vault.folders.values.toList()
      ..sort((a, b) => folderPath(a.id, vault).compareTo(folderPath(b.id, vault)));
    final r = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHeader(title: 'Move to folder'),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md),
                  itemCount: folders.length + 2,
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return PickRow(
                        icon: Icons.folder_off_rounded,
                        label: 'No folder',
                        selected: _item.folderId == null,
                        onTap: () => Navigator.pop(c, ''),
                      );
                    }
                    if (i == folders.length + 1) {
                      return PickRow(
                        icon: Icons.create_new_folder_rounded,
                        label: 'New folder…',
                        accent: true,
                        onTap: () async {
                          final name = await promptText(c, title: 'New folder');
                          if (name == null || name.trim().isEmpty) return;
                          final f = await ref.read(vaultProvider.notifier).saveFolder(name: name);
                          if (c.mounted) Navigator.pop(c, f.id);
                        },
                      );
                    }
                    final f = folders[i - 1];
                    return PickRow(
                      icon: Icons.folder_rounded,
                      label: folderPath(f.id, vault),
                      selected: f.id == _item.folderId,
                      onTap: () => Navigator.pop(c, f.id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (r == null) return;
    setState(() {
      _item = _item.copyWith(folderId: r.isEmpty ? null : r);
      _dirty = true;
    });
  }

  Future<void> _pickTags() async {
    final selected = {..._item.tagIds};
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final tags = ref.read(vaultProvider).tags.values.toList()..sort((a, b) => a.name.compareTo(b.name));
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SheetHeader(
                    title: 'Tags',
                    subtitle: '${selected.length} selected',
                    trailing: TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md),
                      itemCount: tags.length + 1,
                      itemBuilder: (_, i) {
                        if (i == tags.length) {
                          return PickRow(
                            icon: Icons.add_rounded,
                            label: 'New tag…',
                            accent: true,
                            onTap: () async {
                              final name = await promptText(c, title: 'New tag');
                              if (name == null || name.trim().isEmpty) return;
                              final t = await ref
                                  .read(vaultProvider.notifier)
                                  .saveTag(name: name, color: tagPalette[tags.length % tagPalette.length]);
                              set(() => selected.add(t.id));
                            },
                          );
                        }
                        final t = tags[i];
                        final on = selected.contains(t.id);
                        return PickRow(
                          dot: Color(t.color),
                          label: t.name,
                          selected: on,
                          multi: true,
                          onTap: () => set(() => on ? selected.remove(t.id) : selected.add(t.id)),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    setState(() {
      _item = _item.copyWith(tagIds: selected.toList());
      _dirty = true;
    });
  }
}

/// Compact gradient "Save" pill for the app bar, with a busy state.
class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.busy, required this.onPressed});
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: busy ? null : onPressed,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg + 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.accentFill, borderRadius: BorderRadius.circular(Radii.sm + 2)),
        child: AnimatedSwitcher(
          duration: Motion.fast,
          child: busy
              ? const SizedBox.square(
                  key: ValueKey('busy'),
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  'Save',
                  key: const ValueKey('label'),
                  style: context.t.labelLarge?.copyWith(color: context.c.onAccent),
                ),
        ),
      ),
    );
  }
}

/// Text-style "+ Add …" row used inside form groups.
class _AddRowButton extends StatelessWidget {
  const _AddRowButton({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm, horizontal: Space.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: context.c.accent),
          const SizedBox(width: Space.sm),
          Text(label, style: context.t.labelLarge?.copyWith(color: context.c.accent)),
        ],
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: onTap == null ? row : InkWell(borderRadius: BorderRadius.circular(Radii.sm), onTap: onTap, child: row),
    );
  }
}

const tagPalette = [0xFF6366F1, 0xFF0EA5E9, 0xFF10B981, 0xFFF59E0B, 0xFFEF4444, 0xFFEC4899, 0xFF8B5CF6, 0xFF64748B];

/// Manual TOTP entry: accepts an otpauth:// URI or a base32 secret, with
/// optional algorithm/digits/period and a live preview before saving.
Future<String?> showTotpEntryDialog(BuildContext context) =>
    showAppSheet<String>(context, (_) => const _TotpEntrySheet());

class _TotpEntrySheet extends StatefulWidget {
  const _TotpEntrySheet();
  @override
  State<_TotpEntrySheet> createState() => _TotpEntrySheetState();
}

class _TotpEntrySheetState extends State<_TotpEntrySheet> {
  final _secret = TextEditingController();
  var _alg = TotpAlgorithm.sha1;
  var _digits = 6;
  var _period = 30;
  bool _advanced = false;
  String? _error;
  TotpConfig? _preview;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  bool get _isUri => _secret.text.trim().contains('://');

  void _validate() {
    final raw = _secret.text.trim().replaceAll(' ', '');
    if (raw.isEmpty) {
      _preview = null;
      _error = null;
      return;
    }
    try {
      final lower = raw.toLowerCase();
      final cfg = lower.startsWith('otpauth://') || lower.startsWith('steam://')
          ? TotpConfig.parse(raw)
          : TotpConfig(secret: Base32.decode(raw), algorithm: _alg, digits: _digits, period: _period);
      TotpConfig.parse(cfg.toUri());
      _preview = cfg;
      _error = null;
    } catch (_) {
      _preview = null;
      _error = _isUri
          ? 'This link is not a valid authenticator link.'
          : 'Not a valid key. Keys use letters A-Z and digits 2-7.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final summary = '${_alg.name.toUpperCase()} · $_digits digits · ${_period}s';
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle(
              title: 'Enter authenticator key',
              message: 'Paste the setup key the website shows next to its QR code.',
              icon: Icons.keyboard_outlined,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl - 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _secret,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    style: context.mono(),
                    decoration: InputDecoration(
                      labelText: 'Setup key or otpauth:// link',
                      errorText: _error,
                      errorMaxLines: 2,
                    ),
                    onChanged: (_) => setState(_validate),
                  ),
                  if (!_isUri) ...[
                    const SizedBox(height: Space.xs),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: c.textMuted),
                        onPressed: () => setState(() => _advanced = !_advanced),
                        icon: AnimatedRotation(
                          turns: _advanced ? 0.5 : 0,
                          duration: Motion.fast,
                          child: const Icon(Icons.expand_more_rounded, size: 20),
                        ),
                        label: Text('Advanced · $summary'),
                      ),
                    ),
                    AnimatedSize(
                      duration: Motion.medium,
                      curve: Motion.out,
                      child: !_advanced
                          ? const SizedBox(width: double.infinity)
                          : Column(
                              children: [
                                const SizedBox(height: Space.xs),
                                PickerField<TotpAlgorithm>(
                                  label: 'Algorithm',
                                  value: _alg,
                                  options: [
                                    for (final a in TotpAlgorithm.values)
                                      ChoiceOption(
                                        a,
                                        a.name.toUpperCase(),
                                        detail: a == TotpAlgorithm.sha1 ? 'Most common' : null,
                                      ),
                                  ],
                                  onChanged: (v) => setState(() {
                                    _alg = v;
                                    _validate();
                                  }),
                                ),
                                const SizedBox(height: Space.md),
                                Row(
                                  children: [
                                    Expanded(
                                      child: PickerField<int>(
                                        label: 'Digits',
                                        value: _digits,
                                        options: [
                                          for (final d in [6, 7, 8]) ChoiceOption(d, '$d digits'),
                                        ],
                                        onChanged: (v) => setState(() {
                                          _digits = v;
                                          _validate();
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: Space.md),
                                    Expanded(
                                      child: PickerField<int>(
                                        label: 'Period',
                                        value: _period,
                                        options: [
                                          for (final p in [30, 60, 90]) ChoiceOption(p, '$p seconds'),
                                        ],
                                        onChanged: (v) => setState(() {
                                          _period = v;
                                          _validate();
                                        }),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ],
                  AnimatedSize(
                    duration: Motion.medium,
                    curve: Motion.out,
                    child: _preview == null
                        ? const SizedBox(width: double.infinity, height: Space.lg)
                        : Padding(
                            padding: const EdgeInsets.symmetric(vertical: Space.lg),
                            child: Panel(
                              color: c.surface2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Check it matches the website', style: context.t.bodySmall),
                                  const SizedBox(height: Space.xs),
                                  TotpCodeView(config: _preview!, compact: true),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            SheetActions(
              confirm: 'Add key',
              onConfirm: _preview == null ? null : () => Navigator.pop(context, _preview!.toUri()),
            ),
          ],
        ),
      ),
    );
  }
}

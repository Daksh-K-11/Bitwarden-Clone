import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/util/user_errors.dart';
import '../../../app/common_widgets.dart';
import '../../../app/lock_guard.dart';
import '../../../app/providers.dart';
import '../../../core/crypto/crypto_exceptions.dart';
import '../../settings/settings_controller.dart';
import '../../vault/application/vault_controller.dart';
import '../../vault/domain/item_type.dart';
import '../backup_format.dart';
import '../backup_service.dart';
import '../import_export.dart';

final _localBackupsProvider = FutureProvider.autoDispose((ref) => ref.read(backupServiceProvider).listLocal());

class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(settingsProvider);
    final backups = ref.watch(_localBackupsProvider);
    final cloudReady = ref.watch(objectStorageProvider).available && ref.watch(cloudUserProvider).value != null;
    final svc = ref.read(backupServiceProvider);

    Future<void> busy(Future<void> Function() fn, String done) async {
      try {
        await runBusy(context, 'Creating backup…', fn);
        if (context.mounted) showInfo(context, done);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    final c = context.c;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & export')),
      body: ListView(
        padding: const EdgeInsets.only(top: Space.xs, bottom: Space.xxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
            child: InfoBanner(
              icon: Icons.history_rounded,
              text: 'Sync mirrors deletions. Backups let you go back in time.',
            ),
          ).enter(0),
          SettingsGroup(
            title: 'Encrypted backups',
            children: [
              SettingsTile(
                icon: Icons.backup_rounded,
                color: c.secure,
                title: 'Back up now',
                subtitle: cloudReady ? 'This device + cloud · includes files' : 'This device · includes files',
                onTap: () => busy(() async {
                  final f = await svc.createLocalBackup();
                  if (cloudReady) await svc.uploadToCloud(f);
                  ref.invalidate(_localBackupsProvider);
                }, cloudReady ? 'Backed up here and in the cloud' : 'Backed up on this device'),
              ),
              SettingsSwitch(
                icon: Icons.schedule_rounded,
                title: 'Daily backup',
                subtitle: 'On this device · keeps the last ${st.autoBackupKeep}',
                value: st.autoBackupEnabled,
                onChanged: (v) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(autoBackupEnabled: v)),
              ),
              SettingsTile(
                icon: Icons.restore_rounded,
                title: 'Restore from a file',
                subtitle: '.citadel backup or encrypted export',
                onTap: () => _restoreFromPicker(context, ref),
              ),
            ],
          ).enter(1),
          backups.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(Space.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: InfoBanner(
                icon: Icons.error_outline_rounded,
                color: c.danger,
                text: 'Could not list backups. ${userMessage(e)}',
              ),
            ),
            data: (list) => list.isEmpty
                ? const SizedBox.shrink()
                : SettingsGroup(
                    title: 'On this device',
                    children: [
                      for (final b in list)
                        SettingsTile(
                          icon: b.name.contains('-auto')
                              ? Icons.schedule_rounded
                              : b.name.contains('-pre-')
                              ? Icons.shield_rounded
                              : Icons.inventory_2_rounded,
                          color: b.name.contains('-pre-') ? c.warn : c.accent,
                          title: DateFormat.MMMd().add_jm().format(b.modified),
                          subtitle: '${_purposeLabel(b.name)} · ${_kb(b.size)}',
                          trailing: PopupMenuButton<String>(
                            icon: Icon(Icons.more_horiz_rounded, color: c.textMuted),
                            onSelected: (v) async {
                              switch (v) {
                                case 'verify':
                                  final data = await b.file.readAsBytes();
                                  if (context.mounted) await _verify(context, ref, data);
                                case 'restore':
                                  final data = await b.file.readAsBytes();
                                  if (context.mounted) await _restore(context, ref, data);
                                case 'save':
                                  await LockGuard.run(
                                    ref,
                                    () => FilePicker.saveFile(fileName: b.name, bytes: b.file.readAsBytesSync()),
                                  );
                                case 'delete':
                                  final ok = await confirmDialog(
                                    context,
                                    title: 'Delete this backup?',
                                    message: 'It cannot be recovered.',
                                    confirm: 'Delete',
                                    destructive: true,
                                  );
                                  if (!ok) return;
                                  await b.file.delete();
                                  ref.invalidate(_localBackupsProvider);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'verify', child: Text('Verify')),
                              PopupMenuItem(value: 'restore', child: Text('Restore')),
                              PopupMenuItem(value: 'save', child: Text('Save a copy…')),
                              PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          SettingsGroup(
            title: 'Export',
            children: [
              SettingsTile(
                icon: Icons.enhanced_encryption_rounded,
                color: c.secure,
                title: 'Encrypted export',
                subtitle: 'Password-protected · includes files',
                onTap: () => _export(context, ref, 'encrypted'),
              ),
              SettingsTile(
                icon: Icons.data_object_rounded,
                color: c.danger,
                title: 'Plain JSON',
                subtitle: 'Readable by anyone with the file',
                onTap: () => _export(context, ref, 'json'),
              ),
              SettingsTile(
                icon: Icons.table_chart_rounded,
                color: c.danger,
                title: 'Plain CSV',
                subtitle: 'Logins and notes · works with most password managers',
                onTap: () => _export(context, ref, 'csv'),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Import',
            children: [
              SettingsTile(
                icon: Icons.file_download_rounded,
                title: 'Import from file',
                subtitle: 'Citadel, or JSON / CSV from another password manager',
                onTap: () => _import(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _purposeLabel(String name) {
    final purpose = name.split('-').skip(3).join('-').replaceAll('.citadel', '');
    if (purpose == 'auto') return 'Daily';
    if (purpose == 'manual') return 'Manual';
    if (purpose.startsWith('pre-')) return 'Before ${purpose.substring(4).replaceAll('-', ' ')}';
    return purpose;
  }

  static String _kb(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';

  Future<void> _verify(BuildContext context, WidgetRef ref, Uint8List data, {String? password}) async {
    try {
      final v = await runBusy(
        context,
        'Verifying backup…',
        () => ref.read(backupServiceProvider).verify(data, password: password),
      );
      if (!context.mounted) return;
      await showAppSheet<void>(
        context,
        (c) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              title: 'Backup verified',
              message:
                  'Decrypted and checked. Created ${DateFormat.yMMMd().add_jm().format(v.header.createdAt.toLocal())}.',
              icon: Icons.verified_outlined,
              tone: c.c.secure,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl - 4),
              child: Panel(
                padding: const EdgeInsets.symmetric(vertical: Space.lg),
                child: Row(
                  children: [
                    for (final (n, label) in [
                      (v.items, 'Items'),
                      (v.folders, 'Folders'),
                      (v.tags, 'Tags'),
                      (v.attachments, 'Files'),
                    ])
                      Expanded(
                        child: Column(
                          children: [
                            Text('$n', style: c.t.headlineSmall),
                            const SizedBox(height: 2),
                            Text(label, style: c.t.bodySmall),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (v.missingAttachments > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl - 4, Space.md, Space.xl - 4, 0),
                child: InfoBanner(
                  icon: Icons.warning_amber_rounded,
                  color: c.c.warn,
                  text: '${v.missingAttachments} attachment(s) were unavailable when this backup was made.',
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl - 4, Space.xl, Space.xl - 4, Space.lg),
              child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
            ),
          ],
        ),
      );
    } on PasswordRequiredException catch (e) {
      if (!context.mounted) return;
      final pw = await promptText(
        context,
        title: 'Password required',
        message: e.toString(),
        label: 'Export password',
        obscure: true,
        confirm: 'Verify',
      );
      if (pw != null && context.mounted) await _verify(context, ref, data, password: pw);
    } on DecryptionFailedException catch (e) {
      if (context.mounted) showError(context, 'Verification failed: ${e.message}');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _restore(BuildContext context, WidgetRef ref, Uint8List data, {String? password}) async {
    final mode = await showChoiceSheet<String>(
      context,
      title: 'Restore backup',
      message: 'A safety backup of your current vault is taken first.',
      options: const [
        ChoiceOption(
          'merge',
          'Merge',
          detail: 'Add or update items from the backup, keep everything else',
          icon: Icons.call_merge_rounded,
        ),
        ChoiceOption(
          'replace',
          'Replace',
          detail: 'Current items not in the backup move to Trash',
          icon: Icons.swap_horiz_rounded,
        ),
      ],
    );
    if (mode == null || !context.mounted) return;
    try {
      final n = await runBusy(
        context,
        'Restoring…',
        () => ref.read(backupServiceProvider).restore(data, password: password, replace: mode == 'replace'),
      );
      if (context.mounted) showInfo(context, 'Restored $n items.');
    } on PasswordRequiredException catch (e) {
      if (!context.mounted) return;
      final pw = await promptText(
        context,
        title: 'Password required',
        label: e.toString(),
        obscure: true,
        confirm: 'Restore',
      );
      if (pw != null && context.mounted) await _restore(context, ref, data, password: pw);
    } on DecryptionFailedException catch (e) {
      if (context.mounted) showError(context, 'Restore failed: ${e.message}');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _restoreFromPicker(BuildContext context, WidgetRef ref) async {
    final files = await LockGuard.run(ref, () => FilePicker.pickFiles(dialogTitle: 'Choose a .citadel file'));
    if (files.isEmpty) return;
    final data = await files.first.readAsBytes();
    if (context.mounted) await _restore(context, ref, data);
  }

  Future<ExportSelection?> _chooseSelection(BuildContext context, WidgetRef ref) async {
    final vault = ref.read(vaultProvider);
    final types = <ItemType>{};
    final folders = <String>{};
    return showModalBottomSheet<ExportSelection>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(Space.lg),
            children: [
              Text('What to export', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.pop(c, const ExportSelection.all()),
                child: const Text('Entire vault'),
              ),
              const SectionHeader('Or only these types'),
              Wrap(
                spacing: 6,
                children: [
                  for (final t in ItemType.values)
                    FilterChip(
                      label: Text(t.template.label),
                      selected: types.contains(t),
                      onSelected: (v) => set(() => v ? types.add(t) : types.remove(t)),
                    ),
                ],
              ),
              if (vault.folders.isNotEmpty) ...[
                const SectionHeader('And/or these folders'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final f in vault.folders.values)
                      FilterChip(
                        label: Text(f.name),
                        selected: folders.contains(f.id),
                        onSelected: (v) => set(() => v ? folders.add(f.id) : folders.remove(f.id)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: types.isEmpty && folders.isEmpty
                    ? null
                    : () => Navigator.pop(
                        c,
                        ExportSelection(
                          types: types.isEmpty ? null : types,
                          folderIds: folders.isEmpty ? null : folders,
                        ),
                      ),
                child: const Text('Export selection'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref, String kind) async {
    final selection = await _chooseSelection(context, ref);
    if (selection == null || !context.mounted) return;
    final stamp = DateFormat('yyyyMMdd').format(DateTime.now());
    final vault = ref.read(vaultProvider);
    final items = selection.apply(vault.items.values);
    try {
      if (kind == 'encrypted') {
        final pw = await promptText(
          context,
          title: 'Export password',
          label: 'At least 8 characters - you will need it to import',
          obscure: true,
          confirm: 'Next',
        );
        if (pw == null || !context.mounted) return;
        final again = await promptText(
          context,
          title: 'Confirm export password',
          label: 'Export password',
          obscure: true,
          confirm: 'Export',
        );
        if (again != pw) {
          if (context.mounted) showError(context, 'Passwords do not match.');
          return;
        }
        if (!context.mounted) return;
        final bytes = await runBusy(
          context,
          'Encrypting export…',
          () => ref.read(backupServiceProvider).exportEncrypted(pw, selection),
        );
        await LockGuard.run(ref, () => FilePicker.saveFile(fileName: 'citadel-export-$stamp.citadel', bytes: bytes));
        return;
      }
      if (!context.mounted) return;
      final ok = await typedConfirmDialog(
        context,
        title: 'Export unencrypted?',
        message: 'Anyone with this file can read all ${items.length} items. Delete it when done.',
        word: 'EXPORT',
      );
      if (!ok) return;
      final text = kind == 'json'
          ? Exporters.citadelJson(
              items: items,
              folders: vault.folders.values.toList(),
              tags: vault.tags.values.toList(),
            )
          : Exporters.bitwardenCsv(items: items, folders: vault.folders);
      // Written straight to the user's chosen location via the system file
      // dialog - never staged in a temporary file.
      await LockGuard.run(
        ref,
        () => FilePicker.saveFile(
          fileName: 'citadel-export-$stamp.${kind == 'json' ? 'json' : 'csv'}',
          bytes: Uint8List.fromList(utf8.encode(text)),
          mimeType: kind == 'json' ? 'application/json' : 'text/csv',
        ),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final files = await LockGuard.run(ref, () => FilePicker.pickFiles(dialogTitle: 'Choose a file to import'));
    if (files.isEmpty || !context.mounted) return;
    final bytes = await files.first.readAsBytes();
    if (!context.mounted) return;
    try {
      // Encrypted Citadel archives restore via the backup path.
      if (bytes.length > ArchiveFormat.magic.length &&
          utf8.decode(bytes.sublist(0, ArchiveFormat.magic.length), allowMalformed: true) ==
              utf8.decode(ArchiveFormat.magic)) {
        await _restore(context, ref, bytes);
        return;
      }
      final result = Importers.parseAny(utf8.decode(bytes));
      bytes.fillRange(0, bytes.length, 0);
      if (!context.mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'Import ${result.items.length} items?',
        message:
            '${result.folders.length} folder(s) will be created.'
            '${result.warnings.isEmpty ? '' : '\n\n${result.warnings.take(5).join('\n')}'}'
            '\n\nDelete the source file afterwards.',
        confirm: 'Import',
      );
      if (!ok || !context.mounted) return;
      await runBusy(
        context,
        'Importing…',
        () =>
            ref.read(vaultProvider.notifier).importAll(items: result.items, folders: result.folders, tags: result.tags),
      );
      if (context.mounted) showInfo(context, 'Imported ${result.items.length} items.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

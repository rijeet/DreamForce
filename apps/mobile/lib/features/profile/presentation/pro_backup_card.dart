import 'dart:async';

import 'package:dream_force/core/local/local_store.dart';
import 'package:dream_force/core/local/pro_backup.dart';
import 'package:dream_force/core/local/pro_refresh.dart';
import 'package:dream_force/core/platform/plan_reminder_sync.dart';
import 'package:dream_force/core/platform/session_media.dart';
import 'package:material_ui/material_ui.dart';

class ProBackupCard extends StatefulWidget {
  const ProBackupCard({super.key});
  @override
  State<ProBackupCard> createState() => _ProBackupCardState();
}

class _ProBackupCardState extends State<ProBackupCard> {
  final _backup = ProBackup();
  bool _busy = false;

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _password({required bool creating}) async {
    return showDialog<String>(
      context: context,
      builder: (_) => _PasswordDialog(creating: creating),
    );
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _export() async {
    final password = await _password(creating: true);
    if (password == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final saved = await _backup.exportFile(password);
      if (saved) _message('Encrypted backup saved.');
    } catch (_) {
      _message(
        'Could not create the backup. Check available storage and try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      final bytes = await _backup.pickFile();
      if (bytes == null || !mounted) return;
      final password = await _password(creating: false);
      if (password == null || !mounted) return;
      final data = await _backup.decrypt(bytes, password);
      if (!mounted) return;
      final count = data.values.fold<int>(0, (n, rows) => n + rows.length);
      if (!await _confirm(
        'Restore backup?',
        'This backup contains $count records. Restoring replaces all current local data on this device.',
        'Restore',
      )) {
        return;
      }
      await _backup.restore(data);
      await PlanReminderSync.clear();
      await SessionMedia.scheduleSessionAlerts(const []);
      await SessionMedia.hide();
      ProRefresh.restartScreens();
      _message('Backup restored.');
    } catch (_) {
      _message('Could not restore the backup. Check the password and file.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteHistory() async {
    if (!await _confirm(
      'Delete local history?',
      'This permanently removes saved sessions, reviews, screen-time history and plan occurrence history. Your activities and weekly plans will remain.',
      'Delete history',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final store = LocalStore.instance;
      await store.exclusive(() => store.deleteHistory());
      await PlanReminderSync.clear();
      await SessionMedia.scheduleSessionAlerts(const []);
      await SessionMedia.hide();
      ProRefresh.restartScreens();
      _message('Local history deleted.');
    } catch (_) {
      _message('Could not delete local history.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        const ListTile(
          leading: Icon(Icons.lock_outline),
          title: Text('Local data'),
          subtitle: Text('Your history stays on this device.'),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.save_alt),
          title: const Text('Create encrypted backup'),
          enabled: !_busy,
          onTap: _export,
        ),
        ListTile(
          leading: const Icon(Icons.restore),
          title: const Text('Restore backup'),
          enabled: !_busy,
          onTap: _restore,
        ),
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const Text('Delete local history'),
          enabled: !_busy,
          onTap: _deleteHistory,
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    ),
  );
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.creating});
  final bool creating;
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.length < 12 ||
        (widget.creating && _password.text != _confirm.text)) {
      setState(
        () => _error = 'Use at least 12 characters and check the confirmation.',
      );
      return;
    }
    Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.creating ? 'Protect your backup' : 'Enter backup password',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.creating)
            const Text('Keep this password safe. It cannot be recovered.'),
          TextField(
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          if (widget.creating)
            TextField(
              controller: _confirm,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Confirm password'),
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Continue')),
    ],
  );
}

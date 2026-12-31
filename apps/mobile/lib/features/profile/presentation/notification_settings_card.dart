import 'dart:async';

import 'package:dream_force/core/platform/device_settings.dart';
import 'package:dream_force/core/platform/session_media.dart';
import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:material_ui/material_ui.dart';

/// Applies the notification choices in a `/v1/me` response to this phone.
Future<void> applyProfileNotifications(Map<String, dynamic> profile) =>
    SessionMedia.applyNotificationSettings(
      phaseAlerts: profile['phaseNotificationsEnabled'] as bool? ?? true,
      sound: profile['soundEnabled'] as bool? ?? true,
      vibration: profile['hapticsEnabled'] as bool? ?? true,
    );

class NotificationSettingsCard extends StatefulWidget {
  const NotificationSettingsCard({required this.profile, super.key});

  final Map<String, dynamic> profile;

  @override
  State<NotificationSettingsCard> createState() =>
      _NotificationSettingsCardState();
}

class _NotificationSettingsCardState extends State<NotificationSettingsCard>
    with WidgetsBindingObserver {
  late Map<String, dynamic> _profile = widget.profile;
  var _allowed = true;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkPermission());
  }

  @override
  void didUpdateWidget(NotificationSettingsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.profile, oldWidget.profile)) {
      _profile = widget.profile;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkPermission());
  }

  Future<void> _checkPermission() async {
    final allowed = await SessionMedia.hasNotificationPermission();
    if (mounted) setState(() => _allowed = allowed);
  }

  Future<void> _allow() async {
    if (!await SessionMedia.requestNotificationPermission()) {
      await DeviceSettings.openNotificationSettings();
    }
    await _checkPermission();
  }

  Future<void> _set(String key, bool value) async {
    final previous = _profile;
    setState(() {
      _profile = {..._profile, key: value};
      _saving = true;
      _error = null;
    });
    try {
      await const DreamForceAuthApi().request(
        'PATCH',
        '/v1/me',
        body: {
          'settings': {key: value},
        },
      );
      await applyProfileNotifications(_profile);
    } catch (error) {
      if (mounted) {
        setState(() {
          _profile = previous;
          _error = error is AuthApiException
              ? error.message
              : 'Could not save this setting.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _toggle(String key, String title, String subtitle) => SwitchListTile(
    title: Text(title),
    subtitle: Text(subtitle),
    value: _profile[key] as bool? ?? true,
    onChanged: _saving ? null : (value) => _set(key, value),
  );

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        const ListTile(
          leading: Icon(Icons.notifications_outlined),
          title: Text('Notifications'),
        ),
        if (!_allowed)
          ListTile(
            title: const Text('Notifications are off for Dream Force'),
            subtitle: const Text('Allow them to get alerts on this phone.'),
            trailing: TextButton(onPressed: _allow, child: const Text('Allow')),
          ),
        _toggle(
          'phaseNotificationsEnabled',
          'Focus and rest alerts',
          'Tell me when a focus or rest block finishes.',
        ),
        _toggle(
          'soundEnabled',
          'Sound',
          'Play a sound with alerts and plan reminders.',
        ),
        _toggle(
          'hapticsEnabled',
          'Vibration',
          'Vibrate with alerts and plan reminders.',
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );
}

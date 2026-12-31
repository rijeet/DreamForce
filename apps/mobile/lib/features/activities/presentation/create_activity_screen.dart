import 'dart:async';

import 'package:dream_force/features/activities/domain/activity_draft.dart';
import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:material_ui/material_ui.dart';

class CreateActivityScreen extends StatefulWidget {
  const CreateActivityScreen({
    required this.onBack,
    required this.onSave,
    super.key,
  });

  final VoidCallback onBack;
  final Future<void> Function(ActivityDraft activity) onSave;

  @override
  State<CreateActivityScreen> createState() => _CreateActivityScreenState();
}

class _CreateActivityScreenState extends State<CreateActivityScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  var _seconds = 3600;
  var _unit = 'Minutes';
  var _iconKey = 'focus';
  static const _activityIcons = <String, IconData>{
    'focus': Icons.bolt_outlined,
    'study': Icons.menu_book_outlined,
    'coding': Icons.code,
    'exercise': Icons.directions_run_outlined,
    'reading': Icons.auto_stories_outlined,
  };
  Timer? _repeatTimer;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _repeatTimer?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  void _adjust(int direction) {
    setState(() => _seconds = (_seconds + direction * _step).clamp(60, 28800));
  }

  void _startRepeat(int direction) {
    _repeatTimer?.cancel();
    _repeatTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (mounted) _adjust(direction);
    });
  }

  void _stopRepeat() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  Widget _stepperButton({required int direction, required IconData icon}) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _adjust(direction),
        onLongPressStart: (_) => _startRepeat(direction),
        onLongPressEnd: (_) => _stopRepeat(),
        onLongPressCancel: _stopRepeat,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Icon(icon, color: Theme.of(context).colorScheme.primary),
        ),
      );

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        ActivityDraft.seconds(
          name: _nameController.text.trim(),
          icon: _activityIcons[_iconKey]!,
          iconKey: _iconKey,
          plannedSeconds: _seconds,
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AuthApiException
              ? error.message
              : 'Could not save this activity.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
        child: Row(
          children: [
            IconButton(
              onPressed: widget.onBack,
              tooltip: 'Back to activities',
              icon: const Icon(Icons.arrow_back),
            ),
            const SizedBox(width: 8),
            Text(
              'Create activity',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ],
        ),
      ),
      Expanded(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            children: [
              Text(
                'Set a reusable default.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 22),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Activity name',
                  hintText: 'Deep work',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter an activity name.'
                    : null,
              ),
              const SizedBox(height: 20),
              Text(
                'Planned duration',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _stepperButton(
                    direction: -1,
                    icon: Icons.remove_circle_outline,
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        _durationLabel,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                  ),
                  _stepperButton(direction: 1, icon: Icons.add_circle_outline),
                ],
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Minutes', label: Text('Min')),
                  ButtonSegment(value: 'Hours', label: Text('Hour')),
                ],
                selected: {_unit},
                onSelectionChanged: (value) =>
                    setState(() => _unit = value.first),
              ),
              const SizedBox(height: 8),
              Text(
                'Focus and rest are calculated automatically.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              Text('Icon', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: _activityIcons.entries
                    .map(
                      (entry) => ChoiceChip(
                        label: Icon(entry.value),
                        selected: _iconKey == entry.key,
                        onSelected: (_) => setState(() => _iconKey = entry.key),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save activity'),
            ),
          ],
        ),
      ),
    ],
  );

  int get _step => switch (_unit) {
    'Hours' => 3600,
    _ => 60,
  };
  String get _durationLabel => switch (_unit) {
    'Hours' =>
      '${(_seconds / 3600).toStringAsFixed(_seconds % 3600 == 0 ? 0 : 1)} hr',
    _ => '${(_seconds / 60).round()} min',
  };
}

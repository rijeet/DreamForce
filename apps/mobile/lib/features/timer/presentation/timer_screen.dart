import 'dart:async';

import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:dream_force/features/timer/domain/focus_session.dart';
import 'package:material_ui/material_ui.dart';

class TimerScreen extends StatefulWidget {
  const TimerScreen({required this.session, required this.onDelete, super.key});
  final FocusSession session;

  /// Completes once the session is cancelled, or throws and leaves it open.
  final Future<void> Function() onDelete;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> {
  var _deleting = false;

  FocusSession get session => widget.session;

  Future<void> _delete() async {
    setState(() => _deleting = true);
    try {
      await widget.onDelete();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'The session was not deleted. ${error is AuthApiException ? error.message : 'Check your connection.'}',
          ),
          action: SnackBarAction(label: 'Retry', onPressed: _retryDelete),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _retryDelete() {
    if (mounted && !_deleting) unawaited(_delete());
  }

  String _time(int seconds) {
    if (seconds >= 3600) {
      final hours = seconds ~/ 3600;
      final minutes = (seconds % 3600) ~/ 60;
      final remainder = seconds % 60;
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  String _duration(int seconds) {
    if (seconds >= 3600) {
      final hours = seconds ~/ 3600;
      final minutes = (seconds % 3600) ~/ 60;
      return minutes == 0 ? '$hours hr' : '$hours hr $minutes min';
    }
    if (seconds >= 60) return '${seconds ~/ 60} min';
    return '$seconds sec';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (_, _) {
      final next = session.nextPhase;
      final phase = session.phaseName.toUpperCase();
      final phaseColor = session.phaseName == 'Rest'
          ? Theme.of(context).colorScheme.secondary
          : Theme.of(context).colorScheme.primary;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        children: [
          Text(
            '${session.activity.name} session',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 4),
          const Text('Stay with the current block.'),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            children: [
              Chip(
                backgroundColor: phaseColor.withValues(alpha: 0.12),
                label: Text('$phase · CYCLE ${session.currentCycle}'),
              ),
              Chip(
                label: Text('${session.currentCycle} of ${session.cycleCount}'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 270,
            child: Center(
              child: SizedBox(
                width: 220,
                height: 220,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: session.progress.clamp(0, 1),
                        strokeWidth: 9,
                        backgroundColor: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.12),
                        color: phaseColor,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _time(session.remainingSeconds),
                          style: Theme.of(context).textTheme.displayMedium,
                        ),
                        Text(
                          session.status == SessionStatus.paused
                              ? 'Paused · ${session.phaseName.toLowerCase()} time left'
                              : '${session.phaseName} time left',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Text(
              '${session.activity.name} · ${_duration(session.activity.plannedSeconds)} plan',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          const SizedBox(height: 16),
          if (next != null)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Next: ${next.name} ${next.name == 'Rest' ? 'break' : 'block'} · ${_duration(next.seconds)}',
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (session.status == SessionStatus.running ||
              session.status == SessionStatus.paused)
            FilledButton(
              onPressed: _deleting
                  ? null
                  : () async {
                      try {
                        await session.togglePause();
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Could not sync timer action: $error',
                              ),
                            ),
                          );
                        }
                      }
                    },
              child: Text(
                session.status == SessionStatus.running
                    ? 'Pause session'
                    : 'Resume session',
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: _deleting
                ? null
                : () async {
                    final accepted = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Delete session?'),
                        content: const Text(
                          'This cancels the current session. Elapsed time is kept in history.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Keep session'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Delete session'),
                          ),
                        ],
                      ),
                    );
                    if ((accepted ?? false) && mounted) await _delete();
                  },
            icon: const Icon(Icons.delete_outline),
            label: Text(_deleting ? 'Deleting…' : 'Delete session'),
          ),
          const SizedBox(height: 4),
          Text(
            'This session stays in the notification shade. A sound plays when a block finishes.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    },
  );
}

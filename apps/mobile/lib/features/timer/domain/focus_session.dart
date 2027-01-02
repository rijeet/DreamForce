import 'dart:async';
import 'dart:convert';

import 'package:dream_force/core/platform/session_notice.dart';
import 'package:dream_force/features/activities/domain/activity_draft.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';

enum SessionStatus { running, paused, completed, cancelled }

class SessionPhase {
  const SessionPhase(this.name, this.seconds);
  final String name;
  final int seconds;
}

class FocusSession extends ChangeNotifier {
  FocusSession(
    this.activity, {
    this.remoteId,
    int version = 1,
    DateTime? phaseTargetEndAt,
    this.phaseIndex = 0,
    this.status = SessionStatus.running,
    this.pausedAt,
    List<SessionPhase>? phases,
  }) : startedAt = DateTime.now(),
       _remoteVersion = version,
       _scheduledPhases = phases {
    _phaseEndsAt =
        phaseTargetEndAt ??
        DateTime.now().add(Duration(seconds: _phases.first.seconds));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _advance());
    if (status == SessionStatus.completed ||
        status == SessionStatus.cancelled) {
      _ticker.cancel();
    }
  }
  final ActivityDraft activity;
  final String? remoteId;
  int _remoteVersion;
  List<SessionPhase>? _scheduledPhases;
  final DateTime startedAt;
  late DateTime _phaseEndsAt;
  late Timer _ticker;
  int phaseIndex;
  SessionStatus status;
  DateTime? pausedAt;
  var _syncingRemote = false;
  var _disposed = false;
  DateTime? _lastRemoteSyncAt;

  /// Read the schedule stored with the session, including sessions created by
  /// older versions whose block lengths may differ from the current policy.
  static List<SessionPhase>? parsePhases(Object? value) {
    if (value is! List || value.length < 2 || value.length.isOdd) return null;
    final phases = <SessionPhase>[];
    for (var i = 0; i < value.length; i++) {
      final row = value[i];
      if (row is! Map) return null;
      final type = row['phaseType'];
      final seconds = row['plannedSeconds'];
      if (type != (i.isEven ? 'focus' : 'rest') ||
          seconds is! int ||
          seconds <= 0) {
        return null;
      }
      phases.add(SessionPhase(i.isEven ? 'Focus' : 'Rest', seconds));
    }
    return List.unmodifiable(phases);
  }

  List<SessionPhase> get _phases => _scheduledPhases ?? _legacyPhases;

  // Compatibility for older API responses without a persisted phase list.
  List<SessionPhase> get _legacyPhases {
    if (activity.plannedSeconds == 90 * 60) {
      return const [
        SessionPhase('Focus', 2400),
        SessionPhase('Rest', 300),
        SessionPhase('Focus', 2400),
        SessionPhase('Rest', 300),
      ];
    }
    final total = activity.plannedSeconds;
    final focus = (total * 5 / 6).round();
    return [SessionPhase('Focus', focus), SessionPhase('Rest', total - focus)];
  }

  String get phaseName =>
      status == SessionStatus.completed || status == SessionStatus.cancelled
      ? 'Finished'
      : _phases[phaseIndex].name;
  int get phaseCount => _phases.length;
  int get currentCycle => _phases
      .take(phaseIndex + 1)
      .where((phase) => phase.name == 'Focus')
      .length;
  int get cycleCount => _phases.where((phase) => phase.name == 'Focus').length;
  int get restCount => _phases.length - cycleCount;
  int get plannedFocusSeconds => _plannedSeconds('Focus');
  int get plannedRestSeconds => _plannedSeconds('Rest');
  int _plannedSeconds(String name) => _phases
      .where((phase) => phase.name == name)
      .fold(0, (total, phase) => total + phase.seconds);
  SessionPhase? get nextPhase =>
      phaseIndex + 1 < _phases.length ? _phases[phaseIndex + 1] : null;
  int get remainingSeconds =>
      (status == SessionStatus.paused && pausedAt != null
              ? _phaseEndsAt.difference(pausedAt!)
              : _phaseEndsAt.difference(DateTime.now()))
          .inSeconds
          .clamp(0, 999999);
  int get phaseSeconds => phaseIndex >= 0 && phaseIndex < _phases.length
      ? _phases[phaseIndex].seconds
      : 0;
  int get elapsedSeconds {
    final total = phaseSeconds;
    if (total == 0) return 0;
    return (total - remainingSeconds).clamp(0, total);
  }

  double get progress => status == SessionStatus.completed
      ? 1
      : 1 - remainingSeconds / _phases[phaseIndex].seconds;

  String boundaryKey(int index) =>
      '${remoteId ?? startedAt.millisecondsSinceEpoch}:$index';

  /// Ends of the current and later blocks. Empty unless the session is running.
  List<PhaseBoundary> get remainingBoundaries {
    if (status != SessionStatus.running) return const [];
    final boundaries = <PhaseBoundary>[];
    var end = _phaseEndsAt;
    for (var index = phaseIndex; index < _phases.length; index++) {
      if (index > phaseIndex) {
        end = end.add(Duration(seconds: _phases[index].seconds));
      }
      final last = index == _phases.length - 1;
      final notice = SessionNotice.forTransition(
        previousPhase: _phases[index].name,
        previousPhaseIndex: index,
        previousStatus: 'running',
        phaseIndex: last ? index : index + 1,
        status: last ? 'completed' : 'running',
      );
      if (notice == null) continue;
      boundaries.add(
        PhaseBoundary(key: boundaryKey(index), notice: notice, at: end),
      );
    }
    return boundaries;
  }

  void _advance() {
    if (status != SessionStatus.running) {
      final lastSync = _lastRemoteSyncAt;
      if (status == SessionStatus.completed &&
          remoteId != null &&
          !_syncingRemote &&
          (lastSync == null ||
              DateTime.now().difference(lastSync).inSeconds >= 5)) {
        unawaited(_syncRemoteSnapshot());
      }
      return;
    }
    if (DateTime.now().isBefore(_phaseEndsAt)) {
      notifyListeners();
      return;
    }
    if (phaseIndex == _phases.length - 1) {
      status = SessionStatus.completed;
      notifyListeners();
      unawaited(_syncRemoteSnapshot());
      return;
    }
    phaseIndex++;
    // Counted from the planned end, like the server, so a phone that slept
    // through the boundary does not start the next block late.
    _phaseEndsAt = _phaseEndsAt.add(
      Duration(seconds: _phases[phaseIndex].seconds),
    );
    notifyListeners();
    unawaited(_syncRemoteSnapshot());
  }

  Future<void> _syncRemoteSnapshot() async {
    if (remoteId == null || _syncingRemote) return;
    _syncingRemote = true;
    _lastRemoteSyncAt = DateTime.now();
    try {
      await _fetchSnapshot();
    } catch (_) {
      // Keep the local timer responsive; a later boundary or explicit refresh
      // can reconcile the session with the server.
    } finally {
      _syncingRemote = false;
    }
  }

  Future<void> _fetchSnapshot() async {
    final response = await const DreamForceAuthApi().request(
      'GET',
      '/v1/sessions/$remoteId',
    );
    final snapshot = jsonDecode(response.body) as Map<String, dynamic>;
    final remoteStatus = snapshot['status'] as String?;
    _scheduledPhases = parsePhases(snapshot['phases']) ?? _scheduledPhases;
    final remotePhaseIndex = snapshot['currentPhaseIndex'] as int?;
    final target = snapshot['phaseTargetEndAt'] as String?;
    if (remotePhaseIndex != null &&
        remotePhaseIndex >= 0 &&
        remotePhaseIndex < _phases.length) {
      phaseIndex = remotePhaseIndex;
    }
    if (target != null) _phaseEndsAt = DateTime.parse(target).toLocal();
    _remoteVersion = snapshot['version'] as int? ?? _remoteVersion;
    switch (remoteStatus) {
      case 'running':
        status = SessionStatus.running;
        pausedAt = null;
        break;
      case 'paused':
        status = SessionStatus.paused;
        final remotePausedAt = snapshot['pausedAt'] as String?;
        if (remotePausedAt != null) {
          pausedAt = DateTime.parse(remotePausedAt).toLocal();
        }
        break;
      case 'completed':
        status = SessionStatus.completed;
        pausedAt = null;
        _ticker.cancel();
        break;
      case 'cancelled':
        status = SessionStatus.cancelled;
        pausedAt = null;
        _ticker.cancel();
        break;
    }
    notifyListeners();
  }

  Future<void> togglePause() async {
    final wasRunning = status == SessionStatus.running;
    final previousEnd = _phaseEndsAt;
    final previousPausedAt = pausedAt;
    if (status == SessionStatus.running) {
      status = SessionStatus.paused;
      pausedAt = DateTime.now();
    } else if (status == SessionStatus.paused) {
      _phaseEndsAt = _phaseEndsAt.add(DateTime.now().difference(pausedAt!));
      pausedAt = null;
      status = SessionStatus.running;
    }
    notifyListeners();
    if (remoteId == null) return;
    try {
      final response = await const DreamForceAuthApi().request(
        'POST',
        '/v1/sessions/$remoteId/events',
        body: {
          'clientEventId': DreamForceAuthApi.newRequestId(),
          'eventType': wasRunning ? 'pause' : 'resume',
          'expectedVersion': _remoteVersion,
        },
      );
      _remoteVersion =
          (jsonDecode(response.body) as Map<String, dynamic>)['version']
              as int? ??
          _remoteVersion + 1;
    } catch (error) {
      if (wasRunning) {
        status = SessionStatus.running;
        pausedAt = null;
      } else {
        status = SessionStatus.paused;
        pausedAt = DateTime.now();
        _phaseEndsAt = previousEnd;
      }
      if (previousPausedAt != null && !wasRunning) pausedAt = previousPausedAt;
      notifyListeners();
      // The session changed elsewhere; show what the server has.
      if (error is AuthApiException && error.code == 'VERSION_STALE') {
        unawaited(_syncRemoteSnapshot());
      }
      rethrow;
    }
  }

  bool get _isOpen =>
      status == SessionStatus.running || status == SessionStatus.paused;

  /// Cancels on the server first. Throws, leaving the session open, on failure.
  Future<void> cancel() async {
    if (remoteId != null && _isOpen) {
      try {
        await _sendCancel();
      } on AuthApiException catch (error) {
        if (error.code != 'VERSION_STALE' && error.code != 'SESSION_TERMINAL') {
          rethrow;
        }
        // A block ended, or an earlier cancel arrived but its reply was lost.
        await _fetchSnapshot();
        if (_isOpen) await _sendCancel();
      }
      if (!_isOpen) return;
    }
    status = SessionStatus.cancelled;
    _ticker.cancel();
    notifyListeners();
  }

  Future<void> _sendCancel() async {
    final response = await const DreamForceAuthApi().request(
      'POST',
      '/v1/sessions/$remoteId/events',
      body: {
        'clientEventId': DreamForceAuthApi.newRequestId(),
        'eventType': 'cancel',
        'expectedVersion': _remoteVersion,
      },
    );
    _remoteVersion =
        (jsonDecode(response.body) as Map<String, dynamic>)['version']
            as int? ??
        _remoteVersion + 1;
  }

  // Replies can arrive after the screen has let go of this session.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.cancel();
    super.dispose();
  }
}

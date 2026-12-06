import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../models/bedtime_preset_model.dart';
import '../database/database_helper.dart';
import '../models/history_model.dart';
import '../models/preset_model.dart';
import '../services/native_control_service.dart';

enum TimerStatus {
  idle,
  running,
  paused,
}

class TimerController extends ChangeNotifier with WidgetsBindingObserver {
  final DatabaseHelper _databaseHelper;
  final NativeControlService _nativeControlService;

  Timer? _countdownTimer;
  DateTime? _deadline;

  static const String defaultIdleLabel = 'Pilih Durasi / Preset';

  int _initialSeconds = 0;
  int _remainingSeconds = 0;
  String _activePresetLabel = defaultIdleLabel;
  TimerStatus _timerStatus = TimerStatus.idle;

  bool _isAdminActive = false;
  bool _isMuted = false;
  bool _isPitchBlack = false;
  bool _isHapticEnabled = true;
  bool _isToastEnabled = true;
  bool _hasCompletedOnboarding = false;
  bool _isInitialized = false;
  bool _isObservingLifecycle = false;
  bool _isCompleting = false;

  List<PresetModel> _presets = <PresetModel>[];
  List<BedtimePresetModel> _bedtimePresets = <BedtimePresetModel>[];
  bool _bedtimeEnabled = false;
  int _bedtimeHour = 22;
  int _bedtimeMinute = 0;
  Set<int> _bedtimeDays = <int>{1, 2, 3, 4, 5, 6, 7}; // 1 = Senin ... 7 = Minggu
  DateTime? _bedtimeNextTrigger;
  List<HistoryModel> _historyList = <HistoryModel>[];
  Map<String, int> _habitSummary = const <String, int>{
    'totalSessions': 0,
    'totalSleepSeconds': 0,
    'averageSleepSeconds': 0,
  };

  TimerController({
    DatabaseHelper? databaseHelper,
    NativeControlService? nativeControlService,
  })  : _databaseHelper = databaseHelper ?? DatabaseHelper.instance,
        _nativeControlService =
            nativeControlService ?? NativeControlService.instance {
    _nativeControlService.setNativeTimerEventHandler(_onNativeTimerEvent);
  }

  // ===========================================================================
  // GETTERS
  // ===========================================================================

  int get initialSeconds => _initialSeconds;
  int get remainingSeconds => _remainingSeconds;
  String get activePresetLabel => _activePresetLabel;
  TimerStatus get timerStatus => _timerStatus;
  DateTime? get deadline => _deadline;

  bool get isAdminActive => _isAdminActive;
  bool get isMuted => _isMuted;
  bool get isFadingOut =>
      _timerStatus == TimerStatus.running &&
      _remainingSeconds > 0 &&
      _remainingSeconds <= 20;
  bool get isPitchBlack => _isPitchBlack;
  bool get isHapticEnabled => _isHapticEnabled;
  bool get isToastEnabled => _isToastEnabled;
  bool get hasCompletedOnboarding => _hasCompletedOnboarding;
  bool get isInitialized => _isInitialized;

  List<PresetModel> get presets => List<PresetModel>.unmodifiable(_presets);
  List<BedtimePresetModel> get bedtimePresets =>
      List<BedtimePresetModel>.unmodifiable(_bedtimePresets);
  bool get bedtimeEnabled => _bedtimeEnabled;
  int get bedtimeHour => _bedtimeHour;
  int get bedtimeMinute => _bedtimeMinute;
  Set<int> get bedtimeDays => Set<int>.unmodifiable(_bedtimeDays);
  DateTime? get bedtimeNextTrigger => _bedtimeNextTrigger;
  List<HistoryModel> get historyList =>
      List<HistoryModel>.unmodifiable(_historyList);
  Map<String, int> get habitSummary =>
      Map<String, int>.unmodifiable(_habitSummary);

  double get progress {
    if (_initialSeconds <= 0) {
      return 0.0;
    }
    return (_remainingSeconds / _initialSeconds).clamp(0.0, 1.0);
  }

  String get formattedRemainingTime => formatDuration(_remainingSeconds);

  static String formatDuration(int totalSeconds) {
    final int safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    final int hours = safeSeconds ~/ 3600;
    final int minutes = (safeSeconds % 3600) ~/ 60;
    final int seconds = safeSeconds % 60;

    final String hh = hours.toString().padLeft(2, '0');
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  // ===========================================================================
  // INISIALISASI, LIFECYCLE, & SINKRONISASI DATA
  // ===========================================================================

  Future<void> initialize() async {
    if (!_isObservingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _isObservingLifecycle = true;
    }

    await Future.wait(<Future<void>>[
      checkAdminStatus(),
      loadSettings(),
      loadPresets(),
      loadHistoryAndSummary(),
      loadBedtimeSchedule(),
      loadBedtimePresets()
    ]);

    await syncWithNativeState();
    _isInitialized = true;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkAdminStatus();
      syncWithNativeState();
      loadBedtimeSchedule();
      if (_timerStatus == TimerStatus.running) {
        _syncFromClock();
      }
    }
  }

  Future<void> syncWithNativeState() async {
    final Map<String, Object?>? nativeState =
        await _nativeControlService.getNativeTimerState();
    if (nativeState == null) {
      return;
    }
    await _applyNativeStateMap(nativeState);
  }

  Future<void> _onNativeTimerEvent(Map<String, Object?> payload) async {
    await _applyNativeStateMap(payload);
  }

  Future<void> _applyNativeStateMap(Map<String, Object?> stateMap) async {
    // 1. Simpan sesi tidur yang telah selesai (saat layar dibuka kembali / bangun tidur)
    final Object? rawPending = stateMap['pendingCompletions'];
    bool insertedAny = false;
    if (rawPending is List<Object?> && rawPending.isNotEmpty) {
      for (final Object? item in rawPending) {
        if (item is Map<Object?, Object?>) {
          final String? rawSessionKey = item['sessionKey'] as String?;
          final String label =
              (item['presetLabel'] as String?) ?? _activePresetLabel;
          final int duration =
              (item['durationSeconds'] as num?)?.toInt() ?? _initialSeconds;
          final String executedAt = (item['executedAt'] as String?) ??
              DateTime.now().toIso8601String();
          final String? rawWokeUp = item['wokeUpAt'] as String?;
          final int? sleepSeconds =
              (item['sleepDurationSeconds'] as num?)?.toInt();
          final bool locked = item['isScreenLocked'] != false;
          final bool muted = item['isAudioMuted'] != false;

          await _databaseHelper.insertHistory(
            HistoryModel(
              sessionKey: (rawSessionKey != null && rawSessionKey.isNotEmpty)
                  ? rawSessionKey
                  : null,
              presetLabel: label,
              durationSeconds: duration,
              executedAt: executedAt,
              wokeUpAt:
                  (rawWokeUp != null && rawWokeUp.isNotEmpty) ? rawWokeUp : null,
              sleepDurationSeconds:
                  (sleepSeconds != null && sleepSeconds > 0)
                      ? sleepSeconds
                      : null,
              isScreenLocked: locked,
              isAudioMuted: muted,
            ),
          );
          insertedAny = true;
        }
      }
    }
    if (insertedAny) {
      await loadHistoryAndSummary();
    }

    // 2. Sync mute flag
    if (stateMap.containsKey('isMuted')) {
      _isMuted = stateMap['isMuted'] == true;
    }

    // 3. Sync timer state
    final String? statusStr = stateMap['status'] as String?;
    final int nativeInitial =
        (stateMap['initialSeconds'] as num?)?.toInt() ?? _initialSeconds;
    final String? nativeLabel = stateMap['presetLabel'] as String?;
    final int deadlineMs = (stateMap['deadlineMs'] as num?)?.toInt() ?? 0;
    final int pausedRem =
        (stateMap['pausedRemainingSeconds'] as num?)?.toInt() ?? 0;

    if (statusStr == 'running' && deadlineMs > 0) {
      _initialSeconds = nativeInitial > 0 ? nativeInitial : _initialSeconds;
      if (nativeLabel != null && nativeLabel.isNotEmpty) {
        _activePresetLabel = nativeLabel;
      }
      _deadline = DateTime.fromMillisecondsSinceEpoch(deadlineMs);
      _timerStatus = TimerStatus.running;
      _syncFromClock();
      _ensureHeartbeatRunning();
    } else if (statusStr == 'paused') {
      _countdownTimer?.cancel();
      _deadline = null;
      _initialSeconds = nativeInitial > 0 ? nativeInitial : _initialSeconds;
      if (nativeLabel != null && nativeLabel.isNotEmpty) {
        _activePresetLabel = nativeLabel;
      }
      _remainingSeconds = pausedRem > 0 ? pausedRem : _remainingSeconds;
      _timerStatus = TimerStatus.paused;
      notifyListeners();
    } else if ((statusStr == 'idle' || statusStr == 'sleeping') &&
        _timerStatus != TimerStatus.idle) {
      _countdownTimer?.cancel();
      _deadline = null;
      _timerStatus = TimerStatus.idle;
      _initialSeconds = 0;
      _remainingSeconds = 0;
      _activePresetLabel = defaultIdleLabel;
      notifyListeners();
    } else {
      notifyListeners();
    }
  }

  Future<void> checkAdminStatus() async {
    _isAdminActive = await _nativeControlService.checkAdmin();
    notifyListeners();
  }

  Future<void> requestAdminPermission() async {
    _triggerHaptic();
    await _nativeControlService.requestAdmin();
    await checkAdminStatus();
  }

  Future<bool> revokeAdminPermission() async {
    _triggerHaptic();
    final bool revoked = await _nativeControlService.revokeAdmin();
    await checkAdminStatus();
    return revoked;
  }

  Future<void> loadBedtimeSchedule() async {
    final Map<String, Object?>? raw =
    await _nativeControlService.getBedtimeSchedule();
    _applyBedtimeMap(raw);
    notifyListeners();
  }

  Future<void> updateBedtimeSchedule({
    bool? enabled,
    int? hour,
    int? minute,
    Set<int>? days,
  }) async {
    final Set<int> newDays = days ?? _bedtimeDays;
    if (newDays.isEmpty) return;
    _triggerHaptic();

    _bedtimeEnabled = enabled ?? _bedtimeEnabled;
    _bedtimeHour = hour ?? _bedtimeHour;
    _bedtimeMinute = minute ?? _bedtimeMinute;
    _bedtimeDays = Set<int>.of(newDays);
    notifyListeners();

    final Map<String, Object?>? result =
    await _nativeControlService.setBedtimeSchedule(
      enabled: _bedtimeEnabled,
      hour: _bedtimeHour,
      minute: _bedtimeMinute,
      days: (_bedtimeDays.toList()..sort()),
    );
    _applyBedtimeMap(result);
    notifyListeners();
  }

  void _applyBedtimeMap(Map<String, Object?>? raw) {
    if (raw == null) return;
    _bedtimeEnabled = raw['enabled'] == true;
    _bedtimeHour = (raw['hour'] as num?)?.toInt() ?? _bedtimeHour;
    _bedtimeMinute = (raw['minute'] as num?)?.toInt() ?? _bedtimeMinute;

    final Object? rawDays = raw['days'];
    if (rawDays is List<Object?>) {
      final Set<int> parsed = rawDays
          .whereType<num>()
          .map((num d) => d.toInt())
          .where((int d) => d >= 1 && d <= 7)
          .toSet();
      if (parsed.isNotEmpty) _bedtimeDays = parsed;
    }

    final int nextMs = (raw['nextTriggerMs'] as num?)?.toInt() ?? 0;
    _bedtimeNextTrigger = (_bedtimeEnabled && nextMs > 0)
        ? DateTime.fromMillisecondsSinceEpoch(nextMs)
        : null;
  }

  Future<void> loadBedtimePresets() async {
    _bedtimePresets = await _databaseHelper.getBedtimePresets();
    notifyListeners();
  }

  Future<void> addBedtimePreset(
      String label,
      int hour,
      int minute,
      Set<int> days,
      ) async {
    if (label.trim().isEmpty || days.isEmpty) return;
    _triggerHaptic();
    await _databaseHelper.insertBedtimePreset(
      BedtimePresetModel(
        label: label.trim(),
        hour: hour,
        minute: minute,
        days: Set<int>.of(days),
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    await loadBedtimePresets();
  }

  Future<void> removeBedtimePreset(int id) async {
    _triggerHaptic();
    await _databaseHelper.deleteBedtimePreset(id);
    await loadBedtimePresets();
  }

  Future<void> applyBedtimePreset(BedtimePresetModel preset) {
    return updateBedtimeSchedule(
      hour: preset.hour,
      minute: preset.minute,
      days: preset.days,
    );
  }

  Future<void> loadPresets() async {
    _presets = await _databaseHelper.getPresets();
    notifyListeners();
  }

  Future<void> addPreset(String label, int durationSeconds) async {
    if (label.trim().isEmpty || durationSeconds <= 0) {
      return;
    }
    _triggerHaptic();
    final PresetModel newPreset = PresetModel(
      label: label.trim(),
      durationSeconds: durationSeconds,
      createdAt: DateTime.now().toIso8601String(),
    );
    await _databaseHelper.insertPreset(newPreset);
    await loadPresets();
  }

  Future<void> removePreset(int id) async {
    _triggerHaptic();
    await _databaseHelper.deletePreset(id);
    await loadPresets();
  }

  Future<void> loadHistoryAndSummary() async {
    _historyList = await _databaseHelper.getHistory();
    _habitSummary = await _databaseHelper.getHabitSummary();
    notifyListeners();
  }

  Future<bool> deleteHistoryItem(int id) async {
    _triggerHaptic();
    try {
      final int deleted = await _databaseHelper.deleteHistory(id);
      return deleted > 0;
    } finally {
      await loadHistoryAndSummary();
    }
  }

  Future<int> clearAllHistory({
    void Function(int deletedCount, int totalCount)? onProgress,
  }) async {
    _triggerHaptic();
    try {
      return await _databaseHelper.clearHistory(
        onProgress: onProgress,
      );
    } finally {
      await loadHistoryAndSummary();
    }
  }

  Future<void> loadSettings() async {
    final String? pitchBlackVal =
        await _databaseHelper.getSetting('pitch_black_mode');
    final String? hapticVal =
        await _databaseHelper.getSetting('haptic_feedback');
    final String? toastVal =
        await _databaseHelper.getSetting('toast_notifications');
    final String? onboardingVal =
        await _databaseHelper.getSetting('onboarding_completed');

    _isPitchBlack = pitchBlackVal == 'true';
    _isHapticEnabled = hapticVal != 'false';
    _isToastEnabled = toastVal != 'false';
    _hasCompletedOnboarding = onboardingVal == 'true';
    await _nativeControlService.setNativeToastEnabled(_isToastEnabled);
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    _hasCompletedOnboarding = true;
    notifyListeners();
    await _databaseHelper.updateSetting('onboarding_completed', 'true');
  }

  Future<void> togglePitchBlackMode(bool enabled) async {
    _isPitchBlack = enabled;
    notifyListeners();
    _triggerHaptic();
    await _databaseHelper.updateSetting(
      'pitch_black_mode',
      enabled ? 'true' : 'false',
    );
  }

  Future<void> toggleHapticFeedback(bool enabled) async {
    _isHapticEnabled = enabled;
    notifyListeners();
    if (enabled) {
      HapticFeedback.lightImpact();
    }
    await _databaseHelper.updateSetting(
      'haptic_feedback',
      enabled ? 'true' : 'false',
    );
  }

  Future<void> toggleToastNotifications(bool enabled) async {
    _isToastEnabled = enabled;
    notifyListeners();
    _triggerHaptic();
    await _nativeControlService.setNativeToastEnabled(enabled);
    await _databaseHelper.updateSetting(
      'toast_notifications',
      enabled ? 'true' : 'false',
    );
  }

  // ===========================================================================
  // MESIN HITUNG MUNDUR BERBASIS DEADLINE (DEADLINE-BASED TIMER ENGINE)
  // ===========================================================================

  /// Memilih durasi baru (baik dari input manual maupun kartu preset).
  void selectDuration(int seconds, String label) {
    if (seconds <= 0) {
      return;
    }
    _triggerHaptic();
    _countdownTimer?.cancel();
    _deadline = null;
    _initialSeconds = seconds;
    _remainingSeconds = seconds;
    _activePresetLabel = label.trim().isEmpty ? 'Durasi Kustom' : label.trim();
    _timerStatus = TimerStatus.idle;
    _nativeControlService.stopNativeTimer();
    notifyListeners();
  }

  /// Mengatur durasi secara langsung saat pengguna memutar roda melingkar (wheel).
  /// Mendukung pengembalian ke `0` detik tanpa membanjiri MethodChannel.
  void setDurationFromWheel(int seconds, {String? label}) {
    final int clamped = seconds.clamp(0, 12 * 3600);
    if (_timerStatus == TimerStatus.idle &&
        _initialSeconds == clamped &&
        _remainingSeconds == clamped) {
      return;
    }

    if (_isHapticEnabled) {
      HapticFeedback.selectionClick();
    }

    final bool wasActive = _timerStatus != TimerStatus.idle;
    _countdownTimer?.cancel();
    _deadline = null;
    _initialSeconds = clamped;
    _remainingSeconds = clamped;
    _timerStatus = TimerStatus.idle;

    if (clamped <= 0) {
      _activePresetLabel = defaultIdleLabel;
    } else if (label != null && label.trim().isNotEmpty) {
      _activePresetLabel = label.trim();
    } else {
      final int hours = clamped ~/ 3600;
      final int minutes = (clamped % 3600) ~/ 60;
      final List<String> parts = <String>[];
      if (hours > 0) {
        parts.add('$hours Jam');
      }
      if (minutes > 0) {
        parts.add('$minutes Menit');
      }
      _activePresetLabel = 'Manual (${parts.join(' ')})';
    }

    if (wasActive) {
      _nativeControlService.stopNativeTimer();
    }
    notifyListeners();
  }

  /// Memulai atau menjeda hitung mundur berbasis waktu selesai (`_deadline`).
  /// Mengembalikan `false` jika belum ada durasi (> 0 detik) yang dipilih.
  bool startOrPauseTimer() {
    if (_timerStatus == TimerStatus.running) {
      _triggerHaptic();
      _syncFromClock(allowCompletion: false);
      _countdownTimer?.cancel();
      _deadline = null;
      _timerStatus = TimerStatus.paused;
      _nativeControlService.pauseNativeTimer(
        remainingSeconds: _remainingSeconds,
        initialSeconds: _initialSeconds,
        presetLabel: _activePresetLabel,
      );
      notifyListeners();
      return true;
    }

    if (_remainingSeconds <= 0) {
      if (_initialSeconds > 0) {
        _remainingSeconds = _initialSeconds;
      } else {
        return false;
      }
    }

    _triggerHaptic();
    _deadline = DateTime.now().add(Duration(seconds: _remainingSeconds));
    _timerStatus = TimerStatus.running;
    notifyListeners();

    _nativeControlService.startNativeTimer(
      deadlineMs: _deadline!.millisecondsSinceEpoch,
      initialSeconds: _initialSeconds,
      presetLabel: _activePresetLabel,
      toastEnabled: _isToastEnabled,
    );

    _ensureHeartbeatRunning();
    return true;
  }

  /// Menambah durasi timer (mis. +10 menit / 600 detik).
  void extendTimer({int additionalSeconds = 600}) {
    if (additionalSeconds <= 0) {
      return;
    }
    _triggerHaptic();
    _initialSeconds += additionalSeconds;
    if (_timerStatus == TimerStatus.running && _deadline != null) {
      final DateTime now = DateTime.now();
      final DateTime base = _deadline!.isAfter(now) ? _deadline! : now;
      _deadline = base.add(Duration(seconds: additionalSeconds));
      _syncFromClock(allowCompletion: false);
      _nativeControlService.extendNativeTimer(
        additionalSeconds: additionalSeconds,
      );
    } else {
      _remainingSeconds += additionalSeconds;
      if (_timerStatus == TimerStatus.paused) {
        _nativeControlService.pauseNativeTimer(
          remainingSeconds: _remainingSeconds,
          initialSeconds: _initialSeconds,
          presetLabel: _activePresetLabel,
        );
      }
      notifyListeners();
    }
  }

  void _ensureHeartbeatRunning() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _syncFromClock(),
    );
  }

  void _syncFromClock({bool allowCompletion = true}) {
    final DateTime? target = _deadline;
    if (target == null) {
      return;
    }

    final int diffMs = target.difference(DateTime.now()).inMilliseconds;
    if (diffMs <= 0 && allowCompletion) {
      _countdownTimer?.cancel();
      _deadline = null;
      _remainingSeconds = 0;
      notifyListeners();
      _onTimerCompleted();
      return;
    }

    final int computedSeconds = diffMs <= 0 ? 0 : ((diffMs + 999) ~/ 1000);
    if (computedSeconds != _remainingSeconds) {
      _remainingSeconds = computedSeconds;
      notifyListeners();
    }
  }

  /// Mengembalikan angka hitung mundur kembali ke 0 (`00:00:00`).
  void resetTimer() {
    _triggerHaptic();
    _countdownTimer?.cancel();
    _deadline = null;
    _initialSeconds = 0;
    _remainingSeconds = 0;
    _activePresetLabel = defaultIdleLabel;
    _timerStatus = TimerStatus.idle;
    _nativeControlService.stopNativeTimer();
    notifyListeners();
  }

  /// Dieksekusi otomatis tepat ketika batas waktu (`_deadline`) tercapai.
  /// Mengunci layar, meredam suara, dan memulai penghitungan waktu tidur aktual di layer native
  /// hingga pengguna membuka kunci layar kembali.
  Future<void> _onTimerCompleted() async {
    if (_isCompleting) {
      return;
    }
    _isCompleting = true;
    try {
      _timerStatus = TimerStatus.idle;
      _deadline = null;
      notifyListeners();

      if (_isHapticEnabled) {
        HapticFeedback.heavyImpact();
      }

      final Map<String, bool> executionResult =
          await _nativeControlService.executeSleepAndMute();

      final bool mutedSuccess = executionResult['muted'] ?? true;
      final bool lockedSuccess = executionResult['locked'] ?? false;

      _isMuted = mutedSuccess;
      _isAdminActive = lockedSuccess || _isAdminActive;

      _initialSeconds = 0;
      _remainingSeconds = 0;
      _activePresetLabel = defaultIdleLabel;
      notifyListeners();
    } finally {
      _isCompleting = false;
    }
  }

  // ===========================================================================
  // KONTROL CEPAT (ONE-TAP ACTIONS)
  // ===========================================================================

  /// Meredam suara media (`STREAM_MUSIC`) ke titik 0 secara instan.
  Future<int> oneTapMute() async {
    _triggerHaptic();
    final int previousVolume = await _nativeControlService.muteAudio();
    _isMuted = true;
    notifyListeners();
    return previousVolume;
  }

  /// Memulihkan suara media (`STREAM_MUSIC`) ke level sebelum diredam.
  Future<int> restoreAudio() async {
    _triggerHaptic();
    final int restoredVolume = await _nativeControlService.restoreAudio();
    _isMuted = false;
    notifyListeners();
    return restoredVolume;
  }

  /// Mengunci layar perangkat seketika menggunakan `DevicePolicyManager.lockNow()`.
  Future<bool> oneTapLock() async {
    _triggerHaptic();
    final bool locked = await _nativeControlService.lockScreen();
    if (!locked) {
      _isAdminActive = false;
      notifyListeners();
    }
    return locked;
  }

  void _triggerHaptic() {
    if (_isHapticEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  void dispose() {
    if (_isObservingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _isObservingLifecycle = false;
    }
    _nativeControlService.setNativeTimerEventHandler(null);
    _countdownTimer?.cancel();
    super.dispose();
  }
}

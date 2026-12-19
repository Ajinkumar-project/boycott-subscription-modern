import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';

enum SettingsStatus { initial, loading, loaded, failure }

enum SupportSubmissionStatus { idle, submitting, success, failure }

class SettingsState {
  const SettingsState({
    this.status = SettingsStatus.initial,
    this.preferences = const UserPreferences(),
    this.isSaving = false,
    this.isResetting = false,
    this.isOfflineSynced = false,
    this.failure,
    this.supportStatus = SupportSubmissionStatus.idle,
    this.supportReferenceId,
    this.supportFailure,
  });

  final SettingsStatus status;
  final UserPreferences preferences;
  final bool isSaving;
  final bool isResetting;
  final bool isOfflineSynced;
  final AppFailure? failure;
  final SupportSubmissionStatus supportStatus;
  final String? supportReferenceId;
  final AppFailure? supportFailure;

  SettingsData get settingsData =>
      preferences.settingsData ?? const SettingsData();

  ThemePreference get theme => preferences.theme ?? ThemePreference.system;

  PlaybackQuality get playbackQuality =>
      preferences.playbackQuality ?? PlaybackQuality.auto;

  PlaybackQuality get downloadQuality =>
      settingsData.downloadQuality ?? PlaybackQuality.kbps320;

  String get accentColor => settingsData.accentColor ?? 'pink';

  String get layoutDensity => settingsData.layoutDensity ?? 'comfortable';

  bool get smartQueueEnabled => settingsData.smartQueueEnabled ?? true;

  bool get autoplaySimilar => settingsData.autoplaySimilar ?? true;

  int get discoveryBalance => settingsData.discoveryBalance ?? 50;

  bool get skipSilence => settingsData.skipSilence ?? false;

  int get crossfadeSeconds => settingsData.crossfadeSeconds ?? 0;

  String get eqPreset => settingsData.eqPreset ?? 'flat';

  List<num> get eqBands => settingsData.eqBands ?? const <num>[];

  double get defaultVolume =>
      (settingsData.defaultVolume ?? 1.0).clamp(0.0, 1.0);

  bool get preloadNextTrack => settingsData.preloadNextTrack ?? true;

  List<String> get preferredLanguages => preferences.preferredLanguages;

  bool get explicitContentEnabled => preferences.explicitContentEnabled ?? true;

  bool get showLyrics => settingsData.showLyrics ?? true;

  bool get showVisualizers => settingsData.showVisualizers ?? true;

  bool get privateListeningMode => settingsData.privateListeningMode ?? false;

  bool get recordListeningHistory =>
      settingsData.recordListeningHistory ?? true;

  bool get personalizeRecommendations =>
      settingsData.personalizeRecommendations ?? true;
  SettingsState copyWith({
    SettingsStatus? status,
    UserPreferences? preferences,
    bool? isSaving,
    bool? isResetting,
    bool? isOfflineSynced,
    AppFailure? failure,
    bool clearFailure = false,
    SupportSubmissionStatus? supportStatus,
    String? supportReferenceId,
    bool clearSupportReferenceId = false,
    AppFailure? supportFailure,
    bool clearSupportFailure = false,
  }) {
    return SettingsState(
      status: status ?? this.status,
      preferences: preferences ?? this.preferences,
      isSaving: isSaving ?? this.isSaving,
      isResetting: isResetting ?? this.isResetting,
      isOfflineSynced: isOfflineSynced ?? this.isOfflineSynced,
      failure: clearFailure ? null : (failure ?? this.failure),
      supportStatus: supportStatus ?? this.supportStatus,
      supportReferenceId: clearSupportReferenceId
          ? null
          : (supportReferenceId ?? this.supportReferenceId),
      supportFailure: clearSupportFailure
          ? null
          : (supportFailure ?? this.supportFailure),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          preferences == other.preferences &&
          isSaving == other.isSaving &&
          isResetting == other.isResetting &&
          isOfflineSynced == other.isOfflineSynced &&
          failure == other.failure &&
          supportStatus == other.supportStatus &&
          supportReferenceId == other.supportReferenceId &&
          supportFailure == other.supportFailure;

  @override
  int get hashCode => Object.hash(
    status,
    preferences,
    isSaving,
    isResetting,
    isOfflineSynced,
    failure,
    supportStatus,
    supportReferenceId,
    supportFailure,
  );
}

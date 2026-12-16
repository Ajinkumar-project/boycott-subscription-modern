import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Documented playback / download audio quality options.
enum PlaybackQuality {
  auto('auto'),
  kbps96('96'),
  kbps160('160'),
  kbps320('320');

  const PlaybackQuality(this.wireValue);
  final String wireValue;

  static PlaybackQuality? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in PlaybackQuality.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Documented backend theme preferences.
enum ThemePreference {
  dark('dark'),
  light('light'),
  system('system');

  const ThemePreference(this.wireValue);
  final String wireValue;

  static ThemePreference? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in ThemePreference.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Documented support report categories for `POST /api/auth/support/report/`.
enum SupportReportCategory {
  bug('bug'),
  playback('playback'),
  account('account'),
  feedback('feedback');

  const SupportReportCategory(this.wireValue);
  final String wireValue;

  static SupportReportCategory? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in SupportReportCategory.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Typed representation of `preferences.settings_data` returned and clamped by
/// `/api/auth/preferences/`.
class SettingsData {
  const SettingsData({
    this.smartQueueEnabled,
    this.autoplaySimilar,
    this.discoveryBalance,
    this.excludeRecentInSmartQueue,
    this.preloadNextTrack,
    this.crossfadeSeconds,
    this.skipSilence,
    this.silenceThresholdDb,
    this.silenceSafetyMarginMs,
    this.eqPreset,
    this.eqBands,
    this.defaultVolume,
    this.accentColor,
    this.layoutDensity,
    this.showLyrics,
    this.showVisualizers,
    this.downloadQuality,
    this.downloadQualityRaw,
    this.privateListeningMode,
    this.recordListeningHistory,
    this.personalizeRecommendations,
    this.extra = const <String, dynamic>{},
  });

  final bool? smartQueueEnabled;
  final bool? autoplaySimilar;
  final int? discoveryBalance;
  final bool? excludeRecentInSmartQueue;
  final bool? preloadNextTrack;
  final int? crossfadeSeconds;
  final bool? skipSilence;
  final double? silenceThresholdDb;
  final int? silenceSafetyMarginMs;
  final String? eqPreset;
  final List<num>? eqBands;
  final double? defaultVolume;
  final String? accentColor;
  final String? layoutDensity;
  final bool? showLyrics;
  final bool? showVisualizers;
  final PlaybackQuality? downloadQuality;
  final String? downloadQualityRaw;
  final bool? privateListeningMode;
  final bool? recordListeningHistory;
  final bool? personalizeRecommendations;
  final Map<String, dynamic> extra;

  factory SettingsData.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'smart_queue_enabled',
      'autoplay_similar',
      'discovery_balance',
      'exclude_recent_in_smart_queue',
      'preload_next_track',
      'crossfade_seconds',
      'skip_silence',
      'silence_threshold_db',
      'silence_safety_margin_ms',
      'eq_preset',
      'eq_bands',
      'default_volume',
      'accent_color',
      'layout_density',
      'show_lyrics',
      'show_visualizers',
      'download_quality',
      'private_listening_mode',
      'record_listening_history',
      'personalize_recommendations',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawDownloadQuality = JsonParsers.asString(json['download_quality']);

    return SettingsData(
      smartQueueEnabled: JsonParsers.asBool(json['smart_queue_enabled']),
      autoplaySimilar: JsonParsers.asBool(json['autoplay_similar']),
      discoveryBalance: JsonParsers.asInt(json['discovery_balance']),
      excludeRecentInSmartQueue: JsonParsers.asBool(
        json['exclude_recent_in_smart_queue'],
      ),
      preloadNextTrack: JsonParsers.asBool(json['preload_next_track']),
      crossfadeSeconds: JsonParsers.asInt(json['crossfade_seconds']),
      skipSilence: JsonParsers.asBool(json['skip_silence']),
      silenceThresholdDb: JsonParsers.asDouble(json['silence_threshold_db']),
      silenceSafetyMarginMs: JsonParsers.asInt(
        json['silence_safety_margin_ms'],
      ),
      eqPreset: JsonParsers.asString(json['eq_preset']),
      eqBands: json.containsKey('eq_bands')
          ? JsonParsers.asNumList(json['eq_bands'])
          : null,
      defaultVolume: JsonParsers.asDouble(json['default_volume']),
      accentColor: JsonParsers.asString(json['accent_color']),
      layoutDensity: JsonParsers.asString(json['layout_density']),
      showLyrics: JsonParsers.asBool(json['show_lyrics']),
      showVisualizers: JsonParsers.asBool(json['show_visualizers']),
      downloadQuality: PlaybackQuality.tryFromWire(rawDownloadQuality),
      downloadQualityRaw: rawDownloadQuality,
      privateListeningMode: JsonParsers.asBool(json['private_listening_mode']),
      recordListeningHistory: JsonParsers.asBool(
        json['record_listening_history'],
      ),
      personalizeRecommendations: JsonParsers.asBool(
        json['personalize_recommendations'],
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedDownloadQuality =
        downloadQuality?.wireValue ?? downloadQualityRaw;
    return <String, dynamic>{
      ...extra,
      if (smartQueueEnabled != null) 'smart_queue_enabled': smartQueueEnabled,
      if (autoplaySimilar != null) 'autoplay_similar': autoplaySimilar,
      if (discoveryBalance != null) 'discovery_balance': discoveryBalance,
      if (excludeRecentInSmartQueue != null)
        'exclude_recent_in_smart_queue': excludeRecentInSmartQueue,
      if (preloadNextTrack != null) 'preload_next_track': preloadNextTrack,
      if (crossfadeSeconds != null) 'crossfade_seconds': crossfadeSeconds,
      if (skipSilence != null) 'skip_silence': skipSilence,
      if (silenceThresholdDb != null)
        'silence_threshold_db': silenceThresholdDb,
      if (silenceSafetyMarginMs != null)
        'silence_safety_margin_ms': silenceSafetyMarginMs,
      if (eqPreset != null) 'eq_preset': eqPreset,
      if (eqBands != null) 'eq_bands': eqBands,
      if (defaultVolume != null) 'default_volume': defaultVolume,
      if (accentColor != null) 'accent_color': accentColor,
      if (layoutDensity != null) 'layout_density': layoutDensity,
      if (showLyrics != null) 'show_lyrics': showLyrics,
      if (showVisualizers != null) 'show_visualizers': showVisualizers,
      if (resolvedDownloadQuality != null)
        'download_quality': resolvedDownloadQuality,
      if (privateListeningMode != null)
        'private_listening_mode': privateListeningMode,
      if (recordListeningHistory != null)
        'record_listening_history': recordListeningHistory,
      if (personalizeRecommendations != null)
        'personalize_recommendations': personalizeRecommendations,
    };
  }

  SettingsData copyWith({
    bool? smartQueueEnabled,
    bool? autoplaySimilar,
    int? discoveryBalance,
    bool? excludeRecentInSmartQueue,
    bool? preloadNextTrack,
    int? crossfadeSeconds,
    bool? skipSilence,
    double? silenceThresholdDb,
    int? silenceSafetyMarginMs,
    String? eqPreset,
    List<num>? eqBands,
    double? defaultVolume,
    String? accentColor,
    String? layoutDensity,
    bool? showLyrics,
    bool? showVisualizers,
    PlaybackQuality? downloadQuality,
    String? downloadQualityRaw,
    bool? privateListeningMode,
    bool? recordListeningHistory,
    bool? personalizeRecommendations,
    Map<String, dynamic>? extra,
  }) {
    return SettingsData(
      smartQueueEnabled: smartQueueEnabled ?? this.smartQueueEnabled,
      autoplaySimilar: autoplaySimilar ?? this.autoplaySimilar,
      discoveryBalance: discoveryBalance ?? this.discoveryBalance,
      excludeRecentInSmartQueue:
          excludeRecentInSmartQueue ?? this.excludeRecentInSmartQueue,
      preloadNextTrack: preloadNextTrack ?? this.preloadNextTrack,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      skipSilence: skipSilence ?? this.skipSilence,
      silenceThresholdDb: silenceThresholdDb ?? this.silenceThresholdDb,
      silenceSafetyMarginMs:
          silenceSafetyMarginMs ?? this.silenceSafetyMarginMs,
      eqPreset: eqPreset ?? this.eqPreset,
      eqBands: eqBands ?? this.eqBands,
      defaultVolume: defaultVolume ?? this.defaultVolume,
      accentColor: accentColor ?? this.accentColor,
      layoutDensity: layoutDensity ?? this.layoutDensity,
      showLyrics: showLyrics ?? this.showLyrics,
      showVisualizers: showVisualizers ?? this.showVisualizers,
      downloadQuality: downloadQuality ?? this.downloadQuality,
      downloadQualityRaw: downloadQualityRaw ?? this.downloadQualityRaw,
      privateListeningMode: privateListeningMode ?? this.privateListeningMode,
      recordListeningHistory:
          recordListeningHistory ?? this.recordListeningHistory,
      personalizeRecommendations:
          personalizeRecommendations ?? this.personalizeRecommendations,
      extra: extra ?? this.extra,
    );
  }
}

/// Typed representation of `preferences.recommendation_notes`.
class RecommendationNotes {
  const RecommendationNotes({
    this.recentSearches,
    this.preferredGenres,
    this.preferredMoods,
    this.lastSearchQuery,
    this.extra = const <String, dynamic>{},
  });

  final List<String>? recentSearches;
  final List<String>? preferredGenres;
  final List<String>? preferredMoods;
  final String? lastSearchQuery;
  final Map<String, dynamic> extra;

  factory RecommendationNotes.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'recent_searches',
      'preferred_genres',
      'preferred_moods',
      'last_search_query',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return RecommendationNotes(
      recentSearches: json.containsKey('recent_searches')
          ? JsonParsers.asStringList(json['recent_searches'])
          : null,
      preferredGenres: json.containsKey('preferred_genres')
          ? JsonParsers.asStringList(json['preferred_genres'])
          : null,
      preferredMoods: json.containsKey('preferred_moods')
          ? JsonParsers.asStringList(json['preferred_moods'])
          : null,
      lastSearchQuery: json['last_search_query']?.toString(),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    if (recentSearches != null) 'recent_searches': recentSearches,
    if (preferredGenres != null) 'preferred_genres': preferredGenres,
    if (preferredMoods != null) 'preferred_moods': preferredMoods,
    if (lastSearchQuery != null) 'last_search_query': lastSearchQuery,
  };
}

/// Authenticated user preferences from `/api/auth/preferences/` and
/// `/api/auth/preferences/reset/`.
class UserPreferences {
  const UserPreferences({
    this.displayName,
    this.avatarUrl,
    this.preferredLanguages = const <String>[],
    this.playbackQuality,
    this.playbackQualityRaw,
    this.explicitContentEnabled,
    this.theme,
    this.themeRaw,
    this.settingsData,
    this.recommendationNotes,
    this.extra = const <String, dynamic>{},
  });

  final String? displayName;
  final String? avatarUrl;
  final List<String> preferredLanguages;
  final PlaybackQuality? playbackQuality;
  final String? playbackQualityRaw;
  final bool? explicitContentEnabled;
  final ThemePreference? theme;
  final String? themeRaw;
  final SettingsData? settingsData;
  final RecommendationNotes? recommendationNotes;
  final Map<String, dynamic> extra;

  factory UserPreferences.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['preferences']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'display_name',
      'avatar_url',
      'preferred_languages',
      'playback_quality',
      'explicit_content_enabled',
      'theme',
      'settings_data',
      'recommendation_notes',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawQuality = JsonParsers.asString(source['playback_quality']);
    final rawTheme = JsonParsers.asString(source['theme']);
    final rawSettings = JsonParsers.asMap(source['settings_data']);
    final rawNotes = JsonParsers.asMap(source['recommendation_notes']);

    return UserPreferences(
      displayName: JsonParsers.asString(source['display_name']),
      avatarUrl: JsonParsers.asString(source['avatar_url']),
      preferredLanguages: JsonParsers.asStringList(
        source['preferred_languages'],
      ),
      playbackQuality: PlaybackQuality.tryFromWire(rawQuality),
      playbackQualityRaw: rawQuality,
      explicitContentEnabled: JsonParsers.asBool(
        source['explicit_content_enabled'],
      ),
      theme: ThemePreference.tryFromWire(rawTheme),
      themeRaw: rawTheme,
      settingsData: rawSettings != null
          ? SettingsData.fromJson(rawSettings)
          : null,
      recommendationNotes: rawNotes != null
          ? RecommendationNotes.fromJson(rawNotes)
          : null,
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedQuality = playbackQuality?.wireValue ?? playbackQualityRaw;
    final resolvedTheme = theme?.wireValue ?? themeRaw;
    return <String, dynamic>{
      ...extra,
      if (displayName != null) 'display_name': displayName,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'preferred_languages': preferredLanguages,
      if (resolvedQuality != null) 'playback_quality': resolvedQuality,
      if (explicitContentEnabled != null)
        'explicit_content_enabled': explicitContentEnabled,
      if (resolvedTheme != null) 'theme': resolvedTheme,
      if (settingsData != null) 'settings_data': settingsData!.toJson(),
      if (recommendationNotes != null)
        'recommendation_notes': recommendationNotes!.toJson(),
    };
  }

  UserPreferences copyWith({
    String? displayName,
    String? avatarUrl,
    List<String>? preferredLanguages,
    PlaybackQuality? playbackQuality,
    String? playbackQualityRaw,
    bool? explicitContentEnabled,
    ThemePreference? theme,
    String? themeRaw,
    SettingsData? settingsData,
    RecommendationNotes? recommendationNotes,
    Map<String, dynamic>? extra,
  }) {
    return UserPreferences(
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      preferredLanguages: preferredLanguages ?? this.preferredLanguages,
      playbackQuality: playbackQuality ?? this.playbackQuality,
      playbackQualityRaw: playbackQualityRaw ?? this.playbackQualityRaw,
      explicitContentEnabled:
          explicitContentEnabled ?? this.explicitContentEnabled,
      theme: theme ?? this.theme,
      themeRaw: themeRaw ?? this.themeRaw,
      settingsData: settingsData ?? this.settingsData,
      recommendationNotes: recommendationNotes ?? this.recommendationNotes,
      extra: extra ?? this.extra,
    );
  }
}

/// Partial update payload for `PATCH /api/auth/preferences/`.
class UpdatePreferencesRequest {
  const UpdatePreferencesRequest({
    this.preferredLanguages,
    this.playbackQuality,
    this.theme,
    this.explicitContentEnabled,
    this.settingsData,
    this.recommendationNotes,
  });

  final List<String>? preferredLanguages;
  final PlaybackQuality? playbackQuality;
  final ThemePreference? theme;
  final bool? explicitContentEnabled;
  final SettingsData? settingsData;
  final RecommendationNotes? recommendationNotes;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (preferredLanguages != null) 'preferred_languages': preferredLanguages,
    if (playbackQuality != null) 'playback_quality': playbackQuality!.wireValue,
    if (theme != null) 'theme': theme!.wireValue,
    if (explicitContentEnabled != null)
      'explicit_content_enabled': explicitContentEnabled,
    if (settingsData != null) 'settings_data': settingsData!.toJson(),
    if (recommendationNotes != null)
      'recommendation_notes': recommendationNotes!.toJson(),
  };
}

/// Response payload from `DELETE /api/auth/me/`.
class DeleteAccountResponse {
  const DeleteAccountResponse({required this.deleted});

  final bool deleted;

  factory DeleteAccountResponse.fromJson(Map<String, dynamic> json) {
    return DeleteAccountResponse(
      deleted: JsonParsers.asBool(json['deleted']) ?? false,
    );
  }
}

/// Request payload for `POST /api/auth/support/report/`.
class SupportReportRequest {
  const SupportReportRequest({
    required this.category,
    required this.subject,
    required this.message,
    this.contactEmail,
  });

  final SupportReportCategory category;
  final String subject;
  final String message;
  final String? contactEmail;

  Map<String, dynamic> toJson() {
    final trimmedEmail = contactEmail?.trim();
    return <String, dynamic>{
      'category': category.wireValue,
      'subject': subject.trim(),
      'message': message.trim(),
      if (trimmedEmail != null && trimmedEmail.isNotEmpty)
        'contact_email': trimmedEmail,
    };
  }
}

/// Response payload from `POST /api/auth/support/report/`.
class SupportReportResponse {
  const SupportReportResponse({
    required this.submitted,
    required this.referenceId,
  });

  final bool submitted;
  final String referenceId;

  factory SupportReportResponse.fromJson(Map<String, dynamic> json) {
    return SupportReportResponse(
      submitted: JsonParsers.asBool(json['submitted']) ?? false,
      referenceId: JsonParsers.asString(json['reference_id']) ?? '',
    );
  }
}

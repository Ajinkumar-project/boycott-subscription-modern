import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:flutter/foundation.dart';

/// Lifecycle states exposed by `HomeCubit`.
enum HomeStatus {
  initial,
  loading,
  loaded,
  empty,
  unauthenticated,
  offline,
  error,
}

/// Immutable state for personalized Home, Browse categories, Trending, and
/// language-based Charts.
@immutable
class HomeState {
  HomeState({
    this.status = HomeStatus.initial,
    this.isRefreshing = false,
    this.isDiscoverLoading = false,
    this.selectedLanguage,
    List<SupportedLanguage> supportedLanguages = const <SupportedLanguage>[],
    this.browse = const BrowseModules(),
    this.personalized = const HomePersonalizedShelves(),
    this.discoverBrowse,
    List<NormalizedBrowseItem> trendingItems = const <NormalizedBrowseItem>[],
    List<NormalizedBrowseItem> chartItems = const <NormalizedBrowseItem>[],
    this.isFromCache = false,
    this.lastUpdatedAt,
    this.error,
    this.discoverError,
  }) : supportedLanguages = List<SupportedLanguage>.unmodifiable(
         supportedLanguages,
       ),
       trendingItems = List<NormalizedBrowseItem>.unmodifiable(trendingItems),
       chartItems = List<NormalizedBrowseItem>.unmodifiable(chartItems);

  const HomeState.initial()
    : status = HomeStatus.initial,
      isRefreshing = false,
      isDiscoverLoading = false,
      selectedLanguage = null,
      supportedLanguages = const <SupportedLanguage>[],
      browse = const BrowseModules(),
      personalized = const HomePersonalizedShelves(),
      discoverBrowse = null,
      trendingItems = const <NormalizedBrowseItem>[],
      chartItems = const <NormalizedBrowseItem>[],
      isFromCache = false,
      lastUpdatedAt = null,
      error = null,
      discoverError = null;

  final HomeStatus status;
  final bool isRefreshing;
  final bool isDiscoverLoading;
  final String? selectedLanguage;
  final List<SupportedLanguage> supportedLanguages;
  final BrowseModules browse;
  final HomePersonalizedShelves personalized;
  final BrowseModules? discoverBrowse;
  final List<NormalizedBrowseItem> trendingItems;
  final List<NormalizedBrowseItem> chartItems;
  final bool isFromCache;
  final DateTime? lastUpdatedAt;
  final AppFailure? error;
  final AppFailure? discoverError;

  List<HistoryTrackEntry> get recentlyPlayed => personalized.recentlyPlayed;
  List<RecommendedTrack> get recommendedTracks =>
      personalized.recommendedForYou;
  String? get recommendedLabel => personalized.recommendedLabel;
  List<NormalizedArtist> get favoriteArtists => personalized.favoriteArtists;
  List<UserPlaylist> get userPlaylists => personalized.userPlaylists;

  List<NormalizedBrowseItem> get browseCategories =>
      discoverBrowse?.browseDiscover.isNotEmpty == true
      ? discoverBrowse!.browseDiscover
      : browse.browseDiscover;
  List<NormalizedBrowseItem> get newAlbums =>
      discoverBrowse?.newAlbums.isNotEmpty == true
      ? discoverBrowse!.newAlbums
      : browse.newAlbums;
  List<NormalizedBrowseItem> get topPlaylists =>
      discoverBrowse?.topPlaylists.isNotEmpty == true
      ? discoverBrowse!.topPlaylists
      : browse.topPlaylists;
  List<NormalizedBrowseItem> get trendingContent =>
      trendingItems.isNotEmpty ? trendingItems : browse.newTrending;
  List<NormalizedBrowseItem> get chartContent =>
      chartItems.isNotEmpty ? chartItems : browse.charts;

  bool get hasBrowseContent =>
      browse.newTrending.isNotEmpty ||
      browse.charts.isNotEmpty ||
      browse.topPlaylists.isNotEmpty ||
      browse.newAlbums.isNotEmpty ||
      browse.browseDiscover.isNotEmpty ||
      trendingItems.isNotEmpty ||
      chartItems.isNotEmpty ||
      (discoverBrowse != null &&
          (discoverBrowse!.newTrending.isNotEmpty ||
              discoverBrowse!.charts.isNotEmpty ||
              discoverBrowse!.topPlaylists.isNotEmpty ||
              discoverBrowse!.newAlbums.isNotEmpty ||
              discoverBrowse!.browseDiscover.isNotEmpty));

  bool get hasPersonalizedContent =>
      personalized.recentlyPlayed.isNotEmpty ||
      personalized.recommendedForYou.isNotEmpty ||
      personalized.favoriteArtists.isNotEmpty ||
      personalized.userPlaylists.isNotEmpty;

  bool get hasContent => hasBrowseContent || hasPersonalizedContent;

  HomeState copyWith({
    HomeStatus? status,
    bool? isRefreshing,
    bool? isDiscoverLoading,
    String? selectedLanguage,
    bool clearSelectedLanguage = false,
    List<SupportedLanguage>? supportedLanguages,
    BrowseModules? browse,
    HomePersonalizedShelves? personalized,
    BrowseModules? discoverBrowse,
    bool clearDiscoverBrowse = false,
    List<NormalizedBrowseItem>? trendingItems,
    List<NormalizedBrowseItem>? chartItems,
    bool? isFromCache,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
    AppFailure? error,
    bool clearError = false,
    AppFailure? discoverError,
    bool clearDiscoverError = false,
  }) {
    return HomeState(
      status: status ?? this.status,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isDiscoverLoading: isDiscoverLoading ?? this.isDiscoverLoading,
      selectedLanguage: clearSelectedLanguage
          ? null
          : (selectedLanguage ?? this.selectedLanguage),
      supportedLanguages: supportedLanguages ?? this.supportedLanguages,
      browse: browse ?? this.browse,
      personalized: personalized ?? this.personalized,
      discoverBrowse: clearDiscoverBrowse
          ? null
          : (discoverBrowse ?? this.discoverBrowse),
      trendingItems: trendingItems ?? this.trendingItems,
      chartItems: chartItems ?? this.chartItems,
      isFromCache: isFromCache ?? this.isFromCache,
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
      error: clearError ? null : (error ?? this.error),
      discoverError: clearDiscoverError
          ? null
          : (discoverError ?? this.discoverError),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is HomeState &&
            other.status == status &&
            other.isRefreshing == isRefreshing &&
            other.isDiscoverLoading == isDiscoverLoading &&
            other.selectedLanguage == selectedLanguage &&
            listEquals(other.supportedLanguages, supportedLanguages) &&
            identical(other.browse, browse) &&
            identical(other.personalized, personalized) &&
            identical(other.discoverBrowse, discoverBrowse) &&
            listEquals(other.trendingItems, trendingItems) &&
            listEquals(other.chartItems, chartItems) &&
            other.isFromCache == isFromCache &&
            other.lastUpdatedAt == lastUpdatedAt &&
            other.error == error &&
            other.discoverError == discoverError);
  }

  @override
  int get hashCode => Object.hash(
    status,
    isRefreshing,
    isDiscoverLoading,
    selectedLanguage,
    Object.hashAll(supportedLanguages),
    browse,
    personalized,
    discoverBrowse,
    Object.hashAll(trendingItems),
    Object.hashAll(chartItems),
    isFromCache,
    lastUpdatedAt,
    error,
    discoverError,
  );
}

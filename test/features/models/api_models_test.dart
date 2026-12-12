import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:boycott_subscription/features/catalog/models/catalog_models.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/health/models/health_status.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _sampleSongJson() => <String, dynamic>{
  'id': 'jiosaavn:song:dRAtNrGk',
  'provider': 'jiosaavn',
  'provider_id': 'dRAtNrGk',
  'url_token': 'FDoqRTpCcFg',
  'title': 'Halla Bol',
  'artists': <Map<String, dynamic>>[
    <String, dynamic>{'id': '456323', 'name': 'Pritam'},
  ],
  'album': <String, dynamic>{
    'id': '1028145',
    'url_token': 'JBaojZeDNsI_',
    'title': 'Goal',
  },
  'duration_seconds': 305,
  'language': 'hindi',
  'release_year': '2007',
  'release_date': '2007-11-23',
  'label': 'T-Series',
  'artwork_url': 'https://c.saavncdn.com/123-500x500.jpg',
  'explicit': false,
  'has_lyrics': true,
  'supports_320kbps': true,
  'perma_url': 'https://www.jiosaavn.com/song/halla-bol/FDoqRTpCcFg',
};

void main() {
  group('Module 1 & 2 models (Health & Account Preferences)', () {
    test('HealthStatus parses healthy and degraded payloads', () {
      final ok = HealthStatus.fromJson(const <String, dynamic>{
        'status': 'ok',
        'database': 'connected',
      });
      expect(ok.isHealthy, isTrue);
      expect(ok.toJson()['database'], 'connected');

      final degraded = HealthStatus.fromJson(const <String, dynamic>{
        'status': 'error',
        'database': 'unreachable',
      });
      expect(degraded.isHealthy, isFalse);
    });

    test(
      'UserPreferences parses nested preferences, settings_data, notes, and round-trips',
      () {
        final prefs = UserPreferences.fromJson(<String, dynamic>{
          'preferences': <String, dynamic>{
            'display_name': 'Music Fan',
            'avatar_url': '',
            'preferred_languages': <String>['hindi', 'english'],
            'playback_quality': 'auto',
            'explicit_content_enabled': true,
            'theme': 'dark',
            'settings_data': <String, dynamic>{
              'smart_queue_enabled': true,
              'discovery_balance': 35,
              'silence_threshold_db': -45,
              'eq_bands': <int>[0, 2, -1, 1, 0],
              'default_volume': 0.85,
              'download_quality': '320',
            },
            'recommendation_notes': <String, dynamic>{
              'recent_searches': <String>['pritam'],
              'preferred_genres': <String>['bollywood'],
              'last_search_query': 'pritam',
            },
          },
        });

        expect(prefs.displayName, 'Music Fan');
        expect(prefs.avatarUrl, isNull);
        expect(prefs.preferredLanguages, <String>['hindi', 'english']);
        expect(prefs.playbackQuality, PlaybackQuality.auto);
        expect(prefs.theme, ThemePreference.dark);
        expect(prefs.settingsData?.discoveryBalance, 35);
        expect(prefs.settingsData?.eqBands, <int>[0, 2, -1, 1, 0]);
        expect(prefs.settingsData?.downloadQuality, PlaybackQuality.kbps320);
        expect(prefs.recommendationNotes?.recentSearches, <String>['pritam']);

        final roundTrip = UserPreferences.fromJson(prefs.toJson());
        expect(roundTrip.playbackQuality, PlaybackQuality.auto);
        expect(roundTrip.settingsData?.defaultVolume, 0.85);
      },
    );

    test(
      'UpdatePreferencesRequest omits unset fields and encodes enums cleanly',
      () {
        const request = UpdatePreferencesRequest(
          playbackQuality: PlaybackQuality.kbps320,
          theme: ThemePreference.system,
          settingsData: SettingsData(crossfadeSeconds: 5, skipSilence: true),
        );
        final json = request.toJson();
        expect(json['playback_quality'], '320');
        expect(json['theme'], 'system');
        expect(json['settings_data']['crossfade_seconds'], 5);
        expect(json.containsKey('preferred_languages'), isFalse);
      },
    );
  });

  group('Module 3, 4, 5 & 6 models (Home, Search, Catalog, Lyrics)', () {
    test(
      'NormalizedSong parses full schema, handles missing optional fields, and preserves extra',
      () {
        final full = NormalizedSong.fromJson(<String, dynamic>{
          ..._sampleSongJson(),
          'custom_backend_tag': 'verified',
        });
        expect(full.effectiveProviderId, 'dRAtNrGk');
        expect(full.artists.single.name, 'Pritam');
        expect(full.album?.title, 'Goal');
        expect(full.durationSeconds, 305);
        expect(full.extra['custom_backend_tag'], 'verified');
        expect(full.toJson()['custom_backend_tag'], 'verified');

        final minimal = NormalizedSong.fromJson(const <String, dynamic>{
          'id': 'abc',
          'title': 'Minimal',
        });
        expect(minimal.effectiveProviderId, 'abc');
        expect(minimal.artists, isEmpty);
        expect(minimal.album, isNull);

        expect(
          () => NormalizedSong.fromJson(const <String, dynamic>{}),
          throwsA(isA<UnexpectedFailure>()),
        );
      },
    );

    test(
      'HomeFeedResponse, SearchSuggestions, ArtistSongsPage, and TrackLyrics decode cleanly',
      () {
        final home = HomeFeedResponse.fromJson(<String, dynamic>{
          'language': 'hindi',
          'supported_languages': <Map<String, dynamic>>[
            <String, dynamic>{'code': 'hindi', 'label': 'Hindi'},
          ],
          'browse': <String, dynamic>{
            'language': 'hindi',
            'new_trending': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 't1',
                'type': 'song',
                'title': 'Trending 1',
              },
            ],
            'charts': <Map<String, dynamic>>[],
          },
          'personalized': <String, dynamic>{
            'recently_played': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 9,
                'played_at': '2026-01-01T10:00:00Z',
                'song': _sampleSongJson(),
              },
            ],
            'recommended_for_you': <Map<String, dynamic>>[
              <String, dynamic>{
                'song': _sampleSongJson(),
                'reason': 'Because you played Goal',
                'score': 8.4,
              },
            ],
            'recommended_label': 'Generated by Boycott Sub',
            'favorite_artists': <Map<String, dynamic>>[
              <String, dynamic>{'id': '456323', 'name': 'Pritam'},
            ],
            'user_playlists': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 3,
                'title': 'Late Night',
                'visibility': 'private',
                'track_count': 14,
              },
            ],
          },
        });
        expect(home.supportedLanguages.single.code, 'hindi');
        expect(home.browse.newTrending.single.displayTitle, 'Trending 1');
        expect(home.personalized.recentlyPlayed.single.song.title, 'Halla Bol');
        expect(home.personalized.recommendedForYou.single.score, 8.4);
        expect(home.personalized.favoriteArtists.single.name, 'Pritam');
        expect(
          home.personalized.userPlaylists.single.visibility,
          PlaylistVisibility.private,
        );

        final suggestions = SearchSuggestions.fromJson(const <String, dynamic>{
          'suggestions': <String, dynamic>{
            'songs': <Map<String, dynamic>>[
              <String, dynamic>{'id': 's1', 'title': 'Song One'},
            ],
            'albums': <Map<String, dynamic>>[],
            'artists': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'a1', 'name': 'Artist One'},
            ],
            'playlists': <Map<String, dynamic>>[],
          },
        });
        expect(suggestions.songs.single.displayTitle, 'Song One');
        expect(suggestions.artists.single.displayTitle, 'Artist One');
        expect(suggestions.isEmpty, isFalse);

        final artistPage = ArtistSongsPage.fromJson(<String, dynamic>{
          'artist_id': '456323',
          'page': 0,
          'total': 40,
          'songs': <Map<String, dynamic>>[_sampleSongJson()],
        });
        expect(artistPage.page, 0);
        expect(artistPage.hasMore, isTrue);

        final lyrics = TrackLyrics.fromJson(const <String, dynamic>{
          'lyrics': <String, dynamic>{
            'song_id': 'dRAtNrGk',
            'title': 'Halla Bol',
            'source': 'LRCLIB',
            'synced': true,
            'instrumental': false,
            'plain_lyrics': 'Halla Bol',
            'synced_lyrics': '[00:12.50] Halla Bol',
            'lines': <Map<String, dynamic>>[
              <String, dynamic>{
                'time_ms': 12500,
                'timestamp': '[00:12.50]',
                'text': 'Halla Bol',
              },
            ],
            'download_format': 'lrc',
          },
        });
        expect(lyrics.synced, isTrue);
        expect(lyrics.lines.single.timeMs, 12500);
        expect(lyrics.downloadFormat, 'lrc');
      },
    );

    test('PaginatedResponse handles search 1-indexed pagination', () {
      final page = PaginatedResponse<NormalizedSong>.fromJson(<String, dynamic>{
        'query': 'halla',
        'page': 1,
        'page_size': 20,
        'total': 25,
        'results': <Map<String, dynamic>>[_sampleSongJson()],
      }, NormalizedSong.fromJson);

      expect(page.items, hasLength(1));
      expect(page.hasMore, isTrue);
    });
  });

  group(
    'Module 7–13 models (Playback, Downloads, Library, Playlists, History, Recos, Analytics)',
    () {
      test(
        'PlaybackResolution & PlaybackTelemetryResponse handle both event and privacy skip',
        () {
          final playback = PlaybackResolution.fromJson(<String, dynamic>{
            'playback': <String, dynamic>{
              'provider': 'jiosaavn',
              'provider_id': 'dRAtNrGk',
              'stream_url':
                  '/api/playback/stream/dRAtNrGk/?quality=320&st=signed_tok',
              'available_qualities': <String>['96', '160', '320'],
              'selected_quality': '320',
              'codec': 'aac-lc',
              'container': 'm4a',
              'is_preview': false,
              'duration_seconds': 305,
              'song': _sampleSongJson(),
            },
          });
          expect(playback.streamUrl, contains('st=signed_tok'));
          expect(playback.song?.title, 'Halla Bol');

          final recorded = PlaybackTelemetryResponse.fromJson(
            const <String, dynamic>{
              'event': <String, dynamic>{
                'id': 42,
                'session_id': 'sess-1',
                'played_seconds': 35,
                'last_position_seconds': 35,
                'completed': false,
                'skipped': false,
                'qualified': true,
              },
            },
          );
          expect(recorded.recorded, isTrue);
          expect(recorded.event?.qualified, isTrue);

          final skippedPrivacy = PlaybackTelemetryResponse.fromJson(
            const <String, dynamic>{
              'recorded': false,
              'reason': 'privacy_setting',
            },
          );
          expect(skippedPrivacy.recorded, isFalse);
          expect(skippedPrivacy.reason, 'privacy_setting');
        },
      );

      test(
        'ServerDownloadRecord & DownloadResolveResponse parse dates and enums',
        () {
          final resolve = DownloadResolveResponse.fromJson(<String, dynamic>{
            'permitted': true,
            'song': _sampleSongJson(),
            'available_qualities': <String>['160', '320'],
            'recommended_quality': '320',
            'selected_quality': '320',
            'container': 'm4a',
            'codec': 'aac-lc',
          });
          expect(resolve.permitted, isTrue);
          expect(resolve.selectedQuality, '320');

          final serverList = ServerDownloadsListResponse.fromJson(
            <String, dynamic>{
              'downloads_enabled': true,
              'total_size_bytes': 7420912,
              'results': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 5,
                  'status': 'completed',
                  'actual_quality': '320',
                  'container': 'm4a',
                  'codec': 'aac-lc',
                  'base_filename': 'Halla Bol',
                  'lyrics_ext': 'lrc',
                  'file_size_bytes': 7420912,
                  'created_at': '2026-03-01T12:00:00Z',
                  'completed_at': '2026-03-01T12:00:04Z',
                  'song': _sampleSongJson(),
                },
              ],
            },
          );
          expect(serverList.downloadsEnabled, isTrue);
          expect(serverList.results.single.status, DownloadStatus.completed);
          expect(serverList.results.single.createdAt?.year, 2026);
        },
      );

      test(
        'Library, Playlists, History, Recommendations, and Analytics models decode',
        () {
          final overview = LibraryOverviewResponse.fromJson(<String, dynamic>{
            'favorites': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'created_at': '2026-02-01T00:00:00Z',
                'song': _sampleSongJson(),
              },
            ],
            'albums': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 2,
                'created_at': '2026-02-01T00:00:00Z',
                'album': <String, dynamic>{'id': '1028145', 'title': 'Goal'},
              },
            ],
            'artists': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 3,
                'created_at': '2026-02-01T00:00:00Z',
                'artist': <String, dynamic>{'id': '456323', 'name': 'Pritam'},
              },
            ],
            'provider_playlists': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 4,
                'created_at': '2026-02-01T00:00:00Z',
                'playlist': <String, dynamic>{'id': 'pl1', 'title': 'Top 50'},
              },
            ],
          });
          expect(overview.favorites.single.song.title, 'Halla Bol');
          expect(overview.albums.single.album.title, 'Goal');
          expect(overview.artists.single.artist.name, 'Pritam');
          expect(overview.providerPlaylists.single.playlist.title, 'Top 50');

          final playlist = UserPlaylist.fromJson(<String, dynamic>{
            'playlist': <String, dynamic>{
              'id': 11,
              'title': 'Roadtrip',
              'visibility': 'public',
              'track_count': 1,
              'tracks': <Map<String, dynamic>>[
                <String, dynamic>{
                  'track_id': 99,
                  'position': 0,
                  'added_at': '2026-02-01T08:30:00Z',
                  'song': _sampleSongJson(),
                },
              ],
            },
          });
          expect(playlist.visibility, PlaylistVisibility.public);
          expect(playlist.tracks?.single.trackId, 99);

          final history = RecentlyPlayedResponse.fromJson(<String, dynamic>{
            'results': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 101,
                'played_at': '2026-02-02T09:00:00Z',
                'played_seconds': 180,
                'completed': true,
                'source_context': 'home',
                'song': _sampleSongJson(),
              },
            ],
          });
          expect(history.results.single.completed, isTrue);

          const similarQuery = SimilarTracksQuery(
            limit: 12,
            exclude: <String>['s1', 's2'],
            languages: <String>['hindi'],
            discoveryBalance: 40,
            excludeRecent: true,
            explicit: false,
          );
          expect(similarQuery.toQueryParameters()['exclude'], 's1,s2');
          expect(similarQuery.toQueryParameters()['discovery_balance'], 40);

          final analytics = AnalyticsSummary.fromJson(const <String, dynamic>{
            'summary': <String, dynamic>{
              'qualified_plays': 64,
              'listening_minutes': 218.5,
              'favorites_count': 19,
              'saved_albums_count': 4,
              'followed_artists_count': 7,
              'top_languages': <Map<String, dynamic>>[
                <String, dynamic>{'language': 'hindi', 'plays': 51},
              ],
              'top_artists': <Map<String, dynamic>>[
                <String, dynamic>{'name': 'Pritam', 'plays': 18},
              ],
            },
          });
          expect(analytics.listeningMinutes, 218.5);
          expect(analytics.topArtists.single.name, 'Pritam');
        },
      );
    },
  );
}

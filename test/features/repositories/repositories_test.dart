import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/playlists/repositories/playlists_repository.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture,
    );

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);

  final _Handler _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

Map<String, dynamic> _songMap([String id = 'dRAtNrGk']) => <String, dynamic>{
  'id': 'jiosaavn:song:$id',
  'provider': 'jiosaavn',
  'provider_id': id,
  'title': 'Halla Bol',
};

void main() {
  late AppConfig config;
  late InMemoryAccessTokenStore tokenStore;
  late InMemoryAuthCredentialStorage credentialStorage;

  ApiClient buildClient(_MockAdapter adapter) {
    return ApiClient(
      config: config,
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.android),
      accessTokenStore: tokenStore,
      credentialStorage: credentialStorage,
      httpClientAdapter: adapter,
    );
  }

  setUp(() async {
    config = AppConfig.validated(
      environmentRaw: 'development',
      apiBaseUrlRaw: 'https://api.boycottsub.example',
      enableHttpLogging: false,
    );
    tokenStore = InMemoryAccessTokenStore()..writeAccessToken('jwt-access-1');
    credentialStorage = InMemoryAuthCredentialStorage();
    await credentialStorage.writeRefreshCredential('refresh-1');
  });

  group('Health & Account repositories', () {
    test('HealthRepository calls /api/health/ unauthenticated', () async {
      final adapter = _MockAdapter((options, _, _) async {
        expect(options.method, 'GET');
        expect(options.uri.path, '/api/health/');
        expect(options.headers.containsKey('Authorization'), isFalse);
        return _json(<String, dynamic>{
          'status': 'ok',
          'database': 'connected',
        });
      });
      final client = buildClient(adapter);
      final repo = BackendHealthRepository(apiClient: client);

      final result = await repo.checkHealth();
      expect(result.isHealthy, isTrue);
      client.close();
    });

    test(
      'AccountRepository delegates profile/preferences/support and clears local session on delete',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          switch ('${options.method} ${options.uri.path}') {
            case 'GET /api/auth/me/':
              return _json(<String, dynamic>{
                'user': <String, dynamic>{'id': 5, 'email': 'u@example.com'},
              });
            case 'GET /api/auth/preferences/':
              return _json(<String, dynamic>{
                'preferences': <String, dynamic>{
                  'preferred_languages': <String>['hindi'],
                  'playback_quality': 'auto',
                  'theme': 'dark',
                },
              });
            case 'PATCH /api/auth/preferences/':
              expect(options.data['playback_quality'], '320');
              return _json(<String, dynamic>{
                'preferences': <String, dynamic>{
                  'preferred_languages': <String>['hindi'],
                  'playback_quality': '320',
                  'theme': 'dark',
                },
              });
            case 'POST /api/auth/preferences/reset/':
              return _json(<String, dynamic>{
                'preferences': <String, dynamic>{
                  'preferred_languages': <String>['hindi', 'english'],
                  'playback_quality': 'auto',
                  'theme': 'dark',
                },
              });
            case 'POST /api/auth/support/report/':
              expect(options.data['category'], 'bug');
              return _json(<String, dynamic>{
                'submitted': true,
                'reference_id': 'BS-1234',
              }, statusCode: 201);
            case 'DELETE /api/auth/me/':
              expect(options.data['password'], 'secret123');
              return _json(<String, dynamic>{'deleted': true});
            default:
              fail('Unexpected call: ${options.method} ${options.uri}');
          }
        });

        final client = buildClient(adapter);
        final repo = BackendAccountRepository(
          apiClient: client,
          authApiService: AuthApiService(apiClient: client),
        );

        final me = await repo.getMe();
        expect(me.email, 'u@example.com');

        final prefs = await repo.getPreferences();
        expect(prefs.playbackQuality, PlaybackQuality.auto);

        final updated = await repo.updatePreferences(
          const UpdatePreferencesRequest(
            playbackQuality: PlaybackQuality.kbps320,
          ),
        );
        expect(updated.playbackQuality, PlaybackQuality.kbps320);

        final reset = await repo.resetPreferences();
        expect(reset.preferredLanguages, contains('english'));

        final report = await repo.submitSupportReport(
          const SupportReportRequest(
            category: SupportReportCategory.bug,
            subject: 'Sync issue',
            message: 'Detailed description over 10 chars',
          ),
        );
        expect(report.submitted, isTrue);
        expect(report.referenceId, 'BS-1234');

        final del = await repo.deleteAccount(password: 'secret123');
        expect(del.deleted, isTrue);
        expect(tokenStore.readAccessToken(), isNull);
        expect(await credentialStorage.readRefreshCredential(), isNull);
        client.close();
      },
    );
  });

  group('Home, Search, Catalog & Lyrics repositories', () {
    test(
      'Home, Search, Catalog preserve trailing slashes and query params',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          final path = options.uri.path;
          if (path == '/api/home/') {
            expect(options.uri.queryParameters['language'], 'tamil');
            return _json(<String, dynamic>{
              'language': 'tamil',
              'supported_languages': <Map<String, dynamic>>[],
              'browse': <String, dynamic>{},
              'personalized': <String, dynamic>{},
            });
          }
          if (path == '/api/discover/trending/') {
            return _json(<String, dynamic>{
              'language': 'hindi',
              'results': <Map<String, dynamic>>[
                <String, dynamic>{'id': '1', 'title': 'Hit'},
              ],
            });
          }
          if (path == '/api/search/suggestions/') {
            return _json(<String, dynamic>{
              'suggestions': <String, dynamic>{
                'songs': <Map<String, dynamic>>[
                  <String, dynamic>{'id': 's1', 'title': 'Suggested'},
                ],
              },
            });
          }
          if (path == '/api/search/songs/') {
            expect(options.uri.queryParameters, <String, String>{
              'q': 'arijit',
              'page': '2',
              'page_size': '10',
            });
            return _json(<String, dynamic>{
              'query': 'arijit',
              'page': 2,
              'page_size': 10,
              'total': 30,
              'results': <Map<String, dynamic>>[_songMap()],
            });
          }
          if (path == '/api/search/albums/') {
            return _json(<String, dynamic>{
              'query': 'goal',
              'page': 1,
              'page_size': 20,
              'total': 1,
              'results': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'alb1', 'title': 'Goal'},
              ],
            });
          }
          if (path == '/api/artists/456323/songs/') {
            expect(options.uri.queryParameters['page'], '0');
            return _json(<String, dynamic>{
              'artist_id': '456323',
              'page': 0,
              'total': 25,
              'songs': <Map<String, dynamic>>[_songMap()],
            });
          }
          if (path == '/api/provider-playlists/pl_tok/') {
            expect(options.uri.queryParameters, <String, String>{
              'p': '1',
              'n': '100',
              'full': 'true',
            });
            return _json(<String, dynamic>{
              'playlist': <String, dynamic>{
                'id': 'pl_tok',
                'title': 'Top Hits',
                'songs': <Map<String, dynamic>>[_songMap()],
              },
            });
          }
          fail('Unexpected path: ${options.uri}');
        });

        final client = buildClient(adapter);
        final home = BackendHomeRepository(apiClient: client);
        final search = BackendSearchRepository(apiClient: client);
        final catalog = BackendCatalogRepository(apiClient: client);

        expect((await home.getHomeFeed(language: 'tamil')).language, 'tamil');
        expect((await home.getTrending()).results.single.displayTitle, 'Hit');
        expect(
          (await search.getSuggestions(
            query: 'arijit',
          )).songs.single.displayTitle,
          'Suggested',
        );

        final songsPage = await search.searchSongs(
          query: 'arijit',
          page: 2,
          pageSize: 10,
        );
        expect(songsPage.items.single.title, 'Halla Bol');
        expect(songsPage.hasMore, isTrue);

        final albumsByType = await search.searchByType(
          entityType: SearchEntityType.albums,
          query: 'goal',
        );
        expect(albumsByType.items.single.displayTitle, 'Goal');

        final artistPage = await catalog.getArtistSongs('456323', page: 0);
        expect(artistPage.page, 0);
        expect(artistPage.hasMore, isTrue);

        final pl = await catalog.getProviderPlaylistDetail(
          'pl_tok',
          pageSize: 100,
          full: true,
        );
        expect(pl.songs.single.effectiveProviderId, 'dRAtNrGk');

        await expectLater(
          () => search.searchSongs(query: '   '),
          throwsA(isA<ValidationFailure>()),
        );
        client.close();
      },
    );

    test(
      'LyricsRepository parses JSON lyrics, attachment filename, and 404 LYRICS_NOT_FOUND',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/songs/dRAtNrGk/lyrics/') {
            return _json(<String, dynamic>{
              'lyrics': <String, dynamic>{
                'song_id': 'dRAtNrGk',
                'synced': true,
                'plain_lyrics': 'Halla Bol',
                'download_format': 'lrc',
              },
            });
          }
          if (options.uri.path == '/api/songs/dRAtNrGk/lyrics/download/') {
            return ResponseBody.fromString(
              '[00:12.50] Halla Bol',
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[
                  'text/plain; charset=utf-8',
                ],
                'content-disposition': <String>[
                  'attachment; filename="Halla Bol.lrc"',
                ],
              },
            );
          }
          if (options.uri.path == '/api/songs/missing/lyrics/download/') {
            return ResponseBody.fromString(
              jsonEncode(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': ApiErrorCodes.lyricsNotFound,
                  'message': 'No lyrics found.',
                },
              }),
              404,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[Headers.jsonContentType],
              },
            );
          }
          fail('Unexpected path: ${options.uri}');
        });

        final client = buildClient(adapter);
        final repo = BackendLyricsRepository(apiClient: client);

        final trackLyrics = await repo.getSongLyrics('dRAtNrGk');
        expect(trackLyrics.synced, isTrue);

        final file = await repo.downloadSongLyrics('dRAtNrGk');
        expect(file.filename, 'Halla Bol.lrc');
        expect(file.format, 'lrc');
        expect(file.content, contains('[00:12.50] Halla Bol'));

        await expectLater(
          () => repo.downloadSongLyrics('missing'),
          throwsA(
            isA<NotFoundFailure>().having(
              (f) => f.code,
              'code',
              ApiErrorCodes.lyricsNotFound,
            ),
          ),
        );
        client.close();
      },
    );
  });

  group('Playback, Downloads & Error Mapping', () {
    test(
      'PlaybackRepository preserves signed ?st= URL verbatim and supports Range 206 + telemetry',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.method == 'POST' &&
              options.uri.path == '/api/playback/resolve/') {
            return _json(<String, dynamic>{
              'playback': <String, dynamic>{
                'provider': 'jiosaavn',
                'provider_id': 'dRAtNrGk',
                'stream_url':
                    '/api/playback/stream/dRAtNrGk/?quality=320&st=signed.ticket.abc',
                'selected_quality': '320',
                'container': 'm4a',
                'codec': 'aac-lc',
              },
            });
          }
          if (options.method == 'GET' &&
              options.uri.path == '/api/playback/stream/dRAtNrGk/') {
            expect(options.uri.queryParameters['quality'], '320');
            expect(options.uri.queryParameters['st'], 'signed.ticket.abc');
            expect(options.headers['Range'], 'bytes=0-3');
            expect(options.headers.containsKey('Authorization'), isFalse);
            return ResponseBody.fromBytes(
              <int>[1, 2, 3, 4],
              206,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['audio/mp4'],
                'content-range': <String>['bytes 0-3/100'],
                'content-length': <String>['4'],
              },
            );
          }
          if (options.method == 'POST' &&
              options.uri.path == '/api/playback/events/') {
            return _json(<String, dynamic>{
              'recorded': false,
              'reason': 'privacy_setting',
            });
          }
          fail('Unexpected: ${options.method} ${options.uri}');
        });

        final client = buildClient(adapter);
        final repo = BackendPlaybackRepository(apiClient: client);

        final resolution = await repo.resolveStream(
          const PlaybackResolveRequest(
            providerId: 'dRAtNrGk',
            quality: PlaybackQuality.kbps320,
            mode: PlaybackResolveMode.play,
          ),
        );
        expect(
          resolution.resolvedStreamUri.toString(),
          'https://api.boycottsub.example/api/playback/stream/dRAtNrGk/?quality=320&st=signed.ticket.abc',
        );

        final chunk = await repo.fetchResolvedStream(
          resolution,
          rangeHeader: 'bytes=0-3',
        );
        expect(chunk.statusCode, 206);
        expect(chunk.bytes, <int>[1, 2, 3, 4]);
        expect(chunk.contentRange, 'bytes 0-3/100');

        final telemetry = await repo.recordEvent(
          const PlaybackTelemetryRequest(
            sessionId: 'sess-1',
            providerId: 'dRAtNrGk',
            playedSeconds: 20,
            positionSeconds: 20,
            completed: false,
            skipped: false,
          ),
        );
        expect(telemetry.recorded, isFalse);
        expect(telemetry.reason, 'privacy_setting');
        client.close();
      },
    );

    test(
      'DownloadsRepository handles resolve 403, binary M4A fetch, server CRUD, and network timeouts',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            if (options.data['provider_id'] == 'blocked') {
              return _json(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': ApiErrorCodes.downloadNotPermitted,
                  'message': 'Disabled by server',
                },
              }, statusCode: 403);
            }
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
            });
          }
          if (options.uri.path == '/api/downloads/direct/dRAtNrGk/') {
            return ResponseBody.fromBytes(
              <int>[9, 8, 7],
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['audio/mp4'],
                'content-disposition': <String>[
                  'attachment; filename="Halla Bol.m4a"',
                ],
                'content-length': <String>['3'],
              },
            );
          }
          if (options.method == 'GET' &&
              options.uri.path == '/api/downloads/') {
            return _json(<String, dynamic>{
              'downloads_enabled': true,
              'total_size_bytes': 1024,
              'results': <Map<String, dynamic>>[
                <String, dynamic>{'id': 5, 'status': 'completed'},
              ],
            });
          }
          if (options.method == 'PATCH' &&
              options.uri.path == '/api/downloads/5/') {
            expect(options.data['name'], 'Renamed');
            return _json(<String, dynamic>{'base_filename': 'Renamed'});
          }
          if (options.method == 'GET' &&
              options.uri.path == '/api/downloads/5/status/') {
            return _json(<String, dynamic>{
              'download': <String, dynamic>{'id': 5, 'status': 'downloading'},
            });
          }
          if (options.uri.path == '/api/downloads/999/status/') {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.receiveTimeout,
            );
          }
          fail('Unexpected: ${options.method} ${options.uri}');
        });

        final client = buildClient(adapter);
        final repo = BackendDownloadsRepository(apiClient: client);

        await expectLater(
          () => repo.resolveDownload(
            const DownloadResolveRequest(providerId: 'blocked'),
          ),
          throwsA(
            isA<AuthorizationFailure>().having(
              (f) => f.code,
              'code',
              ApiErrorCodes.downloadNotPermitted,
            ),
          ),
        );

        final file = await repo.downloadDirectAudio(
          'dRAtNrGk',
          quality: PlaybackQuality.kbps320,
        );
        expect(file.filename, 'Halla Bol.m4a');
        expect(file.bytes, <int>[9, 8, 7]);

        final list = await repo.listServerDownloads();
        expect(list.results.single.id, 5);

        final status = await repo.getServerDownloadStatus(5);
        expect(status.status, DownloadStatus.downloading);

        final renamed = await repo.renameServerDownload(5, name: 'Renamed');
        expect(renamed.baseFilename, 'Renamed');

        await expectLater(
          () => repo.getServerDownloadStatus(999),
          throwsA(isA<NetworkFailure>().having((f) => f.isTimeout, 't', true)),
        );
        client.close();
      },
    );
  });

  group(
    'Library, Playlists, History, Recommendations & Analytics repositories',
    () {
      test(
        'all remaining endpoints route cleanly with expected methods & params',
        () async {
          final adapter = _MockAdapter((options, _, _) async {
            final key = '${options.method} ${options.uri.path}';
            switch (key) {
              case 'POST /api/library/favorites/':
                return _json(<String, dynamic>{
                  'favorite': <String, dynamic>{'id': 1, 'song': _songMap()},
                  'already_saved': false,
                }, statusCode: 201);
              case 'DELETE /api/library/albums/alb1/':
                return _json(<String, dynamic>{'deleted': true});
              case 'POST /api/playlists/':
                return _json(<String, dynamic>{
                  'playlist': <String, dynamic>{
                    'id': 8,
                    'title': 'Gym',
                    'visibility': 'private',
                  },
                }, statusCode: 201);
              case 'POST /api/playlists/8/tracks/':
                return _json(<String, dynamic>{
                  'added_count': 1,
                  'playlist': <String, dynamic>{'id': 8, 'title': 'Gym'},
                }, statusCode: 201);
              case 'PATCH /api/playlists/8/tracks/reorder/':
                expect(options.data['track_ids'], <int>[2, 1]);
                return _json(<String, dynamic>{
                  'playlist': <String, dynamic>{'id': 8, 'title': 'Gym'},
                });
              case 'DELETE /api/history/':
                return _json(<String, dynamic>{
                  'cleared': true,
                  'deleted_count': 12,
                });
              case 'DELETE /api/recommendations/feedback/':
                expect(options.uri.queryParameters['provider_id'], 'dRAtNrGk');
                return _json(<String, dynamic>{
                  'dismissed_ids': <String>[],
                  'deleted': true,
                });
              case 'GET /api/recommendations/similar/dRAtNrGk/':
                expect(options.uri.queryParameters['limit'], '6');
                expect(
                  options.uri.queryParameters['languages'],
                  'hindi,punjabi',
                );
                return _json(<String, dynamic>{
                  'label': 'Smart Queue · Boycott Music',
                  'results': <Map<String, dynamic>>[_songMap('next1')],
                });
              case 'GET /api/analytics/summary/':
                return _json(<String, dynamic>{
                  'summary': <String, dynamic>{
                    'qualified_plays': 10,
                    'listening_minutes': 35.0,
                    'favorites_count': 2,
                    'saved_albums_count': 1,
                    'followed_artists_count': 1,
                  },
                });
              default:
                fail('Unexpected: $key');
            }
          });

          final client = buildClient(adapter);
          final library = BackendLibraryRepository(apiClient: client);
          final playlists = BackendPlaylistsRepository(apiClient: client);
          final history = BackendHistoryRepository(apiClient: client);
          final recos = BackendRecommendationsRepository(apiClient: client);
          final analytics = BackendAnalyticsRepository(apiClient: client);

          final favSave = await library.saveFavorite(
            const SaveFavoriteRequest.byProviderId('dRAtNrGk'),
          );
          expect(favSave.alreadySaved, isFalse);
          expect(favSave.item.song.title, 'Halla Bol');
          expect((await library.removeAlbum('alb1')).deleted, isTrue);

          final createdPl = await playlists.createPlaylist(
            const CreatePlaylistRequest(title: 'Gym'),
          );
          expect(createdPl.id, 8);
          final added = await playlists.addTracks(
            8,
            const AddPlaylistTracksRequest.providerId('dRAtNrGk'),
          );
          expect(added.addedCount, 1);
          await playlists.reorderTracks(
            8,
            const ReorderPlaylistTracksRequest(trackIds: <int>[2, 1]),
          );

          final cleared = await history.clearHistory();
          expect(cleared.deletedCount, 12);

          final deletedFeedback = await recos.deleteFeedback('dRAtNrGk');
          expect(deletedFeedback.deleted, isTrue);

          final similar = await recos.getSimilarTracks(
            'dRAtNrGk',
            query: const SimilarTracksQuery(
              limit: 6,
              languages: <String>['hindi', 'punjabi'],
            ),
          );
          expect(similar.results.single.effectiveProviderId, 'next1');

          final summary = await analytics.getSummary();
          expect(summary.qualifiedPlays, 10);
          client.close();
        },
      );
    },
  );
}

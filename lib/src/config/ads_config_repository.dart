import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ads_logger.dart';
import 'ads_config.dart';

/// Where the active config came from.
enum AdsConfigSource { remote, cache, fallback }

/// Stores the last good remote config.
abstract interface class AdsConfigCache {
  Future<String?> read(String url);

  Future<void> write(String url, String json);
}

/// The default [AdsConfigCache].
class SharedPreferencesAdsConfigCache implements AdsConfigCache {
  static const _prefix = 'ads_integration.config.';

  @override
  Future<String?> read(String url) =>
      SharedPreferencesAsync().getString('$_prefix$url');

  @override
  Future<void> write(String url, String json) =>
      SharedPreferencesAsync().setString('$_prefix$url', json);
}

/// A config together with its origin.
class LoadedAdsConfig {
  const LoadedAdsConfig(this.config, this.source);

  final AdsConfig config;
  final AdsConfigSource source;
}

/// Loads the config: remote first, then the cache, then the bundled fallback.
class AdsConfigRepository {
  AdsConfigRepository({
    required this.cache,
    required this.logger,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final AdsConfigCache cache;
  final AdsLogger logger;
  final http.Client Function() _clientFactory;

  Future<LoadedAdsConfig?> load({
    required String url,
    required Duration timeout,
    required int attempts,
    String? fallbackJson,
  }) async {
    final remote = await _fetch(url, timeout, attempts);
    if (remote != null) return remote;

    try {
      final cached = await cache.read(url).timeout(const Duration(seconds: 3));
      final parsed = _tryParse(cached, AdsConfigSource.cache);
      if (parsed != null) return parsed;
    } catch (e) {
      logger('Could not read the cached config: $e');
    }

    return _tryParse(fallbackJson, AdsConfigSource.fallback);
  }

  Future<LoadedAdsConfig?> _fetch(
    String url,
    Duration timeout,
    int attempts,
  ) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      logger('Invalid config URL: "$url"');
      return null;
    }

    for (var attempt = 1; attempt <= attempts; attempt++) {
      final client = _clientFactory();
      try {
        final response = await client
            .get(uri, headers: const {'Cache-Control': 'no-cache'})
            .timeout(timeout);
        if (response.statusCode == 200) {
          // Decode the bytes as UTF-8 whatever charset the server declares.
          final body = utf8.decode(response.bodyBytes);
          final config = AdsConfig.parse(body);
          unawaited(
            cache.write(url, body).catchError((Object e) {
              logger('Could not cache the config: $e');
            }),
          );
          return LoadedAdsConfig(config, AdsConfigSource.remote);
        }
        logger('Config request returned HTTP ${response.statusCode}.');
        // Client errors such as 404 will not fix themselves on retry.
        final code = response.statusCode;
        if (code >= 400 && code < 500 && code != 408 && code != 429) break;
      } on FormatException catch (e) {
        logger('The remote config is not valid: ${e.message}');
        break;
      } catch (e) {
        logger('Config request $attempt/$attempts failed: $e');
      } finally {
        client.close();
      }
    }
    return null;
  }

  LoadedAdsConfig? _tryParse(String? json, AdsConfigSource source) {
    if (json == null || json.trim().isEmpty) return null;
    try {
      return LoadedAdsConfig(AdsConfig.parse(json), source);
    } on FormatException catch (e) {
      logger('The ${source.name} config is not valid: ${e.message}');
      return null;
    }
  }
}

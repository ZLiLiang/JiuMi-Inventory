import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/release_source.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';

/// GitHub Releases API implementation of [ReleaseSource] for
/// `ZLiLiang/JiuMi-Inventory`.
class GitHubReleaseSource implements ReleaseSource {
  GitHubReleaseSource({
    this.owner = defaultOwner,
    this.repo = defaultRepo,
    Uri? apiBaseUri,
    HttpClient Function()? httpClientFactory,
    this.timeout = const Duration(seconds: 15),
  })  : apiBaseUri = apiBaseUri ?? Uri.parse(defaultApiBaseUrl),
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  static const String defaultOwner = 'ZLiLiang';
  static const String defaultRepo = 'JiuMi-Inventory';
  static const String defaultApiBaseUrl = 'https://api.github.com';
  static const String userAgent = 'JiuMi-Inventory';

  final String owner;
  final String repo;
  final Uri apiBaseUri;
  final HttpClient Function() _httpClientFactory;
  final Duration timeout;

  @override
  Uri get fallbackReleasePageUrl =>
      Uri.parse('https://github.com/$owner/$repo/releases/latest');

  @override
  Future<ReleaseInfo?> fetchLatestRelease() async {
    final uri = apiBaseUri.resolve(
      '/repos/$owner/$repo/releases?per_page=20',
    );
    final client = _httpClientFactory();
    client.connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      final response = await request.close().timeout(timeout);
      final body = await utf8.decoder.bind(response).join().timeout(timeout);

      if (response.statusCode != HttpStatus.ok) {
        throw UpdateException(
          UpdateErrorCode.httpError,
          statusCode: response.statusCode,
          detail: 'HTTP ${response.statusCode}',
        );
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException catch (e) {
        throw UpdateException(
          UpdateErrorCode.invalidResponse,
          detail: e.message,
        );
      }

      final List<dynamic> entries;
      if (decoded is List<dynamic>) {
        entries = decoded;
      } else if (decoded is Map<String, dynamic>) {
        entries = [decoded];
      } else {
        throw const UpdateException(
          UpdateErrorCode.invalidResponse,
          detail: 'Unexpected JSON payload type',
        );
      }

      ReleaseInfo? best;
      for (final raw in entries) {
        final parsed = _parseRelease(raw);
        if (parsed == null) continue;
        if (best == null || parsed.version > best.version) {
          best = parsed;
        }
      }
      return best;
    } on UpdateException {
      rethrow;
    } on TimeoutException catch (e) {
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: e.message ?? 'Request timed out',
      );
    } on SocketException catch (e) {
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: e.message,
      );
    } on HttpException catch (e) {
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: e.message,
      );
    } on HandshakeException catch (e) {
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: e.message,
      );
    } finally {
      client.close(force: true);
    }
  }

  ReleaseInfo? _parseRelease(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw['draft'] == true || raw['prerelease'] == true) {
      return null;
    }

    final tagName = raw['tag_name'];
    if (tagName is! String || tagName.trim().isEmpty) {
      return null;
    }
    final version = SemanticVersion.tryParse(tagName);
    if (version == null) {
      return null;
    }

    final htmlUrlRaw = raw['html_url'];
    final releasePageUrl = (htmlUrlRaw is String && htmlUrlRaw.trim().isNotEmpty)
        ? Uri.tryParse(htmlUrlRaw.trim()) ?? fallbackReleasePageUrl
        : fallbackReleasePageUrl;

    final bodyRaw = raw['body'];
    final releaseNotes = bodyRaw is String ? bodyRaw.trim() : '';

    final publishedRaw = raw['published_at'];
    final publishedAtUtc = publishedRaw is String
        ? DateTime.tryParse(publishedRaw)?.toUtc()
        : null;

    final assetsRaw = raw['assets'];
    final assets = <ReleaseAsset>[];
    if (assetsRaw is List<dynamic>) {
      for (final item in assetsRaw) {
        if (item is! Map<String, dynamic>) continue;
        final name = item['name'];
        final downloadUrlRaw = item['browser_download_url'];
        final size = item['size'];
        if (name is! String ||
            name.isEmpty ||
            downloadUrlRaw is! String ||
            downloadUrlRaw.isEmpty) {
          continue;
        }
        final downloadUri = Uri.tryParse(downloadUrlRaw);
        if (downloadUri == null) continue;
        assets.add(
          ReleaseAsset(
            name: name,
            downloadUrl: downloadUri,
            sizeBytes: size is int ? size : 0,
          ),
        );
      }
    }

    return ReleaseInfo(
      version: version,
      tagName: tagName.trim(),
      releaseNotes: releaseNotes,
      publishedAtUtc: publishedAtUtc,
      releasePageUrl: releasePageUrl,
      assets: List.unmodifiable(assets),
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';

void main() {
  group('GitHubReleaseSource', () {
    test('ignores draft and prerelease entries and picks the highest stable release', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      String? seenPath;
      String? seenAccept;
      server.listen((request) async {
        seenPath = request.uri.path;
        seenAccept = request.headers.value(HttpHeaders.acceptHeader);
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode([
              {
                'tag_name': 'v2.0.0',
                'draft': true,
                'prerelease': false,
                'body': 'Draft release',
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v2.0.0',
                'published_at': '2026-12-26T00:00:00Z',
                'assets': [],
              },
              {
                'tag_name': 'v1.5.0-rc.1',
                'draft': false,
                'prerelease': true,
                'body': 'Prerelease',
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.5.0-rc.1',
                'published_at': '2026-12-25T00:00:00Z',
                'assets': [],
              },
              {
                'tag_name': 'v1.3.0',
                'draft': false,
                'prerelease': false,
                'body': 'Stable 1.3.0 notes',
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
                'published_at': '2026-12-24T08:00:00Z',
                'assets': [
                  {
                    'name': 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
                    'browser_download_url':
                        'https://github.com/ZLiLiang/JiuMi-Inventory/releases/download/v1.3.0/JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
                    'size': 26214400,
                  },
                ],
              },
              {
                'tag_name': 'v1.4.2',
                'draft': false,
                'prerelease': false,
                'body': 'Stable 1.4.2 notes',
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.4.2',
                'published_at': '2026-12-24T12:00:00Z',
                'assets': [
                  {
                    'name': 'JiuMi-Inventory-v1.4.2-windows-x64-setup.exe',
                    'browser_download_url':
                        'https://github.com/ZLiLiang/JiuMi-Inventory/releases/download/v1.4.2/JiuMi-Inventory-v1.4.2-windows-x64-setup.exe',
                    'size': 27262976,
                  },
                ],
              },
            ]),
          );
        await request.response.close();
      });

      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );
      final release = await source.fetchLatestRelease();

      expect(seenPath, '/repos/ZLiLiang/JiuMi-Inventory/releases');
      expect(seenAccept, 'application/vnd.github+json');
      expect(release, isNotNull);
      expect(release!.version, const SemanticVersion(1, 4, 2));
      expect(release.tagName, 'v1.4.2');
      expect(release.releaseNotes, 'Stable 1.4.2 notes');
      expect(
        release.releasePageUrl,
        Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.4.2'),
      );
      expect(release.publishedAtUtc, DateTime.utc(2026, 12, 24, 12, 0, 0));
      expect(release.assets, hasLength(1));
      expect(release.assets.first.name, 'JiuMi-Inventory-v1.4.2-windows-x64-setup.exe');
      expect(release.assets.first.sizeBytes, 27262976);
    });

    test('returns null when only drafts or prereleases exist', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode([
              {
                'tag_name': 'v1.5.0',
                'draft': true,
                'prerelease': false,
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.5.0',
              },
              {
                'tag_name': 'v1.5.0-beta.1',
                'draft': false,
                'prerelease': true,
                'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.5.0-beta.1',
              },
            ]),
          );
        await request.response.close();
      });

      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );
      expect(await source.fetchLatestRelease(), isNull);
    });

    test('throws UpdateException on non-200 HTTP status', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        request.response
          ..statusCode = HttpStatus.forbidden
          ..write('rate limit exceeded');
        await request.response.close();
      });

      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );
      await expectLater(
        source.fetchLatestRelease(),
        throwsA(
          isA<UpdateException>()
              .having((e) => e.code, 'code', UpdateErrorCode.httpError)
              .having((e) => e.statusCode, 'statusCode', HttpStatus.forbidden),
        ),
      );
    });

    test('throws UpdateException on network failure', () async {
      final closedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = closedServer.port;
      await closedServer.close(force: true);

      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:$closedPort'),
        timeout: const Duration(seconds: 2),
      );
      await expectLater(
        source.fetchLatestRelease(),
        throwsA(
          isA<UpdateException>()
              .having((e) => e.code, 'code', UpdateErrorCode.networkError),
        ),
      );
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();
  static const _releasesEndpoint =
      'https://api.github.com/repos/ne0gl1tch20/taskblasterplus/releases';
  static const _userAgent = 'TaskBlasterPlus-Updater';

  Uri? _pendingUpdateUri;

  String get channel => kDebugMode ? 'debug' : 'release';

  Future<Map<String, Object?>> check() async {
    _pendingUpdateUri = null;
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw UnsupportedError('Update checks are supported on Android and Windows only.');
    }
    final package = await PackageInfo.fromPlatform();
    final currentVersion = package.version;
    final isDebug = kDebugMode;
    final endpoint = '$_releasesEndpoint?per_page=30';

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.parse(endpoint)).timeout(
        const Duration(seconds: 10),
      );
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, _userAgent)
        ..set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'GitHub update service returned HTTP ${response.statusCode}.',
          uri: Uri.parse(endpoint),
        );
      }

      final body = await response.transform(utf8.decoder).join().timeout(
        const Duration(seconds: 10),
      );
      final decoded = jsonDecode(body);
      final releases = decoded is List
          ? decoded.whereType<Map<String, dynamic>>().toList()
          : decoded is Map<String, dynamic>
              ? <Map<String, dynamic>>[decoded]
              : <Map<String, dynamic>>[];

      final candidates = releases.where((release) {
        return isReleaseForChannel(release, debug: isDebug);
      }).toList()
        ..sort((a, b) => compareVersions(
              _versionFromTag(b['tag_name'] as String, isDebug),
              _versionFromTag(a['tag_name'] as String, isDebug),
            ));

      if (candidates.isEmpty) {
        _pendingUpdateUri = null;
        return {
          'channel': channel,
          'currentVersion': currentVersion,
          'updateAvailable': false,
          'releaseFound': false,
          'message': isDebug
              ? 'No debug preview release is published yet.'
              : 'No stable release is published yet.',
        };
      }

      final release = candidates.first;
      final tag = release['tag_name'] as String;
      final latestVersion = _versionFromTag(tag, isDebug);
      final assets = release['assets'] is List
          ? (release['assets'] as List).whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      final asset = _selectPlatformAsset(assets, isDebug);
      final page = release['html_url'] is String
          ? release['html_url'] as String
          : 'https://github.com/ne0gl1tch20/taskblasterplus/releases';
      final assetUrl = asset?['browser_download_url'];
      final selectedUrl = assetUrl is String ? assetUrl : page;
      final available = compareVersions(latestVersion, currentVersion) > 0;
      _pendingUpdateUri = available ? Uri.tryParse(selectedUrl) : null;

      return {
        'channel': channel,
        'currentVersion': currentVersion,
        'latestVersion': latestVersion,
        'tag': tag,
        'updateAvailable': available,
        'releaseFound': true,
        'releaseUrl': page,
        'downloadUrl': assetUrl is String ? assetUrl : null,
        'assetName': asset?['name'],
        'publishedAt': release['published_at'],
        'notes': release['body'] is String ? release['body'] as String : '',
        'message': available
            ? 'A newer ${isDebug ? 'debug preview' : 'stable'} build is available.'
            : 'You are using the latest ${isDebug ? 'debug preview' : 'stable'} version.',
      };
    } on FormatException {
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> openUpdate() async {
    final uri = _pendingUpdateUri;
    if (uri == null ||
        uri.scheme != 'https' ||
        !['github.com', 'objects.githubusercontent.com'].contains(uri.host)) {
      return false;
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Map<String, dynamic>? _selectPlatformAsset(
    List<Map<String, dynamic>> assets,
    bool isDebug,
  ) {
    final expected = expectedAssetName(
      debug: isDebug,
      android: Platform.isAndroid,
    );
    for (final asset in assets) {
      if (asset['name'] == expected) return asset;
    }
    return null;
  }

  static bool isReleaseForChannel(
    Map<String, dynamic> release, {
    required bool debug,
  }) {
    final tag = release['tag_name'];
    if (tag is! String) return false;
    final prerelease = release['prerelease'] == true;
    final channelMatches = debug
        ? prerelease && tag.startsWith('debug-v')
        : !prerelease && tag.startsWith('v');
    return channelMatches && _isSupportedVersionTag(tag, debug);
  }

  static String expectedAssetName({
    required bool debug,
    required bool android,
  }) {
    if (android) {
      return debug
          ? 'taskblasterplus-android-debug.apk'
          : 'taskblasterplus-android-release.apk';
    }
    return debug
        ? 'taskblasterplus-windows-debug.zip'
        : 'taskblasterplus-windows-release.msix';
  }

  static bool _isSupportedVersionTag(String tag, bool debug) {
    try {
      _versionParts(_versionFromTag(tag, debug));
      return true;
    } on FormatException {
      return false;
    }
  }

  static String _versionFromTag(String tag, bool debug) {
    final prefix = debug ? 'debug-v' : 'v';
    return tag.startsWith(prefix) ? tag.substring(prefix.length) : tag;
  }

  static int compareVersions(String left, String right) {
    final a = _versionParts(left);
    final b = _versionParts(right);
    for (var i = 0; i < 3; i++) {
      final comparison = a[i].compareTo(b[i]);
      if (comparison != 0) return comparison;
    }
    return 0;
  }

  static List<int> _versionParts(String value) {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:\+\d+)?
    if (match == null) {
      throw FormatException('Unsupported app version: $value');
    }
    return [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
  }
}
).firstMatch(value);
    if (match == null) {
      throw FormatException('Unsupported app version: $value');
    }
    return [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
  }
}

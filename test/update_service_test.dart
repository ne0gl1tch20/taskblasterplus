import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/services/update_service.dart';

void main() {
  group('UpdateService version comparison', () {
    test('compares major, minor and patch versions', () {
      expect(UpdateService.compareVersions('2.0.0', '1.99.99'), greaterThan(0));
      expect(UpdateService.compareVersions('1.4.0', '1.3.9'), greaterThan(0));
      expect(UpdateService.compareVersions('1.3.4', '1.3.3'), greaterThan(0));
      expect(UpdateService.compareVersions('1.3.3', '1.3.3'), 0);
      expect(UpdateService.compareVersions('1.3.2', '1.3.3'), lessThan(0));
    });

    test('ignores numeric build metadata but rejects prerelease versions', () {
      expect(UpdateService.compareVersions('1.2.3+45', '1.2.3+44'), 0);
      expect(
        () => UpdateService.compareVersions('1.2.4-beta.1', '1.2.3'),
        throwsFormatException,
      );
    });

    test('rejects malformed versions instead of guessing', () {
      expect(
        () => UpdateService.compareVersions('latest', '1.0.0'),
        throwsFormatException,
      );
    });
    test('keeps debug previews and stable releases isolated', () {
      final preview = {'tag_name': 'debug-v0.2.0', 'prerelease': true};
      final stable = {'tag_name': 'v0.2.0', 'prerelease': false};
      expect(UpdateService.isReleaseForChannel(preview, debug: true), isTrue);
      expect(UpdateService.isReleaseForChannel(preview, debug: false), isFalse);
      expect(UpdateService.isReleaseForChannel(stable, debug: false), isTrue);
      expect(UpdateService.isReleaseForChannel(stable, debug: true), isFalse);
      expect(
        UpdateService.isReleaseForChannel(
          {'tag_name': 'v0.2.0-beta', 'prerelease': false},
          debug: false,
        ),
        isFalse,
      );
      expect(
        UpdateService.isReleaseForChannel(
          {'tag_name': 'v0.3.0', 'prerelease': false, 'draft': true},
          debug: false,
        ),
        isFalse,
      );
    });

    test('selects the expected package for every channel and platform', () {
      expect(
        UpdateService.expectedAssetName(debug: true, android: true),
        'taskblasterplus-android-debug.apk',
      );
      expect(
        UpdateService.expectedAssetName(debug: false, android: true),
        'taskblasterplus-android-release.apk',
      );
      expect(
        UpdateService.expectedAssetName(debug: true, android: false),
        'taskblasterplus-windows-debug.zip',
      );
      expect(
        UpdateService.expectedAssetName(debug: false, android: false),
        'taskblasterplus-windows-release.msix',
      );
    });
  });
}

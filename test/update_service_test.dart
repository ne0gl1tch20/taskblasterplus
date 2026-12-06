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

    test('ignores build metadata and prerelease suffix for ordering', () {
      expect(UpdateService.compareVersions('1.2.3+45', '1.2.3+44'), 0);
      expect(UpdateService.compareVersions('1.2.4-beta.1', '1.2.3'), greaterThan(0));
    });

    test('rejects malformed versions instead of guessing', () {
      expect(
        () => UpdateService.compareVersions('latest', '1.0.0'),
        throwsFormatException,
      );
    });
  });
}

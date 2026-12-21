import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_ui/app_update.dart';

void main() {
  group('AppUpdateService.compareVersions', () {
    test('compares multi-digit segments numerically', () {
      expect(AppUpdateService.compareVersions('1.0.10', '1.0.9'), 1);
      expect(AppUpdateService.compareVersions('1.0.9', '1.0.10'), -1);
    });

    test('treats equal versions and build metadata as equal', () {
      expect(AppUpdateService.compareVersions('1.0.10+13', '1.0.10'), 0);
      expect(AppUpdateService.compareVersions('1.0.10', '1.0.10'), 0);
    });

    test('compares shorter version strings as zero-padded', () {
      expect(AppUpdateService.compareVersions('1.2', '1.2.0'), 0);
      expect(AppUpdateService.compareVersions('1.2.1', '1.2'), 1);
    });
  });
}

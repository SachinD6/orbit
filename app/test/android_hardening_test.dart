import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String relativePath) => File(relativePath).readAsStringSync();

void main() {
  group('Android backup exclusions', () {
    test('manifest disables backup and references both rule files', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
          manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
    });

    test('full backup rules exclude every app data domain', () {
      final rules = _read('android/app/src/main/res/xml/backup_rules.xml');
      for (final domain in const [
        'root',
        'file',
        'database',
        'sharedpref',
        'external',
      ]) {
        expect(
          rules,
          contains('<exclude domain="$domain" path="." />'),
          reason: 'backup_rules.xml should exclude $domain',
        );
      }
    });

    test('Android 12+ rules exclude cloud backup and device transfer', () {
      final rules =
          _read('android/app/src/main/res/xml/data_extraction_rules.xml');
      for (final section in const ['cloud-backup', 'device-transfer']) {
        final start = rules.indexOf('<$section>');
        final end = rules.indexOf('</$section>', start);
        expect(start, greaterThanOrEqualTo(0));
        expect(end, greaterThan(start));
        final body = rules.substring(start, end);
        for (final domain in const [
          'root',
          'file',
          'database',
          'sharedpref',
          'external',
        ]) {
          expect(
            body,
            contains('<exclude domain="$domain" path="." />'),
            reason: '$section should exclude $domain',
          );
        }
      }
    });
  });

  group('Release signing guard', () {
    test('release builds require key.properties instead of debug signing', () {
      final gradle = _read('android/app/build.gradle');
      expect(gradle, contains('Release builds require android/key.properties'));
      expect(gradle, isNot(contains('signingConfigs.debug')));
      expect(gradle, contains('gradle.startParameter.taskNames'));
      expect(gradle, contains('gradle.taskGraph.whenReady'));
    });

    test('key.properties template fields are validated', () {
      final gradle = _read('android/app/build.gradle');
      for (final field in const [
        'storeFile',
        'storePassword',
        'keyAlias',
        'keyPassword',
      ]) {
        expect(gradle, contains('"$field"'));
      }
    });
  });

  group('In-app update install path', () {
    test('manifest grants install permission and a scoped FileProvider', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      expect(
        manifest,
        contains('android.permission.REQUEST_INSTALL_PACKAGES'),
      );
      expect(manifest, contains('android:name=".UpdateFileProvider"'));
      expect(manifest,
          contains('android:authorities="\${applicationId}.updates"'));
      expect(manifest, contains('android:name=".OutboundFileProvider"'));
      expect(manifest,
          contains('android:authorities="\${applicationId}.outbound"'));
      final providers = _read(
          'android/app/src/main/kotlin/com/sachind6/orbit/OrbitFileProviders.kt');
      expect(providers, contains('class UpdateFileProvider : FileProvider()'));
      expect(
          providers, contains('class OutboundFileProvider : FileProvider()'));
      expect(manifest, contains('android:exported="false"'));
      expect(manifest, contains('android.support.FILE_PROVIDER_PATHS'));
      expect(manifest, contains('@xml/update_paths'));
    });

    test('FileProvider exposes only the cache updates directory', () {
      final paths = _read('android/app/src/main/res/xml/update_paths.xml');
      expect(paths, contains('<cache-path name="updates" path="updates/" />'));
      expect(paths, isNot(contains('<files-path')));
      expect(paths, isNot(contains('<external-path')));
    });
  });
}

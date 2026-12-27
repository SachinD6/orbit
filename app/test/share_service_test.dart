import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/sharing/share_service.dart';

String _read(String relativePath) => File(relativePath).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('orbit/share_out');
  final calls = <MethodCall>[];

  setUp(calls.clear);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mockChannel(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return handler(call);
    });
  }

  group('ShareService channel contract', () {
    test('shareFiles sends paths, mime types and title', () async {
      mockChannel((call) async => true);
      final service = ShareService(channel: channel);

      final shared = await service.shareFiles(
        const [
          ShareFile(
            path: '/data/user/0/com.sachind6.orbit/files/orbit-tmp/a.pdf',
            mimeType: 'application/pdf',
          ),
          ShareFile(
            path: '/data/user/0/com.sachind6.orbit/files/orbit-tmp/b.png',
          ),
        ],
        title: 'Share Orbit files',
      );

      expect(shared, isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'shareFiles');
      expect(calls.single.arguments, {
        'paths': [
          '/data/user/0/com.sachind6.orbit/files/orbit-tmp/a.pdf',
          '/data/user/0/com.sachind6.orbit/files/orbit-tmp/b.png',
        ],
        'mimeTypes': ['application/pdf', null],
        'title': 'Share Orbit files',
      });
    });

    test('shareFiles honors false and null native results', () async {
      mockChannel((call) async => false);
      final service = ShareService(channel: channel);

      expect(
        await service.shareFiles(const [ShareFile(path: '/tmp/a.txt')]),
        isFalse,
      );

      mockChannel((call) async => null);
      expect(
        await service.shareFiles(const [ShareFile(path: '/tmp/a.txt')]),
        isFalse,
      );
    });

    test('openFile sends path and mimeType and returns the native result',
        () async {
      mockChannel((call) async => true);
      final service = ShareService(channel: channel);

      final opened = await service.openFile(
        const ShareFile(
          path: '/data/user/0/com.sachind6.orbit/files/orbit-tmp/photo.jpg',
          mimeType: 'image/jpeg',
        ),
      );

      expect(opened, isTrue);
      expect(calls.single.method, 'openFile');
      expect(calls.single.arguments, {
        'path': '/data/user/0/com.sachind6.orbit/files/orbit-tmp/photo.jpg',
        'mimeType': 'image/jpeg',
      });
    });

    test('cleanupShared invokes the cleanup method', () async {
      mockChannel((call) async => true);
      final service = ShareService(channel: channel);

      await service.cleanupShared();

      expect(calls.single.method, 'cleanupShared');
      expect(calls.single.arguments, isNull);
    });

    test('missing native handler returns false and cleanup is a no-op',
        () async {
      final service = ShareService(channel: channel);

      expect(
        await service.shareFiles(const [ShareFile(path: '/tmp/a.txt')]),
        isFalse,
      );
      expect(
        await service.openFile(const ShareFile(path: '/tmp/a.txt')),
        isFalse,
      );
      await service.cleanupShared();
      expect(calls, isEmpty);
    });

    test('platform errors become friendly ShareException without paths',
        () async {
      mockChannel((call) async {
        throw PlatformException(
          code: 'bad_path',
          message: '/data/user/0/com.sachind6.orbit/files/secret.txt',
        );
      });
      final service = ShareService(channel: channel);

      await expectLater(
        service.shareFiles(
          const [
            ShareFile(path: '/data/user/0/app/files/orbit-tmp/secret.txt')
          ],
        ),
        throwsA(
          isA<ShareException>()
              .having((error) => error.code, 'code', 'bad_path')
              .having(
                (error) => error.message,
                'message',
                isNot(contains('secret.txt')),
              ),
        ),
      );
    });

    test('no_handler maps to a user-facing message', () async {
      mockChannel((call) async {
        throw PlatformException(code: 'no_handler', message: 'native detail');
      });
      final service = ShareService(channel: channel);

      await expectLater(
        service.openFile(const ShareFile(path: '/tmp/a.pdf')),
        throwsA(
          isA<ShareException>()
              .having((error) => error.code, 'code', 'no_handler')
              .having(
                (error) => error.message,
                'message',
                'No app can handle this file.',
              ),
        ),
      );
    });

    test('rejects empty, oversized, and blank-path requests in Dart', () async {
      mockChannel((call) async => true);
      final service = ShareService(channel: channel);

      await expectLater(
        service.shareFiles(const []),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        service.shareFiles([
          for (var i = 0; i < 51; i++) ShareFile(path: '/tmp/$i.txt'),
        ]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        service.shareFiles(const [ShareFile(path: '   ')]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        service.openFile(const ShareFile(path: '')),
        throwsA(isA<ArgumentError>()),
      );
      expect(calls, isEmpty);
    });
  });

  group('mimeTypeForName', () {
    test('maps common extensions case-insensitively', () {
      expect(mimeTypeForName('photo.JPG'), 'image/jpeg');
      expect(mimeTypeForName('clip.mp4'), 'video/mp4');
      expect(mimeTypeForName('song.mp3'), 'audio/mpeg');
      expect(mimeTypeForName('report.pdf'), 'application/pdf');
      expect(mimeTypeForName('letter.docx'),
          contains('wordprocessingml.document'));
      expect(mimeTypeForName('archive.zip'), 'application/zip');
      expect(mimeTypeForName('notes.txt'), 'text/plain');
      expect(mimeTypeForName('sheet.xlsx'), contains('spreadsheetml.sheet'));
    });

    test('uses the basename and falls back for unknown names', () {
      expect(mimeTypeForName('/vault/dir.with.dot/photo.png'), 'image/png');
      expect(mimeTypeForName(r'C:\vault\dir\clip.webm'), 'video/webm');
      expect(mimeTypeForName('no-extension'), 'application/octet-stream');
      expect(mimeTypeForName('trailing.'), 'application/octet-stream');
      expect(mimeTypeForName('unknown.xyz'), 'application/octet-stream');
    });

    test('maps extended media extensions and rejects leading-dot names', () {
      expect(mimeTypeForName('clip.mkv'), 'video/x-matroska');
      expect(mimeTypeForName('voice.opus'), 'audio/ogg');
      expect(mimeTypeForName('track.flac'), 'audio/flac');
      expect(mimeTypeForName('clip.m4v'), 'video/mp4');
      expect(mimeTypeForName('stream.ts'), 'video/mp2t');
      expect(mimeTypeForName('old.3gp'), 'video/3gpp');
      expect(mimeTypeForName('clip.webm'), 'video/webm');
      expect(mimeTypeForName('audio.mka'), 'audio/x-matroska');
      expect(mimeTypeForName('memo.amr'), 'audio/amr');
      expect(mimeTypeForName('.mp4'), 'application/octet-stream');
    });

    test('share temp directory name matches the outbound provider path', () {
      expect(shareTempDirectoryName, 'orbit-tmp');
    });
  });

  group('Android outbound FileProvider config', () {
    test('manifest declares an unexported outbound provider', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      const authority = 'android:authorities="\${applicationId}.outbound"';
      final authorityIndex = manifest.indexOf(authority);
      expect(authorityIndex, greaterThanOrEqualTo(0));
      final providerStart = manifest.lastIndexOf('<provider', authorityIndex);
      final providerEnd = manifest.indexOf('</provider>', authorityIndex);
      expect(providerStart, greaterThanOrEqualTo(0));
      expect(providerEnd, greaterThan(authorityIndex));
      final provider = manifest.substring(providerStart, providerEnd);
      expect(provider, contains('android:name=".OutboundFileProvider"'));
      expect(provider, contains('android:exported="false"'));
      expect(provider, contains('android:grantUriPermissions="true"'));
      expect(provider, contains('android.support.FILE_PROVIDER_PATHS'));
      expect(provider, contains('@xml/outbound_paths'));
    });

    test('outbound paths expose only filesDir/orbit-tmp', () {
      final paths = _read('android/app/src/main/res/xml/outbound_paths.xml');
      final stripped =
          paths.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
      expect(
        stripped,
        contains('<files-path name="orbit_tmp" path="orbit-tmp/" />'),
      );
      expect(RegExp(r'<[a-z]+-path\b').allMatches(stripped).length, 1);
      for (final forbidden in const [
        '<cache-path',
        '<external-path',
        '<external-files-path',
        '<external-cache-path',
        '<root-path',
      ]) {
        expect(stripped, isNot(contains(forbidden)));
      }
    });

    test('manifest keeps backup and app lock protections intact', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
          manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
      expect(manifest, contains('android.permission.USE_BIOMETRIC'));
      expect(
        manifest,
        contains('android:authorities="\${applicationId}.updates"'),
      );
    });
  });
}

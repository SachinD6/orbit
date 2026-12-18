import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/updates/update_controller.dart';
import 'package:orbit/updates/update_service.dart';
import 'package:orbit/updates/update_sheet.dart';
import 'package:path/path.dart' as p;

import 'ui_harness.dart';

// Restores the real dart:io client in tests that use a local HttpServer.
class _RealHttpOverrides extends HttpOverrides {}

class FakeHttpClient implements UpdateHttpClient {
  FakeHttpClient(this.handler);

  final Future<UpdateHttpResponse> Function(
    Uri uri,
    Map<String, String> headers,
  ) handler;
  final List<Uri> requests = [];
  final List<Map<String, String>> requestHeaders = [];

  @override
  Future<UpdateHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
  }) {
    requests.add(uri);
    requestHeaders.add(Map<String, String>.from(headers));
    return handler(uri, headers);
  }
}

UpdateHttpResponse jsonResponse(Map<String, dynamic> json) {
  final bytes = utf8.encode(jsonEncode(json));
  return UpdateHttpResponse(
    statusCode: 200,
    contentLength: bytes.length,
    body: Stream<List<int>>.value(bytes),
  );
}

Map<String, dynamic> releaseJson({
  String tag = 'v0.19.0',
  String name = 'Orbit 0.19.0',
  String body = '# Orbit 0.19.0\n\n- Faster sync',
  String digest = '',
  List<Map<String, dynamic>>? assets,
}) {
  return {
    'tag_name': tag,
    'name': name,
    'body': body,
    'assets': assets ??
        [
          {
            'name': 'Orbit.apk',
            'browser_download_url': 'https://example.test/Orbit.apk',
            'size': 4,
            'digest': digest,
          },
        ],
  };
}

UpdateRelease makeRelease({
  String version = '0.19.0',
  String body = '# Orbit 0.19.0\n\n- Faster sync',
}) {
  return UpdateRelease(
    version: version,
    tagName: 'v$version',
    name: 'Orbit $version',
    body: body,
    assetName: 'Orbit.apk',
    downloadUrl: Uri.parse('https://example.test/Orbit.apk'),
    expectedSha256: 'a' * 64,
    assetSize: 100,
  );
}

class FakeUpdateService extends UpdateService {
  FakeUpdateService({
    this.version = '0.18.0',
    this.release,
    this.checkError,
    this.downloadError,
    this.installError,
    this.allowed = true,
    this.filePath = '/tmp/orbit-updates/Orbit-0.19.0.apk',
  });

  String? version;
  UpdateRelease? release;
  Object? checkError;
  Object? downloadError;
  Object? installError;
  bool allowed;
  String filePath;
  int checkCalls = 0;
  int downloadCalls = 0;
  int installCalls = 0;
  int openSettingsCalls = 0;
  final List<String> installedPaths = [];

  @override
  Future<String?> getCurrentVersion() async => version;

  @override
  Future<UpdateRelease?> checkForUpdate(String currentVersion) async {
    checkCalls++;
    final error = checkError;
    if (error != null) throw error;
    return release;
  }

  @override
  Future<File> download(
    UpdateRelease release, {
    void Function(int received, int? total)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(50, 100);
    final error = downloadError;
    if (error != null) throw error;
    onProgress?.call(100, 100);
    return File(filePath);
  }

  @override
  Future<bool> canInstallPackages() async => allowed;

  @override
  Future<bool> openInstallPermissionSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<bool> installApk(String path) async {
    installCalls++;
    final error = installError;
    if (error != null) throw error;
    installedPaths.add(path);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('version parsing and comparison', () {
    test('accepts v prefix and ignores build metadata', () {
      final older = OrbitVersion.parse('0.18.0')!;
      final newer = OrbitVersion.parse('v0.19.0')!;
      expect(newer > older, isTrue);
      expect(older.compareTo(newer), lessThan(0));
      expect(
        OrbitVersion.parse('0.19.0+abc123'),
        equals(OrbitVersion.parse('v0.19.0')),
      );
      expect(
        OrbitVersion.parse('0.19.0-beta')!
            .compareTo(OrbitVersion.parse('0.19.0')!),
        lessThan(0),
      );
      expect(OrbitVersion.parse('nightly'), isNull);
      expect(OrbitVersion.parse('1.2'), isNull);
    });
  });

  group('release parsing and version checks', () {
    test('fetches latest release with required headers and digest', () async {
      final digest = 'A' * 64;
      final client = FakeHttpClient(
        (uri, headers) async =>
            jsonResponse(releaseJson(digest: 'sha256:$digest')),
      );
      final service = UpdateService(httpClient: client);
      final release = await service.checkForUpdate('0.18.0');

      expect(release, isNotNull);
      expect(release!.version, '0.19.0');
      expect(release.tagName, 'v0.19.0');
      expect(release.expectedSha256, digest.toLowerCase());
      expect(release.assetName, 'Orbit.apk');
      expect(client.requests.single.toString(), updateLatestReleaseUrl);
      expect(
        client.requestHeaders.single['Accept'],
        'application/vnd.github+json',
      );
      expect(client.requestHeaders.single['User-Agent'], 'Orbit');
    });

    test('falls back to body sha256 and selects Orbit.apk', () async {
      final digest = 'b' * 64;
      final client = FakeHttpClient(
        (uri, headers) async => jsonResponse(
          releaseJson(
            body: '# Orbit 0.19.0\n\nSHA-256 of `Orbit.apk`. `$digest`',
            assets: [
              {
                'name': 'Other.apk',
                'browser_download_url': 'https://example.test/Other.apk',
                'size': 10,
              },
              {
                'name': 'Orbit.apk',
                'browser_download_url': 'https://example.test/Orbit.apk',
                'size': 20,
              },
            ],
          ),
        ),
      );
      final release =
          await UpdateService(httpClient: client).checkForUpdate('0.18.0');
      expect(release!.expectedSha256, digest);
      expect(release.assetName, 'Orbit.apk');
      expect(release.downloadUrl.toString(), 'https://example.test/Orbit.apk');
    });

    test('falls back to the first apk asset', () async {
      final client = FakeHttpClient(
        (uri, headers) async => jsonResponse(
          releaseJson(
            assets: [
              {
                'name': 'notes.txt',
                'browser_download_url': 'https://example.test/notes.txt',
              },
              {
                'name': 'Custom.apk',
                'browser_download_url': 'https://example.test/Custom.apk',
              },
              {
                'name': 'Later.apk',
                'browser_download_url': 'https://example.test/Later.apk',
              },
            ],
          ),
        ),
      );
      final release =
          await UpdateService(httpClient: client).checkForUpdate('0.18.0');
      expect(release!.assetName, 'Custom.apk');
    });

    test('ignores older and equal versions', () async {
      final client = FakeHttpClient(
        (uri, headers) async => jsonResponse(releaseJson()),
      );
      final service = UpdateService(httpClient: client);
      expect(await service.checkForUpdate('0.19.0'), isNull);
      expect(await service.checkForUpdate('0.20.0'), isNull);
      expect((await service.checkForUpdate('0.18.0'))!.version, '0.19.0');
    });

    test('errors on missing asset, unparsable version, and bad status',
        () async {
      final missingAsset = FakeHttpClient(
        (uri, headers) async => jsonResponse(
          releaseJson(assets: [
            {
              'name': 'notes.txt',
              'browser_download_url': 'https://example.test/notes.txt',
            },
          ]),
        ),
      );
      await expectLater(
        UpdateService(httpClient: missingAsset).checkForUpdate('0.18.0'),
        throwsA(isA<UpdateException>()),
      );

      final badVersion = FakeHttpClient(
        (uri, headers) async =>
            jsonResponse(releaseJson(tag: 'nightly', name: 'Nightly')),
      );
      await expectLater(
        UpdateService(httpClient: badVersion).checkForUpdate('0.18.0'),
        throwsA(isA<UpdateException>()),
      );

      final badStatus = FakeHttpClient(
        (uri, headers) async => UpdateHttpResponse(
          statusCode: 500,
          body: Stream<List<int>>.value(utf8.encode('oops')),
        ),
      );
      await expectLater(
        UpdateService(httpClient: badStatus).checkForUpdate('0.18.0'),
        throwsA(isA<UpdateException>()),
      );
    });
  });

  group('download', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('orbit-update-test-');
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('streams with progress and verifies sha256', () async {
      final bytes = List<int>.generate(100 * 1024, (i) => i % 251);
      final digest = sha256.convert(bytes).toString();
      final chunks = [
        bytes.sublist(0, 40000),
        bytes.sublist(40000, 80000),
        bytes.sublist(80000),
      ];
      final client = FakeHttpClient(
        (uri, headers) async => UpdateHttpResponse(
          statusCode: 200,
          contentLength: bytes.length,
          body: Stream<List<int>>.fromIterable(chunks),
        ),
      );
      final service = UpdateService(
        httpClient: client,
        temporaryDirectory: () async => temp,
      );
      final release = UpdateRelease(
        version: '0.19.0',
        tagName: 'v0.19.0',
        name: 'Orbit 0.19.0',
        body: '',
        assetName: 'Orbit.apk',
        downloadUrl: Uri.parse('https://example.test/Orbit.apk'),
        expectedSha256: digest,
        assetSize: bytes.length,
      );
      final received = <int>[];
      final totals = <int?>[];
      final file = await service.download(
        release,
        onProgress: (got, total) {
          received.add(got);
          totals.add(total);
        },
      );

      expect(
        file.path,
        p.join(temp.path, 'updates', 'Orbit-0.19.0.apk'),
      );
      expect(await file.readAsBytes(), bytes);
      expect(received, [40000, 80000, bytes.length]);
      expect(totals, [bytes.length, bytes.length, bytes.length]);

      await service.download(release, onProgress: (got, total) {});
      expect(client.requests, hasLength(1));
    });

    test('deletes the file on sha256 mismatch', () async {
      final bytes = utf8.encode('not the expected bytes');
      final client = FakeHttpClient(
        (uri, headers) async => UpdateHttpResponse(
          statusCode: 200,
          contentLength: bytes.length,
          body: Stream<List<int>>.value(bytes),
        ),
      );
      final service = UpdateService(
        httpClient: client,
        temporaryDirectory: () async => temp,
      );
      final release = UpdateRelease(
        version: '0.19.0',
        tagName: 'v0.19.0',
        name: 'Orbit 0.19.0',
        body: '',
        assetName: 'Orbit.apk',
        downloadUrl: Uri.parse('https://example.test/Orbit.apk'),
        expectedSha256: '0' * 64,
        assetSize: bytes.length,
      );

      await expectLater(
        service.download(release),
        throwsA(isA<UpdateException>()),
      );
      final target = File(p.join(temp.path, 'updates', 'Orbit-0.19.0.apk'));
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('real http client streams from a local server', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final bytes = List<int>.generate(4096, (i) => i % 97);
      server.listen((request) async {
        request.response.statusCode = 200;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });
      final service = UpdateService(
        httpClient: const IoUpdateHttpClient(),
        temporaryDirectory: () async => temp,
      );
      final release = UpdateRelease(
        version: '0.19.0',
        tagName: 'v0.19.0',
        name: 'Orbit 0.19.0',
        body: '',
        assetName: 'Orbit.apk',
        downloadUrl: Uri.parse('http://127.0.0.1:${server.port}/Orbit.apk'),
        expectedSha256: sha256.convert(bytes).toString(),
        assetSize: bytes.length,
      );
      final file = await HttpOverrides.runWithHttpOverrides(
        () => service.download(release),
        _RealHttpOverrides(),
      );
      expect(await file.readAsBytes(), bytes);
    });
  });

  group('platform channel helpers', () {
    const channel = MethodChannel(updateChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('current version returns null for missing plugin and platform errors',
        () async {
      final service = UpdateService();
      expect(await service.getCurrentVersion(), isNull);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'ERR');
      });
      expect(await service.getCurrentVersion(), isNull);
    });

    test('calls native methods and propagates install failures', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'getVersionName' => '0.18.0',
          'canInstallPackages' => false,
          'openInstallPermissionSettings' => true,
          'installApk' => true,
          _ => null,
        };
      });
      final service = UpdateService();
      expect(await service.getCurrentVersion(), '0.18.0');
      expect(await service.canInstallPackages(), isFalse);
      expect(await service.openInstallPermissionSettings(), isTrue);
      expect(await service.installApk('/tmp/update.apk'), isTrue);
      expect(
        calls.map((call) => call.method).toList(),
        [
          'getVersionName',
          'canInstallPackages',
          'openInstallPermissionSettings',
          'installApk',
        ],
      );
      expect(calls.last.arguments, {'path': '/tmp/update.apk'});

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'INSTALL_FAILED');
      });
      await expectLater(
        service.installApk('/tmp/update.apk'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('UpdateController', () {
    ProviderContainer makeContainer(FakeUpdateService service) {
      final container = ProviderContainer(
        overrides: [updateServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('transitions available to downloading, ready, and installing',
        () async {
      final service = FakeUpdateService(release: makeRelease());
      final container = makeContainer(service);
      final phases = <UpdatePhase>[];
      container.listen<UpdateState>(
        updateControllerProvider,
        (previous, next) => phases.add(next.phase),
      );
      final controller = container.read(updateControllerProvider.notifier);

      await controller.checkForUpdate();
      var state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.available);
      expect(state.release?.version, '0.19.0');
      expect(state.currentVersion, '0.18.0');
      expect(state.showBanner, isTrue);

      await controller.startUpdate();
      state = container.read(updateControllerProvider);
      expect(service.downloadCalls, 1);
      expect(service.installCalls, 1);
      expect(service.installedPaths, [service.filePath]);
      expect(state.phase, UpdatePhase.installing);
      expect(
        phases,
        containsAllInOrder([
          UpdatePhase.checking,
          UpdatePhase.available,
          UpdatePhase.downloading,
          UpdatePhase.readyToInstall,
          UpdatePhase.installing,
        ]),
      );

      await controller.onAppResumed();
      expect(
        container.read(updateControllerProvider).phase,
        UpdatePhase.readyToInstall,
      );
    });

    test('waits for install permission and auto-continues on resume', () async {
      final service = FakeUpdateService(
        release: makeRelease(),
        allowed: false,
      );
      final container = makeContainer(service);
      final controller = container.read(updateControllerProvider.notifier);
      await controller.checkForUpdate();
      await controller.startUpdate();

      var state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.awaitingPermission);
      expect(service.openSettingsCalls, 1);
      expect(service.installCalls, 0);

      await controller.onAppResumed();
      expect(
        container.read(updateControllerProvider).phase,
        UpdatePhase.awaitingPermission,
      );

      service.allowed = true;
      await controller.onAppResumed();
      state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.installing);
      expect(service.installCalls, 1);
      expect(service.installedPaths, [service.filePath]);
    });

    test('handles check and download errors and retries', () async {
      final service = FakeUpdateService(
        checkError: const UpdateException('offline'),
      );
      final container = makeContainer(service);
      final controller = container.read(updateControllerProvider.notifier);
      await controller.checkForUpdate();
      var state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.error);
      expect(
        updateTileSubtitle(state),
        "Couldn't check for updates. Tap to retry.",
      );

      service.checkError = null;
      service.release = makeRelease();
      await controller.retry();
      state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.available);

      service.downloadError = const UpdateException('checksum mismatch');
      await controller.startUpdate();
      state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.error, 'checksum mismatch');
      expect(state.apkPath, isNull);

      service.downloadError = null;
      await controller.retry();
      state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.installing);
      expect(service.installCalls, 1);
    });

    test('handles install failure and retries the downloaded apk', () async {
      final service = FakeUpdateService(
        release: makeRelease(),
        installError: PlatformException(code: 'ERR'),
      );
      final container = makeContainer(service);
      final controller = container.read(updateControllerProvider.notifier);
      await controller.checkForUpdate();
      await controller.startUpdate();
      var state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.apkPath, service.filePath);
      expect(service.downloadCalls, 1);

      service.installError = null;
      await controller.retry();
      state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.installing);
      expect(service.downloadCalls, 1);
      expect(service.installCalls, 2);
    });

    test('silent check stays idle and skips http when version is null',
        () async {
      final service = FakeUpdateService(
        version: null,
        release: makeRelease(),
      );
      final container = makeContainer(service);
      final controller = container.read(updateControllerProvider.notifier);
      await controller.checkForUpdate(silent: true);
      final state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.idle);
      expect(state.error, isNull);
      expect(service.checkCalls, 0);
    });

    test('settings status text covers phases', () {
      final release = makeRelease();
      expect(updateTileSubtitle(const UpdateState()), 'Check for updates');
      expect(
        updateTileSubtitle(const UpdateState(phase: UpdatePhase.checking)),
        'Checking...',
      );
      expect(
        updateTileSubtitle(const UpdateState(phase: UpdatePhase.upToDate)),
        "You're on the latest version",
      );
      expect(
        updateTileSubtitle(
          UpdateState(phase: UpdatePhase.available, release: release),
        ),
        'Update to 0.19.0 available',
      );
      expect(
        updateTileSubtitle(const UpdateState(phase: UpdatePhase.error)),
        "Couldn't check for updates. Tap to retry.",
      );
    });

    test('release notes strip light markdown and keep text', () {
      final plain = plainReleaseNotes(
        '# Orbit 0.19.0\n\n- **Faster** `sync` [docs](https://x.test)',
      );
      expect(plain, contains('Orbit 0.19.0'));
      expect(plain, contains('Faster sync docs'));
      expect(plain, isNot(contains('**')));
    });
  });

  group('update widgets', () {
    testWidgets(
        'banner shows, dismiss hides it, and settings tile shows status',
        (tester) async {
      final service = FakeUpdateService(release: makeRelease());
      await startUi(
        tester,
        overrides: [updateServiceProvider.overrideWithValue(service)],
      );
      await tester.pumpAndSettle();
      expect(service.checkCalls, 1);
      expect(find.byKey(const ValueKey('update-banner')), findsOneWidget);
      expect(find.text('Orbit 0.19.0 is available'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-banner')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tab-settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-updates')), findsOneWidget);
      expect(find.text('App updates'), findsOneWidget);
      expect(find.text('Update to 0.19.0 available'), findsOneWidget);
      expect(find.text('v0.18.0'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-updates')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-sheet')), findsOneWidget);

      await stopUi(tester);
    });

    testWidgets('sheet opens and downloads plus launches the installer',
        (tester) async {
      final service = FakeUpdateService(
        release: makeRelease(
          body: '# Orbit 0.19.0\n\n- **Faster** sync',
        ),
      );
      await startUi(
        tester,
        overrides: [updateServiceProvider.overrideWithValue(service)],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('update-banner')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-sheet')), findsOneWidget);
      expect(find.textContaining('0.18.0'), findsWidgets);
      expect(find.textContaining('0.19.0'), findsWidgets);
      expect(find.textContaining('Faster sync'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-download')));
      await tester.pumpAndSettle();
      expect(service.downloadCalls, 1);
      expect(service.installCalls, 1);
      expect(service.installedPaths, [service.filePath]);
      expect(find.text('Opening the system installer...'), findsOneWidget);

      await stopUi(tester);
    });

    testWidgets('settings tile shows latest status and triggers manual check',
        (tester) async {
      final service = FakeUpdateService(release: null);
      await startUi(
        tester,
        overrides: [updateServiceProvider.overrideWithValue(service)],
      );
      await tester.pumpAndSettle();
      expect(service.checkCalls, 1);

      await tester.tap(find.byKey(const ValueKey('tab-settings')));
      await tester.pumpAndSettle();
      expect(find.text("You're on the latest version"), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-updates')));
      await tester.pumpAndSettle();
      expect(service.checkCalls, 2);
      expect(find.byKey(const ValueKey('update-sheet')), findsNothing);

      await stopUi(tester);
    });

    testWidgets('banner and sheet fit 200 percent text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final service = FakeUpdateService(release: makeRelease());
      await startUi(
        tester,
        width: 360,
        height: 800,
        overrides: [updateServiceProvider.overrideWithValue(service)],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('update-now')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-sheet')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await stopUi(tester);
    });
  });
}

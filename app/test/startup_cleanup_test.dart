import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/vault/startup_cleanup.dart';
import 'package:path/path.dart' as p;

void main() {
  test('startup sweep removes orbit-tmp contents and stale bundle temps', () {
    final support = Directory.systemTemp.createTempSync('orbit-cleanup-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final orbitTmp = Directory(p.join(support.path, 'orbit-tmp'))
      ..createSync(recursive: true);
    final nested = File(p.join(orbitTmp.path, 'nested', 'stale.pdf'))
      ..createSync(recursive: true)
      ..writeAsStringSync('pdf');
    final loose = File(p.join(orbitTmp.path, 'loose.tmp'))
      ..writeAsStringSync('tmp');
    final vault = Directory(p.join(support.path, 'orbit', 'vault-1'))
      ..createSync(recursive: true);
    final bundle = File(p.join(vault.path, 'bundle-abc.tmp'))
      ..writeAsStringSync('plaintext');
    final keepVaultFile = File(p.join(vault.path, 'keep.txt'))
      ..writeAsStringSync('keep');
    final otherVault = Directory(p.join(support.path, 'orbit', 'vault-2'))
      ..createSync(recursive: true);
    final otherBundle = File(p.join(otherVault.path, 'bundle-def.tmp'))
      ..writeAsStringSync('plaintext');
    final telegramTmp = Directory(p.join(vault.path, 'telegram-tmp'))
      ..createSync(recursive: true);
    final stalePart = File(p.join(telegramTmp.path, 'orbit-part-abc123.bin'))
      ..writeAsStringSync('ciphertext');
    final tdlib = Directory(p.join(support.path, 'orbit', 'telegram-tdlib'))
      ..createSync(recursive: true);
    final tdlibBundle = File(p.join(tdlib.path, 'bundle-tdlib.tmp'))
      ..writeAsStringSync('tdlib');
    final tdlibTmpPart =
        File(p.join(tdlib.path, 'telegram-tmp', 'orbit-part-keep.bin'))
          ..createSync(recursive: true)
          ..writeAsStringSync('keep');

    sweepStalePlaintextTemp(support);

    expect(nested.existsSync(), isFalse);
    expect(loose.existsSync(), isFalse);
    expect(Directory(p.join(orbitTmp.path, 'nested')).existsSync(), isFalse);
    expect(orbitTmp.existsSync(), isTrue);
    expect(bundle.existsSync(), isFalse);
    expect(keepVaultFile.existsSync(), isTrue);
    expect(otherBundle.existsSync(), isFalse);
    expect(stalePart.existsSync(), isFalse);
    expect(telegramTmp.existsSync(), isTrue);
    expect(tdlibBundle.existsSync(), isTrue);
    expect(tdlibTmpPart.existsSync(), isTrue);
  });

  test('startup sweep removes legacy top-level pdf previews', () {
    final support = Directory.systemTemp.createTempSync('orbit-cleanup-pdf-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final legacy = Directory.systemTemp.createTempSync('orbit-legacy-tmp-');
    addTearDown(() {
      if (legacy.existsSync()) legacy.deleteSync(recursive: true);
    });
    final preview = File(p.join(legacy.path, 'abc.pdf'))
      ..writeAsStringSync('pdf');
    final keep = File(p.join(legacy.path, 'note.txt'))
      ..writeAsStringSync('text');
    final nestedPdf = File(p.join(legacy.path, 'sub', 'nested.pdf'))
      ..createSync(recursive: true)
      ..writeAsStringSync('pdf');

    sweepStalePlaintextTemp(support, legacyTempDirectory: legacy);

    expect(preview.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    expect(nestedPdf.existsSync(), isTrue);
  });

  test('startup sweep removes orbit-ocr and orbit-pdf directories', () {
    final support = Directory.systemTemp.createTempSync('orbit-cleanup-ocr-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });
    final legacy = Directory.systemTemp.createTempSync('orbit-legacy-ocr-');
    addTearDown(() {
      if (legacy.existsSync()) legacy.deleteSync(recursive: true);
    });
    final ocrFile = File(p.join(legacy.path, 'orbit-ocr', 'page.png'))
      ..createSync(recursive: true)
      ..writeAsStringSync('png');
    final pdfFile = File(p.join(legacy.path, 'orbit-pdf', 'doc-no-ext'))
      ..createSync(recursive: true)
      ..writeAsStringSync('pdf');
    final keep = File(p.join(legacy.path, 'keep.txt'))
      ..writeAsStringSync('text');

    sweepStalePlaintextTemp(support, legacyTempDirectory: legacy);

    expect(ocrFile.existsSync(), isFalse);
    expect(pdfFile.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
  });

  test('startup sweep tolerates a missing support tree', () {
    final support = Directory.systemTemp.createTempSync('orbit-cleanup-none-');
    addTearDown(() {
      if (support.existsSync()) support.deleteSync(recursive: true);
    });

    sweepStalePlaintextTemp(Directory(p.join(support.path, 'missing')));
  });
}

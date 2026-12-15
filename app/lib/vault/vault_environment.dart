import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/database.dart';
import '../telegram_gateway/local_gateway.dart';
import 'local_metadata_gateway.dart';
import 'secret_store.dart';

/// Everything scoped to one vault on this install.
///
/// The phrase derives the vault id, so two phrases never share a database or
/// a local gateway directory. Opening happens only after a session exists,
/// including a session created by onboarding in the same process.
class VaultEnvironment {
  VaultEnvironment._({
    required this.session,
    required this.root,
    required this.db,
    required this.gateway,
    required this.metadata,
  });

  final VaultSession session;
  final Directory root;
  final OrbitDatabase db;
  final LocalGateway gateway;
  final LocalMetadataGateway metadata;

  static Future<VaultEnvironment> open({
    required Directory support,
    required VaultSession session,
  }) async {
    final root = Directory(
      p.join(support.path, 'orbit', session.vaultId),
    );
    await root.create(recursive: true);
    final db = OrbitDatabase.at(
      File(p.join(root.path, 'orbit.sqlite')),
      databaseKeyHex: databaseKeyFor(session.masterKey),
    );
    final gateway = await LocalGateway.open(root);
    final metadata = LocalMetadataGateway(root);
    return VaultEnvironment._(
      session: session,
      root: root,
      db: db,
      gateway: gateway,
      metadata: metadata,
    );
  }

  Future<void> close() => db.close();
}

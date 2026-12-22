import '../vault/secret_store.dart';

/// Telegram API credentials compiled into official Orbit builds through
/// `--dart-define=ORBIT_TELEGRAM_API_ID=...` and
/// `--dart-define=ORBIT_TELEGRAM_API_HASH=...`. Never commit real values.
const String bundledTelegramApiId = String.fromEnvironment(
  'ORBIT_TELEGRAM_API_ID',
);

const String bundledTelegramApiHash = String.fromEnvironment(
  'ORBIT_TELEGRAM_API_HASH',
);

/// Build-time Orbit API credentials, or null when the build has none and
/// sign-in should keep asking the user for their own app credentials.
TelegramAppCredentials? bundledTelegramCredentials({
  String apiId = bundledTelegramApiId,
  String apiHash = bundledTelegramApiHash,
}) {
  final parsedId = int.tryParse(apiId.trim());
  final hash = apiHash.trim();
  if (parsedId == null || parsedId <= 0 || hash.isEmpty) return null;
  return TelegramAppCredentials(apiId: parsedId, apiHash: hash);
}

# ADR-001 Flutter on Android first

Status. Accepted for Phase 0 and Phase 1. Scope was narrowed by the owner. Desktop and iOS are out of scope for now.

Context. The app needs custom high frame rate UI, large lists, background transfers, a local streaming server, crypto, and TDLib access.

Decision. Build with Flutter and Dart. Ship Android first. Keep platform code in Kotlin only where Android demands it. Foreground service, share target, keystore access, and media storage access sit behind gateway interfaces.

Consequences. One UI codebase and one logic language for the core. TDLib reached through FFI. iOS and desktop stay possible later, but no code in this phase may depend on them.

Validation owed. Phase 0 must prove the TDLib FFI path builds for Android arm64. If FFI proves painful, this ADR gets revisited with a shared Rust or C++ core.

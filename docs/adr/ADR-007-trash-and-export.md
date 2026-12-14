# ADR-007 Trash grace period and export escape hatch

Status. Proposed. Lands with the next Phase 1 unit.

Context. Two promises need explicit semantics. Deletion must never lose data, and the user must always be able to take decrypted data out.

Decision. Trash.
- Delete writes a tombstone op. The node disappears from normal listings and appears under Trash.
- Parts stay in Telegram untouched for 30 days. A purge job removes message ids only after the grace period and only for purged nodes.
- Restore clears the tombstone with a newer clock. Undo is a restore op, so it is the same mechanism.
- Every operation in the UI offers Undo for the duration of the session toast, and Trash is the durable longer window.

Decision. Export.
- Export walks the local DB and writes plaintext files to a user chosen folder using the platform file picker.
- Export bypasses Telegram entirely when the file is cached, and downloads parts when it is not. It is resumable and reports per file status.
- Export never deletes anything. Failure leaves partial output plus a manifest with what completed.
- The exported tree mirrors folder names. This is the explicit moment plaintext leaves the vault, and the UI says so once, plainly.

Consequences. Purge needs the Health scan to avoid deleting parts shared by a restore. Dedup means two nodes can point at one part set, so purge must check references before deleting anything from Telegram.

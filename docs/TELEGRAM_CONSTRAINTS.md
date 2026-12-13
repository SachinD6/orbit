# Telegram constraints

All rows verified against official sources on 2026-12-13. TDLib source pinned at commit ba53e6aefe05047ca11c476bfad519c5d580e7d5. No row here may be hardcoded where a runtime read exists.

| Topic | Finding | Source |
|---|---|---|
| Auth start | `setTdlibParameters` with api_id, api_hash, database and files directories, encryption key, language, device model, system and app version | td_api.tl line 12878, core.telegram.org/tdlib/getting-started |
| Phone flow | `setAuthenticationPhoneNumber`, then `checkAuthenticationCode`. Resend via `resendAuthenticationCode` | td_api.tl lines 12885, 12915 |
| 2FA flow | `checkAuthenticationPassword`, recovery via `requestAuthenticationPasswordRecovery` and `checkAuthenticationPasswordRecoveryCode` | td_api.tl lines 12955 to 12963 |
| Registration | `registerUser` after terms acceptance state | td_api.tl line 12947 |
| QR login | Supported. `requestQrCodeAuthentication` yields a tg:// link in `authorizationStateWaitOtherDeviceConfirmation`. Link rotates often, about 30 seconds per core.telegram.org/api/qr-login | td_api.tl line 12921 |
| Create channel | `createNewSupergroupChat` with is_channel true. Title 1 to 128 chars, description 0 to 255 chars. No username field. Set username separately or use an invite link via `createChatInviteLink` | td_api.tl lines 15308 to 15316, 16165, 17303 |
| Post file | `sendMessage` with `inputMessageDocument` caption as formattedText. InputFile local path variant `inputFileLocal` | td_api.tl lines 7226, 6948, 14053 |
| Read history | `getChatHistory` with from_message_id, offset, limit | td_api.tl line 13551 |
| Delete messages | `deleteMessages` with revoke flag | td_api.tl line 14139 |
| Pre-upload | `preliminaryUploadFile` exists, but upload completes only when the file is sent in a message | td_api.tl line 16061 |
| Range download | `downloadFile` takes offset and limit in bytes. Limit 0 means no limit. Priority 1 to 32 | td_api.tl lines 16032 to 16039 |
| Partial read | `readFilePart` reads the local TDLib cache at offset with count. `getFileDownloadedPrefixSize` reports the ready prefix from download_offset | td_api.tl lines 16044, 16049, 16090 |
| Partial download caveat | Docs guarantee one contiguous downloaded prefix from download_offset. Retention of disjoint ranges is unverified. Streaming must treat each range read as its own download and verify bytes before serving | td_api.tl lines 321 to 325 |
| Caption limit | Read `message_caption_length_max` with `getOption` at runtime. MTProto appConfig defaults seen are 1024 plain and 4096 premium, in UTF-8 bytes. TDLib wording says characters. Unit equivalence unverified, so the envelope must fit the smaller reading until proven | td_api.tl line 7226, core.telegram.org/api/config |
| Upload size limit | Part based. appConfig defaults are 4000 parts plain and 8000 parts premium at 524288 bytes per part. Arithmetic gives about 2 GB and 4 GB. These keys are not TDLib options, so the gateway must stay well under the plain ceiling by design margin rather than by runtime read | core.telegram.org/api/config, core.telegram.org/api/files |
| Premium effect | `more_upload` raises the part ceiling. Any user may download large files uploaded by premium users | core.telegram.org/api/premium, telegram.org/faq_premium |
| FloodWait | 420 errors. FLOOD_WAIT_X and FLOOD_PREMIUM_WAIT_X carry wait seconds. TDLib errors return only code and message, and both are subject to change. Parse both, never assume a stable string format | core.telegram.org/api/errors, td_api.tl lines 15 to 18 |
| Global rate number | No numeric requests per second limit found in official pages checked. Download parallelism options exist with defaults for small and large queues | core.telegram.org/api/files, core.telegram.org/api/config |
| File lookup | `getFile` is offline. Progress arrives through `updateFile` | td_api.tl lines 346, 12237, 13190 |
| Local file fields | localFile exposes path, download_offset, downloaded_prefix_size, downloaded_size, completion flags. Path may be empty | td_api.tl line 325 |
| Remote file fields | remoteFile id persists across restarts and devices per comments. unique_id is stable per file content across users. Reacquire with `getRemoteFile` if still accessible | td_api.tl lines 328 to 338, 13199 |
| Persistence rule for Orbit | Persist remoteFile id, unique_id, chat_id, and message_id in metadata. Never persist the local int32 file id as the durable reference. Local id lifetime across database wipes is unverified | td_api.tl lines 13192 to 13199 |
| Runtime options | `getOption` and `setOption` work before authorization. Relevant reads are message_caption_length_max, message_text_length_max, is_premium, premium_upload_speedup, premium_download_speedup, version, commit_hash | td_api.tl lines 17964 to 17969, core.telegram.org/tdlib/options |
| Terms risk one | Clause 1.3 says basic Telegram features must work in expected ways and forbids forcing other clients to install your app to view content. A private ciphertext-only channel plausibly avoids this, but the reading is unverified legal interpretation | core.telegram.org/api/terms |
| Terms risk two | Clause 3.3 requires sponsored messages support in apps that access channel content. Applicability to an owner-only ciphertext channel is unverified | core.telegram.org/api/terms |
| Terms risk three | Clause 2.x needs your own api_id, disclosure of Telegram API use, and no official branding. Unofficial clients face account observation automatically and flooding can ban an account forever | core.telegram.org/api/terms, core.telegram.org/api/obtaining_api_id |
| Explicit ban check | No explicit ban on storing encrypted user files in your own channels was found in the API terms checked. Absence is unverified, not a clearance | core.telegram.org/api/terms |

## Design consequences

- Part size default stays far below the plain upload ceiling. The ceiling is read from appConfig defaults in docs only as a safety bound, with part size chosen by benchmark inside that bound.
- Envelope header must fit a 1024 unit caption until the runtime option proves a larger readable value. Compact binary plus base64 or base85 encoding of the encrypted header.
- Downloads for streaming use downloadFile offset and limit per needed block range and honor the contiguous prefix caveat.
- Every flood error carries wait seconds parsed from code plus message into a typed gateway error.
- Channel provisioning creates the channel with is_channel true and no username, then optionally creates an invite link for recovery on other devices.

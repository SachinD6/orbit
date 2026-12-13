# ADR-005 Telegram terms risk

Status. Open risk. No blocker proven. Legal reading unverified.

Findings from the official API terms.
- No explicit ban was found on storing your own encrypted files in your own channels.
- Clause 1.3 requires basic Telegram features to work in expected ways and forbids forcing other client users to install your app to view content.
- Clause 3.3 requires sponsored messages support in apps that access content from Telegram channels.
- Clause 2.x requires your own api_id, disclosure of Telegram API use, and no official branding. The app name Vault with no Telegram branding follows this.
- Unofficial API clients face automatic account observation. Flooding can ban an account forever.

Design mitigations already in the plan.
- Channels hold owner-only ciphertext. Other Telegram users never need this app to view anything because nothing readable sits in Telegram.
- Upload pacing honors FloodWait exactly and stays well under documented ceilings.
- No public channel directory exists in the product, so sponsored messages support looks inapplicable. That reading needs confirmation before any public release.

Action owed. Get a definitive reading before shipping beyond personal testing. Until then treat account ban risk as real and keep a throwaway test account separate from any valued account.

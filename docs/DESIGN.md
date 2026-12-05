# Raven Works — Technical Design

## Product and invariants

Raven Works transfers large files between people over unreliable networks. The sender uploads encrypted chunks to durable object storage. A recipient can download later without the sender being online. If both are online, the recipient can fetch already-available chunks while the upload continues.

Security invariants:
- File bytes are encrypted in the browser before upload.
- The server stores ciphertext and operational metadata, never plaintext file contents or plaintext file keys.
- Private keys never reach the server in plaintext.
- The server authorizes every transfer and chunk operation.
- Chunk readiness events are hints; the authoritative chunk manifest is reconciled after reconnect.
- Each AES-GCM nonce is unique for its file key; chunk identity and manifest version are authenticated as additional data.
- Storage credentials remain server-side; browsers receive only short-lived, narrowly scoped upload/download URLs.
- Logs, analytics, and operational events must not contain file contents, plaintext keys, private keys, or reusable signed URLs.

## Components

### Browser client

TypeScript application responsible for file selection, chunking, hashing, encryption, transfer orchestration, decryption, verification, and saving. IndexedDB stores transfer identifiers, verified chunk state, and resumable local progress. Web Crypto supplies SHA-256, AES-GCM, and public-key cryptographic operations.

### Metadata/API service

TypeScript API with PostgreSQL metadata. It manages accounts, public-key versions, transfers, recipients, chunk manifests, expiry, and minimal audit events. It issues short-lived, narrowly scoped upload/download URLs or coordinates an approved platform storage SDK. It must not proxy plaintext file bytes.

Floot endpoints are serverless and use GET/POST routes; endpoint handlers must await their work before returning and have a documented 15-minute timeout. Large file bytes should not pass through these endpoints: the browser sends them directly to the storage provider using signed URLs.

### Database

PostgreSQL stores structured metadata only:
- `users`: account identity and profile metadata.
- `user_keys`: public-key versions and algorithm metadata.
- `transfers`: owner, encrypted metadata, state, chunk size/count, timestamps, expiry.
- `transfer_recipients`: recipient identity, wrapped file key, permissions, and status.
- `transfer_chunks`: transfer ID, index, object key, ciphertext size, digest, availability state.
- `transfer_events`: minimal operational events for support and audit.

Do not store file bytes or large ciphertext blobs in database rows. Exact columns, constraints, indexes, and retention rules are decided in the relevant implementation stage.

### Object storage

Prefer S3-compatible object storage. Store each encrypted chunk as an immutable object. Signed URLs are short-lived and restricted to a single object and operation. Metadata must not mark a chunk available until storage confirms the upload and the metadata transaction commits.

### Live signalling

Use a supported realtime channel to announce a chunk only after durable storage and metadata commit. Reconnecting clients fetch the authoritative manifest and reconcile missing indexes. Realtime delivery is a notification mechanism, not durable storage or proof that a chunk exists.

## Chunk protocol

- Initial target chunk size: approximately 8 MiB; version and record the chosen size in the transfer manifest.
- Chunks have zero-based indexes and record ciphertext size, nonce, and SHA-256 digest of ciphertext.
- Encrypt each chunk independently and upload it independently.
- On resume, fetch the manifest and upload only missing chunk indexes.
- A failed chunk can be retried independently; if its signed URL expires, request a new URL for that chunk.
- On download, verify ciphertext digest before decryption; persist verified progress in IndexedDB.
- Reassemble in index order and verify final size and manifest consistency.
- Never trust a client completion flag or digest without validating storage state and metadata.

## Cryptography and key lifecycle

Generate a random per-file encryption key. Use AES-GCM with a unique nonce for every chunk under that key. Bind transfer ID, chunk index, and manifest version as authenticated additional data where practical. Wrap the file key for the recipient using a reviewed public-key scheme supported by the browser cryptography APIs.

**Identity key agreement is fixed for v1: ECDH over P-256**, using the browser Web Crypto API. Generate extractable private material only as needed for local wrapping/export, then protect it immediately; use non-extractable CryptoKey objects for normal in-memory operations where feasible. P-256 is selected for its long-established Web Crypto support across Chrome, Edge, Firefox, Safari, iOS and Android browsers. X25519 has reached modern-browser support (Chrome/Edge 133+, Firefox 130+, Safari 17+), but its newer availability excludes older browser/device versions that Raven should not unnecessarily exclude. The v1 compatibility baseline will be tested explicitly before launch. Sources: [MDN browser compatibility data](https://github.com/mdn/browser-compat-data/blob/main/api/SubtleCrypto.json) and [Can I use — X25519](https://caniuse.com/mdn-api_subtlecrypto_derivekey_x25519).

Use ECDH-derived shared secrets with HKDF-SHA-256 to derive recipient wrapping keys; bind sender/recipient key IDs, transfer ID, and algorithm/version context. Do not use raw ECDH output directly as an encryption key. The approved private-key-at-rest and recovery policy is recorded in **Decisions (approved)** below. Public keys may be stored by the service; private keys remain client-side and must be protected at rest. Do not add server-readable key escrow.

## Decisions (approved)

These decisions were explicitly approved by the project owner for v1. They supersede conflicting earlier open-decision notes.

### 1. Private-key backup and recovery

- Generate the user's asymmetric keypair in the browser. The private key is never sent to the server in plaintext.
- Encrypt the private-key export locally with an authenticated encryption scheme. Derive the password wrapping key using **Argon2id**, implemented with a maintained, security-reviewed WebAssembly implementation because the browser Web Crypto API does not currently provide Argon2id. Argon2id is selected over Web Crypto's PBKDF2 because its memory-hard design raises the cost of large-scale offline password guessing. Benchmark and version parameters for supported devices; use a unique random salt and store the algorithm/version/parameters with the encrypted blob. Do not silently fall back to a weaker KDF.
- At signup, generate a 12-word recovery phrase from 128 bits of cryptographically secure random entropy with a checksum. Display it once and require the user to confirm they have saved it. Normalize the phrase consistently and derive a separate recovery wrapping key with Argon2id and a distinct random salt. The phrase decrypts the same encrypted private-key material; it is not sent to or stored by the server.
- The server stores only the encrypted private-key blob, salts, KDF identifiers/parameters, nonce, and public-key material. It must never receive the password, recovery phrase, plaintext private key, or derived wrapping keys.
- Password changes re-encrypt/re-wrap the private key client-side; they do not change the identity keypair. Recovery uses the phrase to decrypt locally and may then establish a new password wrapper.
- If both the password and recovery phrase are lost, encrypted data is unrecoverable. State this clearly during signup and in recovery-related UI. No server-side escrow or bypass is permitted.

### 2. Sharing

- Accounts are required for all senders and recipients in v1.
- A sender selects one registered recipient. A transfer has exactly one recipient in v1.
- Link-based sharing is out of scope for v1. It may be considered later; if implemented, the proposed approach is to keep key material in a URL fragment so it is not sent in the HTTP request, with a separate security review before approval.

### 3. Limits and plans

- Initial free-tier limits: maximum file size 500 MB; retention 24 hours after upload completion; per-user active storage 2 GB; one recipient per transfer.
- Every limit is configurable by tier/plan and must not be hardcoded in business logic.
- Model plans from the beginning (for example, a `plans` table or versioned configuration object), with one free plan in v1 and room for paid tiers with higher limits later.
- Enforce limits on the server, not only in the client. Define how concurrent uploads reserve/release quota and how expiry cleanup affects active-storage accounting during implementation.

### 4. Abuse handling and beta access

- v1 is invite-only beta and requires email verification.
- Apply rate limits to signup and upload operations. Use trusted platform-provided client IP metadata where available and durable shared counters, not per-process in-memory counters.
- Recipients can report a transfer. Admins can disable a transfer and ban an account.
- Because of end-to-end encryption, the server cannot inspect file contents. Abuse response must rely on metadata, account activity, recipient reports, rate limits, and operational controls; do not imply server-side content scanning.
- Complete legal review and define the prohibited-use/report response process before public launch.

### 5. Storage provider

- Use Floot Storage for v1, with one encrypted object per approximately 8 MiB application chunk.
- Put storage operations behind one provider-neutral storage module/interface. Transfer, authorization, chunk-manifest, and client orchestration code must depend on that interface rather than Floot-specific SDK calls.
- Keep the interface narrow: create a scoped upload URL, create a scoped download URL, verify/inspect object availability as supported, and delete an object. Record provider-specific behavior behind the adapter.
- Preserve the option to replace the Floot adapter with Cloudflare R2 later without changing transfer-domain logic. This is a portability goal, not a claim that the providers have identical semantics.

## Stage 1 delivery plan (approved scope; implementation awaits owner go-ahead)

Stage 1 is deliberately split into two review gates. Complete **Stage 1a**, report and stop for owner review. Do not begin Stage 1b until the owner explicitly approves continuing.

### Stage 1a — Accounts, access and plan foundation

1. **Floot auth resource evaluation and use:** provision Floot's built-in `auth` resource as the starting implementation after the owner authorizes coding. It supplies email/password authentication, session authentication, a JWT secret, and seeded pages/endpoints/helpers; it also provisions a database if one is absent. Use its credential verification and session/cookie foundation rather than replacing it by default. Inspect every generated auth file before customization. Adapt signup to require a valid invite and email verification; adapt login/signup/reset response shapes to avoid account enumeration; add Raven-specific account status, roles, plan association, verification state, invitation and administrative controls. Keep the Floot session mechanism unless inspection shows a required capability cannot be safely implemented with it. Do not use `@floot/viewer` as Raven's public identity system: it is for internally published Floot apps and does not provide accounts for a public app.
2. **Invitations:** admins alone create invitations. Each invitation is tied to one normalized email address, has a cryptographically random single-use token stored only as a hash, an expiry timestamp, creation/admin metadata, and a consumed timestamp. Signup must match the invited address and consume the invite atomically with account creation. Repeated or expired use is rejected with a generic response that does not reveal account existence.
3. **Email verification:** require verification before enabling the account's protected actions. Use Floot's built-in `@floot/email` backend package for delivery. Persist a hash of each verification token, its expiry, use time, and the email address it verifies. Tokens are single-use and must be rate-limited.
4. **First administrator bootstrap:** create the first admin through a one-time bootstrap operation protected by a high-entropy secret configured directly in Floot's server-side secret/resource settings (never in source control or chat). Require the matching verified email, compare the secret safely, and atomically consume/disable bootstrap so it cannot create a second initial admin. Do not leave an unauthenticated public admin-creation path enabled. If Floot offers a secure owner-only bootstrap path for the auth resource, evaluate it first and document the exact chosen mechanism before enabling it.
5. **Sessions:** retain the built-in auth session/cookie implementation after reviewing its token storage, expiry, rotation and revocation behavior. Add Raven session-management records or revocation metadata only where the built-in implementation does not meet the required controls. Never expose raw session tokens to the browser application code or store them in localStorage.
6. **Rate limits and anti-enumeration:** enforce limits on signup, login, verification resend and password reset. Use Floot's trusted `x-floot-client-ip` metadata plus account/email-keyed durable counters; never trust caller-supplied forwarding headers or rely solely on process memory. Floot's Firewall can add published-path IP limits on paid plans, but application-level account limits remain necessary. Login, signup and reset must return generic responses that do not reveal whether an email is registered, invited, verified, disabled, or unknown. Avoid timing differences and distinguishable error codes in public responses; log internal reason codes without sensitive request data.
7. **Plans:** create a `plans` table/configuration with the free tier and all limits. Add `users.plan_id` referencing the plan. Enforce plan limits server-side. Stage 1a establishes the data/config foundation; actual transfer quota accounting is implemented with transfer workflows.
8. **Account and admin data:** include role/status fields, normalized unique email, verification state, plan association, created/updated timestamps, invitation audit fields, and minimal admin audit events. Admin actions must be authorized server-side and audited.

### Stage 1b — Browser identity and recovery

1. Generate the v1 P-256 ECDH identity keypair in the browser before registering any key. Record the algorithm and key format explicitly in every public-key record.
2. Generate a canonical fingerprint from a stable, canonical encoding of the public key and algorithm identifier (SHA-256, displayed in grouped form). Register public key, fingerprint, key version, status and creation timestamp.
3. Encrypt the private-key export locally with AES-GCM under a key derived from the user's password using Argon2id. Use a unique random salt and nonce; persist KDF name/version/parameters and cipher metadata with the encrypted blob. Derive the recovery wrapping key independently from the 12-word recovery phrase with a different salt and domain-separated context.
4. Show the recovery phrase once, then require re-entry of selected word positions (for example, words 3, 7 and 11) before the user can finish signup. Never send phrase words or a full phrase to the server.
5. Implement password change and both password-reset branches described in **Password reset and key consequences** below.
6. Implement key versioning and revocation. A key version is immutable; key rotation creates a new version and never overwrites an old public key record.
7. Implement the local recipient-key trust pin store and key-substitution protections described below.
8. Automated crypto and privacy tests must cover correct/incorrect password unwrap, recovery unwrap, wrong phrase, nonce/salt uniqueness, key versioning, fingerprint stability, reset consequences, and proof that plaintext keys/passwords/phrase words are absent from actual HTTP request bodies and application logs.

### Floot auth resource: scope and customization assessment

Floot documents the `auth` resource as email/password plus session authentication. Provisioning injects auth pages, endpoints and helpers, creates a server-side `JWT_SECRET`, and auto-provisions a database if needed. Floot's test-account guide documents the seeded `users` and `user_passwords` records, bcryptjs password hashes, and the `floot_built_app_session` cookie used by the seeded auth flow. Floot also provides trusted client-IP metadata and an email-sending package without a separate email resource.

This is a practical base for Raven's account credentials and sessions, but it is not a complete Raven account policy out of the box. Raven must add invite records and atomic invite consumption, verified-email state and token lifecycle, first-admin bootstrap, Raven roles and account status, `plans` and `users.plan_id`, generic anti-enumeration responses, account-keyed durable rate limits, encrypted private-key backup fields, public-key versioning and fingerprints. These additions should extend the seeded auth schema/endpoints rather than replace the password/session core unless inspection of the generated implementation proves a hard incompatibility.

Before customizing, inspect the exact generated auth files and verify whether its reset flow, signup response, session revocation and email behavior can be adapted without patching platform-owned internals. If a requirement cannot be met safely, isolate only that missing capability behind Raven-owned endpoints/tables; do not rebuild password verification or sessions wholesale without documenting the specific blocker. No auth resource has been provisioned yet.

### Password reset and key consequences

- **Recovery phrase available:** user supplies the phrase locally; browser derives the recovery wrapping key, decrypts the existing private key, then encrypts/re-wraps that same key with a new password-derived Argon2id key and fresh salt/nonce. Identity and access to old transfers remain intact. The phrase is never sent to the server.
- **Recovery phrase unavailable:** password reset can restore account sign-in only. Before confirmation, show a prominent irreversible warning: a new P-256 identity keypair will be generated, the previous public-key version will be marked revoked, and transfers whose file keys were wrapped to the old private key will become unreadable to this account. After explicit confirmation, register the new key version and revoke the old one. Do not imply that old encrypted transfers can be recovered by administrators.
- Public login/reset responses remain generic regardless of whether the email exists. The user-facing reset page may explain the consequences only after a valid recovery step or authenticated account context, without disclosing account existence to an unauthenticated requester.

### Recipient key-substitution protection

The server's public-key directory is a delivery mechanism, not an independent proof of identity. A malicious or compromised server could attempt to replace a recipient's key, so the client must detect changes:

- On first send to a recipient, show the recipient's key fingerprint clearly and require the sender to acknowledge it before encrypting/sharing. Encourage verification with the recipient through an independent channel.
- Store the observed recipient user ID, key version, fingerprint, algorithm and first-seen timestamp in a client-side trust-pin store (IndexedDB). This local pin is authoritative for that browser profile; a server response must never silently overwrite it.
- On later sends, compare the fetched key against the pinned fingerprint. If the fingerprint or key version changes, show a blocking **Key changed** warning with old and new fingerprints; require explicit re-verification before sending.
- Keep immutable public-key version history in `user_keys`. The Stage 1 data model must also include a server-side `recipient_key_observations` audit/replication record keyed by observing user, recipient and device identifier, but it is not a substitute for the local pin and must not be treated as proof against a malicious server.
- The full first-use and changed-key UX is delivered with the Stage 4/5 encryption and sharing flows; Stage 1 establishes the schema, fingerprint format and client storage contract.

### Stage 1 data model additions

- `users`: add `plan_id`, `email_verified_at`, `status`, `role`, and normalized unique email.
- `plans`: plan key/name, configurable limits, feature flags, active state and version/effective timestamps.
- `invitations`: email, token hash, expiry, consumed timestamp, created-by admin and audit timestamps.
- `email_verification_tokens`: user/email reference, token hash, expiry and consumed timestamp.
- `user_keys`: immutable key version, algorithm (`ECDH-P-256`), public key, fingerprint, status, created/revoked timestamps.
- `encrypted_private_key_backups` (or equivalent columns on users): ciphertext blob, cipher, nonce, password KDF identifier/version/parameters/salt, recovery KDF identifier/version/parameters/salt. No plaintext secrets.
- `recipient_key_observations`: observer user, recipient user, device identifier, observed key version/fingerprint and first/last observed timestamps. The browser's IndexedDB pin remains authoritative.
- `auth_rate_limits` or equivalent durable counters: operation, account/email hash where applicable, IP key, window and count.
- `admin_audit_events`: admin actor, action, target, timestamp and minimal safe metadata.

### Automated privacy and anti-enumeration tests

Tests must inspect actual serialized request bodies at the network boundary and captured application logs, not merely mock helper arguments. Assert that passwords, recovery phrase words/full phrase, plaintext private-key exports and derived wrapping keys never appear in requests or logs. Test login/signup/reset with registered, unregistered, invited, uninvited, verified and unverified addresses and assert the same public response shape/status where the operation should not disclose existence. Ensure test fixtures use synthetic accounts and reserved example domains.

### Argon2id dependency feasibility

Floot's supported dependency installer accepted and installed `hash-wasm@4.13.0` in this project. A Node VM smoke test imported `argon2id` from `hash-wasm`, ran Argon2id with test-only parameters, and returned a 64-character hexadecimal digest successfully. The package is a browser/Node WebAssembly implementation, advertises Argon2id v1.3, built-in TypeScript types and zero runtime dependencies, and npm lists 4.13.0 as recently published. This confirms installation and server-VM execution in Floot; it does **not** yet prove browser bundling, Web Worker execution, mobile WebView behavior, performance, or production security. Stage 1b must run browser-side tests, inspect the dependency/license and release history, and benchmark parameters on target devices. Do not fall back to PBKDF2 or another weaker KDF. Package reference: [hash-wasm on npm](https://www.npmjs.com/package/hash-wasm).

### Email sending-domain setup required from the owner

Floot's built-in `@floot/email` package sends from a domain enabled in the project's **Services → Email** area. The owner must control a domain or subdomain and have access to its DNS settings. Recommended: a dedicated subdomain such as `mail.yourdomain.com`; this does not need to be the app's hosting/custom domain. In Services → Email, choose **Add email domain**, enter the chosen domain/subdomain, then publish the exact DNS records Floot displays (or use its automatic setup if the DNS provider is supported). Wait for verification and enable sending. Floot's guide says the sender domain is verified through DNS (DKIM/MX records as shown in the setup flow); do not guess records or add unrelated records manually. No inbound-email/MX receiving setup is required for verification-only outbound mail unless Raven later needs to receive email. Without a verified sending domain, preview messages fall back to a Floot platform sender that only reaches the workspace owner (free-plan limit: 10/day), so that fallback is not sufficient for real user verification. A hosting custom domain is not required.

## Stage 1 delivery plan (approved scope; implementation awaits owner go-ahead)

Stage 1 is split into two review gates. Complete **Stage 1a**, report and stop for owner review. Do not begin Stage 1b until the owner explicitly approves continuing.

### Stage 1a — Accounts, access and plan foundation

1. **Floot auth resource evaluation and use:** provision Floot's built-in `auth` resource as the starting implementation after the owner authorizes coding. It supplies email/password authentication, session authentication, a JWT secret, and seeded pages/endpoints/helpers; it also provisions a database if one is absent. Use its credential verification and session/cookie foundation rather than replacing it by default. Inspect every generated auth file before customization. Adapt signup to require a valid invite and email verification; adapt login/signup/reset response shapes to avoid account enumeration; add Raven-specific account status, roles, plan association, verification state, invitation and administrative controls. Keep the Floot session mechanism unless inspection shows a required capability cannot be safely implemented with it. Do not use `@floot/viewer` as Raven's public identity system: it is for internally published Floot apps and does not provide accounts for a public app.
2. **Invitations:** admins alone create invitations. Each invitation is tied to one normalized email address, has a cryptographically random single-use token stored only as a hash, an expiry timestamp, creation/admin metadata, and a consumed timestamp. Signup must match the invited address and consume the invite atomically with account creation. Repeated or expired use is rejected with a generic response that does not reveal account existence.
3. **Email verification:** require verification before enabling the account's protected actions. Use Floot's built-in `@floot/email` backend package for delivery. Persist a hash of each verification token, its expiry, use time, and the email address it verifies. Tokens are single-use and must be rate-limited.
4. **First administrator bootstrap:** create the first admin through a one-time bootstrap operation protected by a high-entropy secret configured directly in Floot's server-side secret/resource settings (never in source control or chat). Require the matching verified email, compare the secret safely, and atomically consume/disable bootstrap so it cannot create a second initial admin. Before implementation, verify whether the auth seed has an owner-only admin bootstrap or whether an app-owned bootstrap secret must be configured. Do not leave an unauthenticated public admin-creation path enabled.
5. **Sessions:** retain the built-in auth session/cookie implementation after reviewing its token storage, expiry, rotation and revocation behavior. Add Raven session-management records or revocation metadata only where the built-in implementation does not meet the required controls. Never expose raw session tokens to application code or store them in localStorage.
6. **Rate limits and anti-enumeration:** enforce limits on signup, login, verification resend and password reset. Use Floot's trusted `x-floot-client-ip` metadata plus account/email-keyed durable counters; never trust caller-supplied forwarding headers or rely solely on process memory. Floot's Firewall can add published-path IP limits on paid plans, but application-level account limits remain necessary. Login, signup and reset must return generic responses that do not reveal whether an email is registered, invited, verified, disabled, or unknown. Avoid timing differences and distinguishable public error codes; log internal reason codes without sensitive request data.
7. **Plans:** create a `plans` table/configuration with the free tier and all limits. Add `users.plan_id` referencing the plan. Enforce plan limits server-side. Stage 1a establishes the data/config foundation; actual transfer quota accounting is implemented with transfer workflows.
8. **Account and admin data:** include role/status fields, normalized unique email, verification state, plan association, created/updated timestamps, invitation audit fields, and minimal admin audit events. Admin actions must be authorized server-side and audited.

### Stage 1b — Browser identity and recovery (requires separate approval)

1. Generate the v1 P-256 ECDH identity keypair in the browser before registering any key. Record the algorithm and key format explicitly in every public-key record.
2. Generate a canonical fingerprint from a stable, canonical encoding of the public key and algorithm identifier (SHA-256, displayed in grouped form). Register public key, fingerprint, key version, status and creation timestamp.
3. Encrypt the private-key export locally with AES-GCM under a key derived from the user's password using Argon2id. Use a unique random salt and nonce; persist KDF name/version/parameters and cipher metadata with the encrypted blob. Derive the recovery wrapping key independently from the 12-word recovery phrase with a different salt and domain-separated context.
4. Show the recovery phrase once, then require re-entry of selected word positions (for example, words 3, 7 and 11) before the user can finish signup. Never send phrase words or a full phrase to the server.
5. Implement password change and both password-reset branches described in **Password reset and key consequences** below.
6. Implement key versioning and revocation. A key version is immutable; key rotation creates a new version and never overwrites an old public key record.
7. Implement the local recipient-key trust pin store and key-substitution protections described below.
8. Automated crypto and privacy tests must cover correct/incorrect password unwrap, recovery unwrap, wrong phrase, nonce/salt uniqueness, key versioning, fingerprint stability, reset consequences, and proof that plaintext keys/passwords/phrase words are absent from actual HTTP request bodies and application logs.

### Floot auth resource: scope and customization assessment

Floot's documented `auth` resource provides email/password authentication, session authentication, a generated `JWT_SECRET`, and seeded auth pages, endpoints and helpers. Provisioning also provisions a Floot-managed PostgreSQL database if one is not already attached. Floot's test-account guide documents the seeded `users` and `user_passwords` records, bcryptjs password hashes, and the `floot_built_app_session` cookie used by the seeded login flow. Floot also provides trusted client-IP metadata and a built-in email-sending package without a separate email resource.

This is a practical base for Raven's account credentials and sessions, but it is not a complete Raven account policy out of the box. Raven must add invite records and atomic invite consumption, verified-email state and token lifecycle, first-admin bootstrap, Raven roles and account status, `plans` and `users.plan_id`, generic anti-enumeration responses, account-keyed durable rate limits, encrypted private-key backup fields, public-key versioning and fingerprints. These additions should extend the seeded auth schema/endpoints rather than replace the password/session core unless inspection of the generated implementation proves a hard incompatibility.

Before customizing, inspect the exact generated auth files and verify whether its reset flow, signup response, session revocation and email behavior can be adapted without patching platform-owned internals. If a requirement cannot be met safely, isolate only that missing capability behind Raven-owned endpoints/tables; do not rebuild password verification or sessions wholesale without documenting the specific blocker. No auth resource has been provisioned yet.

### Password reset and key consequences

- **Recovery phrase available:** user supplies the phrase locally; browser derives the recovery wrapping key, decrypts the existing private key, then encrypts/re-wraps that same key with a new password-derived Argon2id key and fresh salt/nonce. Identity and access to old transfers remain intact. The phrase is never sent to the server.
- **Recovery phrase unavailable:** password reset can restore account sign-in only. Before confirmation, show a prominent irreversible warning: a new P-256 identity keypair will be generated, the previous public-key version will be marked revoked, and transfers whose file keys were wrapped to the old private key will become unreadable to this account. After explicit confirmation, register the new key version and revoke the old one. Do not imply that old encrypted transfers can be recovered by administrators.
- Public login/reset responses remain generic regardless of whether the email exists. The user-facing reset page may explain consequences only after a valid recovery step or authenticated account context, without disclosing account existence to an unauthenticated requester.

### Recipient key-substitution protection

The server's public-key directory is a delivery mechanism, not an independent proof of identity. A malicious or compromised server could attempt to replace a recipient's key, so the client must detect changes:

- On first send to a recipient, show the recipient's key fingerprint clearly and require the sender to acknowledge it before encrypting/sharing. Encourage verification with the recipient through an independent channel.
- Store the observed recipient user ID, key version, fingerprint, algorithm and first-seen timestamp in a client-side trust-pin store (IndexedDB). This local pin is authoritative for that browser profile; a server response must never silently overwrite it.
- On later sends, compare the fetched key against the pinned fingerprint. If the fingerprint or key version changes, show a blocking **Key changed** warning with old and new fingerprints; require explicit re-verification before sending.
- Keep immutable public-key version history in `user_keys`. The Stage 1 data model must also include a server-side `recipient_key_observations` audit/replication record keyed by observing user, recipient and device identifier, but it is not a substitute for the local pin and must not be treated as proof against a malicious server.
- The full first-use and changed-key UX is delivered with the Stage 4/5 encryption and sharing flows; Stage 1 establishes the schema, fingerprint format and client storage contract.

### Stage 1 data model additions

- `users`: add `plan_id`, `email_verified_at`, `status`, `role`, and normalized unique email.
- `plans`: plan key/name, configurable limits, feature flags, active state and version/effective timestamps.
- `invitations`: email, token hash, expiry, consumed timestamp, created-by admin and audit timestamps.
- `email_verification_tokens`: user/email reference, token hash, expiry and consumed timestamp.
- `user_keys`: immutable key version, algorithm (`ECDH-P-256`), public key, fingerprint, status, created/revoked timestamps.
- `encrypted_private_key_backups` (or equivalent columns on users): ciphertext blob, cipher, nonce, password KDF identifier/version/parameters/salt, recovery KDF identifier/version/parameters/salt. No plaintext secrets.
- `recipient_key_observations`: observer user, recipient user, device identifier, observed key version/fingerprint and first/last observed timestamps. The browser's IndexedDB pin remains authoritative.
- `auth_rate_limits` or equivalent durable counters: operation, account/email hash where applicable, IP key, window and count.
- `admin_audit_events`: admin actor, action, target, timestamp and minimal safe metadata.

### Automated privacy and anti-enumeration tests

Tests must inspect actual serialized request bodies at the network boundary and captured application logs, not merely mock helper arguments. Assert that passwords, recovery phrase words/full phrase, plaintext private-key exports and derived wrapping keys never appear in requests or logs. Test login/signup/reset with registered, unregistered, invited, uninvited, verified and unverified addresses and assert the same public response shape/status where the operation should not disclose existence. Ensure test fixtures use synthetic accounts and reserved example domains.

### Argon2id dependency feasibility

Floot's supported dependency installer accepted and installed `hash-wasm@4.13.0` in this project. A Node VM smoke test imported `argon2id` from `hash-wasm`, ran Argon2id with test-only parameters, and returned a 64-character hexadecimal digest successfully. This confirms installation and server-VM execution in Floot; it does **not** yet prove browser bundling, Web Worker execution, mobile WebView behavior, performance, or production security. Stage 1b must run browser-side tests, inspect the dependency/license and release history, and benchmark parameters on target devices. Do not fall back to PBKDF2 or another weaker KDF. Package reference: [hash-wasm on npm](https://www.npmjs.com/package/hash-wasm).

### Email sending-domain setup required from the owner

Floot's built-in `@floot/email` package sends from a domain enabled in the project's **Services → Email** area. The owner must control a domain or subdomain and have access to its DNS settings. Recommended: a dedicated subdomain such as `mail.yourdomain.com`; this does not need to be the app's hosting/custom domain. In Services → Email, choose **Add email domain**, enter the chosen domain/subdomain, then publish the exact DNS records Floot displays (or use its automatic setup if the DNS provider is supported). Wait for verification and enable sending. Floot verifies the sending domain through DNS; follow the exact records shown in its setup flow rather than guessing or adding unrelated records. No inbound-email setup is required for outbound verification messages. Without a verified sending domain, preview messages fall back to a Floot platform sender that only reaches the workspace owner (free-plan limit: 10/day), so that fallback is not sufficient for real user verification. A hosting custom domain is not required.

## Floot platform feasibility (design assessment only)

This section records what Floot's current first-party guides describe. It is not a decision to replace the preferred stack, and no storage/database resource has been provisioned as part of this assessment.

### File storage — `@floot/storage`

Floot's `user-app-storage` guide describes a backend SDK that creates pre-signed URLs. The browser uploads bytes directly to the storage provider; file bytes must not transit an API endpoint or be stored in Postgres.

- **Single-object upload:** up to 100 MB per object. The SDK returns a pre-signed PUT URL valid for 15 minutes and the required headers. An 8 MiB encrypted chunk fits within this documented limit.
- **Multipart upload:** up to 5 GB per file, but only when the Floot project owner is on a paid plan. The documented part size is 16 MiB, and part URLs remain valid for 12 hours. This is a different mechanism from storing our own 8 MiB chunk objects.
- **8 MiB encrypted chunks:** supported by the documented single-object upload path. Each application chunk can be a separate immutable private object.
- **Resumability:** supported at the application level by tracking each independently uploaded chunk in Postgres and retrying only missing chunks. If a chunk's 15-minute URL expires, the client requests a fresh URL. Floot multipart also supports retrying individual 16 MiB parts, but is paid-plan-only and is not required for the proposed one-object-per-chunk protocol.
- **Live chunk-ready events:** storage itself does not provide the event; after a chunk is stored and its metadata is committed, the API can publish a realtime event (see below).
- **Constraints to evaluate:** private files are served through signed read URLs; Floot documents storage in the US region. Its optional S3 Transfer Acceleration can improve ingress from distant regions, but the guide lists an additional usage charge. Confirm actual account quotas, retention, pricing, and regional performance before selecting it for production.

**Possible paths (no choice made):**
1. Use Floot Storage for one encrypted object per 8 MiB chunk. This fits the documented 100 MB single-object path and supports application-level resume.
2. Use Floot multipart for a single larger object only if the paid-plan requirement, 16 MiB part size, and whole-file completion behavior fit the product. Do not assume an unfinished multipart object's parts are independently downloadable for live delivery.
3. Use an external S3-compatible provider such as Cloudflare R2 for chunk objects and signed URLs, while retaining Floot for the app/API, Postgres metadata, and realtime signalling. This preserves the preferred S3-compatible boundary but introduces an external service, credentials/connection setup, and separate cost/limits to review.

### Realtime — `@floot/realtime`

Floot's `floot-realtime` guide describes a multi-tenant WebSocket pub/sub service with server-side `publish(channel, data)`, scoped channel tokens, reconnecting clients, and live-query helpers.

- **8 MiB encrypted chunks:** realtime is not the file transport and should never carry chunk bytes. It can carry a small event containing transfer ID, chunk index, and manifest version.
- **Resumability:** realtime does not make uploads resumable. The Postgres manifest and object store remain authoritative; clients reconcile the manifest after reconnect.
- **Live chunk-ready events:** supported. After a chunk upload succeeds and its metadata transaction commits, the backend can publish a narrowly scoped `chunk-ready` event. The recipient then fetches the object from storage.
- **Important limitation:** pub/sub is not a durable event log; a disconnected or late subscriber can miss a signal. Re-fetching the authoritative manifest on reconnect is mandatory. Channel grants must be scoped to recipients authorized for that transfer.

### Database — Floot-managed PostgreSQL

Floot's resource guide documents an optional managed PostgreSQL database (Neon) provisioned for the project, with `FLOOT_DATABASE_URL` supplied to the backend. Floot's database stack uses postgres-js and Kysely.

- **8 MiB encrypted chunks:** the database should store chunk metadata and object keys, not the chunk bytes. The encrypted object itself belongs in object storage.
- **Resumability:** suitable for durable transfer manifests and per-chunk status records; it is not the byte-transfer mechanism.
- **Live chunk-ready events:** the API can commit chunk metadata and then publish through `@floot/realtime`. Do not assume database writes automatically emit realtime events.
- **Current project state:** this assessment does not provision a database or create tables. Database availability and plan/compute settings must be checked before implementation.

### Floot feasibility summary

| Design need | Floot capability | Assessment |
|---|---|---|
| Store one 8 MiB encrypted chunk | Pre-signed single-object PUT up to 100 MB | Supported by documented limits |
| Resume a multi-chunk upload | Independent chunk objects + Postgres manifest + retry | Supported at application level |
| Resume one large object via multipart | Up to 5 GB, 16 MiB parts, paid plan | Supported with plan/part-size constraints |
| Live chunk-ready notification | WebSocket pub/sub via `@floot/realtime` | Supported as a signal; manifest reconciliation required |
| Durable metadata | Managed PostgreSQL (Neon) | Suitable for metadata, not file bytes |

**No architecture change is approved by this document.** Before Stage 1/implementation, the owner must choose whether to use Floot Storage for independent encrypted chunk objects or an external S3-compatible store (for example R2). The choice should be based on account plan, quotas, total storage/egress costs, regional performance, and operational portability.

## Floot adaptation policy

Preferred stack: TypeScript, PostgreSQL, and S3-compatible object storage. Floot may provide managed Postgres, serverless endpoints, realtime, and storage SDKs. Before substituting any component, record the preferred component, Floot replacement, exact constraint or benefit, and effects on portability, resumability, object size, signed URLs, cost, and data ownership. Do not add paid services or change architecture without approval.

If Floot storage cannot safely support large encrypted chunk objects and resumable uploads, stop and present alternatives instead of silently changing the design.

## Security and operations

Use least-privilege signed URLs, keep credentials server-side, and avoid logging filenames, key material, signed URLs, or sensitive identifiers. Threat-model account takeover, recipient-key substitution, malicious manifests, replay, nonce misuse, leaked share links, unauthorized chunk access, storage URL leakage, and object replacement races. Quotas, retention, deletion, rate limits, abuse reporting, and legal policy must be settled before public launch.

## Remaining open decisions

- Exact Argon2id parameter profile after browser-device benchmarking and dependency review.
- Exact session lifetime and refresh/rotation policy after inspection of Floot's generated auth implementation.
- Owner's email-sending domain/subdomain and DNS setup.
- Operational storage quotas, egress costs, and regional performance under real beta traffic.
- Detailed admin role assignment and report-triage workflow for later abuse-control stages.
- Whether to sync recipient-key trust pins across a user's devices; local IndexedDB pins remain the v1 trust baseline.

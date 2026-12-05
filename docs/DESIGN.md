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

The user's identity-key algorithm and recipient key-wrapping scheme must be selected and threat-modelled before implementation. The approved private-key-at-rest and recovery policy is recorded in **Decisions (approved)** below. Public keys may be stored by the service; private keys remain client-side and must be protected at rest. Do not add server-readable key escrow.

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

- Identity-key algorithm and recipient key-wrapping scheme, including compatibility across supported browsers.
- Session lifetime, refresh/rotation policy, and account recovery UX details.
- Exact Argon2id parameter profile after browser-device benchmarking and dependency review.
- Email verification provider/domain and invite issuance/administration workflow.
- Operational storage quotas, egress costs, and regional performance under real beta traffic.
- Admin role assignment, audit trail, and report triage workflow.

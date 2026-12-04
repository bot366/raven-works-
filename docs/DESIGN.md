# Raven Works — Technical Design

## Product goal

Raven Works transfers large files reliably between people over unstable networks. It supports resumable transfers, asynchronous store-and-forward delivery, and live downloads while upload is still in progress.

## Core requirements

1. Upload and download progress must survive network interruptions and page reloads.
2. A sender may go offline after the file has been uploaded successfully; the recipient can download later.
3. A recipient may begin downloading verified chunks while the sender is still uploading.
4. File encryption and decryption happen in the browser. The server and object storage must not receive plaintext or unwrapped file keys.

## Proposed architecture

- **Browser client:** file selection, chunking, SHA-256 hashing, encryption/decryption, resumable state, and local download assembly.
- **TypeScript API:** accounts, transfer metadata, authorization, chunk manifests, signed storage requests, and expiry policy.
- **PostgreSQL:** users, public keys, transfers, chunk metadata, recipient grants, and activity records.
- **S3-compatible object storage:** encrypted chunk objects. The API issues short-lived pre-signed upload/download URLs where supported.
- **Realtime signalling:** WebSocket events or polling notify recipients when new chunks become available. This is signalling only; the object store remains the data path.

## Chunk and resume model

- Initial target chunk size: 8 MiB; make it configurable after performance testing.
- Each chunk has a transfer ID, zero-based index, byte range, ciphertext size, and SHA-256 digest.
- The API records accepted chunk metadata only after the storage operation is confirmed.
- On reconnect, the client retrieves the accepted chunk manifest and uploads only missing chunks.
- Downloads verify ciphertext chunk hashes before decryption and persist progress locally (for example, IndexedDB).
- Final file assembly must preserve the original chunk order and verify the completed output where a whole-file digest is available.

## Encryption design — to be validated

- Generate a fresh random file key per transfer in the browser.
- Encrypt each chunk with AES-GCM and a unique nonce; never reuse a nonce with the same key.
- Bind transfer ID, chunk index, and relevant manifest version as authenticated additional data to prevent chunk substitution or reordering.
- Share the file key only by wrapping it for the intended recipient's public key.
- Keep private keys and plaintext file keys out of API requests, logs, analytics, and server storage.
- Select and document the recipient key agreement/wrapping scheme, key rotation, backup, and recovery behavior before implementing account key management.

## Initial data model (conceptual)

- `users`: account identity and authentication metadata.
- `user_keys`: public-key versions and lifecycle metadata; never store plaintext private keys.
- `transfers`: owner, filename metadata, total size, chunk size/count, state, timestamps, and expiry.
- `transfer_chunks`: transfer ID, index, object key, ciphertext size, and digest.
- `transfer_recipients`: recipient access and wrapped file-key material.
- `transfer_events`: bounded audit/activity records without file contents or secret material.

Exact columns, indexes, retention, and constraints will be finalized with migrations in the relevant implementation stage.

## Security and operational requirements

- Enforce authorization for every transfer and chunk operation.
- Use short-lived, narrowly scoped storage URLs; never expose storage credentials to browsers.
- Validate chunk index, size, digest format, transfer ownership, and state transitions server-side.
- Apply quotas, rate limits, expiry, and cleanup for abandoned transfers.
- Avoid logging filenames or metadata unnecessarily; never log encryption keys or file contents.
- Use TLS for all network communication.

## Live transfer behavior

Live and asynchronous delivery use the same chunk manifest and storage mechanism. The recipient is notified when a chunk is committed and fetches it from storage. If the sender disconnects, the recipient continues with available chunks and resumes when more arrive. Realtime events must not be treated as proof that a chunk exists; the API/storage manifest is authoritative.

## Floot adaptation

Floot may provide its own application/runtime conventions. Preserve the logical client/API/storage boundaries and document any implementation-specific adaptation. Do not silently replace PostgreSQL or S3-compatible storage assumptions with a materially different architecture.

## Decisions still open

- Recipient key backup and account recovery model.
- Whether unauthenticated link recipients are supported, and how key material is delivered safely.
- Default and maximum transfer expiry, quotas, and abuse handling.
- Exact public-key wrapping/key agreement scheme and key rotation strategy.
- Whether the first release supports multiple recipients per transfer.

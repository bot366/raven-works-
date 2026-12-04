# Raven Works — Roadmap

Work proceeds one stage at a time. Each stage is reviewed before the next begins. Do not merge later-stage branches without explicit approval.

## Stage 0 — Setup and design

- [x] Create project README and design documentation.
- [ ] Add initial client/server repository structure and ignore rules.
- [ ] Confirm Floot/GitHub synchronization and source-of-truth workflow.
- [ ] Review architecture and resolve blocking design questions.

## Stage 1 — Accounts and keypairs

- [ ] Account registration, login, and session lifecycle.
- [ ] Browser-side keypair generation and public-key registration.
- [ ] Define private-key protection, backup, recovery, and rotation.

## Stage 2 — Chunked upload and resume

- [ ] Create transfer and chunk manifest APIs.
- [ ] Split files into configurable chunks (initial target: 8 MiB).
- [ ] Hash chunks with SHA-256 and upload to object storage.
- [ ] Resume by querying the server for missing chunks.

## Stage 3 — Chunked download and resume

- [ ] Authorized chunk manifest and download URLs.
- [ ] Verify chunk hashes and persist download progress in IndexedDB.
- [ ] Resume after reload or network interruption.
- [ ] Assemble chunks in the correct order and verify the completed file.

## Stage 4 — End-to-end encryption

- [ ] Finalize and document key agreement/wrapping design.
- [ ] Encrypt each chunk in the browser with AES-GCM and unique nonces.
- [ ] Bind chunk identity to authenticated additional data.
- [ ] Wrap file keys for recipients; verify the server never receives plaintext keys.

## Stage 5 — Sharing and asynchronous delivery

- [ ] Recipient permissions and wrapped-key delivery.
- [ ] Sender can finish upload and go offline.
- [ ] Recipient can retrieve the transfer later.
- [ ] Expiry and revocation behavior.

## Stage 6 — Live transfer

- [ ] Notify recipients when chunks are committed.
- [ ] Download available chunks while upload continues.
- [ ] Fall back to polling/reconnect behavior when realtime is unavailable.

## Stage 7 — Quotas, expiry, and abuse protection

- [ ] Per-account and per-transfer limits.
- [ ] Rate limits and abuse reporting/response process.
- [ ] Expiry jobs and reliable object cleanup.
- [ ] Operational metrics without collecting file contents or secrets.

## Stage 8 — Polish and testing

- [ ] Automated unit, integration, and end-to-end tests.
- [ ] Network interruption and resume tests.
- [ ] Security review and threat-model review.
- [ ] Accessibility, responsive layout, and performance checks.
- [ ] Deployment and recovery runbooks.

## Later, outside the initial release

- WebRTC peer-to-peer acceleration where it is safe and beneficial.
- Dedicated mobile applications.

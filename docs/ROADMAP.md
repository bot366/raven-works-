# Raven Works — Roadmap

Complete one stage at a time. At each stage boundary, report files changed, tests and results, known gaps, and wait for owner approval.

## Stage 0 — Setup and design
- [x] Repository structure and project documentation.
- [x] Architecture, security boundaries, assumptions, and open decisions documented.
- [x] Floot workspace and design foundation created.
- [x] GitHub/Floot source-of-truth and manual synchronization workflow documented and mirrored.
- [x] No runtime transfer functionality added; Stage 0 remains documentation and setup only.

## Stage 1 — Accounts and keypairs
- [ ] Registration, sign-in, and session handling.
- [ ] Browser-generated public/private keypairs.
- [ ] Public-key registration and versioning.
- [ ] Approve private-key protection and recovery design.
- [ ] Authorization and key-lifecycle tests.

## Stage 2 — Chunked upload with resume
- [ ] Versioned transfer manifest and chunk metadata.
- [ ] Configurable chunking, initially targeting approximately 8 MiB.
- [ ] SHA-256 chunk hashing.
- [ ] Encrypted chunk upload through scoped signed URLs or approved platform equivalent.
- [ ] Missing-chunk reconciliation and retry.
- [ ] Interrupted-upload tests.

## Stage 3 — Chunked download with resume
- [ ] Recipient authorization and chunk listing.
- [ ] Chunk download and integrity verification.
- [ ] IndexedDB persistence across tab/browser restarts.
- [ ] Ordered assembly and final size verification.
- [ ] Interrupted-download tests.

## Stage 4 — Encryption
- [ ] Finalize reviewed key-wrapping algorithm and threat model.
- [ ] Random per-file key and AES-GCM per chunk.
- [ ] Unique nonce handling and authenticated chunk context.
- [ ] Recipient key wrapping and browser-side decryption.
- [ ] Verify stored server content is ciphertext.

## Stage 5 — Sharing and async delivery
- [ ] Recipient grants and invitations.
- [ ] Sender can go offline after upload completes.
- [ ] Recipient can retrieve later.
- [ ] Expiry and revocation semantics.
- [ ] Decide account-required versus link-based sharing.

## Stage 6 — Live transfer
- [ ] Realtime chunk-ready signalling.
- [ ] Recipient downloads available chunks during upload.
- [ ] Reconnect reconciliation against authoritative manifest.
- [ ] Interruption, ordering, and concurrency tests.

## Stage 7 — Quotas, expiry, and abuse protection
- [ ] Per-user quotas.
- [ ] Expiry cleanup and deletion verification.
- [ ] Rate limits and abuse reporting.
- [ ] Operational/legal policy review before public access.

## Stage 8 — Polish and testing
- [ ] Responsive and accessible UX.
- [ ] Network interruption, retry, and concurrency test matrix.
- [ ] Security review and dependency audit.
- [ ] Observability without sensitive data leakage.
- [ ] Deployment and launch-readiness checklist.

## Later
- [ ] Optional WebRTC peer-to-peer transport.
- [ ] Native mobile app.

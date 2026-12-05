# Raven Works — Roadmap

Complete one stage at a time. At each stage boundary, report files changed, tests and results, known gaps, and wait for owner approval.

## Stage 0 — Setup and design
- [x] Repository structure and project documentation.
- [x] Architecture, security boundaries, assumptions, and open decisions documented.
- [x] Floot workspace and design foundation created.
- [x] GitHub/Floot source-of-truth and manual synchronization workflow documented and mirrored.
- [x] No runtime transfer functionality added; Stage 0 remains documentation and setup only.

## Stage 1a — Accounts, access and plans (review gate)
- [ ] Evaluate and provision Floot's built-in email/password + session auth as the base; inspect generated files before customization.
- [ ] Invite-only registration: admin-created, single-use, email-bound, expiring invitations.
- [ ] First-admin bootstrap with a one-time protected setup path.
- [ ] Email verification using Floot's built-in email service.
- [ ] Login/logout, session expiry/revocation, and generic anti-enumeration responses.
- [ ] Signup, login, verification and reset rate limits with trusted IP and durable account-keyed counters.
- [ ] Plans table/configuration and users.plan_id; configure the initial free tier.
- [ ] Stage 1a authorization, invitation, email, session and rate-limit tests.
- [ ] Stop and report for owner review before Stage 1b.

## Stage 1b — Browser identity and recovery (requires separate approval)
- [ ] Generate P-256 ECDH identity keypair in browser.
- [ ] Argon2id password wrapping using maintained hash-wasm WebAssembly package; benchmark browser/Web Worker parameters.
- [ ] Generate 12-word recovery phrase and selected-word confirmation.
- [ ] Recovery-based password reset and new-key reset path with irreversible-loss warning.
- [ ] Public-key registration, immutable key versions, SHA-256 fingerprints and revocation.
- [ ] Client-side recipient-key trust pins and key-changed detection contract.
- [ ] Automated cryptographic tests and real request-body/log privacy tests.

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

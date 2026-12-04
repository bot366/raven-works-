# Raven Works

Raven Works is a web application for reliable large-file transfer over unstable networks. It combines resumable chunked transfers, asynchronous store-and-forward delivery, live transfer, accounts, and browser-based end-to-end encryption.

## Project status

Stage 0 — setup and design. See [docs/DESIGN.md](docs/DESIGN.md) and [docs/ROADMAP.md](docs/ROADMAP.md).

## Principles

- Resume uploads and downloads after interruptions.
- Allow senders to go offline after a successful upload.
- Support live downloads as chunks arrive.
- Encrypt files in the browser; the server must not receive plaintext or unwrapped file keys.
- Keep secrets, private keys, and environment files out of version control.

## Planned stack

TypeScript, PostgreSQL, and S3-compatible object storage. Architecture changes require explicit approval.

# Raven Works

Raven Works is a browser-first large-file transfer app designed for unreliable networks. It combines resumable chunk transfers, store-and-forward delivery, optional live delivery, and browser-side end-to-end encryption.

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

## Source of truth and Floot workflow

- **GitHub is the canonical source of truth** for project code and documentation. The default branch is `main`; later implementation stages use their own branches and are merged only with approval.
- **Floot is the live development workspace** used to build and preview the application. Its current project is named Raven Works. It is not a second independent source of truth.
- Changes are made and committed in GitHub first. The corresponding files are then mirrored into Floot at their agreed paths (human-facing project docs live under `static/__dev/docs/`).
- After mirroring, compare the complete file contents (or SHA-256 hashes) on both sides. Record the GitHub commit and confirm the Floot copies match before treating a documentation change or stage as reconciled.
- Do not make an untracked change only in Floot. If a Floot-side edit is necessary, backport it to GitHub, commit it there, then mirror the committed version back into Floot.
- At each stage boundary, reconcile every changed file and report any files that could not be synchronized. Do not claim automatic synchronization: no automatic GitHub↔Floot sync has been configured or verified.

This workflow is currently a deliberate manual mirror. It prevents silent divergence by making GitHub commits authoritative and requiring a content comparison after every mirror. No production publish is implied by editing the Floot workspace.

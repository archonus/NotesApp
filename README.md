# Notes App Monorepo

This repository is a small monorepo for a notes app with a SwiftUI iOS client and a Rust backend.

The goal of the project is not feature breadth. It is a compact foundation that shows how the codebase is organized, how the mobile app talks to the backend, and how Bazel fits into the build story.

## Repository Layout

- `apps/ios/NotesApp` - the iOS client, written in SwiftUI.
- `backend` - the Rust HTTP service.
- `shared` - shared Rust domain and API contract types.
- `SYSTEM_DESIGN.md` - architecture and performance notes.
- `TEST_PLAN.md` - how to verify the system.
- `RETROSPECTIVE.md` - decision log and tradeoffs.

## What It Does

The app lets a user:

- create a note
- list saved notes
- delete a note
- sync the data against a local Rust API

The backend keeps notes in memory and exposes JSON endpoints for CRUD operations.

## Build and Run

### Rust backend

Run locally with Cargo:

```bash
cargo test
cargo run -p notes-backend
```

The backend binds to `127.0.0.1:8080` by default. Set `BIND_ADDR` to change it.

### iOS app

The client is set up as a Bazel-built SwiftUI app. On macOS with the Apple toolchain installed, the intended build entry point is:

```bash
bazel build //apps/ios/NotesApp:notes_app
```

To run it in Xcode, point the app at the backend base URL `http://127.0.0.1:8080`.

## Bazel

Bazel is wired in through `MODULE.bazel`, `.bazelrc`, and the BUILD files under `backend`, `shared`, and `apps/ios/NotesApp`.

The Bazel setup assumes the standard `rules_rust` and `rules_apple` module ecosystem. The Rust code is fully testable with Cargo as well, which keeps the feedback loop fast in this environment.

## Assumptions and Limitations

- Notes are stored in memory, so they reset when the backend restarts.
- There is no authentication or multi-user support.
- The iOS app expects the backend to be reachable on the local network or simulator loopback.
- The Apple build path requires macOS and the Xcode toolchain.

## Agent-Friendly Structure

The repo is intentionally split into small, obvious units.

- The data model lives in `shared`, so the backend logic does not duplicate the contract.
- The backend request handlers are thin wrappers around a store.
- The iOS client separates networking, state, and UI into separate files.
- Documentation is top-level and direct, so an agent can find the architecture and constraints quickly.

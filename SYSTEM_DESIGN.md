# System Design

## Overview

This repository is a notes app monorepo with three runtime pieces:

- a SwiftUI iOS client
- a Jetpack Compose Android client
- a Rust backend service

The clients are organized as a classic view, view model, and data layer split. The view layer stays declarative, the view model owns screen state and user actions, and the data layer handles local persistence plus network sync. The backend exposes a small JSON API and keeps enough history to support lightweight conflict handling without introducing a larger service stack.

## iOS Client Architecture

The iOS app lives under `apps/ios/NotesApp` and is intentionally split into small, role-based files.

### Data layer

The core domain types are defined in `Note.swift`:

- `Note` is the editable app model.
- `NoteMetadata` holds the list view summary fields plus sync metadata.
- `NoteContent` stores the note body separately from metadata.
- `CreateNoteRequest` and `UpdateNoteRequest` mirror the backend payloads.

`NotesAPIClient` is the HTTP boundary. It knows how to call the backend endpoints, decode JSON, and normalize backend errors into local client errors. The client uses metadata endpoints as part of the sync flow so the app can compare note freshness without downloading every body on every refresh.

`NotesLocalStore` is the persistence layer. It stores notes in SQLite under the app support directory and keeps metadata, content, version deltas, and pending sync actions separate. Access is serialized on a dedicated queue, and each write is wrapped in a transaction so local state stays coherent even if sync fails midway.

`NotesRepository` coordinates the client and the store. It loads local notes, computes sync state, writes changes locally first, and then attempts to push or reconcile those changes with the backend. It also tracks failed sync work and retries it later with backoff-aware pending actions.

### View model

`NotesViewModel` is the screen coordinator. It owns `NotesUiState`, exposes user actions, and keeps business rules out of the SwiftUI view.

Its responsibilities are:

- load the local cache on startup
- trigger background sync when the snapshot is not current
- manage editor state for creating and editing notes
- validate save input before dispatching work to the repository
- surface sync and save failures as state, not as direct view logic

The view model starts in a loading state, renders cached notes quickly, and only then syncs against the backend. That keeps the app responsive even if the network is slow or unavailable.

### View layer

`ContentView` is a pure presentation layer on top of the view model. It renders either the note list or the editor depending on the current UI state, and it never reaches into networking or storage directly.

`SyncStatusIndicator` is a small reusable status control. It reflects the current sync state and can trigger a manual sync when that makes sense.

The screen uses a state-driven flow:

- list view for browsing notes
- editor view for create/edit operations
- inline loading and sync indicators
- a single error surface for user-facing failures

## Backend Architecture

The backend lives under `backend` and uses Axum on top of Tokio.

### API layer

`backend/src/api.rs` defines the HTTP router and request handlers. The service exposes:

- `GET /healthz`
- `GET /api/notes`
- `GET /api/notes/ids`
- `GET /api/notes/metadata`
- `GET /api/notes/:id`
- `POST /api/notes`
- `PUT /api/notes/:id`
- `DELETE /api/notes/:id`
- `GET /api/notes/:id/versions/:version_number`

The handlers stay thin. They parse input, call the store, and map domain errors to HTTP responses.

### Storage layer

`backend/src/db.rs` contains the SQLite implementation. It stores the current note row, the body in a separate table, and a version history that preserves per-update diffs plus snapshot rows. That gives the backend a fast current-state path while still retaining enough history to reconstruct older versions.

### Diffs and version replay

The backend computes diffs at the store layer when a note changes. For each update, it compares the previous persisted title and body with the newly resolved values to generate text patches. Those patches are stored in `note_versions.title_diff` and `note_versions.body_diff` alongside the version number and timestamp.

The first version of a note gets a full snapshot row in `note_version_snapshots`, and later versions add another full snapshot whenever the version number is a multiple of the snapshot interval. That snapshot acts as the anchor for reconstruction. When the backend needs an older version, it finds the closest snapshot at or before the requested version number and replays the intermediate diffs in order with `diffy::apply` until it reaches the target revision.

This version history supports stale-client updates. If a client includes an older `last_sync_at` value, the store reconstructs the server state around that sync point, performs a three-way merge with, and then writes the merged result as the next version. This keeps the fast current-state path intact while still preserving changes made by a lagging client when the fields do not conflict.

`backend/src/store.rs` wraps the database in a synchronized store facade. The store validates incoming payloads, creates notes, applies updates, reconstructs versions when needed, and performs delete checks before removal. It also handles the merge path when a client submits an update with an older sync baseline.

The backend entry point wires this together by opening the database path from `DB_PATH`, constructing `NotesStore`, and serving the Axum router on the configured bind address.

## Data Flow

1. The app launches and the view model asks the repository to load local notes.
2. The repository reads SQLite metadata and bodies, then derives a sync status for the snapshot.
3. If the snapshot is not current, the view model starts a background sync.
4. Sync first retries any pending local actions, then compares remote metadata with local metadata.
5. For remote-only or newer remote notes, the repository downloads the full note body and stores it locally.
6. For local changes, the repository sends `PUT` or `POST` requests using the local note data and sync baseline.
7. Deletes remove the local note immediately, then attempt to delete the backend copy.

That flow keeps the UI responsive and makes the local cache the source of truth for presentation, while the backend remains the durable sync target.

## Sync actions and retry strategy

Both clients maintain an explicit table of pending sync actions so uploads and deletes do not block the UI. On iOS this is surfaced by `NotesLocalStore`'s `sync_actions` table, which records one row per `(note_id, action_type)` with fields:

- `attempts` — how many times the action has been attempted
- `last_attempt_at` — timestamp of the last attempt
- `next_attempt_at` — earliest timestamp when the action should be retried

When a local write fails to reach the backend the repository records a failed action via `recordFailedSyncAction(noteId:type:)`. That call upserts a row and computes an exponential backoff using `min(2^attempts * 1000ms, 3_600_000ms)` to set `next_attempt_at`. Pending actions are returned in order by `getPendingSyncActions()` and retried by the repository during the next sync pass.

Important properties of this approach:

- Local-first UX: user saves and deletes complete locally; sync happens in the background and does not block the editor.
- Durable retry state: pending actions survive app restarts because they are persisted to SQLite.
- Backoff and spacing: exponential backoff avoids tight retry loops while still converging when connectivity returns.
- Manual override: the UI exposes an explicit sync trigger (`SyncStatusIndicator` → `syncNow`) that forces retrying pending actions immediately when the user requests it.

The store also provides helpers to clear individual or all actions for a note after a successful sync, keeping the action list compact and focused on outstanding work.

## Tradeoffs

### Local-first iOS persistence

The iOS app persists to SQLite rather than depending on the backend for every interaction. That adds some complexity in the repository and sync logic, but it keeps the interface usable offline and makes startup faster because the app can render cached data immediately.

### Separate metadata and content tables

Splitting metadata from content makes list rendering cheaper and keeps sync comparisons lightweight. The downside is extra schema and a little more orchestration in the store.

### Version history in the backend

The backend keeps note versions and snapshots so it can reconstruct past states and support the simple merge logic already used by the clients. It stores full snapshots periodically so reconstruction does not need to replay the entire history from version 1. That is more work than a plain key-value store, but it gives a better foundation for concurrent edits without needing a full collaboration system.

The merging strategy used is very simple, and notably will display the unmerged contents to the user if automatic merging fails. This is deemed acceptable since the user can then manually resolve the conflict. Due to time limitations, no UI support is implemented for this case, and this is a future extension.


## Performance Considerations

The current design keeps the hot path short.

- The iOS app renders from local SQLite before it waits on the network.
- The repository uses metadata-first sync checks to avoid unnecessary full-body downloads.
- Pending actions are retried locally with backoff instead of blocking the UI.
- The backend request handlers do little more than decode, validate, and delegate.
- SQLite keeps storage local and fast for the small notes dataset this app targets.

For the scope of this exercise, that provides low latency without introducing a heavier service layer or remote database dependency.

## Bazel Notes

Bazel is the repository-level build entry point for the monorepo. The design keeps the source tree easy to map to build targets: one directory per major component, small source files with a single responsibility, and clear boundaries between UI, data, and backend storage code.

## Agent Readability

The repository is intentionally easy to navigate for both people and coding agents.

- UI, view model, and data code are separated in the iOS client.
- Backend routing, store logic, and database code are split by runtime responsibility.
- Shared request and response types live in the Rust contract crate.
- File names describe the role of the code rather than the implementation detail.

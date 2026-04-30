# System Design

## Overview

This repository contains a two-process notes system:

- a SwiftUI iOS client
- a Jetpack Compose Android client
- a Rust HTTP backend
- a small shared Rust contract crate

The client owns presentation and user interaction. The backend owns persistence for the current session and serves the JSON API. The shared crate keeps the request and response types consistent within the Rust side of the monorepo.

## Components

### iOS client

The iOS app lives under `apps/ios/NotesApp`.

Responsibilities:

- render the notes UI
- fetch notes from the backend
- create and delete notes
- keep UI state isolated from transport concerns

The client uses a small `NotesAPIClient` for HTTP and a `NotesViewModel` for state management.

### Android client

The Android app lives under `apps/android/NotesApp`.

Responsibilities:

- render the notes UI in Compose
- fetch notes from the backend
- create and delete notes
- keep state, networking, and composables separate

The Android client mirrors the iOS app's flow so the two platforms stay behaviorally aligned while still using platform-native view layers.

### Rust backend

The backend lives under `backend`.

Responsibilities:

- serve a health check endpoint
- expose CRUD endpoints for notes
- validate note payloads
- store notes in memory with low-overhead concurrent access

The store uses an `Arc<RwLock<HashMap<...>>>`, which is simple, fast for the local-only use case, and easy to replace later.

### Shared Rust contract

The shared crate lives under `shared`.

Responsibilities:

- define the note and request/response types used by the backend
- centralize validation rules and small domain helpers

This prevents the backend from drifting away from the canonical data shape while keeping the shared surface area small.

## Data Flow

1. The iOS app launches and requests `GET /api/notes`.
2. The backend returns the current notes as JSON.
3. The user writes a title and body in the app.
4. The app sends `POST /api/notes` with a JSON payload.
5. The backend validates the request, creates an in-memory note, and returns the created note.
6. Deletions follow the same pattern with `DELETE /api/notes/:id`.

The Android client follows the same request flow, using the emulator loopback address during local development.

The app updates its local view state after each request so the UI stays responsive even though the backend is remote.

## Tradeoffs

### In-memory storage

I chose in-memory storage because the exercise is scoped to local development and the fastest path to a working end-to-end system was more valuable than introducing a database. The tradeoff is that notes are not durable across restarts.

### Thin backend

The backend avoids extra layers such as repositories, services, or databases. That keeps latency low and makes the code easier to reason about in a short time window. The downside is less abstraction for future growth.

### Shared contract on the Rust side only

The shared crate is intentionally Rust-only. Generating cross-language bindings would add complexity without improving the demo materially, so the iOS client keeps a matching Swift model instead.

The Android client follows the same approach with a small Kotlin model and handwritten JSON parsing rather than code generation.

## Performance Considerations

The backend is designed to stay lightweight:

- request handlers do minimal work
- the store stays in memory
- the critical path is JSON decode, validation, lock acquisition, and JSON encode
- list operations sort in memory only when needed

For this scope, that gives a low-latency, low-friction path without over-engineering the persistence layer.

## Bazel Notes

Bazel is present as the cross-project build entry point. The Rust code is still directly testable with Cargo for fast iteration, while the BUILD files keep the larger monorepo story visible and reviewable.

## Agent Readability

The structure is intentionally explicit:

- one directory per major component
- two independent mobile view layers over the same backend API
- small source files with single responsibilities
- names that reflect the runtime role of each file
- top-level docs for design, testing, and retrospective material

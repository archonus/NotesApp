# Test Plan

## Goals

The goal is to verify that the notes app works end to end and that the code stays stable enough to review confidently.

## Automated Checks

### Rust unit tests

Run the full Rust workspace test suite:

```bash
cargo test
```

This covers:

- shared validation rules
- store behavior
- an HTTP-level backend smoke test

### Backend API smoke tests

The backend test under `backend/tests/api.rs` exercises the HTTP surface directly.

It verifies that:

- the service can create a note
- the note is returned by the list endpoint
- JSON serialization works across the wire

## Manual Checks

### Backend

Start the backend:

```bash
cargo run -p notes-backend
```

Then hit the service manually:

```bash
curl http://127.0.0.1:8080/healthz
curl http://127.0.0.1:8080/api/notes
```

Create a note and confirm it is returned:

```bash
curl -X POST http://127.0.0.1:8080/api/notes \
  -H 'content-type: application/json' \
  -d '{"title":"Test note","body":"Hello from curl"}'
```

### iOS client

On a simulator or device, confirm that:

- the app loads the note list
- new notes can be created
- notes can be deleted
- the UI reports backend failures clearly

### Android client

On an Android emulator or device, confirm that:

- the app loads the note list from `http://10.0.2.2:8080` on emulator or the configured host IP on device
- new notes can be created
- notes can be deleted
- backend failures surface in the UI

## Stability Criteria

The system is stable enough for this exercise when:

- all Rust tests pass
- the backend health check responds consistently
- the client can create and reload notes against a local backend
- note creation and deletion survive repeated use during a review session

## What Is Not Tested Yet

Not covered in this submission:

- persistence across process restarts
- authentication and authorization
- concurrent multi-user behavior
- offline sync conflict resolution
- platform-specific UI automation for the mobile apps

Those were intentionally left out to keep the foundation compact and reviewable.

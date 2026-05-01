# Test Plan

## Goals

The goal is to verify that the notes app works end to end, that local persistence and sync behave predictably, and that the backend stays stable.

## Automated Checks

### Rust tests

Run the Rust test suite with:

```bash
cargo test
```

This covers the shared validation rules, the backend store, the SQLite versioning layer, the diff replay path, and the HTTP API smoke tests. It also exercises the backend update path that records a version and periodically stores a full snapshot.

### Backend API coverage

The tests under `backend/tests/api.rs` check the HTTP surface directly. They verify that the backend can create a note, list notes, return a note by id, and report a healthy database connection. Together with the store tests, this gives coverage for the full path from request parsing through persistence and back to JSON response encoding.

### Local sync logic

The backend store tests are also the best automated coverage for the repository sync model because they validate the version history that the clients depend on. That includes reconstructing historical versions from snapshots and replaying diffs, as well as the three-way merge path used when a client submits an update with an older sync baseline.

## Manual Checks

### Backend

Start the backend locally with:

```bash
cargo run -p notes-backend
```

Then confirm the service responds to the health and list endpoints:

```bash
curl http://127.0.0.1:8080/healthz
curl http://127.0.0.1:8080/api/notes
```

Create a note and confirm that the created note is returned and can be read back from the list endpoint:

```bash
curl -X POST http://127.0.0.1:8080/api/notes \
  -H 'content-type: application/json' \
  -d '{"title":"Test note","body":"Hello from curl", "last_synced_at":0}'
```

The `PUT`, `DELETE`, and the version endpoint functionality should also be tested after a few edits.

The apps can also be run in a simulator and connected to a local runtime of the backend to test the app end-to-end.

## Stability Criteria

The system is stable enough for this exercise when the Rust test suite passes, the backend health check responds consistently, the clients can create and reload notes against a local backend, and repeated create/edit/delete cycles do not break the local sync state.

## What Is Not Tested Yet

This submission does not yet cover persistence across process restarts, multi-user concurrency, full offline conflict resolution UX, or automated UI tests for the mobile apps.

Those gaps are due to time constraints.

# Notes App Monorepo

This repository is a small monorepo for a notes app with SwiftUI iOS and Jetpack Compose Android clients, plus a Rust backend.

The goal of the project is not feature breadth. It is a compact foundation that shows how the codebase is organized, how the mobile app talks to the backend, and how Bazel fits into the build story.

## Repository Layout

- `apps/ios/NotesApp` - the iOS client, written in SwiftUI.
- `apps/android/NotesApp` - the Android client, written in Jetpack Compose.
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

Build and run with Bazel:

```bash
bazel build //backend:notes-backend
bazel run //backend:notes-backend
```

The backend binds to `127.0.0.1:8080` by default. Set `BIND_ADDR` to change it.

### Android app

Build the Android app with Gradle:

```bash
cd apps/android/NotesApp
./gradlew build
```

To build and install a debug APK on an emulator or device:

```bash
cd apps/android/NotesApp
./gradlew installDebug
```

To build a release APK:

```bash
cd apps/android/NotesApp
./gradlew build -Dorg.gradle.jvmargs=-Xmx2048m
```

The Android app is configured to reach the backend at `http://10.0.2.2:8080` (emulator loopback) by default. For a physical device, either use your host LAN IP (e.g., `http://192.168.1.25:8080`) or set up adb reverse forwarding.

### iOS app

Build the iOS app with Bazel:

```bash
bazel build //apps/ios/NotesApp:notes_app
```

To run in the simulator, use:

```bash
bazel run //apps/ios/NotesApp:notes_app
```

When running the app, configure it to reach the backend at `http://127.0.0.1:8080`. If running in a simulator, this loopback address reaches the local machine.

## Bazel

Bazel is wired in through `MODULE.bazel`, `.bazelrc`, and BUILD files throughout the workspace for all three platforms:

- **Rust backend**: Built and tested entirely through Bazel using `rules_rust`.
- **Android app**: Built through Bazel using `rules_android` and Gradle integration.
- **iOS app**: Built through Bazel using `rules_apple`.

The Rust code is also fully testable with Cargo for fast local iteration. Android and iOS builds require their respective toolchains (Android SDK/NDK and Xcode) to be installed.

## Assumptions and Limitations

- Notes are stored in memory, so they reset when the backend restarts.
- There is no authentication or multi-user support.
- The iOS app expects the backend to be reachable on the local network or simulator loopback.
- The Android app expects the backend to be reachable from the emulator or device network.
- The Apple build path requires macOS and the Xcode toolchain.

## Agent-Friendly Structure

The repo is intentionally split into small, obvious units.

- The data model lives in `shared`, so the backend logic does not duplicate the contract.
- The backend request handlers are thin wrappers around a store.
- The iOS client separates networking, state, and UI into separate files.
- Documentation is top-level and direct, so an agent can find the architecture and constraints quickly.

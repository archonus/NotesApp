# Retrospective

## Key Decisions

I kept the system deliberately small:

- a SwiftUI client
- a Jetpack Compose Android client
- a Rust HTTP backend
- an in-memory note store
- a shared Rust contract crate

That gave me a complete vertical slice without spending the time budget on infrastructure that would not change the review outcome much.

I also separated networking, state, and UI in the iOS app. That makes the client easier for both humans and agents to navigate, and it keeps the view layer from becoming the place where API details leak through.

I carried that same separation into Android so the two mobile surfaces behave the same way even though they are implemented with different UI frameworks.

## What I Prioritized

Given the 24-hour limit, I prioritized:

- an end-to-end working shape
- a clear repository layout
- direct documentation
- a backend design that could be explained quickly
- a UI that feels like an actual product instead of a demo screen

I did not chase completeness. The point was to show judgment.

## Alternatives I Considered

### Persistent storage

I considered adding SQLite or Postgres. I dropped that because the exercise is local-only and the added complexity would have reduced the time available for structure, docs, and the iOS client.

### Cross-language shared models

I considered generating Swift bindings from Rust types. That would have been interesting, but it would also have consumed time and added another moving part. I kept the shared crate on the Rust side and mirrored the contract in Swift.

### Bigger architecture layers

I considered introducing repositories, domain services, and more abstraction in the backend. For this exercise, that would have been ceremony. The current store-based design is enough to show the direction without hiding behavior.

## What Worked Well

- The repo layout is easy to scan.
- The Rust backend stayed compact while still feeling intentional.
- The iOS UI has enough structure to show the product rather than a raw form.
- The shared crate prevents duplicated validation logic on the Rust side.

## What I Would Change With More Time

- add persistence
- add a small test harness that runs the backend and client together
- add generated API models for Swift
- add generated API models for Kotlin
- support edit and archive flows
- add real offline behavior and reconciliation
- make the Bazel module setup fully turnkey in this environment

## What I Learned

The main lesson was that the hard part of this exercise was not the CRUD logic. It was making the repository understandable under time pressure.

Keeping the design flat, naming things explicitly, and documenting the tradeoffs mattered more than adding more features. That made the project easier to explain and easier to extend.

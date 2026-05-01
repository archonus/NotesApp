# Retrospective

## Decisions
I prioritized local, persistent storage on the client so the app remains responsive and usable offline rather than depending on the backend for every interaction. Although having a simple UI wrapper would have been simpler, it would have meant that the app was not functional if the connection to the backend failed.

The backend stores a version history to support concurrent updates; it uses a simple three-way merge strategy combined with periodic snapshots to balance correctness and reconstruction performance. This was an acceptable middle ground between a more fully-featured CRDT implementation and a simple last edit wins implementation given the time constraints. 

I encapsulated synchronization and coordination between the local cache and the remote backend inside the repository layer so the UI never needs to manage sync concerns directly. Moving the synchronisation logic into the repository logic means that the UI code does not need to concern itself with synchronisation, and allows for the implementation of synchronisation to be changed without affecting the UI code. 

The product follows a local-first UX and maintains a durable `sync_actions` table to record pending updates and deletes, with an exponential-backoff retry strategy to converge when connectivity returns.

### Prioritisations
I prioritized a simple, focused UI so I could concentrate development time on the backend and the core sync logic rather than building a feature-rich frontend. Given the 24-hour constraint I wrote only a small set of targeted tests to validate critical paths instead of an exhaustive test setup. I avoided adding a cross-platform business layer in Rust because introducing that unfamiliar layer would have added significant complexity and risk within the time-frame.


## Reflections
The separation of the data and view layers meant that I was able to revise my database schema several times with only the data layer code affected: the UI code was stabilised early on and did not need to be changed even as the business logic was made more complex. For example, implementing bidirectional sync was done fairly late in the project, but did not pose problems due to this separation of concerns.

I do not have a Mac nor an Apple ID, so I tested the app logic using the Android app and then used Copilot to translate the Kotlin code for Android to Swift, with a manual review of the code. If I had more time, I would be use GitHub actions to compile the build and then perhaps use a cloud server to test the iOS app.

I had never worked with Bazel before, and I used a lot of AI assistance in order to get the set-up working. With more time, I would invest time in fully understanding this system and ensuring that my build set up is optimal rather than having to rely on the judgement of the AI.
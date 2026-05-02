# Mobvibe-To-Linko Implementation Plan

## Purpose

This document is a full-context handoff for rebuilding `Linko` as a Flutter mobile client compatible with the `Mobvibe` gateway + CLI daemon architecture.

It is written for a model or engineer who has no prior context about this project.

The goal is to make `flutter_app/linko` behave like a polished mobile alternative to Mobvibe's WebUI, while preserving Linko's own product identity and better UI.

---

## Repository Context

This repository currently has two main areas:

- `D:\Projects\linko\backend`
- `D:\Projects\linko\flutter_app`

Rules from `AGENTS.md`:

- Backend work must stay inside `/backend`
- Flutter work must stay inside `/flutter_app`
- Do not mix backend and Flutter changes unless a task explicitly requires full-stack work
- Root files are acceptable for documentation and project-level planning

For this implementation effort, the active work area is:

- `D:\Projects\linko\flutter_app\linko`

The `backend` directory is not the implementation target for this plan unless a later task explicitly adds backend work.

---

## Current Product Direction

The original Linko prototype was a custom Dart backend + Flutter client for remote AI agent control.

That direction has changed.

The new strategy is:

- Do not build a custom desktop daemon from scratch
- Do not rely on Ferngeist as the long-term base
- Use Mobvibe's existing architecture and open protocol
- Rebuild `Linko` as a Flutter client that speaks Mobvibe's client/gateway protocol

In other words:

- `Mobvibe CLI daemon` remains the local ACP/agent controller
- `Mobvibe gateway` remains the relay/auth/session router
- `Linko Flutter app` replaces Mobvibe's WebUI for mobile use

---

## Why Ferngeist Is Not The Target

Ferngeist was previously used only as a functional reference for:

- pairing flow
- remote helper concept
- mobile control surface

It is not the implementation base for this plan.

Reasons:

- missing daemon source in the inspected repo snapshot
- no OpenCode support, which is required
- architecture is less useful for the current target than Mobvibe's open protocol

---

## Why Mobvibe Is The Target

Mobvibe is a much better fit because:

- It is open source
- It already supports OpenCode
- It already supports multiple ACP-compatible coding agents
- Its daemon/gateway/client architecture is explicit and inspectable
- Its protocol is strong enough to build a custom client against

Mobvibe was inspected as a reference/protocol source, not as the codebase to modify.

---

## High-Level Architecture

Mobvibe consists of three main layers:

1. WebUI
2. Gateway
3. CLI daemon

### 1. WebUI

The WebUI is not the agent controller. It is primarily:

- an authenticated client
- a secret manager
- a REST client
- a Socket.IO subscriber
- a session event reducer

This is the layer Linko will replace.

### 2. Gateway

The gateway is a relay/router. It handles:

- user auth
- device association
- machine/session routing
- REST endpoints for session operations
- Socket.IO fanout between WebUI and CLI daemon

It is not the ACP runtime itself.

### 3. CLI daemon

The CLI daemon is the real local control plane. It:

- authenticates to the gateway
- registers the machine
- discovers/manages ACP backends
- launches and controls sessions
- emits session events
- handles permission requests
- persists event history in a WAL-like model

This means Linko should not try to replace or bypass the daemon.

---

## Key Conclusion

The correct implementation target is not "copy Mobvibe's screens."

The correct implementation target is:

- reproduce Mobvibe's client protocol
- reproduce Mobvibe's client state behavior
- build a better Flutter mobile UI around that behavior

---

## Important Code References

These files were inspected and define the target contract.

### WebUI Client

- `D:\Projects\linko\mobvibe\apps\webui\src\lib\socket.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\lib\api.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\lib\e2ee.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\lib\auth.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\hooks\useSocket.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\hooks\useSessionMutations.ts`

### Gateway

- `D:\Projects\linko\mobvibe\apps\gateway\src\socket\webui-handlers.ts`
- `D:\Projects\linko\mobvibe\apps\gateway\src\socket\cli-handlers.ts`
- `D:\Projects\linko\mobvibe\apps\gateway\src\routes\sessions.ts`
- `D:\Projects\linko\mobvibe\apps\gateway\src\routes\machines.ts`

### Shared Types And Crypto

- `D:\Projects\linko\mobvibe\packages\shared\src\types\socket-events.ts`
- `D:\Projects\linko\mobvibe\packages\shared\src\types\session.ts`
- `D:\Projects\linko\mobvibe\packages\shared\src\crypto\auth.ts`
- `D:\Projects\linko\mobvibe\packages\shared\src\crypto\envelope.ts`

### CLI Daemon

- `D:\Projects\linko\mobvibe\apps\mobvibe-cli\src\daemon\socket-client.ts`
- `D:\Projects\linko\mobvibe\apps\mobvibe-cli\src\acp\session-manager.ts`
- `D:\Projects\linko\mobvibe\apps\mobvibe-cli\src\auth\login.ts`

---

## What Mobvibe's Client Actually Does

The Mobvibe WebUI uses:

- REST for queries and commands
- Socket.IO for live updates
- local E2EE for message/event payloads
- a local store that applies ordered session events

This means Linko must implement the same responsibilities.

---

## Required Protocol Surface

## REST Endpoints Used By The Client

These endpoints are part of the expected client behavior.

### Session and Backend Inventory

- `GET /acp/backends`
- `GET /acp/sessions`
- `GET /api/machines`

### Session Lifecycle

- `POST /acp/session`
- `PATCH /acp/session`
- `POST /acp/session/archive`
- `POST /acp/session/archive-all`
- `POST /acp/session/cancel`
- `POST /acp/session/mode`
- `POST /acp/session/model`

### Messaging and Permissions

- `POST /acp/message/id`
- `POST /acp/message`
- `POST /acp/permission/decision`

### Historical Sessions

- `GET /acp/sessions/discover`
- `POST /acp/session/load`
- `POST /acp/session/reload`
- `GET /acp/session/events`

### Optional Phase-Later Capability

- `/fs/roots`
- `/fs/entries`
- `/fs/session/...`
- `/fs/session/git/...`

These file/git endpoints should not block the initial mobile client.

---

## Socket.IO Contract

Namespace used by the mobile/WebUI client:

- `/webui`

The client emits:

- `subscribe:session`
- `unsubscribe:session`

The gateway emits:

- `session:event`
- `session:attached`
- `session:detached`
- `permission:request`
- `permission:result`
- `cli:status`
- `sessions:changed`

The client must:

- reconnect automatically
- re-subscribe after reconnect
- preserve session cursors
- backfill missed events after reconnect or out-of-order delivery

---

## Session Event Model

Mobvibe uses a unified event stream.

Key event kinds:

- `user_message`
- `agent_message_chunk`
- `agent_thought_chunk`
- `turn_end`
- `tool_call`
- `tool_call_update`
- `permission_request`
- `permission_result`
- `terminal_output`
- `session_info_update`
- `session_error`
- `usage_update`
- `unknown_update`

Every event carries:

- `sessionId`
- `machineId`
- `revision`
- `seq`
- `kind`
- `createdAt`
- `payload`

The client must not treat these as plain chat messages only.

It must maintain:

- current revision
- last applied sequence number
- out-of-order buffering
- reset behavior on revision changes
- historical event backfill using `GET /acp/session/events`

---

## E2EE Model

This is one of the most important parts of the system.

### Login and Pairing Model

The daemon login flow:

1. User signs into the gateway account
2. CLI generates a `master secret`
3. CLI derives:
   - auth keypair
   - content keypair
4. CLI registers the auth public key with the gateway
5. CLI stores the master secret locally
6. User pairs another client by entering the same master secret

### What The Gateway Can See

The gateway can:

- authenticate users/devices
- route commands
- route events

The gateway should not be able to read encrypted session content.

### Session DEK Flow

For each session:

- the daemon creates a session DEK
- the daemon wraps it as `wrappedDek`
- the client unwraps the DEK locally
- the client decrypts incoming encrypted payloads
- the client encrypts outgoing prompts

### Client-Side Requirements

Linko must support:

- storing one or more paired master secrets
- deriving the necessary keypairs
- unwrapping `wrappedDek`
- tracking whether a session has a usable DEK
- decrypting `session:event.payload`
- encrypting outgoing prompt payloads for `POST /acp/message`

This should use secure storage, not plain shared preferences.

---

## Daemon/Gateway Auth Model

There are two distinct auth stories.

### Client -> Gateway Auth

WebUI/Tauri authenticate as a user client.

In browser mode:

- cookie-backed auth

In Tauri mode:

- bearer token auth

Flutter should behave like the Tauri/mobile style client, not like the browser.

### Daemon -> Gateway Auth

The CLI daemon authenticates with a signed token:

- payload contains `publicKey` and `timestamp`
- payload is signed with the auth private key derived from the master secret

The gateway verifies:

- timestamp freshness
- detached signature validity
- device registration in DB

This part is handled by Mobvibe daemon and gateway, not by Linko directly.

Linko only needs to understand it conceptually.

---

## What Linko Is Replacing

Linko should replace the Mobvibe WebUI layer.

Linko should not replace:

- the Mobvibe gateway
- the Mobvibe CLI daemon
- the ACP integrations inside the daemon

---

## Current State Of Linko Flutter App

Earlier work already restructured `flutter_app/linko` away from the earliest prototype and toward a better mobile shell.

That work included:

- a stronger app shell
- improved theme
- connection-oriented flows
- a runtime workspace screen
- a more product-oriented UI direction

But that implementation was built around the Ferngeist direction, not Mobvibe.

Meaning:

- some UI concepts can be retained
- most networking and session plumbing must be replaced

Previously rewritten Flutter files include:

- `D:\Projects\linko\flutter_app\linko\lib\app\app.dart`
- `D:\Projects\linko\flutter_app\linko\lib\app\theme.dart`
- `D:\Projects\linko\flutter_app\linko\lib\providers\app_state.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\home_screen.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\add_connection_screen.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\manual_server_screen.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\helper_pair_screen.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\source_detail_screen.dart`
- `D:\Projects\linko\flutter_app\linko\lib\screens\runtime_workspace_screen.dart`
- and several Ferngeist-oriented service/model files

Those files should be audited and either adapted or retired during the Mobvibe pivot.

Important rule for this migration:

- do not delete the current Linko app wholesale
- keep reusable UI, screens, widgets, theme, and navigation when still useful
- replace only transport/state pieces that are wrong for the Mobvibe architecture
- add the new Mobvibe-compatible layers beside or beneath the existing app structure
- remove obsolete code only after the replacement path is verified

Important verified status from previous work:

- `dart format lib` was run successfully by the user
- `flutter analyze` reported no issues

That confirms the current Flutter branch is analyzable, but not that it is aligned with the new architecture.

---

## Recommended Linko Target Architecture

Inside `flutter_app/linko/lib`, structure the app around these responsibilities.

### App Layers

1. UI layer
2. feature controllers/state
3. Mobvibe transport/services
4. crypto layer
5. local storage layer
6. domain models

### Recommended Service Set

- `mobvibe_auth_service.dart`
- `mobvibe_api_service.dart`
- `mobvibe_socket_service.dart`
- `mobvibe_crypto_service.dart`
- `mobvibe_secret_store.dart`
- `session_sync_service.dart`
- `session_event_reducer.dart`

### Recommended Domain Models

- `mobvibe_account.dart`
- `machine.dart`
- `backend_summary.dart`
- `session_summary.dart`
- `session_event.dart`
- `permission_request.dart`
- `tool_call.dart`
- `chat_message.dart`
- `session_cursor.dart`
- `paired_secret.dart`

### Recommended State / Controllers

- `auth_controller.dart`
- `machines_controller.dart`
- `sessions_controller.dart`
- `active_session_controller.dart`
- `e2ee_controller.dart`

The exact provider/state-management style can vary, but these responsibilities should remain distinct.

---

## Product UX Direction For Linko

Linko should not mimic the WebUI literally.

It should focus on a mobile-first experience with:

- strong onboarding
- clear machine selection
- clear backend/session inventory
- fast access to active sessions
- compact, readable live session UI
- visible permission requests
- clear attached/detached status

Recommended top-level flows:

1. Sign in
2. Pair master secret
3. See machines
4. Pick machine
5. See backends and sessions
6. Create or load a session
7. Chat/live monitor
8. Approve or deny permissions

---

## Multi-Phase Implementation Plan

This section is the execution plan. Every phase is task-oriented and written so a fresh model can work through it directly.

## Phase 0: Audit And Migration Map

### Objective

Understand the current Flutter app and produce a keep/adapt/retire map before changing architecture-sensitive code.

### Scope

Only work in:

- `D:\Projects\linko\flutter_app\linko`

### Tasks

1. Inspect the current `lib` tree and group files into:
   - `keep as-is`
   - `adapt to Mobvibe`
   - `retire after replacement`
2. Create a short inventory of current app responsibilities:
   - app shell
   - theme
   - routing
   - onboarding
   - connection management
   - session screen
   - persistence
3. Identify every Ferngeist-specific file and mark what exactly makes it Ferngeist-specific:
   - helper API assumptions
   - proof-auth assumptions
   - ACP runtime connection assumptions
4. Identify generic UI pieces that should survive the pivot:
   - shell layout
   - reusable cards/panels
   - screen structure
   - empty states
5. Write the migration result into a small internal note or code comments if helpful, then follow it during implementation.

### Output

A concrete map of:

- what stays
- what gets adapted
- what is safe to remove later

### Instruction

Do not delete Ferngeist-oriented files yet unless they are completely unused and already replaced.

---

## Phase 1: Mobvibe Domain Layer

### Objective

Create the shared data layer that reflects Mobvibe's protocol before touching UI behavior.

### Tasks

1. Add or adapt model files for:
   - account/auth state
   - machine
   - backend summary
   - session summary
   - session event
   - permission request
   - permission result
   - tool call/tool call update
   - chat message
   - session cursor
   - paired secret
2. Ensure `SessionSummary` includes at least:
   - `sessionId`
   - `title`
   - `backendId`
   - `backendLabel`
   - `machineId`
   - `cwd`
   - `workspaceRootCwd`
   - `createdAt`
   - `updatedAt`
   - `agentName`
   - `modelId`
   - `modelName`
   - `modeId`
   - `modeName`
   - `availableModes`
   - `availableModels`
   - `availableCommands`
   - `revision`
   - `wrappedDek`
   - `_meta`
   - `isAttached`
   - `isTitlePinned`
3. Ensure `SessionEvent` includes at least:
   - `sessionId`
   - `machineId`
   - `revision`
   - `seq`
   - `kind`
   - `createdAt`
   - `payload`
4. Create typed wrappers for API responses:
   - machines response
   - sessions response
   - backends response
   - session events response
   - create session response
   - send message response
5. Keep model naming and field mapping close to Mobvibe to reduce translation complexity.

### Output

A stable model layer the rest of the app can build on.

### Instruction

Prefer adding new Mobvibe models over mutating old Ferngeist models until the migration is proven.

---

## Phase 2: Storage And Configuration Foundation

### Objective

Prepare the app to persist auth, E2EE state, and runtime UI state safely.

### Tasks

1. Decide which storage is used for each category:
   - auth token/session: secure storage
   - master secrets: secure storage
   - non-sensitive UI prefs: shared preferences
2. Implement storage services with clear interfaces:
   - auth storage
   - paired secret storage
   - lightweight UI/app settings storage
3. Add gateway base URL configuration support:
   - default URL
   - override support if needed for testing
4. Ensure storage services are injectable/testable.

### Output

Safe storage plumbing ready for auth and E2EE.

### Instruction

Do not store master secrets in plain preferences if secure storage is available.

---

## Phase 3: Authentication Layer

### Objective

Implement Mobvibe gateway authentication in a mobile-friendly way.

### Tasks

1. Build `mobvibe_auth_service` with methods for:
   - sign in
   - sign up if needed
   - sign out
   - restore session
   - get current auth token/session
2. Model Flutter auth behavior after Mobvibe's Tauri/mobile path, not the browser cookie path.
3. Add request helpers so all REST and Socket.IO calls can access auth state.
4. Create an auth controller/provider that exposes:
   - unauthenticated
   - authenticating
   - authenticated
   - auth error
5. Add UI:
   - sign-in screen
   - loading state
   - auth failure state
   - sign-out action
6. Verify app relaunch restores auth state correctly.

### Output

Authenticated Linko client connected to a Mobvibe gateway.

### Instruction

Keep auth concerns isolated from session logic. Do not mix session reducers into auth providers.

---

## Phase 4: E2EE And Secret Pairing

### Objective

Implement master-secret pairing and session content encryption/decryption.

### Tasks

1. Add a crypto service that supports:
   - base64 decoding/encoding
   - key derivation
   - wrapped DEK unwrap
   - payload encryption
   - payload decryption
2. Port the behavior conceptually equivalent to:
   - auth key derivation
   - content key derivation
   - `secretbox`-style payload encryption
3. Add paired-secret management:
   - add secret
   - list paired secrets
   - remove secret
   - compute/display fingerprint
4. Add session-level E2EE state:
   - `none`
   - `ok`
   - `missing_key`
5. Add UI for:
   - entering a master secret
   - viewing paired secret fingerprints
   - removing invalid or old secrets
   - indicating when a session cannot yet be decrypted
6. On receiving a session summary with `wrappedDek`, attempt unwrap immediately.

### Output

Linko can decrypt encrypted events and encrypt prompts for compatible sessions.

### Instruction

If crypto implementation is incomplete, do not fake decryption success. Surface explicit unsupported or missing-key states.

---

## Phase 5: REST API Layer

### Objective

Implement all required Mobvibe REST operations before live socket wiring.

### Tasks

1. Add typed API methods for:
   - `GET /api/machines`
   - `GET /acp/backends`
   - `GET /acp/sessions`
   - `POST /acp/session`
   - `PATCH /acp/session`
   - `POST /acp/session/archive`
   - `POST /acp/session/archive-all`
   - `POST /acp/session/cancel`
   - `POST /acp/session/mode`
   - `POST /acp/session/model`
   - `POST /acp/message/id`
   - `POST /acp/message`
   - `POST /acp/permission/decision`
   - `GET /acp/sessions/discover`
   - `POST /acp/session/load`
   - `POST /acp/session/reload`
   - `GET /acp/session/events`
2. Centralize:
   - headers
   - token injection
   - error normalization
   - timeout behavior
3. Normalize gateway errors into app-friendly error objects.
4. Write service methods so controllers do not need to know raw endpoint strings.

### Output

A complete typed REST client for all required Mobvibe session operations.

### Instruction

Do not mix raw `http` calls directly inside widgets or screens.

---

## Phase 6: Machines, Backends, And Session Inventory

### Objective

Build the first working read-only Mobvibe client flow: sign in, pair secret, list machines/backends/sessions.

### Tasks

1. Create a machines controller/provider:
   - fetch machines
   - track selected machine
   - track online/offline status
2. Create a sessions inventory controller/provider:
   - fetch sessions
   - fetch backends
   - associate sessions with machines
   - associate backend capabilities with machines/backends
3. Decide on grouping behavior:
   - by machine
   - by workspace
   - by active vs historical
4. Update UI to show:
   - machine list
   - selected machine state
   - backend availability
   - sessions list
5. Surface key state clearly:
   - machine online/offline
   - session attached/detached
   - session backend
   - E2EE missing key warning

### Output

A browseable Mobvibe inventory inside Linko before live updates.

### Instruction

Reuse current Linko screens and widgets where possible instead of replacing everything.

---

## Phase 7: Socket.IO Live Transport

### Objective

Add the live event channel that makes the client interactive.

### Tasks

1. Add a Socket.IO client library compatible with Flutter.
2. Implement connection to namespace:
   - `/webui`
3. Support:
   - initial connect
   - auth on connect
   - automatic reconnect
   - reconnect status
   - disconnect status
4. Implement emit methods for:
   - `subscribe:session`
   - `unsubscribe:session`
5. Implement listeners for:
   - `session:event`
   - `session:attached`
   - `session:detached`
   - `permission:request`
   - `permission:result`
   - `cli:status`
   - `sessions:changed`
6. Re-subscribe to active sessions after reconnect.
7. Keep socket connection state observable in app state.

### Output

Linko receives real-time updates from the gateway like Mobvibe WebUI.

### Instruction

Do not substitute raw WebSocket logic for Socket.IO transport behavior.

---

## Phase 8: Session Event Reducer

### Objective

Turn raw live events into a reliable session timeline.

### Tasks

1. Create a session event reducer/service that:
   - receives socket events
   - decrypts payload if needed
   - routes by session ID
   - applies events in order
2. Track per session:
   - current revision
   - last applied sequence number
   - pending out-of-order events
   - E2EE readiness
3. Implement event application for:
   - `user_message`
   - `agent_message_chunk`
   - `agent_thought_chunk`
   - `turn_end`
   - `tool_call`
   - `tool_call_update`
   - `permission_request`
   - `permission_result`
   - `terminal_output`
   - `session_info_update`
   - `session_error`
   - `usage_update`
4. Update session metadata from `session_info_update` while respecting pinned titles.
5. Build buffering logic for out-of-order events.
6. Build recovery logic for revision changes.

### Output

A local session state machine equivalent in behavior to Mobvibe's client-side reducer.

### Instruction

Do not reduce events directly inside widgets. Keep reduction logic in a dedicated service/controller layer.

---

## Phase 9: Backfill And Reconnect Recovery

### Objective

Make session history resilient across reconnects, app resume, and event gaps.

### Tasks

1. Implement `GET /acp/session/events` backfill support.
2. Trigger backfill when:
   - reconnect happens
   - a sequence gap is detected
   - a session is activated and local history is incomplete
3. Maintain a cursor model with:
   - `revision`
   - `afterSeq`
4. Merge backfilled events through the same reducer path as live events.
5. Avoid duplicate application of already-applied events.
6. Add clear recovery states for:
   - syncing
   - recovered
   - backfill failed

### Output

Reliable recovery from dropped or delayed events.

### Instruction

Backfill must go through the same canonical event-application pipeline as live events.

---

## Phase 10: Messaging And Permissions

### Objective

Allow the user to actively work with a session from Linko.

### Tasks

1. Implement prompt send flow:
   - get/generate optimistic message ID if needed
   - encrypt prompt payload
   - call `POST /acp/message`
   - append provisional local user message
2. Implement permission decision flow:
   - approve
   - deny
   - show pending state
   - show final outcome
3. Update session view in response to:
   - tool call events
   - permission events
   - turn completion
   - session error events
4. Add retry and failure states for failed message sends.

### UI Tasks

1. Adapt the current runtime/workspace/chat screen instead of replacing it outright.
2. Add clean sections or components for:
   - user messages
   - assistant response
   - thought stream if shown
   - terminal output
   - permission cards
   - tool call cards

### Output

Linko can chat with Mobvibe sessions and handle approvals in real time.

---

## Phase 11: Session Lifecycle Actions

### Objective

Support creating new sessions and recovering old ones.

### Tasks

1. Implement:
   - create session
   - rename session
   - archive session
   - bulk archive
   - cancel session
   - set model
   - set mode
2. Implement historical flows:
   - discover sessions
   - load session
   - reload session
3. Use optimistic UI only where rollback is clear and safe.
4. Respect machine ownership and backend capability checks.

### UI Tasks

1. Add create-session flow from machine/backend selection.
2. Add load/reload actions for historical sessions.
3. Add session actions menu with rename/archive/cancel/model/mode controls.

### Output

Linko becomes a full session client, not just a viewer.

---

## Phase 12: Crypto Completion And End-To-End E2EE Validation

### Objective

Complete the real Mobvibe cryptography implementation so Linko can:

- unwrap per-session DEKs
- decrypt encrypted session events
- encrypt outgoing prompts correctly
- report accurate E2EE status
- interoperate with the Mobvibe daemon and gateway exactly, not approximately

This phase closes the most important remaining functional gap in the client.

### Canonical Reference Files

These Mobvibe files define the source-of-truth behavior:

- `D:\Projects\linko\mobvibe\packages\shared\src\crypto\keys.ts`
- `D:\Projects\linko\mobvibe\packages\shared\src\crypto\envelope.ts`
- `D:\Projects\linko\mobvibe\packages\shared\src\crypto\types.ts`
- `D:\Projects\linko\mobvibe\apps\webui\src\lib\e2ee.ts`
- `D:\Projects\linko\mobvibe\apps\mobvibe-cli\src\e2ee\crypto-service.ts`

The implementation must match these behaviors closely.

### Linko Files To Touch

At minimum, expect to modify or create code in:

- `D:\Projects\linko\flutter_app\linko\lib\services\mobvibe_crypto_service.dart`
- `D:\Projects\linko\flutter_app\linko\lib\providers\app_state.dart`
- `D:\Projects\linko\flutter_app\linko\lib\models\mobvibe_event.dart`
- `D:\Projects\linko\flutter_app\linko\lib\models\mobvibe_session.dart`
- `D:\Projects\linko\flutter_app\linko\lib\services\secure_store_service.dart`
- any small helper files added under `lib/services/` or `lib/models/` if needed

### Step-By-Step Tasks

#### Task 12.1: Establish The Exact Crypto Contract

Before writing code:

1. Read Mobvibe's `keys.ts`, `envelope.ts`, and `e2ee.ts` carefully.
2. Write down the exact required behavior for:
   - master secret decoding
   - auth key derivation
   - content key derivation
   - DEK wrapping/unwrapping
   - event payload encryption/decryption
   - encrypted payload JSON shape
3. Confirm exact constants:
   - master secret byte length
   - DEK byte length
   - nonce byte length
   - salt/personalization values
   - base64 behavior
4. Confirm exact payload structure for encrypted prompt/event bodies:
   - `{ "t": "encrypted", "c": "<base64>" }`

#### Task 12.2: Add Low-Level Byte And Base64 Helpers

Implement or verify helpers for:

- base64 string -> bytes
- bytes -> base64 string
- UTF-8 encode/decode
- concatenating byte arrays
- slicing nonce and ciphertext from combined byte arrays

Rules:

- keep helpers deterministic and minimal
- do not hide cryptographic behavior behind unclear abstractions

#### Task 12.3: Implement Master Secret Handling

Implement the part that:

1. reads a paired master secret string
2. validates it as decodable base64
3. confirms expected byte length
4. converts it to a `Uint8List`/byte array for downstream use

The app must fail loudly and clearly for invalid secrets.

#### Task 12.4: Implement Content Keypair Derivation Exactly

This is one of the most important tasks.

Implement the equivalent of Mobvibe's content key derivation:

1. derive the content seed/subkey exactly as Mobvibe does
2. preserve the same KDF inputs:
   - subkey id
   - personalization/context string
   - keyed BLAKE2b behavior
3. transform the derived seed into the content keypair using the same X25519-compatible process Mobvibe uses

Expected result:

- given the same master secret, Linko derives the same content public/private keypair as Mobvibe

#### Task 12.5: Implement Wrapped DEK Unwrap

Implement the equivalent of `unwrapDEK(...)`.

This includes:

1. base64-decoding `wrappedDek`
2. extracting the ephemeral public key portion
3. reconstructing the sealed-box nonce exactly the same way Mobvibe does
4. decrypting the remaining sealed-box ciphertext using:
   - recipient content public key
   - recipient content secret key
5. returning the unwrapped 32-byte DEK

Failure handling:

- if unwrap fails, do not silently mark the session as decrypted
- leave E2EE state as `missing_key` or equivalent
- preserve a clear diagnostic path

#### Task 12.6: Implement Secretbox Payload Decryption

Implement the equivalent of `decryptPayload(...)`.

Behavior:

1. accept `{ t: "encrypted", c: "<base64>" }`
2. base64-decode `c`
3. split the combined bytes into:
   - 24-byte nonce
   - ciphertext
4. decrypt using the unwrapped DEK
5. UTF-8 decode the plaintext
6. parse JSON and return the original structured payload

This must work for:

- live socket session events
- backfilled session events from `/acp/session/events`

#### Task 12.7: Implement Secretbox Payload Encryption

Implement the equivalent of `encryptPayload(...)`.

Behavior:

1. JSON-encode the structured prompt payload
2. UTF-8 encode bytes
3. generate a random 24-byte nonce
4. encrypt with secretbox using the session DEK
5. prepend nonce to ciphertext
6. base64-encode the combined bytes
7. return:
   - `{ "t": "encrypted", "c": "<base64>" }`

This encrypted object must be what Linko sends to `POST /acp/message`.

#### Task 12.8: Add Session-Level DEK Cache And Secret Resolution

Linko needs a deterministic session crypto cache.

Implement:

1. a map of `sessionId -> resolved master secret`
2. a map of `sessionId -> unwrapped DEK`
3. logic to try multiple paired secrets when a session has `wrappedDek`
4. a stable result path:
   - success -> cache DEK
   - failure -> leave unresolved
5. session E2EE state updates:
   - `none`
   - `ok`
   - `missing_key`

#### Task 12.9: Integrate Decryption Into Event Processing

Update the reducer/event pipeline so that:

1. socket events are checked before reduction
2. backfilled events are checked before reduction
3. if payload is encrypted and DEK is available:
   - decrypt first
   - then reduce
4. if payload is encrypted and DEK is not available:
   - surface explicit placeholder/diagnostic behavior
   - do not pretend plaintext exists

Important:

- both live and backfilled events must go through the same decryption pipeline

#### Task 12.10: Integrate Encryption Into Prompt Send

Update the prompt send flow so that:

1. the active session is checked for `wrappedDek`
2. the appropriate DEK is resolved or loaded from cache
3. the prompt block list is encrypted correctly
4. the encrypted object is sent to `POST /acp/message`
5. the optimistic local user message is still appended
6. failures surface clear errors:
   - missing secret
   - unwrap failure
   - encryption failure

#### Task 12.11: Add E2EE Status To UI

The UI should accurately reflect encryption state.

Add visible state for:

- not encrypted
- encrypted and ready
- encrypted but missing secret
- encrypted but decrypt/encrypt failed

This should appear at least in:

- session list
- session detail/workspace screen
- setup/pairing screen if useful

#### Task 12.12: Add Focused Validation Helpers

Even if full automated tests are minimal, add validation helpers or targeted tests for:

1. base64 roundtrip
2. content key derivation stability
3. wrapped DEK unwrap
4. payload encrypt -> decrypt roundtrip
5. event decrypt integration
6. prompt encrypt output shape

If exact Mobvibe test vectors are available, use them.

If they are not available, create deterministic local fixtures from a known master secret and expected outputs.

### Special Instruction For This Phase

For every task in this phase, the implementation process must follow this workflow:

1. Open the target file.
2. Write pseudocode for the full intended behavior before final code.
3. Check that the pseudocode:
   - matches the goal of the task
   - matches Mobvibe's actual crypto contract
   - integrates correctly with the other crypto steps
   - does not break the surrounding session/auth/state flow
4. Replace or refine the pseudocode into real code.
5. Move to the next task only after the local logic is coherent.

After all tasks in this phase are complete:

6. Perform one full additional iteration across the entire crypto path.
7. Re-read the whole encryption pipeline end-to-end:
   - master secret parsing
   - key derivation
   - DEK unwrap
   - payload decrypt
   - payload encrypt
   - session cache behavior
   - reducer integration
   - prompt-send integration
   - UI E2EE state
8. Confirm all parts work together in the correct order and with the correct data shapes.
9. Fix any mismatch found during this end-to-end crypto review before considering the phase complete.

### Output

Linko becomes a real encrypted Mobvibe client, not just a gateway-connected session browser.

### Instruction

Do not implement "temporary plaintext fallback" for encrypted prompt sending or encrypted session event decoding. If crypto is not correct, fail explicitly and visibly.

---

## Phase 13: UI Consolidation And Cleanup

### Objective

Remove obsolete code gradually after the Mobvibe path is proven.

### Tasks

1. Identify old Ferngeist-specific services no longer referenced.
2. Remove dead imports and unreachable screens.
3. Delete obsolete Ferngeist transport/state files only after:
   - Mobvibe replacements are wired
   - analyze passes
   - runtime smoke test passes
4. Keep generic reusable widgets and visual shell intact.
5. Simplify navigation so there is one canonical session flow.

### Output

A cleaner Linko codebase without duplicate transport stacks.

### Instruction

This is the main cleanup phase. Do not perform broad deletions earlier unless a file is unquestionably dead.

---

## Phase 14: Product Polish

### Objective

Make the mobile experience strong enough to justify Linko existing separately from the WebUI.

### Tasks

1. Improve onboarding:
   - auth
   - secret pairing
   - machine selection
2. Improve connection-state feedback:
   - online/offline
   - socket reconnecting
   - daemon unavailable
3. Improve session readability on phone screens:
   - typography
   - spacing
   - compact event rendering
4. Improve empty states:
   - no machines
   - no sessions
   - missing E2EE secret
   - no connected daemon
5. Improve destructive/important action UX:
   - archive
   - cancel
   - deny permission

### Output

A better mobile UX than Mobvibe's current WebUI while preserving protocol compatibility.

---

## Phase 15: Optional File And Git Features

### Objective

Add non-core power features after the session experience is stable.

### Tasks

1. Add session file roots/entries browsing
2. Add file preview
3. Add git status
4. Add git diff
5. Add more advanced git views only if they are genuinely useful on mobile

### Output

Optional mobile power-user features.

### Instruction

Treat this phase as optional and lower priority than core session control.

---

## Migration Strategy For Existing Flutter App

Because `flutter_app/linko` already contains a partial rewrite, the safest migration strategy is:

1. Keep the existing shell, theme, and reusable widgets where they still help
2. Add Mobvibe models and services under clear new filenames
3. Rewire screens progressively to the new controllers/services
4. Leave legacy Ferngeist files in place temporarily if the app still depends on them
5. Remove obsolete Ferngeist plumbing only after the Mobvibe path is proven

This avoids confusion while still protecting useful work already done in Linko.

---

## Suggested Implementation Order Inside Flutter

This is the recommended concrete order of work.

1. Audit current Linko files and create keep/adapt/retire map
2. Add Mobvibe models
3. Add secure storage and secret store
4. Add auth service
5. Add crypto service
6. Add REST API service
7. Build machines/backends/sessions inventory flow
8. Add Socket.IO service
9. Add event reducer + reconnect backfill
10. Adapt the current session screen to the new state model
11. Add create/load/reload/mode/model/cancel actions
12. Complete the real Mobvibe crypto pipeline end-to-end
13. Remove dead Ferngeist transport code after verification

---

## Verification Plan

Each phase should be verified with the smallest relevant check.

### Required Baseline Commands

Run from:

- `D:\Projects\linko\flutter_app\linko`

Commands:

- `flutter analyze`
- relevant tests if added
- `flutter run -d <device_id>`

### Integration Verification

Once Mobvibe client wiring exists, verify in this order:

1. Sign in works
2. Session persists across restart
3. Master secret can be entered and stored
4. Machines load
5. Backends load
6. Sessions load
7. Socket connects
8. Session subscription works
9. Live events appear
10. Encrypted events decrypt correctly
11. Encrypted prompt sending works
12. Permission request/decision works
13. Reconnect + backfill works

---

## Common Failure Modes To Watch For

1. Building around raw WebSocket instead of Socket.IO
2. Treating the gateway as if it contains plaintext content
3. Ignoring E2EE and only handling unencrypted cases
4. Not tracking `revision` and `seq`
5. Not handling reconnect backfill
6. Mixing Ferngeist transport assumptions into Mobvibe flows
7. Modeling sessions as plain chat threads instead of machine-owned ACP sessions
8. Using weak storage for secrets
9. Copying WebUI visuals instead of implementing the actual client contract

---

## Explicit Non-Goals

At least for the first Mobvibe-compatible version, do not:

- replace the Mobvibe daemon
- rewrite the gateway
- build a custom desktop helper
- block the client on optional git/file browsing features
- overfit the UI to desktop/web workflows

---

## Final Product Definition

Success means:

- Linko is a Flutter mobile client
- It authenticates to a Mobvibe gateway
- It pairs with a master secret
- It lists machines, backends, and sessions
- It subscribes to live session updates
- It decrypts encrypted content locally
- It sends encrypted prompts
- It handles permission requests
- It supports create/load/reload/cancel session flows
- It presents all of this with a better mobile UX than the current Mobvibe WebUI

That is the target.

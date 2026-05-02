# Linko Personal Daemon Plan

## Purpose

This document is the active implementation plan for the current direction of `Linko`.

It is intentionally narrow and optimized for personal use.

The goal is not to build a reusable open-source platform.
The goal is to build the smallest useful system that lets one user:

- run a local desktop daemon
- connect to OpenCode and Codex through ACP
- expose the local backend over a tunnel
- use the system from a phone

This plan replaces any broader product assumptions.

---

## Current Direction

The working architecture is now:

1. Local Node backend on localhost
2. Minimal TypeScript desktop daemon logic inside that backend
3. Hardcoded OpenCode and Codex integration
4. Simple browser-based UI for debugging and validation
5. External tunnel pointing at the local backend port
6. Mobile access through that tunnel later

Important boundary:

- the tunnel is not part of backend architecture
- the backend only needs to listen on a local port
- tunnel setup is external and manual
- do not redesign the backend around tunnel infrastructure

In other words:

- backend exposes `127.0.0.1:<port>`
- user points `ngrok` / `cloudflared` / another tunnel at that port
- mobile client connects through the tunnel URL

That is enough for personal use and should not alter the implementation phases below.

---

## Non-Goals

Do not build these unless a later task explicitly asks for them:

- agent registry
- plugin system
- multi-user auth
- generic installer flow
- auto-detection framework beyond what is already hardcoded
- full product backend architecture
- remote orchestration layer
- encryption system beyond what ACP agents already need
- database unless local persistence actually becomes necessary
- over-generalized abstractions for future contributors

This is intentionally a personal-use system.

---

## Current Verified State

The current minimal backend already proves these things:

1. Local Node backend runs on `127.0.0.1:8787`
2. OpenCode can be launched and used as an ACP agent
3. Codex can be launched and used as an ACP agent
4. Historical sessions can be listed
5. Full historical transcript replay works
6. Debug logs can be seen:
   - in the browser debug panel
   - in the backend terminal
   - in `backend/dev-server.log`

That means the foundation is good enough to extend rather than redesign.

---

## Repository Scope

All active implementation work for this plan belongs in:

- `D:\Projects\linko\backend`

The `flutter_app` directory is not part of this immediate phase unless a later task explicitly reconnects mobile UI work.

---

## Active Backend Shape

The important files right now are:

- `D:\Projects\linko\backend\src\server.ts`
- `D:\Projects\linko\backend\src\daemon.ts`
- `D:\Projects\linko\backend\src\acp-client.ts`
- `D:\Projects\linko\backend\src\config.ts`
- `D:\Projects\linko\backend\src\types.ts`
- `D:\Projects\linko\backend\public\index.html`
- `D:\Projects\linko\backend\public\app.js`
- `D:\Projects\linko\backend\public\styles.css`

The system currently uses:

- hardcoded OpenCode path
- hardcoded Codex ACP adapter path
- ACP `initialize`
- ACP `session/list`
- ACP `session/load`

The next steps should continue from this exact base.

---

## Product Goal For The Next Milestone

Turn the current read-only ACP session browser into a minimal interactive ACP client.

That means the next milestone should support:

1. creating a new session
2. sending a prompt
3. streaming live agent updates
4. handling permission requests

This is the smallest valuable feature jump.

---

## Tunnel Rule

The tunnel matters for usage, but it should not complicate the backend plan.

### Rule

Treat tunnel setup as external infrastructure.

### Backend responsibility

- listen on localhost
- expose stable HTTP endpoints
- expose stable live-update endpoints if needed

### User responsibility

- run a tunnel against the local backend port
- use the public tunnel URL from mobile

### Implementation consequence

Do not:

- add special tunnel logic
- add backend-managed tunneling
- add tunnel auth flows
- redesign routing around public deployment

Only ensure:

- the UI/backend works through normal HTTP from localhost
- later live features can also work through the tunnel transport

---

## Logging Rule

Keep debugging logs enabled throughout development.

This is a standing rule for all future phases.

### Required behavior

1. Backend daemon logs must remain visible in the backend terminal.
2. The browser debug panel must remain available.
3. New features must add logs at the important lifecycle boundaries.
4. Failures must prefer explicit logs over silent state changes.
5. Timeouts must identify which ACP method or HTTP action timed out.

### Minimum logging expectations for every new feature

- request started
- request succeeded
- request failed
- timeout if applicable
- important state transition

### Examples

For future features, log things like:

- session creation requested / succeeded / failed
- prompt sent / first chunk received / turn finished / turn failed
- permission request received / approved / denied / failed
- interrupt requested / acknowledged / failed
- transcript replay started / finished / empty / failed

### Instruction

Do not remove existing debug logging unless it is replaced with something equally useful.

---

## Multi-Phase Plan

## Phase 1: Stabilize The Current Browser And Debug Flow

### Objective

Make the current local browser client reliable enough that debugging future ACP work is easy.

### Why this phase matters

Before adding interaction, the UI must clearly show:

- what request is in flight
- whether the daemon is connected
- whether an ACP method succeeded, timed out, or failed
- which agent is currently active

Without this, every next feature becomes harder to debug.

### Tasks

1. Keep agent state visible and persistent
   - show `idle`, `starting`, `ready`, `error`, `stopped`
   - do not immediately overwrite failure text with generic ready text

2. Improve per-agent activity reporting
   - `connecting`
   - `initializing`
   - `listing sessions`
   - `loading transcript`
   - `waiting for prompt turn`
   - `permission requested`
   - `failed`

3. Improve debug panel behavior
   - preserve manual scroll position
   - make newest events easy to notice
   - keep backend and browser logs aligned in wording

4. Show request duration or timeout context where helpful
   - especially for Codex cold starts

5. Make transcript load state clearer
   - empty transcript
   - transcript replay in progress
   - transcript failed

### Output

A stable and understandable local debug UI for OpenCode and Codex.

### Instruction

Do not over-design this.
This is a working debug surface, not a polished product UI.

---

## Phase 2: Add New Session Creation

### Objective

Allow the user to create a brand-new ACP session from the page.

### Why this phase matters

Historical browsing proves ACP compatibility, but new session creation proves the system can become a real working client.

### ACP target

Use ACP `session/new`.

### Tasks

1. Add backend support for session creation
   - add a daemon method for `session/new`
   - pass the minimum required payload only
   - reuse the existing `AcpClient`

2. Decide the minimum create-session inputs
   - agent
   - working directory
   - optional title if supported

3. Add a small create-session UI
   - button or compact form
   - working directory input
   - agent selection should reuse the current agent list

4. On create success
   - save the returned session ID
   - select the new session in UI
   - immediately prepare for live updates

5. On create failure
   - keep the error visible
   - log the exact backend/ACP failure

### Output

The page can create a new OpenCode or Codex session.

### Instruction

Keep the form minimal.
Do not add validation systems or directory browsers unless they are strictly needed.

---

## Phase 3: Add Prompt Sending

### Objective

Allow the user to send a prompt to an active ACP session.

### Why this phase matters

Once `session/new` works, prompt sending is the next smallest step that turns the prototype into a usable tool.

### ACP target

Use ACP `session/prompt`.

### Tasks

1. Add backend support for prompt sending
   - add a daemon method for `session/prompt`
   - pass the minimum valid payload
   - support one active prompt at a time per session initially

2. Add a prompt composer to the UI
   - textarea or single prompt box
   - send button
   - disabled while a prompt turn is actively running if needed

3. Show clear prompt lifecycle states
   - ready
   - sending
   - waiting for agent stream
   - turn finished
   - failed

4. Add optimistic local display only if safe
   - if optimistic rendering is used, it must be easy to reconcile with incoming ACP updates

5. Log all prompt-turn boundaries clearly
   - prompt sent
   - first update received
   - turn complete
   - error

### Output

The page can send a prompt into an active ACP session.

### Instruction

Do not try to support advanced input features yet.
Plain text prompt sending is enough.

---

## Phase 4: Add Live Streaming Session Updates

### Objective

Render the response as it arrives instead of only replaying history.

### Why this phase matters

Prompt sending without live `session/update` handling is not pleasant to use.
Streaming is the feature that will make the system feel real on both desktop and mobile.

### ACP target

Use `session/update` notifications from the already running ACP process.

### Tasks

1. Introduce session-level live event state
   - current active session
   - current turn state
   - live updates buffer

2. Reuse the existing stdout notification handling
   - do not build a second event path
   - route both replayed and live updates through shared normalization logic where possible

3. Distinguish between:
   - transcript replay from `session/load`
   - live updates from current prompt turns

4. Normalize the most useful update kinds first
   - user message
   - assistant text chunks
   - thought chunks if present
   - system/tool updates only if they help

5. Update the transcript UI in place as chunks arrive
   - append or merge assistant chunks
   - close the message when the turn is done

6. Keep logs for live stream boundaries
   - first chunk
   - chunk count if useful
   - turn done

### Output

The UI shows live assistant output as ACP updates stream in.

### Instruction

Prefer a clean readable chat view over exposing every raw ACP detail in the main transcript.
Keep raw details in debug logs instead.

---

## Phase 5: Add Permission Request Handling

### Objective

Handle ACP permission requests so OpenCode and Codex can do useful work safely.

### Why this phase matters

Without permission handling, many real tasks will stall when the agent asks to run tools or perform edits.

### ACP target

Use the ACP permission request/response flow exposed by the agent.

### Tasks

1. Detect permission requests from incoming ACP updates or request callbacks
2. Surface them prominently in the UI
   - request summary
   - allow
   - deny
   - pending state

3. Add backend support for returning the permission decision
4. Show the result in both transcript and debug logs
5. Prevent duplicate submissions for the same permission request

### Output

The local client can approve or deny tool-related agent actions.

### Instruction

Keep this explicit and manual for now.
Do not add policy engines or auto-approval logic unless later requested.

---

## Phase 6: Add Minimal Local Persistence

### Objective

Remember just enough local state to make daily use less annoying.

### Why this phase matters

For personal use, small persistence features give a lot of value without needing a database.

### Tasks

1. Persist last selected agent
2. Persist recent working directories
3. Persist last opened session IDs per agent if helpful
4. Persist small UI preferences only if they reduce friction

### Storage guidance

Use a small JSON file or similarly lightweight local storage.

### Output

The local app remembers recent context between restarts.

### Instruction

Do not add a database for this phase.

---

## Phase 7: Add Interrupt / Cancel Controls

### Objective

Give the user a way to stop an in-progress turn.

### Why this phase matters

Interactive use becomes much safer once the user can stop runaway or unwanted work.

### Tasks

1. Identify the ACP-compatible way to stop the active turn
2. Add a backend method for interrupt/cancel
3. Add a simple UI action
4. Reflect the interrupted state clearly in transcript and debug logs

### Output

The user can stop a running task from the local UI.

### Instruction

Keep the stop behavior minimal and explicit.

---

## Phase 8: Prepare A Mobile-Friendly API Surface

### Objective

Shape the local backend so a phone client can consume it cleanly through a tunnel later.

### Why this phase matters

The tunnel itself is external, but the backend still needs a stable and mobile-friendly API.

### Tasks

1. Review current browser endpoints and keep them simple
2. Ensure session, prompt, and permission endpoints are clean enough for mobile use
3. Avoid coupling API behavior to browser-only assumptions
4. If needed, add lightweight JSON endpoints that mirror the browser actions directly
5. Keep the browser UI working while preparing the API

### Output

A stable localhost backend that can later be used by a mobile app over a tunnel.

### Instruction

Do not build tunnel management here.
Only make sure the backend is cleanly consumable through normal HTTP.

---

## Recommended Implementation Order

Follow this order:

1. Phase 1: Stabilize browser/debug flow
2. Phase 2: New session creation
3. Phase 3: Prompt sending
4. Phase 4: Live streaming updates
5. Phase 5: Permission handling
6. Phase 6: Minimal persistence
7. Phase 7: Interrupt/cancel
8. Phase 8: Mobile-friendly API cleanup

This order gives the fastest path from proof-of-concept to useful daily tool.

---

## Verification Plan

After each phase, verify the smallest useful behavior.

### Phase 1 verification

- OpenCode and Codex status display clearly
- errors remain visible
- debug panel and backend logs match

### Phase 2 verification

- create a session with OpenCode
- create a session with Codex
- new session appears and can be selected

### Phase 3 verification

- send a simple prompt
- backend logs prompt request correctly
- UI reflects prompt lifecycle

### Phase 4 verification

- assistant output streams live
- chunks merge into readable transcript
- no duplicate message spam

### Phase 5 verification

- provoke a permission request
- approve once
- deny once
- ensure the session resumes or stops correctly

### Phase 6 verification

- restart backend
- recent items still appear

### Phase 7 verification

- start a longer turn
- interrupt it
- confirm UI and backend agree it stopped

### Phase 8 verification

- browser still works
- backend endpoints are simple enough to call from a future mobile client
- tunnel can point at the same localhost port without backend changes

---

## Final Definition Of Success

This plan succeeds when:

- the local backend runs on localhost
- OpenCode and Codex both work through ACP
- new sessions can be created
- prompts can be sent
- responses stream live
- permission requests can be handled
- the system is usable from a phone through an externally managed tunnel

That is enough.

const state = {
  agents: [],
  selectedAgent: null,
  selectedSession: null,
  currentTranscript: null,
  permissions: [],
  mentionIndexBySession: {},
  mentionIndexRequests: {},
  mentionSuggestions: [],
  activeMention: null,
  activeMentionIndex: 0,
  agentActivity: {},
  browser: {
    root: "D:\\",
    current: "D:\\",
    parent: null,
    entries: [],
    loading: false,
    error: null,
  },
};

const agentsEl = document.getElementById("agents");
const sessionsEl = document.getElementById("sessions");
const transcriptEl = document.getElementById("transcript");
const sessionMetaEl = document.getElementById("sessionMeta");
const transcriptMetaEl = document.getElementById("transcriptMeta");
const sessionMetadataEl = document.getElementById("sessionMetadata");
const sessionMetadataMetaEl = document.getElementById("sessionMetadataMeta");
const sessionMetadataActionsEl = document.getElementById("sessionMetadataActions");
const permissionsEl = document.getElementById("permissions");
const permissionMetaEl = document.getElementById("permissionMeta");
const debugEl = document.getElementById("debug");
const debugMetaEl = document.getElementById("debugMeta");
const refreshAgentsButton = document.getElementById("refreshAgents");
const createSessionForm = document.getElementById("createSessionForm");
const createSessionCwdEl = document.getElementById("createSessionCwd");
const createSessionTitleEl = document.getElementById("createSessionTitle");
const createSessionCreateIfMissingEl = document.getElementById("createSessionCreateIfMissing");
const createSessionButton = document.getElementById("createSessionButton");
const browserPathEl = document.getElementById("browserPath");
const browserEntriesEl = document.getElementById("browserEntries");
const browserUpButton = document.getElementById("browserUpButton");
const browserRefreshButton = document.getElementById("browserRefreshButton");
const promptForm = document.getElementById("promptForm");
const promptInputEl = document.getElementById("promptInput");
const mentionSuggestionsEl = document.getElementById("mentionSuggestions");
const promptSendButton = document.getElementById("promptSendButton");
const promptCancelButton = document.getElementById("promptCancelButton");
let userPinnedDebugToBottom = true;

window.addEventListener("error", (event) => {
  logClient(`Window error: ${event.message}`);
});

window.addEventListener("unhandledrejection", (event) => {
  const reason =
    event.reason instanceof Error ? event.reason.message : String(event.reason);
  logClient(`Unhandled rejection: ${reason}`);
});

debugEl.addEventListener("scroll", () => {
  const distanceFromBottom =
    debugEl.scrollHeight - debugEl.scrollTop - debugEl.clientHeight;
  userPinnedDebugToBottom = distanceFromBottom < 24;
});

refreshAgentsButton.addEventListener("click", async () => {
  await loadAgents({ reason: "Manual refresh" });
});

browserUpButton.addEventListener("click", async () => {
  if (state.browser.parent) {
    await loadBrowser(state.browser.parent, "Browse parent directory");
  }
});

browserRefreshButton.addEventListener("click", async () => {
  await loadBrowser(state.browser.current, "Refresh directory browser");
});

createSessionForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  await handleCreateSession();
});

promptForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  await handlePromptSubmit();
});

promptInputEl.addEventListener("input", () => {
  void handlePromptMentionInput();
});

promptInputEl.addEventListener("keydown", (event) => {
  if (mentionSuggestionsEl.hidden || state.mentionSuggestions.length === 0) {
    return;
  }

  if (event.key === "ArrowDown") {
    event.preventDefault();
    state.activeMentionIndex =
      (state.activeMentionIndex + 1) % state.mentionSuggestions.length;
    renderMentionSuggestions();
    return;
  }

  if (event.key === "ArrowUp") {
    event.preventDefault();
    state.activeMentionIndex =
      (state.activeMentionIndex - 1 + state.mentionSuggestions.length) %
      state.mentionSuggestions.length;
    renderMentionSuggestions();
    return;
  }

  if (event.key === "Enter" && state.activeMention) {
    event.preventDefault();
    const selected = state.mentionSuggestions[state.activeMentionIndex];
    if (selected) {
      applyMentionSuggestion(selected);
    }
    return;
  }

  if (event.key === "Escape") {
    hideMentionSuggestions();
  }
});

promptCancelButton.addEventListener("click", async () => {
  await handlePromptCancel();
});

setInterval(() => {
  void loadDebug();
  void loadPermissions();
  renderAgentCards();
  if (state.selectedAgent && state.selectedSession) {
    void refreshLiveTranscript(state.selectedAgent, state.selectedSession.sessionId, false);
  }
}, 1500);

await loadAgents({ reason: "Initial load" });
await loadDebug();
await loadPermissions();
await loadBrowser(state.browser.root, "Initial browser load");
updateCreateSessionForm();
updatePromptForm();
logClient("Frontend runtime booted.");

async function loadAgents({ reason } = {}) {
  refreshAgentsButton.disabled = true;
  refreshAgentsButton.textContent = "Refreshing...";
  if (reason) {
    logClient(`Refreshing agent list (${reason}).`);
  }

  try {
    const payload = await fetchJson("/api/agents", undefined, "Refresh agent list");
    state.agents = payload.agents;
    renderAgentCards();
    updateCreateSessionForm();
  } finally {
    refreshAgentsButton.disabled = false;
    refreshAgentsButton.textContent = "Refresh agents";
  }
}

function renderAgentCards() {
  agentsEl.innerHTML = "";

  for (const agent of state.agents) {
    const activity = getAgentActivity(agent.id);
    const statusText = describeStatus(agent, activity);
    const detailText =
      activity.errorMessage ??
      agent.availabilityReason ??
      agent.lastError ??
      "Ready to connect";

    const card = document.createElement("button");
    card.className = `agent-card ${activity.errorMessage ? "error" : ""}`;
    card.disabled = Boolean(activity.busy) || !agent.available;
    card.innerHTML = `
      <strong>${escapeHtml(agent.label)}</strong>
      <span>${agent.available ? "Available" : "Unavailable"}</span>
      <span class="runtime-state runtime-${escapeHtml(agent.runtimeState)}">${escapeHtml(agent.runtimeState)}</span>
      <span class="activity ${activity.busy ? "busy" : ""} ${activity.errorMessage ? "error" : ""}">${escapeHtml(statusText)}</span>
      <small>${escapeHtml(detailText)}</small>
    `;
    card.addEventListener("click", () => {
      void handleAgentClick(agent.id);
    });
    agentsEl.appendChild(card);
  }
}

async function handleAgentClick(agentId) {
  const activity = getAgentActivity(agentId);
  const agent = state.agents.find((entry) => entry.id === agentId);

  if (!agent || activity.busy || !agent.available) {
    return;
  }

  logClient(`Clicked agent ${agentId}`);
  state.selectedAgent = agentId;
  state.selectedSession = null;
  state.currentTranscript = null;
  if (!createSessionCwdEl.value.trim()) {
    createSessionCwdEl.value = state.browser.current;
  }
  updateCreateSessionForm();
  updatePromptForm();
  setAgentActivity(agentId, {
    busy: true,
    label: "Connecting / initializing...",
    phase: "connect",
    errorMessage: null,
  });
  sessionMetaEl.textContent = `Connecting to ${agentId}...`;
  sessionsEl.innerHTML = "";
  transcriptEl.innerHTML = "";
  transcriptMetaEl.textContent = "Load a session to replay its chat";
  renderSessionMetadata(null);
  hideMentionSuggestions();

  try {
    await fetchJson(
      `/api/agents/${agentId}/connect`,
      { method: "POST" },
      `Connect ${agentId}`,
      true,
      95000,
    );

    setAgentActivity(agentId, {
      busy: true,
      label: "Loading sessions...",
      phase: "session-list",
    });

    await loadAgents({ reason: `Connected ${agentId}` });
    await loadSessions(agentId);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    setAgentActivity(agentId, {
      busy: false,
      label: "Connect failed",
      phase: "error",
      errorMessage: `Error: ${message}`,
    });
    sessionMetaEl.textContent = `Failed to load ${agentId} sessions`;
  } finally {
    await loadDebug();
  }
}

async function loadSessions(agentId) {
  logClient(`Loading sessions for ${agentId}`);
  sessionMetaEl.textContent = `Loading sessions for ${agentId}...`;
  sessionsEl.innerHTML = "";
  transcriptEl.innerHTML = "";
  transcriptMetaEl.textContent = "Load a session to replay its chat";

  try {
    const payload = await fetchJson(
      `/api/agents/${agentId}/sessions`,
      { method: "POST" },
      `List sessions for ${agentId}`,
      true,
      35000,
    );

    sessionMetaEl.textContent = `${payload.sessions.length} session(s)`;
    setAgentActivity(agentId, {
      busy: false,
      label: `Loaded ${payload.sessions.length} session(s)`,
      phase: "session-list",
      errorMessage: null,
    });

    if (payload.sessions.length === 0) {
      const empty = document.createElement("p");
      empty.className = "muted";
      empty.textContent = "No saved sessions were returned for this agent.";
      sessionsEl.appendChild(empty);
      return;
    }

    for (const session of payload.sessions) {
      const sourceLabel =
        session.source === "local-created" ? "Live in this runtime" : "From agent list";
      const card = document.createElement("button");
      card.className = "session-card";
      card.innerHTML = `
        <strong>${escapeHtml(session.title ?? session.sessionId)}</strong>
        <span>${escapeHtml(session.cwd ?? "No cwd")}</span>
        <small>${escapeHtml(session.updatedAt ?? "Unknown update time")}</small>
        <small>${escapeHtml(sourceLabel)}</small>
      `;
      card.addEventListener("click", async () => {
        logClient(`Loading transcript for session ${session.sessionId}`);
        state.selectedSession = session;
        state.currentTranscript = null;
        await loadTranscript(agentId, session);
        updatePromptForm();
        await loadDebug();
      });
      sessionsEl.appendChild(card);
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    sessionMetaEl.textContent = `Session load failed: ${message}`;
    setAgentActivity(agentId, {
      busy: false,
      label: "Session list failed",
      phase: "error",
      errorMessage: `Error: ${message}`,
    });
  }
}

async function loadTranscript(agentId, session) {
  setAgentActivity(agentId, {
    busy: true,
    label: "Loading transcript...",
    phase: "transcript",
  });
  transcriptMetaEl.textContent = `Replaying ${session.title ?? session.sessionId}...`;
  transcriptEl.innerHTML = "";

  try {
    const payload = await fetchJson(
      `/api/agents/${agentId}/sessions/${encodeURIComponent(session.sessionId)}/transcript`,
      {
        method: "POST",
        body: JSON.stringify({
          cwd: session.cwd,
          title: session.title,
        }),
        headers: {
          "content-type": "application/json",
        },
      },
      `Load transcript ${session.sessionId}`,
      true,
      35000,
    );

    const transcript = payload.transcript;
    state.currentTranscript = structuredClone(transcript);
    renderTranscriptView(transcript);
    await refreshMentionIndex(agentId, session, "Session load", false);

    setAgentActivity(agentId, {
      busy: false,
      label: "Transcript loaded",
      phase: "transcript",
      errorMessage: null,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    transcriptMetaEl.textContent = `Transcript failed: ${message}`;
    setAgentActivity(agentId, {
      busy: false,
      label: "Transcript failed",
      phase: "error",
      errorMessage: `Error: ${message}`,
    });
  }
}

async function handleCreateSession() {
  const agentId = state.selectedAgent;
  if (!agentId) {
    sessionMetaEl.textContent = "Select an agent before creating a session.";
    logClient("Create session blocked: no agent selected.");
    return;
  }

  const cwd = createSessionCwdEl.value.trim();
  const title = createSessionTitleEl.value.trim();
  const createIfMissing = createSessionCreateIfMissingEl.checked;

  if (!cwd) {
    sessionMetaEl.textContent = "Working directory is required.";
    logClient("Create session blocked: cwd missing.");
    return;
  }

  createSessionButton.disabled = true;
  setAgentActivity(agentId, {
    busy: true,
    label: "Creating session...",
    phase: "session-create",
    errorMessage: null,
  });
  sessionMetaEl.textContent = `Creating session for ${agentId}...`;
  logClient(
    `Creating session for ${agentId} in ${cwd}${createIfMissing ? " (create-if-missing enabled)" : ""}`,
  );

  try {
    const payload = await fetchJson(
      `/api/agents/${agentId}/sessions/new`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify({
          cwd,
          title: title || undefined,
          createIfMissing,
        }),
      },
      `Create session for ${agentId}`,
      true,
      35000,
    );

    const created = payload.session;
    createSessionTitleEl.value = "";
    state.selectedSession = created;
    state.currentTranscript = {
      agentId,
      sessionId: created.sessionId,
      title: created.title,
      cwd: created.cwd,
      sessionMetadata: {},
      messages: [],
      rawEventCount: 0,
      turnStatus: "idle",
    };
    updatePromptForm();
    sessionMetaEl.textContent = `Created session ${created.sessionId}`;
    setAgentActivity(agentId, {
      busy: false,
      label: "Session created",
      phase: "session-create",
      errorMessage: null,
    });

    await loadAgents({ reason: `Created session for ${agentId}` });
    await loadSessions(agentId);
    await refreshLiveTranscript(agentId, created.sessionId, true);
    await refreshMentionIndex(agentId, created, "Session created", false);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    sessionMetaEl.textContent = `Create session failed: ${message}`;
    setAgentActivity(agentId, {
      busy: false,
      label: "Session create failed",
      phase: "error",
      errorMessage: `Error: ${message}`,
    });
  } finally {
    createSessionButton.disabled = false;
    updateCreateSessionForm();
    await loadDebug();
  }
}

async function handlePromptSubmit() {
  const agentId = state.selectedAgent;
  const session = state.selectedSession;
  const prompt = promptInputEl.value.trim();

  if (!agentId || !session) {
    transcriptMetaEl.textContent = "Select a session before sending a prompt.";
    logClient("Prompt blocked: no active session selected.");
    return;
  }

  if (!prompt) {
    transcriptMetaEl.textContent = "Prompt cannot be empty.";
    logClient("Prompt blocked: empty input.");
    return;
  }

  if (state.currentTranscript?.turnStatus === "running") {
    transcriptMetaEl.textContent =
      "This session is still busy. Wait for the current turn to finish or resolve its permission request first.";
    logClient("Prompt blocked: session already has a running turn.");
    return;
  }

  const sessionPermissionPending = state.permissions.some(
    (permission) =>
      permission.agentId === agentId && permission.sessionId === session.sessionId,
  );
  if (sessionPermissionPending) {
    transcriptMetaEl.textContent =
      "Resolve the current permission request before sending another prompt.";
    logClient("Prompt blocked: permission request still pending for this session.");
    return;
  }

  promptSendButton.disabled = true;
  promptInputEl.disabled = true;
  transcriptMetaEl.textContent = `Sending prompt to ${session.sessionId}...`;
  logClient(`Sending prompt to ${session.sessionId} (${prompt.length} chars).`);

  const optimisticTranscript =
    state.currentTranscript && state.currentTranscript.sessionId === session.sessionId
      ? structuredClone(state.currentTranscript)
      : {
          agentId,
          sessionId: session.sessionId,
          title: session.title,
          cwd: session.cwd,
          sessionMetadata: {},
          messages: [],
          rawEventCount: 0,
          turnStatus: "idle",
        };
  optimisticTranscript.messages.push({
    role: "user",
    text: prompt,
  });
  optimisticTranscript.turnStatus = "running";
  optimisticTranscript.rawEventCount += 1;
  state.currentTranscript = optimisticTranscript;
  renderTranscriptView(optimisticTranscript);

  try {
    await fetchJson(
      `/api/agents/${agentId}/sessions/${encodeURIComponent(session.sessionId)}/prompt`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify({
          prompt,
          cwd: session.cwd,
          title: session.title,
        }),
      },
      `Prompt ${session.sessionId}`,
      true,
      30000,
    );
    promptInputEl.value = "";
    await refreshLiveTranscript(agentId, session.sessionId, true);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    transcriptMetaEl.textContent = `Prompt failed: ${message}`;
    logClient(`Prompt failed: ${message}`);
    if (state.currentTranscript && state.currentTranscript.sessionId === session.sessionId) {
      state.currentTranscript.turnStatus = "failed";
      state.currentTranscript.lastError = message;
      renderTranscriptView(state.currentTranscript);
    }
  } finally {
    promptSendButton.disabled = false;
    promptInputEl.disabled = false;
    updatePromptForm();
  }
}

async function handlePromptCancel() {
  const agentId = state.selectedAgent;
  const session = state.selectedSession;

  if (!agentId || !session) {
    transcriptMetaEl.textContent = "Select a session before cancelling a turn.";
    logClient("Cancel blocked: no active session selected.");
    return;
  }

  if (
    state.currentTranscript?.turnStatus !== "running" &&
    state.currentTranscript?.turnStatus !== "cancelling"
  ) {
    transcriptMetaEl.textContent = "No running turn to cancel.";
    logClient("Cancel blocked: no running turn.");
    return;
  }

  promptCancelButton.disabled = true;
  transcriptMetaEl.textContent = `Cancelling turn for ${session.sessionId}...`;
  logClient(`Cancelling turn for ${session.sessionId}.`);

  try {
    await fetchJson(
      `/api/agents/${agentId}/sessions/${encodeURIComponent(session.sessionId)}/cancel`,
      {
        method: "POST",
      },
      `Cancel ${session.sessionId}`,
      true,
      15000,
    );

    if (state.currentTranscript?.sessionId === session.sessionId) {
      state.currentTranscript.turnStatus = "cancelling";
      state.currentTranscript.lastStopReason = "cancelled";
      renderTranscriptView(state.currentTranscript);
      updatePromptForm();
    }
    await loadPermissions();
    await refreshLiveTranscript(agentId, session.sessionId, true);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    logClient(`Cancel request raced or failed: ${message}`);
    await loadPermissions();
    await refreshLiveTranscript(agentId, session.sessionId, true);

    const settledStatus = state.currentTranscript?.turnStatus;
    if (
      state.currentTranscript?.sessionId === session.sessionId &&
      settledStatus &&
      settledStatus !== "running" &&
      settledStatus !== "cancelling"
    ) {
      transcriptMetaEl.textContent =
        settledStatus === "completed"
          ? "Turn already finished before cancel arrived."
          : `Turn already settled (${settledStatus}).`;
      logClient(
        `Cancel became a no-op because the turn was already ${settledStatus}.`,
      );
    } else {
      transcriptMetaEl.textContent = `Cancel failed: ${message}`;
    }
  } finally {
    updatePromptForm();
  }
}

async function loadBrowser(targetPath, reason) {
  state.browser.loading = true;
  state.browser.error = null;
  renderBrowser();
  if (reason) {
    logClient(`${reason}: ${targetPath}`);
  }

  try {
    const payload = await fetchJson(
      `/api/fs/list?path=${encodeURIComponent(targetPath)}`,
      undefined,
      `Browse ${targetPath}`,
      true,
      20000,
    );
    state.browser = {
      ...state.browser,
      root: payload.root,
      current: payload.current,
      parent: payload.parent,
      entries: payload.entries,
      loading: false,
      error: null,
    };

    if (!createSessionCwdEl.value.trim() || createSessionCwdEl.value === state.browser.current) {
      createSessionCwdEl.value = payload.current;
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    state.browser.loading = false;
    state.browser.error = message;
    logClient(`Browse failed: ${message}`);
  } finally {
    renderBrowser();
  }
}

function renderBrowser() {
  browserPathEl.textContent = state.browser.loading
    ? `Loading ${state.browser.current}...`
    : state.browser.current;
  browserEntriesEl.innerHTML = "";
  browserUpButton.disabled = !state.browser.parent || state.browser.loading;
  browserRefreshButton.disabled = state.browser.loading;

  if (state.browser.error) {
    const error = document.createElement("p");
    error.className = "muted";
    error.textContent = `Browser error: ${state.browser.error}`;
    browserEntriesEl.appendChild(error);
    return;
  }

  if (state.browser.loading) {
    const loading = document.createElement("p");
    loading.className = "muted";
    loading.textContent = "Loading directories...";
    browserEntriesEl.appendChild(loading);
    return;
  }

  if (state.browser.entries.length === 0) {
    const empty = document.createElement("p");
    empty.className = "muted";
    empty.textContent = "No subdirectories found here.";
    browserEntriesEl.appendChild(empty);
    return;
  }

  for (const entry of state.browser.entries) {
    const card = document.createElement("button");
    card.className = "browser-entry";
    card.innerHTML = `
      <strong>${escapeHtml(entry.name)}</strong>
      <small>${escapeHtml(entry.path)}</small>
    `;
    card.addEventListener("click", async () => {
      createSessionCwdEl.value = entry.path;
      await loadBrowser(entry.path, "Browse child directory");
    });
    browserEntriesEl.appendChild(card);
  }
}

async function refreshLiveTranscript(agentId, sessionId, writeLog = false) {
  try {
    const url = `/api/agents/${agentId}/sessions/${encodeURIComponent(sessionId)}/live?t=${Date.now()}`;
    const payload = await fetchJson(
      url,
      undefined,
      writeLog ? `Live transcript ${sessionId}` : undefined,
      writeLog,
      15000,
    );

    if (!payload.transcript) {
      return;
    }

    if (state.selectedSession && state.selectedSession.sessionId === sessionId) {
      const previousSignature = state.currentTranscript
        ? getTranscriptSignature(state.currentTranscript)
        : null;
      const nextSignature = getTranscriptSignature(payload.transcript);
      logClient(
        `Live transcript snapshot for ${sessionId}: ${payload.transcript.messages.length} message(s), ${payload.transcript.rawEventCount} update(s), turn=${payload.transcript.turnStatus ?? "unknown"}`,
      );
      state.currentTranscript = structuredClone(payload.transcript);
      if (previousSignature !== nextSignature) {
        renderTranscriptView(payload.transcript);
      }
      if (
        state.selectedSession &&
        payload.transcript.cwd &&
        payload.transcript.cwd !== state.selectedSession.cwd
      ) {
        state.selectedSession = {
          ...state.selectedSession,
          cwd: payload.transcript.cwd,
        };
        void refreshMentionIndex(agentId, state.selectedSession, "Cwd changed", true);
      }
      updatePromptForm();
      if (payload.transcript.turnStatus === "running") {
        transcriptMetaEl.textContent = `Live turn in progress · ${payload.transcript.messages.length} message(s), ${payload.transcript.rawEventCount} ACP update(s)`;
      }
    }
  } catch (error) {
    if (writeLog) {
      const message = error instanceof Error ? error.message : String(error);
      logClient(`Live transcript refresh failed: ${message}`);
    }
  }
}

async function loadPermissions() {
  try {
    const payload = await fetchJson("/api/permissions", undefined, undefined, false, 10000);
    state.permissions = Array.isArray(payload.permissions) ? payload.permissions : [];
    logClient(`Permissions snapshot: ${state.permissions.length} pending request(s).`);
    renderPermissions();
    updatePromptForm();
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    permissionMetaEl.textContent = `Permission refresh failed: ${message}`;
    logClient(`Permission refresh failed: ${message}`);
  }
}

async function handlePromptMentionInput() {
  const mention = getActiveMention(promptInputEl.value, promptInputEl.selectionStart ?? 0);
  state.activeMention = mention;

  if (!mention || !state.selectedAgent || !state.selectedSession) {
    hideMentionSuggestions();
    return;
  }

  updateMentionSuggestionsFromCache(mention.query);
  void refreshMentionIndex(
    state.selectedAgent,
    state.selectedSession,
    "Prompt mention refresh",
    true,
  );
}

function renderPermissions() {
  permissionsEl.innerHTML = "";

  const visible = state.selectedAgent
    ? state.permissions.filter((entry) => entry.agentId === state.selectedAgent)
    : state.permissions;

  permissionMetaEl.textContent =
    visible.length === 0
      ? "No pending requests"
      : `${visible.length} pending request(s)`;

  if (visible.length === 0) {
    const empty = document.createElement("p");
    empty.className = "muted";
    empty.textContent = state.selectedAgent
      ? `No pending permissions for ${state.selectedAgent}.`
      : "No pending permissions.";
    permissionsEl.appendChild(empty);
    return;
  }

  for (const permission of visible) {
    const card = document.createElement("article");
    card.className = "permission-card";
    const toolLabel = describeToolCall(permission.toolCall);
    card.innerHTML = `
      <strong>${escapeHtml(toolLabel)}</strong>
      <small>${escapeHtml(permission.agentId)} · ${escapeHtml(permission.sessionId)} · #${escapeHtml(permission.requestId)}</small>
      <div class="permission-actions"></div>
    `;

    const actions = card.querySelector(".permission-actions");
    for (const option of permission.options) {
      const button = document.createElement("button");
      button.type = "button";
      button.textContent = option.name ?? option.optionId;
      if (option.kind?.includes("reject")) {
        button.classList.add("secondary");
      }
      button.addEventListener("click", async () => {
        await resolvePermission(permission.agentId, permission.requestId, {
          optionId: option.optionId,
          label: option.name ?? option.optionId,
        });
      });
      actions.appendChild(button);
    }

    const cancelButton = document.createElement("button");
    cancelButton.type = "button";
    cancelButton.className = "secondary";
    cancelButton.textContent = "Cancel";
    cancelButton.addEventListener("click", async () => {
      await resolvePermission(permission.agentId, permission.requestId, {
        outcome: "cancelled",
        label: "cancelled",
      });
    });
    actions.appendChild(cancelButton);
    permissionsEl.appendChild(card);
  }
}

async function resolvePermission(agentId, requestId, decision) {
  logClient(
    `Resolving permission ${agentId}#${requestId} with ${decision.optionId ?? decision.outcome}.`,
  );
  try {
    await fetchJson(
      `/api/agents/${agentId}/permissions/${requestId}/resolve`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify(
          decision.optionId
            ? { optionId: decision.optionId }
            : { outcome: "cancelled" },
        ),
      },
      `Resolve permission ${requestId}`,
      true,
      15000,
    );
    await loadPermissions();
    await loadDebug();
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    logClient(`Permission resolve failed: ${message}`);
  }
}

function renderTranscriptView(transcript) {
  transcriptEl.innerHTML = "";
  renderSessionMetadata(transcript.sessionMetadata ?? null);
  const turnBits = [];
  if (transcript.turnStatus) {
    turnBits.push(`turn=${transcript.turnStatus}`);
  }
  if (transcript.lastStopReason) {
    turnBits.push(`stop=${transcript.lastStopReason}`);
  }
  if (transcript.lastError) {
    turnBits.push(`error=${transcript.lastError}`);
  }
  const suffix = turnBits.length > 0 ? ` · ${turnBits.join(" · ")}` : "";
  transcriptMetaEl.textContent = `${transcript.messages.length} message(s), ${transcript.rawEventCount} ACP update(s)${suffix}`;

  if (transcript.messages.length === 0) {
    const empty = document.createElement("p");
    empty.className = "muted";
    empty.textContent = "No replayable text was produced for this session yet.";
    transcriptEl.appendChild(empty);
    return;
  }

  for (const message of transcript.messages) {
    const bubble = document.createElement("article");
    bubble.className = `bubble ${message.role}`;
    bubble.innerHTML = `
      <div class="role">${escapeHtml(message.role)}</div>
      <pre>${escapeHtml(message.text)}</pre>
    `;
    transcriptEl.appendChild(bubble);
  }
}

function getMentionSessionKey(agentId, sessionId) {
  return `${agentId}:${sessionId}`;
}

async function refreshMentionIndex(agentId, session, reason, background = true) {
  if (!agentId || !session?.sessionId || !session?.cwd) {
    return null;
  }

  const key = getMentionSessionKey(agentId, session.sessionId);
  if (state.mentionIndexRequests[key]) {
    return state.mentionIndexRequests[key];
  }

  const request = (async () => {
    try {
      logClient(`${reason}: refreshing mention index for ${session.sessionId}.`);
      const payload = await fetchJson(
        `/api/agents/${agentId}/sessions/${encodeURIComponent(session.sessionId)}/mentions-index?cwd=${encodeURIComponent(session.cwd)}`,
        undefined,
        background ? undefined : `Mention index ${session.sessionId}`,
        !background,
        45000,
      );
      if (payload.index) {
        state.mentionIndexBySession[key] = payload.index;
        if (state.activeMention) {
          updateMentionSuggestionsFromCache(state.activeMention.query);
        }
      }
      return payload.index ?? null;
    } finally {
      delete state.mentionIndexRequests[key];
    }
  })();

  state.mentionIndexRequests[key] = request;
  return request;
}

function getCurrentMentionIndexEntries() {
  if (!state.selectedAgent || !state.selectedSession) {
    return [];
  }
  const key = getMentionSessionKey(state.selectedAgent, state.selectedSession.sessionId);
  return state.mentionIndexBySession[key]?.entries ?? [];
}

function getActiveMention(text, cursorIndex) {
  const prefix = text.slice(0, cursorIndex);
  const match = prefix.match(/(^|\s)@([^\s@]*)$/);
  if (!match) {
    return null;
  }

  const query = match[2] ?? "";
  const start = cursorIndex - query.length - 1;
  return {
    query,
    start,
    end: cursorIndex,
  };
}

function updateMentionSuggestionsFromCache(query) {
  const normalizedQuery = query.trim().toLowerCase();
  const entries = getCurrentMentionIndexEntries();

  const ranked = entries
    .map((entry) => ({
      entry,
      score: rankMentionEntry(entry, normalizedQuery),
    }))
    .filter((entry) => entry.score < Infinity)
    .sort((left, right) => {
      if (left.score !== right.score) {
        return left.score - right.score;
      }
      return left.entry.relativePath.localeCompare(right.entry.relativePath);
    })
    .slice(0, 12)
    .map((entry) => entry.entry);

  state.mentionSuggestions = ranked;
  state.activeMentionIndex = 0;
  renderMentionSuggestions();
}

function rankMentionEntry(entry, query) {
  const name = entry.name.toLowerCase();
  const relativePath = entry.relativePath.toLowerCase();
  const trimmedPath = relativePath.replace(/^\//, "");

  if (!query) {
    return entry.kind === "directory" ? 3 : 2;
  }
  if (name.startsWith(query)) {
    return entry.kind === "directory" ? 0.5 : 0;
  }
  if (trimmedPath.startsWith(query)) {
    return entry.kind === "directory" ? 1.5 : 1;
  }
  if (name.includes(query)) {
    return entry.kind === "directory" ? 2.5 : 2;
  }
  if (trimmedPath.includes(query)) {
    return entry.kind === "directory" ? 3.5 : 3;
  }
  return Infinity;
}

function renderMentionSuggestions() {
  mentionSuggestionsEl.innerHTML = "";

  if (!state.activeMention || state.mentionSuggestions.length === 0) {
    hideMentionSuggestions();
    return;
  }

  mentionSuggestionsEl.hidden = false;
  for (const [index, suggestion] of state.mentionSuggestions.entries()) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = `mention-suggestion ${
      index === state.activeMentionIndex ? "active" : ""
    }`;
    button.innerHTML = `
      <strong>${escapeHtml(suggestion.relativePath)}</strong>
      <small>${escapeHtml(suggestion.kind)}</small>
    `;
    button.addEventListener("mousedown", (event) => {
      event.preventDefault();
      applyMentionSuggestion(suggestion);
    });
    mentionSuggestionsEl.appendChild(button);
  }
}

function hideMentionSuggestions() {
  state.activeMention = null;
  state.mentionSuggestions = [];
  state.activeMentionIndex = 0;
  mentionSuggestionsEl.hidden = true;
  mentionSuggestionsEl.innerHTML = "";
}

function applyMentionSuggestion(suggestion) {
  if (!state.activeMention) {
    return;
  }

  const before = promptInputEl.value.slice(0, state.activeMention.start);
  const after = promptInputEl.value.slice(state.activeMention.end);
  const relativePath = suggestion.relativePath.replace(/^\//, "");
  const inserted =
    suggestion.kind === "directory" ? `@${relativePath}/` : `@${relativePath}`;
  promptInputEl.value = `${before}${inserted}${after}`;
  const nextCursor = before.length + inserted.length;
  promptInputEl.focus();
  promptInputEl.setSelectionRange(nextCursor, nextCursor);
  hideMentionSuggestions();
}

function renderSessionMetadata(metadata) {
  sessionMetadataEl.innerHTML = "";
  sessionMetadataActionsEl.innerHTML = "";
  const keys =
    metadata && typeof metadata === "object" ? Object.keys(metadata) : [];
  sessionMetadataMetaEl.textContent =
    keys.length > 0 ? `${keys.length} key(s)` : "No config or mode metadata yet";

  if (keys.length === 0) {
    const empty = document.createElement("p");
    empty.className = "muted";
    empty.textContent =
      "Load a session or wait for updates to inspect the raw ACP config and mode fields.";
    sessionMetadataEl.appendChild(empty);
    return;
  }

  renderSessionMetadataActions(metadata);

  const card = document.createElement("article");
  card.className = "debug-entry";
  const pre = document.createElement("pre");
  pre.textContent = JSON.stringify(metadata, null, 2);
  card.appendChild(pre);
  sessionMetadataEl.appendChild(card);
}

function getTranscriptSignature(transcript) {
  return JSON.stringify({
    sessionId: transcript.sessionId,
    title: transcript.title,
    cwd: transcript.cwd,
    sessionMetadata: transcript.sessionMetadata ?? null,
    messages: transcript.messages,
    rawEventCount: transcript.rawEventCount,
    turnStatus: transcript.turnStatus ?? null,
    lastStopReason: transcript.lastStopReason ?? null,
    lastError: transcript.lastError ?? null,
  });
}

function renderSessionMetadataActions(metadata) {
  if (!state.selectedAgent || !state.selectedSession) {
    return;
  }

  if (Array.isArray(metadata.configOptions) && metadata.configOptions.length > 0) {
    const configCard = document.createElement("article");
    configCard.className = "permission-card";

    const heading = document.createElement("strong");
    heading.textContent = "session/set_config_option";
    configCard.appendChild(heading);

    for (const entry of metadata.configOptions) {
      if (!entry || typeof entry !== "object") {
        continue;
      }
      const option = entry;
      if (option.type !== "select" || !Array.isArray(option.options) || !option.id) {
        continue;
      }

      const row = document.createElement("div");
      row.className = "config-option-row";

      const label = document.createElement("label");
      label.className = "field";
      const labelTitle = document.createElement("span");
      labelTitle.textContent = option.name ?? option.id;
      const select = document.createElement("select");

      for (const candidate of option.options) {
        if (!candidate || typeof candidate !== "object" || typeof candidate.value !== "string") {
          continue;
        }
        const optionEl = document.createElement("option");
        optionEl.value = candidate.value;
        optionEl.textContent = candidate.name ?? candidate.value;
        if (candidate.value === option.currentValue) {
          optionEl.selected = true;
        }
        select.appendChild(optionEl);
      }

      label.appendChild(labelTitle);
      label.appendChild(select);
      row.appendChild(label);

      const applyButton = document.createElement("button");
      applyButton.type = "button";
      applyButton.textContent = `Apply ${option.id}`;
      applyButton.addEventListener("click", async () => {
        await setSessionConfigOption(option.id, select.value);
      });
      row.appendChild(applyButton);
      configCard.appendChild(row);
    }

    sessionMetadataActionsEl.appendChild(configCard);
  }

  if (metadata.modes && typeof metadata.modes === "object") {
    const availableModes = Array.isArray(metadata.modes.availableModes)
      ? metadata.modes.availableModes
      : [];
    if (availableModes.length > 0) {
      const modeCard = document.createElement("article");
      modeCard.className = "permission-card";

      const heading = document.createElement("strong");
      heading.textContent = "session/set_mode";
      modeCard.appendChild(heading);

      const row = document.createElement("div");
      row.className = "config-option-row";

      const label = document.createElement("label");
      label.className = "field";
      const labelTitle = document.createElement("span");
      labelTitle.textContent = "Mode";
      const select = document.createElement("select");

      for (const entry of availableModes) {
        if (!entry || typeof entry !== "object" || typeof entry.id !== "string") {
          continue;
        }
        const optionEl = document.createElement("option");
        optionEl.value = entry.id;
        optionEl.textContent = entry.name ?? entry.id;
        if (entry.id === metadata.modes.currentModeId) {
          optionEl.selected = true;
        }
        select.appendChild(optionEl);
      }

      label.appendChild(labelTitle);
      label.appendChild(select);
      row.appendChild(label);

      const applyButton = document.createElement("button");
      applyButton.type = "button";
      applyButton.textContent = "Apply mode";
      applyButton.addEventListener("click", async () => {
        await setSessionMode(select.value);
      });
      row.appendChild(applyButton);

      modeCard.appendChild(row);
      sessionMetadataActionsEl.appendChild(modeCard);
    }
  }
}

async function setSessionConfigOption(optionId, value) {
  if (!state.selectedAgent || !state.selectedSession) {
    return;
  }

  const agentId = state.selectedAgent;
  const sessionId = state.selectedSession.sessionId;
  logClient(`Setting config option ${optionId}=${value} for ${sessionId}.`);

  try {
    const payload = await fetchJson(
      `/api/agents/${agentId}/sessions/${encodeURIComponent(sessionId)}/config`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify({
          optionId,
          value,
        }),
      },
      `Set config ${optionId}`,
      true,
      30000,
    );

    if (payload.transcript) {
      state.currentTranscript = structuredClone(payload.transcript);
      renderTranscriptView(payload.transcript);
      updatePromptForm();
    }
    await refreshLiveTranscript(agentId, sessionId, true);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    transcriptMetaEl.textContent = `Config update failed: ${message}`;
    logClient(`Config update failed: ${message}`);
  }
}

async function setSessionMode(modeId) {
  if (!state.selectedAgent || !state.selectedSession) {
    return;
  }

  const agentId = state.selectedAgent;
  const sessionId = state.selectedSession.sessionId;
  logClient(`Setting mode ${modeId} for ${sessionId}.`);

  try {
    const payload = await fetchJson(
      `/api/agents/${agentId}/sessions/${encodeURIComponent(sessionId)}/mode`,
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify({
          modeId,
        }),
      },
      `Set mode ${modeId}`,
      true,
      30000,
    );

    if (payload.transcript) {
      state.currentTranscript = structuredClone(payload.transcript);
      renderTranscriptView(payload.transcript);
      updatePromptForm();
    }
    await refreshLiveTranscript(agentId, sessionId, true);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    transcriptMetaEl.textContent = `Mode update failed: ${message}`;
    logClient(`Mode update failed: ${message}`);
  }
}

async function loadDebug() {
  const shouldStickToBottom = userPinnedDebugToBottom;
  const payload = await fetchJson("/api/debug", undefined, undefined, false);
  debugMetaEl.textContent = `${payload.entries.length} event(s)`;
  debugEl.innerHTML = "";
  for (const entry of payload.entries.slice(-80)) {
    const row = document.createElement("article");
    row.className = "debug-entry";
    row.innerHTML = `
      <div class="debug-head">
        <strong>${escapeHtml(entry.scope)}</strong>
        <span>${escapeHtml(entry.at)}</span>
      </div>
      <pre>${escapeHtml(entry.message)}</pre>
    `;
    debugEl.appendChild(row);
  }
  if (shouldStickToBottom) {
    debugEl.scrollTop = debugEl.scrollHeight;
  }
}

async function fetchJson(
  url,
  options = {},
  label,
  writeClientLog = true,
  timeoutMs = 15000,
) {
  if (label && writeClientLog) {
    logClient(`HTTP ${label} -> ${url}`);
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  let response;

  try {
    response = await fetch(url, {
      ...options,
      signal: controller.signal,
    });
  } catch (error) {
    clearTimeout(timer);
    if (error?.name === "AbortError") {
      const message = `Timed out after ${timeoutMs}ms`;
      if (label && writeClientLog) {
        logClient(`HTTP ${label} failed: ${message}`);
      }
      throw new Error(message);
    }
    throw error;
  } finally {
    clearTimeout(timer);
  }

  const payload = await response.json();
  if (!response.ok) {
    if (label && writeClientLog) {
      logClient(`HTTP ${label} failed: ${payload.error ?? response.status}`);
    }
    throw new Error(payload.error ?? `Request failed for ${url}`);
  }
  if (label && writeClientLog) {
    logClient(`HTTP ${label} ok`);
  }
  return payload;
}

function setAgentActivity(agentId, next) {
  const current = getAgentActivity(agentId);
  state.agentActivity[agentId] = {
    ...current,
    ...next,
    startedAt:
      next.busy === true
        ? Date.now()
        : current.startedAt && current.busy === true && next.busy === false
          ? current.startedAt
          : current.startedAt,
    updatedAt: Date.now(),
  };
  renderAgentCards();
  updateCreateSessionForm();
}

function getAgentActivity(agentId) {
  return (
    state.agentActivity[agentId] ?? {
      label: "Ready",
      busy: false,
      phase: "idle",
      startedAt: null,
      updatedAt: null,
      errorMessage: null,
    }
  );
}

function describeStatus(agent, activity) {
  const duration = activity.busy && activity.startedAt
    ? ` (${formatDuration(Date.now() - activity.startedAt)})`
    : "";

  if (activity.errorMessage) {
    return `${activity.label}${duration}`;
  }

  if (activity.busy) {
    return `${activity.label}${duration}`;
  }

  if (agent.runtimeState === "starting") {
    return `Starting...${duration}`;
  }

  if (agent.runtimeState === "error" && agent.lastError) {
    return "Runtime error";
  }

  if (activity.label && activity.label !== "Ready") {
    return activity.label;
  }

  if (agent.runtimeState === "ready") {
    return "Ready to use";
  }

  if (!agent.available) {
    return "Unavailable";
  }

  return "Ready";
}

function formatDuration(ms) {
  const totalSeconds = Math.max(1, Math.floor(ms / 1000));
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  if (minutes > 0) {
    return `${minutes}m ${seconds}s`;
  }
  return `${seconds}s`;
}

function updateCreateSessionForm() {
  const agentId = state.selectedAgent;
  const activity = agentId ? getAgentActivity(agentId) : null;
  const canCreate = Boolean(agentId) && !(activity?.busy);
  createSessionButton.disabled = !canCreate;
  createSessionCwdEl.disabled = !canCreate;
  createSessionTitleEl.disabled = !canCreate;
  createSessionCreateIfMissingEl.disabled = !canCreate;
  createSessionButton.textContent = agentId
    ? activity?.busy
      ? "Working..."
      : `Create session for ${agentId}`
    : "Select an agent first";
}

function updatePromptForm() {
  const hasSession = Boolean(state.selectedAgent && state.selectedSession);
  const runningTurn = state.currentTranscript?.turnStatus === "running";
  const cancellingTurn = state.currentTranscript?.turnStatus === "cancelling";
  const waitingPermission =
    hasSession &&
    state.permissions.some(
      (permission) =>
        permission.agentId === state.selectedAgent &&
        permission.sessionId === state.selectedSession.sessionId,
    );
  const canPrompt =
    Boolean(hasSession) && !runningTurn && !cancellingTurn && !waitingPermission;
  const canCancel = Boolean(hasSession) && (runningTurn || cancellingTurn);

  promptInputEl.disabled = !canPrompt;
  promptSendButton.disabled = !canPrompt;
  promptCancelButton.disabled = !canCancel;
  if (!hasSession) {
    promptSendButton.textContent = "Select a session first";
    promptCancelButton.textContent = "Stop turn";
    return;
  }
  if (waitingPermission) {
    promptSendButton.textContent = "Resolve permission first";
    promptCancelButton.textContent = "Cancel turn";
    return;
  }
  if (cancellingTurn) {
    promptSendButton.textContent = "Wait for cancel";
    promptCancelButton.textContent = "Cancelling...";
    return;
  }
  if (runningTurn) {
    promptSendButton.textContent = "Wait for current turn";
    promptCancelButton.textContent = "Cancel turn";
    return;
  }
  promptSendButton.textContent = `Send prompt to ${state.selectedSession.sessionId}`;
  promptCancelButton.textContent = "Stop turn";
}

function logClient(message) {
  const row = document.createElement("article");
  row.className = "debug-entry client";
  row.innerHTML = `
    <div class="debug-head">
      <strong>client</strong>
      <span>${escapeHtml(new Date().toISOString())}</span>
    </div>
    <pre>${escapeHtml(message)}</pre>
  `;
  debugEl.prepend(row);
}

function describeToolCall(toolCall) {
  if (!toolCall || typeof toolCall !== "object") {
    return "Tool call";
  }

  return (
    toolCall.title ??
    toolCall.toolName ??
    toolCall.kind ??
    toolCall.toolCallId ??
    toolCall.description ??
    "Tool call"
  );
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

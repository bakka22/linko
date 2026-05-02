import { agentConfigs, describeAvailability, type AgentId } from "./config.js";
import {
  AcpClient,
  applyUpdateToMessages,
  extractSessionMetadata,
} from "./acp-client.js";
import { readFile, stat } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import type {
  AgentStatus,
  ChatMessage,
  CreateSessionInput,
  DebugEntry,
  PendingPermission,
  PermissionDecision,
  PromptInputItem,
  SessionSummary,
  TranscriptView,
  WorkspaceSnapshot,
} from "./types.js";

export class LinkoMinimalDaemon {
  private readonly clients = new Map<AgentId, AcpClient>();
  private readonly debugEntries: DebugEntry[] = [];
  private readonly localSessions = new Map<AgentId, Map<string, SessionSummary>>();
  private readonly liveViews = new Map<AgentId, Map<string, TranscriptView>>();
  private readonly pendingPermissions = new Map<
    string,
    PendingPermission & {
      resolve: (decision: PermissionDecision) => void;
    }
  >();
  private readonly workspaceListeners = new Map<
    string,
    Set<(snapshot: WorkspaceSnapshot) => void>
  >();

  listAgentStatuses(): AgentStatus[] {
    return (Object.values(agentConfigs)).map((config) => {
      const availability = describeAvailability(config);
      const client = this.clients.get(config.id);
      return {
        id: config.id,
        label: config.label,
        available: availability.available,
        availabilityReason: availability.reason,
        runtimeState: client?.runtimeState ?? "idle",
        protocolVersion: client?.protocolVersion,
        supportsSessionList: client?.supportsSessionList,
        supportsSessionLoad: client?.supportsSessionLoad,
        lastError: client?.errorMessage,
      };
    });
  }

  async connectAgent(agentId: AgentId): Promise<AgentStatus> {
    this.pushDebug(agentId, "Connect requested from UI.");
    const config = agentConfigs[agentId];
    const availability = describeAvailability(config);
    if (!availability.available) {
      this.pushDebug(agentId, `Availability failed: ${availability.reason ?? "unknown"}`);
      return {
        id: config.id,
        label: config.label,
        available: false,
        availabilityReason: availability.reason,
        runtimeState: "error",
        lastError: availability.reason,
      };
    }

    const client = this.getClient(agentId);
    await client.start();
    this.pushDebug(agentId, "ACP client is ready.");

    return {
      id: config.id,
      label: config.label,
      available: true,
      runtimeState: "ready",
      protocolVersion: client.protocolVersion,
      supportsSessionList: client.supportsSessionList,
      supportsSessionLoad: client.supportsSessionLoad,
      lastError: client.errorMessage,
    };
  }

  async listSessions(agentId: AgentId): Promise<SessionSummary[]> {
    this.pushDebug(agentId, "Listing sessions.");
    const client = this.getClient(agentId);
    await client.start();
    const listed = await client.listSessions();
    const merged = this.mergeSessions(agentId, listed);
    this.pushDebug(
      agentId,
      `Session inventory after merge: ${merged.length} session(s).`,
    );
    return merged;
  }

  async createSession(agentId: AgentId, input: CreateSessionInput): Promise<SessionSummary> {
    this.pushDebug(agentId, `Creating session requested for cwd ${input.cwd}.`);
    const client = this.getClient(agentId);
    await client.start();
    const created = await client.createSession(input);
    this.rememberSession(created);
    this.ensureLiveView(created);
    this.emitWorkspaceSnapshot(agentId, created.sessionId);
    this.pushDebug(agentId, `Created session ${created.sessionId}.`);
    return created;
  }

  async loadTranscript(
    agentId: AgentId,
    sessionId: string,
    cwd: string,
    title?: string,
  ): Promise<TranscriptView> {
    this.pushDebug(agentId, `Loading transcript for session ${sessionId}.`);
    const client = this.getClient(agentId);
    await client.start();
    const transcript = await client.loadTranscript({
      agentId,
      sessionId,
      cwd,
      title,
      raw: {},
    });
    if (agentId === "codex") {
      const remembered = this.peekLiveSession(agentId, sessionId);
      if (remembered) {
        reapplySessionControls(transcript, remembered);
      }
    }
    this.setLiveView(agentId, transcript);
    this.emitWorkspaceSnapshot(agentId, sessionId);
    return transcript;
  }

  async sendPrompt(
    agentId: AgentId,
    sessionId: string,
    promptText: string,
    cwd?: string,
    title?: string,
    promptItems?: PromptInputItem[],
  ): Promise<void> {
    this.pushDebug(agentId, `Prompt requested for session ${sessionId}.`);
    const client = this.getClient(agentId);
    await client.start();

    const summary = this.ensureSessionSummary(agentId, sessionId, cwd, title);
    const liveView = this.ensureLiveView(summary);
    if (liveView.turnStatus === "running") {
      this.pushDebug(
        agentId,
        `Rejected prompt for ${sessionId} because a turn is already running.`,
      );
      throw new Error(
        "This session already has a running turn. Resolve the current permission request or wait for the agent to finish before sending another prompt.",
      );
    }
    liveView.turnStatus = "running";
    liveView.lastError = undefined;
    liveView.lastStopReason = undefined;
    this.emitWorkspaceSnapshot(agentId, sessionId);
    const promptBlocks = await buildPromptBlocks(
      promptText,
      promptItems,
      liveView.cwd ?? cwd,
      client.supportsEmbeddedPromptContext,
    );
    appendMessage(liveView.messages, {
      role: "user",
      text:
        promptText.trim().length > 0
          ? promptText
          : `[Structured prompt with ${promptBlocks.length} item(s)]`,
    });
    liveView.rawEventCount += 1;

    void client
      .promptSession(summary, promptBlocks, promptText)
      .then((result) => {
        liveView.turnStatus = "completed";
        liveView.lastStopReason = result.stopReason;
        this.emitWorkspaceSnapshot(agentId, sessionId);
        this.pushDebug(
          agentId,
          `Prompt completed for ${sessionId}${result.stopReason ? ` (${result.stopReason})` : ""}.`,
        );
      })
      .catch((error) => {
        const message = error instanceof Error ? error.message : String(error);
        liveView.turnStatus = "failed";
        liveView.lastError = message;
        appendMessage(liveView.messages, {
          role: "system",
          text: `Prompt failed: ${message}`,
        });
        this.emitWorkspaceSnapshot(agentId, sessionId);
        this.pushDebug(agentId, `Prompt failed for ${sessionId}: ${message}`);
      });
  }

  async cancelPrompt(agentId: AgentId, sessionId: string): Promise<void> {
    this.pushDebug(agentId, `Cancel requested for session ${sessionId}.`);
    const client = this.getClient(agentId);
    await client.start();

    const summary = this.ensureSessionSummary(agentId, sessionId);
    const liveView = this.ensureLiveView(summary);
    if (liveView.turnStatus !== "running" && liveView.turnStatus !== "cancelling") {
      this.pushDebug(
        agentId,
        `Ignored cancel for ${sessionId} because no turn is running (state=${liveView.turnStatus ?? "unknown"}).`,
      );
      return;
    }

    liveView.turnStatus = "cancelling";
    liveView.lastError = undefined;
    this.emitWorkspaceSnapshot(agentId, sessionId);

    const relatedPermissions = [...this.pendingPermissions.values()].filter(
      (permission) =>
        permission.agentId === agentId && permission.sessionId === sessionId,
    );
    for (const permission of relatedPermissions) {
      this.pendingPermissions.delete(this.permissionKey(agentId, permission.requestId));
      permission.resolve({ outcome: "cancelled" });
      this.pushDebug(
        agentId,
        `Permission ${permission.requestId} cancelled because session ${sessionId} was interrupted.`,
      );
      this.emitWorkspaceSnapshot(agentId, sessionId);
    }

    await client.cancelSession(sessionId);
    liveView.turnStatus = "completed";
    liveView.lastStopReason = "cancelled";
    this.emitWorkspaceSnapshot(agentId, sessionId);
    this.pushDebug(agentId, `Cancel notification sent for ${sessionId}.`);
  }

  async setSessionConfigOption(
    agentId: AgentId,
    sessionId: string,
    optionId: string,
    value: string,
  ): Promise<void> {
    this.pushDebug(
      agentId,
      `Config option change requested for ${sessionId}: ${optionId}=${value}.`,
    );
    const client = this.getClient(agentId);
    await client.start();
    await client.setSessionConfigOption(sessionId, optionId, value);

    const summary = this.ensureSessionSummary(agentId, sessionId);
    const liveView = this.ensureLiveView(summary);
    applyConfigOptionValue(liveView, optionId, value);
    if (liveView.sessionMetadata) {
      summary.raw = {
        ...summary.raw,
        ...liveView.sessionMetadata,
      };
    }
    this.emitWorkspaceSnapshot(agentId, sessionId);
  }

  async setSessionMode(
    agentId: AgentId,
    sessionId: string,
    modeId: string,
  ): Promise<void> {
    this.pushDebug(agentId, `Mode change requested for ${sessionId}: ${modeId}.`);
    const client = this.getClient(agentId);
    await client.start();
    await client.setSessionMode(sessionId, modeId);

    const summary = this.ensureSessionSummary(agentId, sessionId);
    const liveView = this.ensureLiveView(summary);
    applyModeValue(liveView, modeId);
    if (liveView.sessionMetadata) {
      summary.raw = {
        ...summary.raw,
        ...liveView.sessionMetadata,
      };
    }
    this.emitWorkspaceSnapshot(agentId, sessionId);
  }

  getLiveSession(agentId: AgentId, sessionId: string): TranscriptView | null {
    const liveView = this.peekLiveSession(agentId, sessionId);
    if (liveView) {
      this.pushDebug(
        agentId,
        `Live transcript snapshot for ${sessionId}: ${liveView.messages.length} message(s), ${liveView.rawEventCount} update(s), turn=${liveView.turnStatus ?? "unknown"}.`,
      );
    }
    return liveView ? structuredClone(liveView) : null;
  }

  getDebugEntries(): DebugEntry[] {
    return [...this.debugEntries];
  }

  listPendingPermissions(): PendingPermission[] {
    const pending = [...this.pendingPermissions.values()]
      .map(({ resolve, ...permission }) => permission)
      .sort((a, b) => Date.parse(a.requestedAt) - Date.parse(b.requestedAt));
    this.pushDebug("permissions", `Listing ${pending.length} pending permission(s).`);
    return pending;
  }

  subscribeWorkspace(
    agentId: AgentId,
    sessionId: string,
    listener: (snapshot: WorkspaceSnapshot) => void,
  ) {
    const key = this.workspaceKey(agentId, sessionId);
    let listeners = this.workspaceListeners.get(key);
    if (!listeners) {
      listeners = new Set<(snapshot: WorkspaceSnapshot) => void>();
      this.workspaceListeners.set(key, listeners);
    }
    listeners.add(listener);
    listener(this.getWorkspaceSnapshot(agentId, sessionId));
    return () => {
      const current = this.workspaceListeners.get(key);
      if (!current) {
        return;
      }
      current.delete(listener);
      if (current.size === 0) {
        this.workspaceListeners.delete(key);
      }
    };
  }

  resolvePermission(
    agentId: AgentId,
    requestId: string,
    decision: PermissionDecision,
  ) {
    const key = this.permissionKey(agentId, requestId);
    const pending = this.pendingPermissions.get(key);
    if (!pending) {
      throw new Error(`Permission request not found: ${agentId}#${requestId}`);
    }

    this.pendingPermissions.delete(key);
    this.pushDebug(
      agentId,
      `Permission ${requestId} resolved with ${decision.outcome}${decision.outcome === "selected" ? ` (${decision.optionId})` : ""}.`,
    );
    pending.resolve(decision);
    this.emitWorkspaceSnapshot(agentId, pending.sessionId);
  }

  addDebug(scope: string, message: string) {
    this.pushDebug(scope, message);
  }

  private getClient(agentId: AgentId): AcpClient {
    const existing = this.clients.get(agentId);
    if (existing) {
      return existing;
    }
    const created = new AcpClient(agentConfigs[agentId], (scope, message) => {
      this.pushDebug(scope, message);
    });
    created.onSessionUpdate((sessionId, update) => {
      this.handleSessionUpdate(agentId, sessionId, update);
    });
    created.onPermissionRequest((request) => this.handlePermissionRequest(request));
    this.clients.set(agentId, created);
    return created;
  }

  private pushDebug(scope: string, message: string) {
    const at = new Date().toISOString();
    this.debugEntries.push({
      at,
      scope,
      message,
    });
    console.log(`[${at}] [${scope}] ${message}`);
    if (this.debugEntries.length > 300) {
      this.debugEntries.shift();
    }
  }

  private rememberSession(session: SessionSummary) {
    const cache = this.getLocalSessionCache(session.agentId);
    cache.set(session.sessionId, session);
  }

  private mergeSessions(agentId: AgentId, listed: SessionSummary[]) {
    const cache = this.getLocalSessionCache(agentId);

    for (const session of listed) {
      const existing = cache.get(session.sessionId);
      cache.set(session.sessionId, {
        ...existing,
        ...session,
        raw:
          agentId === "codex" && existing?.raw
              ? mergeRememberedRawSessionControls(session.raw, existing.raw)
              : session.raw,
        source: "agent-list",
      });
    }

    const merged = [...cache.values()].sort(compareSessions);
    const localOnly = merged
      .filter((session) => session.source === "local-created")
      .map((session) => session.sessionId);

    if (localOnly.length > 0) {
      this.pushDebug(
        agentId,
        `Keeping locally created sessions not present in session/list: ${localOnly.join(", ")}`,
      );
    }

    return merged;
  }

  private getLocalSessionCache(agentId: AgentId) {
    let cache = this.localSessions.get(agentId);
    if (!cache) {
      cache = new Map<string, SessionSummary>();
      this.localSessions.set(agentId, cache);
    }
    return cache;
  }

  private getLiveViewCache(agentId: AgentId) {
    let cache = this.liveViews.get(agentId);
    if (!cache) {
      cache = new Map<string, TranscriptView>();
      this.liveViews.set(agentId, cache);
    }
    return cache;
  }

  private setLiveView(agentId: AgentId, transcript: TranscriptView) {
    const cache = this.getLiveViewCache(agentId);
    cache.set(transcript.sessionId, structuredClone(transcript));
  }

  private ensureLiveView(session: SessionSummary) {
    const cache = this.getLiveViewCache(session.agentId);
    let view = cache.get(session.sessionId);
    if (!view) {
      view = {
        agentId: session.agentId,
        sessionId: session.sessionId,
        title: session.title,
        cwd: session.cwd,
        sessionMetadata: extractSessionMetadata(session.raw),
        messages: [],
        rawEventCount: 0,
        turnStatus: "idle",
      };
      cache.set(session.sessionId, view);
    } else {
      view.title = session.title ?? view.title;
      view.cwd = session.cwd ?? view.cwd;
      if (session.raw && typeof session.raw === "object") {
        mergeSessionMetadata(view, session.raw as Record<string, unknown>);
      }
    }
    return view;
  }

  private ensureSessionSummary(
    agentId: AgentId,
    sessionId: string,
    cwd?: string,
    title?: string,
  ) {
    const sessions = this.getLocalSessionCache(agentId);
    let summary = sessions.get(sessionId);
    if (!summary) {
      summary = {
        agentId,
        sessionId,
        cwd,
        title,
        updatedAt: new Date().toISOString(),
        raw: {},
        source: "local-created",
      };
      sessions.set(sessionId, summary);
    }
    return summary;
  }

  private handleSessionUpdate(
    agentId: AgentId,
    sessionId: string,
    params: Record<string, unknown>,
  ) {
    const summary = this.ensureSessionSummary(agentId, sessionId);
    const liveView = this.ensureLiveView(summary);

    const beforeCount = liveView.messages.length;
    liveView.rawEventCount += 1;
    applyUpdateToMessages(liveView.messages, params);
    const updateType = getSessionUpdateType(params);
    applyExplicitSessionUpdate(liveView, summary, params, updateType);
    mergeSessionMetadata(liveView, params);
    if (liveView.sessionMetadata) {
      summary.raw = {
        ...summary.raw,
        ...liveView.sessionMetadata,
      };
    }
    if (typeof liveView.title === "string") {
      summary.title = liveView.title;
    }
    if (typeof liveView.cwd === "string") {
      summary.cwd = liveView.cwd;
    }
    const afterCount = liveView.messages.length;

    if (updateType === "user_message_chunk" || updateType === "agent_message_chunk") {
      liveView.turnStatus = "running";
    }
    if (afterCount !== beforeCount) {
      this.pushDebug(
        agentId,
        `Live transcript appended from ${updateType || "unknown-update"} for ${sessionId}: ${beforeCount} -> ${afterCount} message(s).`,
      );
    }
    this.emitWorkspaceSnapshot(agentId, sessionId);
  }

  private async handlePermissionRequest(
    request: PendingPermission,
  ): Promise<PermissionDecision> {
    const key = this.permissionKey(request.agentId, request.requestId);

    const existing = this.pendingPermissions.get(key);
    if (existing) {
      this.pushDebug(
        request.agentId,
        `Replacing existing pending permission ${request.requestId} for ${request.sessionId}.`,
      );
      this.pendingPermissions.delete(key);
    }

    this.pushDebug(
      request.agentId,
      `Permission requested for ${request.sessionId}: ${describeToolCall(request.toolCall)} (${request.options.length} option(s)).`,
    );

    return await new Promise<PermissionDecision>((resolve) => {
      this.pendingPermissions.set(key, {
        ...request,
        resolve,
      });
      this.emitWorkspaceSnapshot(request.agentId, request.sessionId);
      this.pushDebug(
        request.agentId,
        `Pending permission queue size is now ${this.pendingPermissions.size}.`,
      );
    });
  }

  private permissionKey(agentId: AgentId, requestId: string) {
    return `${agentId}:${requestId}`;
  }

  private workspaceKey(agentId: AgentId, sessionId: string) {
    return `${agentId}:${sessionId}`;
  }

  private getWorkspaceSnapshot(agentId: AgentId, sessionId: string): WorkspaceSnapshot {
    return {
      transcript: this.peekLiveSession(agentId, sessionId),
      permissions: this.getPendingPermissionsForSession(agentId, sessionId),
    };
  }

  private emitWorkspaceSnapshot(agentId: AgentId, sessionId: string) {
    const key = this.workspaceKey(agentId, sessionId);
    const listeners = this.workspaceListeners.get(key);
    if (!listeners || listeners.size === 0) {
      return;
    }
    const snapshot = this.getWorkspaceSnapshot(agentId, sessionId);
    for (const listener of listeners) {
      listener(snapshot);
    }
  }

  private peekLiveSession(agentId: AgentId, sessionId: string): TranscriptView | null {
    const liveView = this.liveViews.get(agentId)?.get(sessionId);
    return liveView ? structuredClone(liveView) : null;
  }

  private getPendingPermissionsForSession(agentId: AgentId, sessionId: string) {
    return [...this.pendingPermissions.values()]
      .map(({ resolve, ...permission }) => permission)
      .filter(
        (permission) =>
          permission.agentId === agentId && permission.sessionId === sessionId,
      )
      .sort((a, b) => Date.parse(a.requestedAt) - Date.parse(b.requestedAt));
  }
}

function mergeSessionMetadata(
  transcript: TranscriptView,
  params: Record<string, unknown>,
) {
  const fragments = [params];
  const nestedUpdate = params.update;
  if (nestedUpdate && typeof nestedUpdate === "object") {
    fragments.push(nestedUpdate as Record<string, unknown>);
  }
  const nestedContent = params.content;
  if (nestedContent && typeof nestedContent === "object") {
    fragments.push(nestedContent as Record<string, unknown>);
  }

  const next: Record<string, unknown> = {
    ...(transcript.sessionMetadata ?? {}),
  };

  for (const fragment of fragments) {
    Object.assign(next, extractSessionMetadata(fragment));
  }

  transcript.sessionMetadata = next;
  if (typeof next.title === "string") {
    transcript.title = next.title;
  }
  if (typeof next.cwd === "string") {
    transcript.cwd = next.cwd;
  }
}

function applyExplicitSessionUpdate(
  transcript: TranscriptView,
  summary: SessionSummary,
  params: Record<string, unknown>,
  updateType: string,
) {
  if (updateType === "config_option_update") {
    const configId = firstString(
      params.configId,
      params.optionId,
      readRecord(params.update)?.configId,
      readRecord(params.update)?.optionId,
      readRecord(params.content)?.configId,
      readRecord(params.content)?.optionId,
    );
    const value = firstString(
      params.value,
      params.currentValue,
      readRecord(params.update)?.value,
      readRecord(params.update)?.currentValue,
      readRecord(params.content)?.value,
      readRecord(params.content)?.currentValue,
    );
    if (configId && value) {
      applyConfigOptionValue(transcript, configId, value);
    }
    return;
  }

  if (updateType === "current_mode_update") {
    const modeId = firstString(
      params.modeId,
      params.currentModeId,
      readRecord(params.update)?.modeId,
      readRecord(params.update)?.currentModeId,
      readRecord(params.content)?.modeId,
      readRecord(params.content)?.currentModeId,
    );
    if (modeId) {
      applyModeValue(transcript, modeId);
    }
    return;
  }

  if (updateType === "session_info_update") {
    const title = firstString(
      params.title,
      readRecord(params.update)?.title,
      readRecord(params.content)?.title,
    );
    const cwd = firstString(
      params.cwd,
      readRecord(params.update)?.cwd,
      readRecord(params.content)?.cwd,
    );

    if (title) {
      transcript.title = title;
      summary.title = title;
      transcript.sessionMetadata = {
        ...(transcript.sessionMetadata ?? {}),
        title,
      };
    }

    if (cwd) {
      transcript.cwd = cwd;
      summary.cwd = cwd;
      transcript.sessionMetadata = {
        ...(transcript.sessionMetadata ?? {}),
        cwd,
      };
    }
  }
}

function getSessionUpdateType(params: Record<string, unknown>) {
  const direct = firstString(params.updateType, params.sessionUpdate);
  if (direct) {
    return direct;
  }

  const update = readRecord(params.update);
  const updateType = firstString(update?.updateType, update?.sessionUpdate);
  if (updateType) {
    return updateType;
  }

  const content = readRecord(params.content);
  return firstString(content?.updateType, content?.sessionUpdate) ?? "";
}

function readRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object"
    ? (value as Record<string, unknown>)
    : null;
}

function firstString(...values: unknown[]) {
  for (const value of values) {
    if (typeof value === "string" && value.length > 0) {
      return value;
    }
  }
  return undefined;
}

async function buildPromptBlocks(
  promptText: string,
  promptItems: PromptInputItem[] | undefined,
  cwd: string | undefined,
  supportsEmbeddedContext: boolean,
) {
  const blocks: Record<string, unknown>[] = [];
  const normalizedItems =
    Array.isArray(promptItems) && promptItems.length > 0
      ? promptItems
      : await inferPromptItemsFromText(promptText, cwd);

  if (
    promptText.trim().length > 0 &&
    (normalizedItems.length === 0 || normalizedItems[0]?.type !== "text")
  ) {
    blocks.push({
      type: "text",
      text: promptText,
    });
  }

  for (const item of normalizedItems) {
    const block = await promptItemToContentBlock(item, cwd, supportsEmbeddedContext);
    if (block) {
      blocks.push(block);
    }
  }

  return blocks;
}

async function inferPromptItemsFromText(
  promptText: string,
  cwd: string | undefined,
): Promise<PromptInputItem[]> {
  const items: PromptInputItem[] = [];
  if (promptText.trim().length > 0) {
    items.push({
      type: "text",
      text: promptText,
    });
  }

  if (!cwd) {
    return items;
  }

  const seen = new Set<string>();
  const matches = promptText.matchAll(/(^|\s)@([^\s`"'<>]+)/g);
  for (const match of matches) {
    const mention = match[2];
    const candidatePath = resolveMentionPath(mention, cwd);
    if (!candidatePath || seen.has(candidatePath)) {
      continue;
    }
    if (await isReadableFile(candidatePath)) {
      seen.add(candidatePath);
      items.push({
        type: "file",
        path: candidatePath,
      });
      continue;
    }
    if (await isReadableDirectory(candidatePath)) {
      seen.add(candidatePath);
      items.push({
        type: "resource_link",
        uri: pathToFileURL(candidatePath).toString(),
        name: path.basename(candidatePath),
        title: path.basename(candidatePath),
        description: "Directory mention",
      });
    }
  }

  return items;
}

function resolveMentionPath(mention: string, cwd: string) {
  if (
    !mention.includes("/") &&
    !mention.includes("\\") &&
    !mention.includes(".")
  ) {
    return null;
  }

  const looksAbsolute =
    /^[a-zA-Z]:[\\/]/.test(mention) ||
    mention.startsWith("/") ||
    mention.startsWith("\\");
  return looksAbsolute ? path.resolve(mention) : path.resolve(cwd, mention);
}

async function isReadableFile(targetPath: string) {
  try {
    const details = await stat(targetPath);
    return details.isFile();
  } catch {
    return false;
  }
}

async function isReadableDirectory(targetPath: string) {
  try {
    const details = await stat(targetPath);
    return details.isDirectory();
  } catch {
    return false;
  }
}

async function promptItemToContentBlock(
  item: PromptInputItem,
  cwd: string | undefined,
  supportsEmbeddedContext: boolean,
) {
  if (item.type === "text") {
    return {
      type: "text",
      text: item.text,
    };
  }

  if (item.type === "resource_link") {
    return {
      type: "resource_link",
      uri: item.uri,
      name: item.name,
      mimeType: item.mimeType,
      title: item.title,
      description: item.description,
      size: item.size,
    };
  }

  if (item.type === "resource") {
    return {
      type: "resource",
      resource: {
        uri: item.uri,
        text: item.text,
        mimeType: item.mimeType,
      },
    };
  }

  if (item.type === "file") {
    const resolvedPath = path.isAbsolute(item.path)
      ? item.path
      : cwd
        ? path.resolve(cwd, item.path)
        : item.path;
    const uri = pathToFileURL(resolvedPath).toString();
    const fileName = item.name ?? path.basename(resolvedPath);
    const mimeType = item.mimeType ?? guessMimeType(resolvedPath);

    if (supportsEmbeddedContext && item.includeContent !== false) {
      try {
        const text = await readFile(resolvedPath, "utf8");
        return {
          type: "resource",
          resource: {
            uri,
            text,
            mimeType,
          },
        };
      } catch {
        // Fall back to a resource link when the file cannot be read as text.
      }
    }

    let size: number | undefined;
    try {
      size = (await stat(resolvedPath)).size;
    } catch {
      size = undefined;
    }

    return {
      type: "resource_link",
      uri,
      name: fileName,
      mimeType,
      size,
    };
  }

  return null;
}

function guessMimeType(targetPath: string) {
  const ext = path.extname(targetPath).toLowerCase();
  switch (ext) {
    case ".ts":
      return "text/x-typescript";
    case ".tsx":
      return "text/tsx";
    case ".js":
      return "text/javascript";
    case ".jsx":
      return "text/jsx";
    case ".json":
      return "application/json";
    case ".md":
      return "text/markdown";
    case ".dart":
      return "text/x-dart";
    case ".yaml":
    case ".yml":
      return "application/yaml";
    case ".txt":
    default:
      return "text/plain";
  }
}

function applyConfigOptionValue(
  transcript: TranscriptView,
  optionId: string,
  value: string,
) {
  const metadata = {
    ...(transcript.sessionMetadata ?? {}),
  };
  const configOptions = Array.isArray(metadata.configOptions)
    ? metadata.configOptions.map((entry) => {
        if (!entry || typeof entry !== "object") {
          return entry;
        }
        const option = entry as Record<string, unknown>;
        if (option.id !== optionId) {
          return option;
        }
        return {
          ...option,
          currentValue: value,
        };
      })
    : metadata.configOptions;

  if (configOptions) {
    metadata.configOptions = configOptions;
  }

  transcript.sessionMetadata = metadata;

  if (optionId === "mode") {
    applyModeValue(transcript, value);
  }
}

function applyModeValue(transcript: TranscriptView, modeId: string) {
  const metadata = {
    ...(transcript.sessionMetadata ?? {}),
  };

  metadata.currentModeId = modeId;

  if (metadata.mode && typeof metadata.mode === "object") {
    metadata.mode = {
      ...(metadata.mode as Record<string, unknown>),
      currentValue: modeId,
    };
  }

  if (metadata.modes && typeof metadata.modes === "object") {
    metadata.modes = {
      ...(metadata.modes as Record<string, unknown>),
      currentModeId: modeId,
    };
  }

  if (Array.isArray(metadata.configOptions)) {
    metadata.configOptions = metadata.configOptions.map((entry) => {
      if (!entry || typeof entry !== "object") {
        return entry;
      }
      const option = entry as Record<string, unknown>;
      if (option.id !== "mode") {
        return option;
      }
      return {
        ...option,
        currentValue: modeId,
      };
    });
  }

  transcript.sessionMetadata = metadata;
}

function reapplySessionControls(
  transcript: TranscriptView,
  remembered: Pick<TranscriptView, "sessionMetadata">,
) {
  const rememberedMetadata = remembered.sessionMetadata;
  if (!rememberedMetadata || typeof rememberedMetadata !== "object") {
    return;
  }

  const nextMetadata = mergeRememberedRawSessionControls(
    transcript.sessionMetadata ?? {},
    rememberedMetadata,
  );
  transcript.sessionMetadata = nextMetadata;

  const rememberedModeId =
    typeof rememberedMetadata.currentModeId === "string"
      ? rememberedMetadata.currentModeId
      : typeof readRecord(rememberedMetadata.modes)?.currentModeId === "string"
        ? String(readRecord(rememberedMetadata.modes)?.currentModeId)
        : undefined;
  if (rememberedModeId) {
    applyModeValue(transcript, rememberedModeId);
  }
}

function mergeRememberedRawSessionControls(
  current: Record<string, unknown>,
  remembered: Record<string, unknown>,
) {
  const merged = {
    ...current,
  };
  const rememberedMetadata = extractSessionMetadata(remembered);

  if (Array.isArray(rememberedMetadata.configOptions)) {
    merged.configOptions = rememberedMetadata.configOptions;
  }
  if (rememberedMetadata.modes && typeof rememberedMetadata.modes === "object") {
    merged.modes = rememberedMetadata.modes;
  }
  if (rememberedMetadata.mode && typeof rememberedMetadata.mode === "object") {
    merged.mode = rememberedMetadata.mode;
  }
  if (typeof rememberedMetadata.currentModeId === "string") {
    merged.currentModeId = rememberedMetadata.currentModeId;
  }

  return merged;
}

function compareSessions(a: SessionSummary, b: SessionSummary) {
  const aTime = Date.parse(a.updatedAt ?? "") || 0;
  const bTime = Date.parse(b.updatedAt ?? "") || 0;
  return bTime - aTime;
}

function appendMessage(messages: ChatMessage[], next: ChatMessage) {
  const last = messages[messages.length - 1];
  if (last && last.role === next.role && next.role !== "system") {
    last.text += next.text;
    return;
  }
  messages.push(next);
}

function describeToolCall(toolCall: Record<string, unknown>) {
  const name =
    typeof toolCall.title === "string"
      ? toolCall.title
      : typeof toolCall.kind === "string"
        ? toolCall.kind
        : typeof toolCall.toolName === "string"
          ? toolCall.toolName
          : typeof toolCall.toolCallId === "string"
            ? toolCall.toolCallId
            : "tool call";

  const details =
    typeof toolCall.rawInput === "string"
      ? toolCall.rawInput
      : typeof toolCall.description === "string"
        ? toolCall.description
        : "";

  return details ? `${name}: ${details}` : name;
}

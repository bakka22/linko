import { spawn, type ChildProcessWithoutNullStreams } from "node:child_process";
import readline from "node:readline";

import { resolveLaunchCandidate, type AgentConfig } from "./config.js";
import type {
  ChatMessage,
  CreateSessionInput,
  PermissionDecision,
  PendingPermission,
  RpcRequest,
  RpcResponse,
  SessionSummary,
  TranscriptView,
} from "./types.js";

type PendingRequest = {
  resolve: (value: unknown) => void;
  reject: (error: Error) => void;
  timer: NodeJS.Timeout;
};

type LoadCapture = {
  sessionId: string;
  updates: Record<string, unknown>[];
};

type InitializeResult = {
  protocolVersion?: string;
  capabilities?: Record<string, unknown>;
};

export class AcpClient {
  private process: ChildProcessWithoutNullStreams | null = null;
  private pending = new Map<string | number, PendingRequest>();
  private nextId = 1;
  private initialized = false;
  private initializeResult: InitializeResult | null = null;
  private loadCapture: LoadCapture | null = null;
  private stderrLines: string[] = [];
  private lastError: string | undefined;
  private state: "idle" | "starting" | "ready" | "error" | "stopped" = "idle";
  private readonly sessionUpdateListeners = new Set<
    (sessionId: string, update: Record<string, unknown>) => void
  >();
  private readonly permissionRequestListeners = new Set<
    (request: PendingPermission) => Promise<PermissionDecision>
  >();

  constructor(
    private readonly config: AgentConfig,
    private readonly log: (scope: string, message: string) => void,
  ) {}

  get protocolVersion(): string | undefined {
    return this.initializeResult?.protocolVersion;
  }

  get supportsSessionList(): boolean {
    return this.getBooleanCapability([
      "capabilities",
      "sessionCapabilities",
      "list",
    ]);
  }

  get supportsSessionLoad(): boolean {
    return this.getBooleanCapability([
      "capabilities",
      "loadSession",
    ]);
  }

  get supportsEmbeddedPromptContext(): boolean {
    return (
      this.getBooleanCapability(["capabilities", "promptCapabilities", "embeddedContext"]) ||
      this.getBooleanCapability(["promptCapabilities", "embeddedContext"])
    );
  }

  get errorMessage(): string | undefined {
    return this.lastError;
  }

  get runtimeState(): "idle" | "starting" | "ready" | "error" | "stopped" {
    return this.state;
  }

  get stderrTail(): string[] {
    return this.stderrLines.slice(-20);
  }

  async start(): Promise<void> {
    if (this.process) {
      this.log(this.config.id, "ACP process already running, reusing existing connection.");
      return;
    }

    const launchCandidate = resolveLaunchCandidate(this.config);
    if (!launchCandidate) {
      this.log(
        this.config.id,
        `No launcher found. Tried: ${this.config.launchCandidates
          .map((entry) => entry.command)
          .join(" | ")}`,
      );
      throw new Error(
        `No ACP launcher found for ${this.config.label}. Tried: ${this.config.launchCandidates
          .map((entry) => entry.command)
          .join(
          " | ",
        )}`,
      );
    }

    this.log(
      this.config.id,
      `Starting ACP process: ${launchCandidate.command} ${launchCandidate.args.join(" ")}`,
    );
    this.setState("starting", "Spawning ACP process.");
    this.process = spawnProcessForWindows(launchCandidate.command, launchCandidate.args, {
      cwd: this.config.cwd,
      env: this.config.env ?? process.env,
      stdio: "pipe",
      windowsHide: true,
    });

    this.process.on("error", (error) => {
      this.lastError = error.message;
      this.setState("error", `Process error: ${error.message}`);
      this.log(this.config.id, `Process error: ${error.message}`);
    });

    this.process.on("exit", (code, signal) => {
      const reason = `ACP process exited (${code ?? "null"}${signal ? `, ${signal}` : ""})`;
      this.lastError = reason;
      this.setState("stopped", reason);
      this.log(this.config.id, reason);
      for (const pending of this.pending.values()) {
        clearTimeout(pending.timer);
        pending.reject(new Error(reason));
      }
      this.pending.clear();
      this.process = null;
      this.initialized = false;
      this.initializeResult = null;
    });

    const stdoutReader = readline.createInterface({
      input: this.process.stdout,
      crlfDelay: Infinity,
    });

    stdoutReader.on("line", (line) => {
      void this.handleStdoutLine(line);
    });

    const stderrReader = readline.createInterface({
      input: this.process.stderr,
      crlfDelay: Infinity,
    });

    stderrReader.on("line", (line) => {
      this.stderrLines.push(line);
      if (this.stderrLines.length > 200) {
        this.stderrLines.shift();
      }
      this.log(this.config.id, `stderr: ${line}`);
    });

    await this.initialize();
    this.setState("ready", "ACP client ready.");
  }

  async listSessions(): Promise<SessionSummary[]> {
    await this.start();
    this.log(this.config.id, "Requesting session/list.");
    const result = (await this.sendRequest("session/list", {})) as Record<
      string,
      unknown
    >;
    const sessions = Array.isArray(result.sessions) ? result.sessions : [];
    this.log(this.config.id, `session/list returned ${sessions.length} session(s).`);

    const mapped = sessions
      .filter((entry): entry is Record<string, unknown> => Boolean(entry && typeof entry === "object"))
      .map((entry) => ({
        agentId: this.config.id,
        sessionId: String(entry.sessionId ?? ""),
        title: typeof entry.title === "string" ? entry.title : undefined,
        cwd: typeof entry.cwd === "string" ? entry.cwd : undefined,
        updatedAt:
          typeof entry.updatedAt === "string" ? entry.updatedAt : undefined,
        raw: entry,
        source: "agent-list" as const,
      }))
      .filter((entry) => entry.sessionId.length > 0);

    this.log(
      this.config.id,
      `session/list ids: ${mapped.map((entry) => entry.sessionId).join(", ") || "(none)"}`,
    );
    return mapped;
  }

  async createSession(input: CreateSessionInput): Promise<SessionSummary> {
    await this.start();
    this.log(
      this.config.id,
      `Creating session for cwd ${input.cwd}${input.title ? ` with title "${input.title}"` : ""}.`,
    );

    const result = (await this.sendRequest(
      "session/new",
      {
        cwd: input.cwd,
        mcpServers: [],
      },
      30000,
    )) as Record<string, unknown>;

    const sessionId = String(result.sessionId ?? "");
    if (!sessionId) {
      throw new Error("ACP session/new returned no sessionId.");
    }

    const created: SessionSummary = {
      agentId: this.config.id,
      sessionId,
      title:
        typeof result.title === "string" && result.title.length > 0
          ? result.title
          : input.title,
      cwd: input.cwd,
      updatedAt:
        typeof result.updatedAt === "string" ? result.updatedAt : new Date().toISOString(),
      raw: result,
      source: "local-created",
    };

    this.log(this.config.id, `Created session ${sessionId}.`);
    return created;
  }

  async loadTranscript(session: SessionSummary): Promise<TranscriptView> {
    await this.start();
    this.log(
      this.config.id,
      `Loading transcript for session ${session.sessionId} (cwd: ${session.cwd ?? "unknown"}).`,
    );
    this.loadCapture = {
      sessionId: session.sessionId,
      updates: [],
    };

    try {
      const result = (await this.sendRequest("session/load", {
        sessionId: session.sessionId,
        cwd: session.cwd,
        mcpServers: [],
      }, 30000)) as Record<string, unknown>;
      await this.delay(400);
      const captured = this.loadCapture?.updates ?? [];
      this.log(
        this.config.id,
        `session/load replay captured ${captured.length} update(s) for ${session.sessionId}.`,
      );
      return {
        agentId: session.agentId,
        sessionId: session.sessionId,
        title: session.title,
        cwd: session.cwd,
        sessionMetadata: extractSessionMetadata({
          ...session.raw,
          ...result,
        }),
        messages: reduceUpdatesToMessages(captured),
        rawEventCount: captured.length,
      };
    } finally {
      this.loadCapture = null;
    }
  }

  async promptSession(
    session: SessionSummary,
    prompt: Record<string, unknown>[],
    promptLabel: string,
  ): Promise<{ stopReason?: string }> {
    await this.start();
    this.log(
      this.config.id,
      `Prompting session ${session.sessionId} with ${promptLabel.length} character(s) and ${prompt.length} content item(s).`,
    );

    const result = (await this.sendRequest(
      "session/prompt",
      {
        sessionId: session.sessionId,
        prompt,
      },
      600000,
    )) as Record<string, unknown>;

    const stopReason =
      typeof result.stopReason === "string" ? result.stopReason : undefined;
    this.log(
      this.config.id,
      `Prompt turn finished for ${session.sessionId}${stopReason ? ` with stopReason=${stopReason}` : ""}.`,
    );
    return { stopReason };
  }

  async cancelSession(sessionId: string): Promise<void> {
    await this.start();
    this.log(this.config.id, `Sending session/cancel for ${sessionId}.`);
    await this.sendNotification("session/cancel", {
      sessionId,
    });
  }

  async setSessionConfigOption(
    sessionId: string,
    optionId: string,
    value: string,
  ): Promise<void> {
    await this.start();
    this.log(
      this.config.id,
      `Setting config option ${optionId}=${value} for ${sessionId}.`,
    );
    await this.sendRequest(
      "session/set_config_option",
      {
        sessionId,
        configId: optionId,
        value,
      },
      30000,
    );
  }

  async setSessionMode(sessionId: string, modeId: string): Promise<void> {
    await this.start();
    this.log(this.config.id, `Setting mode ${modeId} for ${sessionId}.`);
    await this.sendRequest(
      "session/set_mode",
      {
        sessionId,
        modeId,
      },
      30000,
    );
  }

  onSessionUpdate(listener: (sessionId: string, update: Record<string, unknown>) => void) {
    this.sessionUpdateListeners.add(listener);
    return () => {
      this.sessionUpdateListeners.delete(listener);
    };
  }

  onPermissionRequest(
    listener: (request: PendingPermission) => Promise<PermissionDecision>,
  ) {
    this.permissionRequestListeners.add(listener);
    return () => {
      this.permissionRequestListeners.delete(listener);
    };
  }

  private async initialize(): Promise<void> {
    if (this.initialized) {
      this.log(this.config.id, "ACP initialize already completed.");
      return;
    }

    const timeoutMs = this.config.initializeTimeoutMs ?? 15000;
    this.log(this.config.id, `Sending initialize request (timeout ${timeoutMs}ms).`);
    let result: Record<string, unknown>;
    try {
      result = (await this.sendRequest("initialize", {
        protocolVersion: 1,
        clientInfo: {
          name: "linko-minimal-daemon",
          version: "0.1.0",
        },
        clientCapabilities: {},
      }, timeoutMs)) as Record<string, unknown>;
    } catch (error) {
      this.setState("error", "ACP initialize failed.");
      throw error;
    }

    this.initializeResult = {
      protocolVersion:
        typeof result.protocolVersion === "string"
          ? result.protocolVersion
          : undefined,
      capabilities:
        result.capabilities && typeof result.capabilities === "object"
          ? (result.capabilities as Record<string, unknown>)
          : undefined,
    };
    this.initialized = true;
    this.log(
      this.config.id,
      `Initialize complete. protocol=${this.protocolVersion ?? "unknown"}, list=${String(this.supportsSessionList)}, load=${String(this.supportsSessionLoad)}`,
    );
  }

  private sendRequest(
    method: string,
    params: Record<string, unknown>,
    timeoutMs = 10000,
  ): Promise<unknown> {
    if (!this.process) {
      return Promise.reject(new Error("ACP process is not running."));
    }

    const id = this.nextId++;
    const payload: RpcRequest = {
      jsonrpc: "2.0",
      id,
      method,
      params,
    };

    return new Promise<unknown>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        this.log(this.config.id, `Request timeout: ${method} (#${id}).`);
        reject(new Error(`Timed out waiting for ${method}`));
      }, timeoutMs);

      this.pending.set(id, { resolve, reject, timer });
      this.log(this.config.id, `-> ${method} (#${id})`);
      this.process!.stdin.write(`${JSON.stringify(payload)}\n`, "utf8");
    });
  }

  private async sendNotification(
    method: string,
    params: Record<string, unknown>,
  ): Promise<void> {
    if (!this.process) {
      throw new Error("ACP process is not running.");
    }

    const payload = {
      jsonrpc: "2.0" as const,
      method,
      params,
    };
    this.log(this.config.id, `-> ${method} (notification)`);
    this.process.stdin.write(`${JSON.stringify(payload)}\n`, "utf8");
  }

  private async handleStdoutLine(line: string): Promise<void> {
    const trimmed = line.trim();
    if (!trimmed) {
      return;
    }

    let parsed: RpcResponse;
    try {
      parsed = JSON.parse(trimmed) as RpcResponse;
    } catch (error) {
      this.lastError = `Failed to parse ACP stdout as JSON: ${String(error)}`;
      this.log(this.config.id, this.lastError);
      return;
    }

    if (
      (typeof parsed.id === "number" || typeof parsed.id === "string") &&
      typeof parsed.method === "string"
    ) {
      if (parsed.method === "session/request_permission") {
        await this.handlePermissionRequest(parsed.id, parsed.params);
        return;
      }
      this.log(this.config.id, `<- request ${parsed.method} (#${parsed.id}) not handled`);
      await this.sendResponse(parsed.id, {
        error: {
          code: -32601,
          message: `Method not found: ${parsed.method}`,
        },
      });
      return;
    }

    if (typeof parsed.id === "number" || typeof parsed.id === "string") {
      const pending = this.pending.get(parsed.id);
      if (!pending) {
        this.log(this.config.id, `<- response for unknown request #${parsed.id}`);
        return;
      }
      clearTimeout(pending.timer);
      this.pending.delete(parsed.id);
      if (parsed.error) {
        this.log(
          this.config.id,
          `<- error response #${parsed.id}: ${parsed.error.message}`,
        );
        this.lastError = parsed.error.message;
        pending.reject(new Error(parsed.error.message));
      } else {
        this.log(this.config.id, `<- success response #${parsed.id}`);
        pending.resolve(parsed.result);
      }
      return;
    }

    if (parsed.method === "session/update") {
      this.log(this.config.id, "<- session/update notification");
      const params = parsed.params;
      const sessionId =
        params && typeof params === "object"
          ? String((params as Record<string, unknown>).sessionId ?? "")
          : "";
      if (
        this.loadCapture &&
        params &&
        typeof params === "object" &&
        sessionId === this.loadCapture.sessionId
      ) {
        this.loadCapture.updates.push(params as Record<string, unknown>);
      }
      if (sessionId && params && typeof params === "object") {
        for (const listener of this.sessionUpdateListeners) {
          listener(sessionId, params as Record<string, unknown>);
        }
      }
    }
  }

  private getBooleanCapability(path: string[]): boolean {
    let current: unknown = this.initializeResult;
    for (const finalKey of path) {
      if (!current || typeof current !== "object") {
        return false;
      }
      current = (current as Record<string, unknown>)[finalKey];
    }
    return current === true;
  }

  private delay(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  private async handlePermissionRequest(
    id: string | number,
    params?: Record<string, unknown>,
  ) {
    const request = normalizePermissionRequest(this.config.id, id, params);
    this.log(
      this.config.id,
      `<- session/request_permission (#${id}) for ${request.sessionId} with ${request.options.length} option(s).`,
    );

    let decision: PermissionDecision = { outcome: "cancelled" };

    if (this.permissionRequestListeners.size === 0) {
      this.log(this.config.id, `No permission handler registered; cancelling request #${id}.`);
    } else {
      const [listener] = this.permissionRequestListeners;
      decision = await listener(request);
    }

    await this.sendResponse(id, {
      result: {
        outcome:
          decision.outcome === "selected"
            ? {
                outcome: "selected",
                optionId: decision.optionId,
              }
            : {
                outcome: "cancelled",
              },
      },
    });
    this.log(
      this.config.id,
      `-> permission response (#${id}): ${decision.outcome}${decision.outcome === "selected" ? ` ${decision.optionId}` : ""}`,
    );
  }

  private async sendResponse(
    id: string | number,
    payload: {
      result?: unknown;
      error?: {
        code: number;
        message: string;
        data?: unknown;
      };
    },
  ) {
    if (!this.process) {
      throw new Error("ACP process is not running.");
    }

    const response = {
      jsonrpc: "2.0" as const,
      id,
      ...payload,
    };
    this.process.stdin.write(`${JSON.stringify(response)}\n`, "utf8");
  }

  private setState(
    next: "idle" | "starting" | "ready" | "error" | "stopped",
    reason: string,
  ) {
    if (this.state === next) {
      return;
    }
    this.state = next;
    this.log(this.config.id, `State -> ${next}: ${reason}`);
  }
}

function spawnProcessForWindows(
  command: string,
  args: string[],
  options: Parameters<typeof spawn>[2],
): ChildProcessWithoutNullStreams {
  const lower = command.toLowerCase();
  if (process.platform !== "win32" || (!lower.endsWith(".cmd") && !lower.endsWith(".bat"))) {
    return spawn(command, args, options) as ChildProcessWithoutNullStreams;
  }

  const shellCommand = [quoteForShell(command), ...args.map(quoteForShell)].join(" ");
  return spawn(shellCommand, [], {
    ...options,
    shell: true,
  }) as ChildProcessWithoutNullStreams;
}

function quoteForShell(value: string): string {
  if (value.length === 0) {
    return '""';
  }

  if (/[\s"&<>^|]/.test(value)) {
    return `"${value.replace(/"/g, '""')}"`;
  }

  return value;
}

function reduceUpdatesToMessages(updates: Record<string, unknown>[]) {
  const messages: TranscriptView["messages"] = [];

  for (const update of updates) {
    applyUpdateToMessages(messages, update);
  }

  return messages;
}

export function extractSessionMetadata(value: Record<string, unknown>) {
  const metadata: Record<string, unknown> = {};

  if (Array.isArray(value.configOptions)) {
    metadata.configOptions = value.configOptions;
  }
  if (value.modes && typeof value.modes === "object") {
    metadata.modes = value.modes;
  }
  if (value.mode && typeof value.mode === "object") {
    metadata.mode = value.mode;
  }
  if (typeof value.currentModeId === "string") {
    metadata.currentModeId = value.currentModeId;
  }
  if (typeof value.title === "string") {
    metadata.title = value.title;
  }
  if (typeof value.cwd === "string") {
    metadata.cwd = value.cwd;
  }
  if (typeof value.sessionId === "string") {
    metadata.sessionId = value.sessionId;
  }

  return metadata;
}

export function applyUpdateToMessages(
  messages: ChatMessage[],
  update: Record<string, unknown>,
) {
  const updateType = resolveUpdateType(update);
  const role = inferRole(updateType);
  const text = extractText(update);
  if (!text) {
    return;
  }

  const last = messages[messages.length - 1];
  if (last && last.role === role && shouldAppendToPrevious(role, updateType)) {
    last.text += text;
    return;
  }

  messages.push({ role, text });
}

function inferRole(
  updateType: string,
): TranscriptView["messages"][number]["role"] {
  if (updateType.includes("user")) return "user";
  if (updateType.includes("thought")) return "thought";
  if (updateType.includes("agent") || updateType.includes("assistant")) {
    return "assistant";
  }
  return "system";
}

function shouldAppendToPrevious(
  role: TranscriptView["messages"][number]["role"],
  updateType: string,
) {
  if (role !== "system") {
    return true;
  }

  return updateType.includes("chunk") || updateType.length === 0;
}

function resolveUpdateType(update: Record<string, unknown>): string {
  const direct = pickUpdateType(update);
  if (direct) {
    return direct;
  }

  const nestedUpdate = update.update;
  if (nestedUpdate && typeof nestedUpdate === "object") {
    const nested = pickUpdateType(nestedUpdate as Record<string, unknown>);
    if (nested) {
      return nested;
    }
  }

  const nestedContent = update.content;
  if (nestedContent && typeof nestedContent === "object") {
    const nested = pickUpdateType(nestedContent as Record<string, unknown>);
    if (nested) {
      return nested;
    }
  }

  return "";
}

function pickUpdateType(update: Record<string, unknown>): string {
  const value = update.updateType ?? update.sessionUpdate ?? update.type;
  return typeof value === "string" ? value : "";
}

function extractText(value: unknown): string {
  if (typeof value === "string") {
    return value;
  }
  if (Array.isArray(value)) {
    return value.map(extractText).filter(Boolean).join("\n");
  }
  if (!value || typeof value !== "object") {
    return "";
  }

  const record = value as Record<string, unknown>;
  if (typeof record.text === "string" && record.text.length > 0) {
    return record.text;
  }
  if (typeof record.message === "string" && record.message.length > 0) {
    return record.message;
  }
  if ("content" in record) {
    const nested = extractText(record.content);
    if (nested) return nested;
  }
  if ("update" in record) {
    const nested = extractText(record.update);
    if (nested) return nested;
  }
  return "";
}

function normalizePermissionRequest(
  agentId: AgentConfig["id"],
  requestId: string | number,
  params?: Record<string, unknown>,
): PendingPermission {
  const sessionId =
    params && typeof params.sessionId === "string" ? params.sessionId : "";
  const toolCall =
    params && params.toolCall && typeof params.toolCall === "object"
      ? (params.toolCall as Record<string, unknown>)
      : {};
  const options = Array.isArray(params?.options)
    ? params.options
        .filter((option): option is Record<string, unknown> => Boolean(option && typeof option === "object"))
        .map((option) => ({
          optionId: typeof option.optionId === "string" ? option.optionId : "",
          name:
            typeof option.name === "string" && option.name.length > 0
              ? option.name
              : typeof option.optionId === "string"
                ? option.optionId
                : "Unnamed option",
          kind: typeof option.kind === "string" ? option.kind : undefined,
          description:
            typeof option.description === "string" ? option.description : undefined,
        }))
        .filter((option) => option.optionId.length > 0)
    : [];

  return {
    requestId: String(requestId),
    agentId,
    sessionId,
    requestedAt: new Date().toISOString(),
    toolCall,
    options,
    status: "pending",
  };
}

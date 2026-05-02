import type { AgentId } from "./config.js";

export type RpcRequest = {
  jsonrpc: "2.0";
  id: string | number;
  method: string;
  params?: Record<string, unknown>;
};

export type RpcResponse = {
  jsonrpc: "2.0";
  id?: string | number;
  result?: unknown;
  error?: {
    code: number;
    message: string;
    data?: unknown;
  };
  method?: string;
  params?: Record<string, unknown>;
};

export type AgentRuntimeState =
  | "idle"
  | "starting"
  | "ready"
  | "error"
  | "stopped";

export type AgentStatus = {
  id: AgentId;
  label: string;
  available: boolean;
  availabilityReason?: string;
  runtimeState: AgentRuntimeState;
  protocolVersion?: string;
  supportsSessionList?: boolean;
  supportsSessionLoad?: boolean;
  lastError?: string;
};

export type SessionSummary = {
  agentId: AgentId;
  sessionId: string;
  title?: string;
  cwd?: string;
  updatedAt?: string;
  raw: Record<string, unknown>;
  source?: "agent-list" | "local-created";
};

export type CreateSessionInput = {
  cwd: string;
  title?: string;
};

export type PromptInputItem =
  | {
      type: "text";
      text: string;
    }
  | {
      type: "file";
      path: string;
      name?: string;
      includeContent?: boolean;
      mimeType?: string;
    }
  | {
      type: "resource_link";
      uri: string;
      name: string;
      mimeType?: string;
      title?: string;
      description?: string;
      size?: number;
    }
  | {
      type: "resource";
      uri: string;
      text: string;
      mimeType?: string;
    };

export type ChatMessage = {
  role: "user" | "assistant" | "thought" | "system";
  text: string;
};

export type LiveTurnStatus =
  | "idle"
  | "running"
  | "cancelling"
  | "completed"
  | "failed";

export type TranscriptView = {
  agentId: AgentId;
  sessionId: string;
  title?: string;
  cwd?: string;
  sessionMetadata?: Record<string, unknown>;
  messages: ChatMessage[];
  rawEventCount: number;
  turnStatus?: LiveTurnStatus;
  lastStopReason?: string;
  lastError?: string;
};

export type DebugEntry = {
  at: string;
  scope: string;
  message: string;
};

export type PermissionOption = {
  optionId: string;
  name: string;
  kind?: string;
  description?: string;
};

export type PermissionDecision =
  | {
      outcome: "selected";
      optionId: string;
    }
  | {
      outcome: "cancelled";
    };

export type PendingPermission = {
  requestId: string;
  agentId: AgentId;
  sessionId: string;
  requestedAt: string;
  toolCall: Record<string, unknown>;
  options: PermissionOption[];
  status: "pending" | "resolved";
};

export type WorkspaceSnapshot = {
  transcript: TranscriptView | null;
  permissions: PendingPermission[];
};

export type MentionIndexEntry = {
  kind: "file" | "directory";
  name: string;
  relativePath: string;
  path: string;
};

export type MentionIndexSnapshot = {
  cwd: string;
  generatedAt: string;
  entries: MentionIndexEntry[];
};

import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { mkdir, readFile, readdir, stat } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { agentConfigs } from "./config.js";
import { LinkoMinimalDaemon } from "./daemon.js";
import type { AgentId } from "./config.js";
import type { PromptInputItem } from "./types.js";

const daemon = new LinkoMinimalDaemon();
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const publicDir = path.resolve(__dirname, "../public");
const host = "127.0.0.1";
const port = 8787;
const allowedBrowseRoot = path.win32.resolve("D:\\");

const server = createServer(async (request, response) => {
  try {
    const url = new URL(request.url ?? "/", `http://${host}:${port}`);

    if (request.method === "GET" && url.pathname === "/") {
      return serveFile(path.join(publicDir, "index.html"), "text/html", response);
    }

    if (request.method === "GET" && url.pathname === "/app.js") {
      return serveFile(
        path.join(publicDir, "app.js"),
        "application/javascript",
        response,
      );
    }

    if (request.method === "GET" && url.pathname === "/styles.css") {
      return serveFile(path.join(publicDir, "styles.css"), "text/css", response);
    }

    if (request.method === "GET" && url.pathname === "/api/agents") {
      return json(response, 200, { agents: daemon.listAgentStatuses() });
    }

    if (request.method === "GET" && url.pathname === "/api/debug") {
      return json(response, 200, { entries: daemon.getDebugEntries() });
    }

    if (request.method === "GET" && url.pathname === "/api/permissions") {
      daemon.addDebug("permissions", "HTTP permissions snapshot requested.");
      return json(response, 200, { permissions: daemon.listPendingPermissions() });
    }

    if (request.method === "GET" && url.pathname.startsWith("/api/agents/")) {
      const parts = url.pathname.split("/").filter(Boolean);
      const agentId = parts[2] as AgentId | undefined;

      if (!agentId || !(agentId in agentConfigs)) {
        return json(response, 404, { error: "Unknown agent." });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "live") {
        const sessionId = decodeURIComponent(parts[4]);
        daemon.addDebug(agentId, `HTTP live transcript requested for ${sessionId}.`);
        const live = daemon.getLiveSession(agentId, sessionId);
        return json(response, 200, { transcript: live });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "stream") {
        const sessionId = decodeURIComponent(parts[4]);
        return openWorkspaceStream(request, response, agentId, sessionId);
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "mentions-index") {
        const sessionId = decodeURIComponent(parts[4]);
        const cwdParam = url.searchParams.get("cwd");
        if (!cwdParam) {
          return json(response, 400, { error: "cwd is required." });
        }

        const windowsCwd = translateAgentPathToWindows(agentId, cwdParam);
        const resolvedWindowsPath = normalizeProjectPath(windowsCwd);
        daemon.addDebug(
          agentId,
          `HTTP mention index requested for ${sessionId} at ${resolvedWindowsPath}.`,
        );
        const snapshot = await buildMentionIndexSnapshot(resolvedWindowsPath);
        return json(response, 200, { index: snapshot });
      }
    }

    if (request.method === "GET" && url.pathname === "/api/fs/list") {
      const requestedPath = url.searchParams.get("path") ?? allowedBrowseRoot;
      const resolvedPath = normalizeProjectPath(requestedPath);
      daemon.addDebug("filesystem", `Listing directories for ${resolvedPath}.`);
      const payload = await listDirectories(resolvedPath);
      return json(response, 200, payload);
    }

    if (request.method === "POST" && url.pathname.startsWith("/api/agents/")) {
      const parts = url.pathname.split("/").filter(Boolean);
      const agentId = parts[2] as AgentId | undefined;

      if (!agentId || !(agentId in agentConfigs)) {
        return json(response, 404, { error: "Unknown agent." });
      }

      if (parts.length === 4 && parts[3] === "connect") {
        const status = await daemon.connectAgent(agentId);
        return json(response, 200, { agent: status });
      }

      if (parts.length === 4 && parts[3] === "sessions") {
        const sessions = await daemon.listSessions(agentId);
        return json(response, 200, { sessions });
      }

      if (
        parts.length === 6 &&
        parts[3] === "permissions" &&
        parts[5] === "resolve"
      ) {
        const requestId = decodeURIComponent(parts[4]);
        if (!requestId) {
          return json(response, 400, { error: "Invalid permission request id." });
        }

        const body = await readJsonBody(request);
        if (typeof body.optionId === "string" && body.optionId.length > 0) {
          daemon.resolvePermission(agentId, requestId, {
            outcome: "selected",
            optionId: body.optionId,
          });
          return json(response, 200, { ok: true });
        }

        if (body.outcome === "cancelled") {
          daemon.resolvePermission(agentId, requestId, {
            outcome: "cancelled",
          });
          return json(response, 200, { ok: true });
        }

        return json(response, 400, {
          error: "optionId or outcome=cancelled is required.",
        });
      }

      if (parts.length === 5 && parts[3] === "sessions" && parts[4] === "new") {
        const body = await readJsonBody(request);
        if (!body.cwd || typeof body.cwd !== "string") {
          return json(response, 400, { error: "cwd is required." });
        }
        const resolvedWindowsPath = normalizeProjectPath(body.cwd);
        const createIfMissing = body.createIfMissing === true;
        const exists = await directoryExists(resolvedWindowsPath);
        if (!exists) {
          if (!createIfMissing) {
            daemon.addDebug(
              "filesystem",
              `Rejected session create because directory does not exist: ${resolvedWindowsPath}.`,
            );
            return json(response, 400, {
              error: `Directory does not exist: ${resolvedWindowsPath}. Enable create-if-missing to create it.`,
            });
          }

          daemon.addDebug("filesystem", `Creating missing directory ${resolvedWindowsPath}.`);
          await mkdir(resolvedWindowsPath, { recursive: true });
        }

        const sessionCwd = translatePathForAgent(agentId, resolvedWindowsPath);
        if (sessionCwd !== resolvedWindowsPath) {
          daemon.addDebug(
            "filesystem",
            `Translated ${resolvedWindowsPath} -> ${sessionCwd} for ${agentId}.`,
          );
        }

        const session = await daemon.createSession(agentId, {
          cwd: sessionCwd,
          title: typeof body.title === "string" ? body.title : undefined,
        });
        return json(response, 200, { session });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "prompt") {
        const body = await readJsonBody(request);
        const hasPromptText = typeof body.prompt === "string";
        const hasPromptItems = Array.isArray(body.promptItems) && body.promptItems.length > 0;
        if (!hasPromptText && !hasPromptItems) {
          return json(response, 400, { error: "prompt or promptItems is required." });
        }
        await daemon.sendPrompt(
          agentId,
          decodeURIComponent(parts[4]),
          hasPromptText ? String(body.prompt) : "",
          typeof body.cwd === "string" ? body.cwd : undefined,
          typeof body.title === "string" ? body.title : undefined,
          hasPromptItems
            ? (body.promptItems as PromptInputItem[])
            : undefined,
        );
        return json(response, 202, { accepted: true });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "cancel") {
        await daemon.cancelPrompt(agentId, decodeURIComponent(parts[4]));
        return json(response, 202, { accepted: true });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "config") {
        const sessionId = decodeURIComponent(parts[4]);
        const body = await readJsonBody(request);
        if (!body.optionId || typeof body.optionId !== "string") {
          return json(response, 400, { error: "optionId is required." });
        }
        if (!body.value || typeof body.value !== "string") {
          return json(response, 400, { error: "value is required." });
        }
        await daemon.setSessionConfigOption(agentId, sessionId, body.optionId, body.value);
        return json(response, 202, {
          accepted: true,
          transcript: daemon.getLiveSession(agentId, sessionId),
        });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "mode") {
        const sessionId = decodeURIComponent(parts[4]);
        const body = await readJsonBody(request);
        if (!body.modeId || typeof body.modeId !== "string") {
          return json(response, 400, { error: "modeId is required." });
        }
        await daemon.setSessionMode(agentId, sessionId, body.modeId);
        return json(response, 202, {
          accepted: true,
          transcript: daemon.getLiveSession(agentId, sessionId),
        });
      }

      if (parts.length === 6 && parts[3] === "sessions" && parts[5] === "transcript") {
        const body = await readJsonBody(request);
        if (!body.cwd || typeof body.cwd !== "string") {
          return json(response, 400, { error: "cwd is required." });
        }
        const transcript = await daemon.loadTranscript(
          agentId,
          decodeURIComponent(parts[4]),
          body.cwd,
          typeof body.title === "string" ? body.title : undefined,
        );
        return json(response, 200, { transcript });
      }
    }

    return json(response, 404, { error: "Not found." });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return json(response, 500, { error: message });
  }
});

server.listen(port, host, () => {
  console.log(`Linko minimal backend running at http://${host}:${port}`);
});

function openWorkspaceStream(
  request: IncomingMessage,
  response: ServerResponse,
  agentId: AgentId,
  sessionId: string,
) {
  response.writeHead(200, {
    "content-type": "text/event-stream",
    "cache-control": "no-store",
    connection: "keep-alive",
    "x-accel-buffering": "no",
  });

  const writeEvent = (event: string, payload: unknown) => {
    response.write(`event: ${event}\n`);
    response.write(`data: ${JSON.stringify(payload)}\n\n`);
  };

  response.write(": connected\n\n");
  const unsubscribe = daemon.subscribeWorkspace(agentId, sessionId, (snapshot) => {
    writeEvent("workspace", snapshot);
  });

  const heartbeat = setInterval(() => {
    response.write(": keep-alive\n\n");
  }, 15000);

  const close = () => {
    clearInterval(heartbeat);
    unsubscribe();
    response.end();
  };

  request.on("close", close);
  request.on("aborted", close);
}

async function serveFile(
  filePath: string,
  contentType: string,
  response: ServerResponse,
) {
  const content = await readFile(filePath);
  response.writeHead(200, {
    "content-type": contentType,
    "cache-control": "no-store",
  });
  response.end(content);
}

function json(response: ServerResponse, status: number, payload: unknown) {
  response.writeHead(status, {
    "content-type": "application/json",
    "cache-control": "no-store",
  });
  response.end(JSON.stringify(payload));
}

async function listDirectories(requestedPath: string) {
  const current = normalizeProjectPath(requestedPath);
  const currentStat = await stat(current);
  if (!currentStat.isDirectory()) {
    throw new Error(`Not a directory: ${current}`);
  }

  const entries = await readdir(current, { withFileTypes: true });
  const directories = entries
    .filter((entry) => entry.isDirectory())
    .map((entry) => ({
      name: entry.name,
      path: path.win32.join(current, entry.name),
    }))
    .sort((a, b) => a.name.localeCompare(b.name));

  return {
    root: allowedBrowseRoot,
    current,
    parent:
      normalizeForCompare(current) === normalizeForCompare(allowedBrowseRoot)
        ? null
        : path.win32.dirname(current),
    entries: directories,
  };
}

async function directoryExists(targetPath: string) {
  try {
    const targetStat = await stat(targetPath);
    return targetStat.isDirectory();
  } catch {
    return false;
  }
}

async function buildMentionIndexSnapshot(cwd: string) {
  const entries: {
    kind: "file" | "directory";
    name: string;
    relativePath: string;
    path: string;
  }[] = [];

  await walkMentionIndex(cwd, cwd, entries);

  return {
    cwd,
    generatedAt: new Date().toISOString(),
    entries,
  };
}

async function walkMentionIndex(
  root: string,
  current: string,
  entries: {
    kind: "file" | "directory";
    name: string;
    relativePath: string;
    path: string;
  }[],
) {
  const directoryEntries = await readdir(current, { withFileTypes: true });
  for (const entry of directoryEntries) {
    const absolutePath = path.win32.join(current, entry.name);
    const relativePath = path.win32.relative(root, absolutePath).replace(/\\/g, "/");
    const normalizedRelativePath = `/${relativePath}`;

    if (entry.isDirectory()) {
      entries.push({
        kind: "directory",
        name: entry.name,
        relativePath: normalizedRelativePath,
        path: absolutePath,
      });
      await walkMentionIndex(root, absolutePath, entries);
      continue;
    }

    if (entry.isFile()) {
      entries.push({
        kind: "file",
        name: entry.name,
        relativePath: normalizedRelativePath,
        path: absolutePath,
      });
    }
  }
}

function normalizeProjectPath(inputPath: string) {
  const resolved = path.win32.resolve(inputPath);
  const compare = normalizeForCompare(resolved);
  const rootCompare = normalizeForCompare(allowedBrowseRoot);
  const rootPrefix = rootCompare.endsWith("\\") ? rootCompare : `${rootCompare}\\`;

  if (compare !== rootCompare && !compare.startsWith(rootPrefix)) {
    throw new Error(`Path is outside the allowed root: ${allowedBrowseRoot}`);
  }

  return resolved;
}

function normalizeForCompare(targetPath: string) {
  return targetPath.replace(/\//g, "\\").toLowerCase().replace(/\\+$/, "");
}

function translatePathForAgent(agentId: AgentId, windowsPath: string) {
  if (agentId !== "opencode-wsl") {
    return windowsPath;
  }

  const normalized = path.win32.resolve(windowsPath);
  const rootMatch = normalized.match(/^([a-zA-Z]):\\(.*)$/);
  if (!rootMatch) {
    return windowsPath;
  }

  const [, driveLetter, remainder] = rootMatch;
  const wslRemainder = remainder.replace(/\\/g, "/");
  return `/mnt/${driveLetter.toLowerCase()}${wslRemainder ? `/${wslRemainder}` : ""}`;
}

function translateAgentPathToWindows(agentId: AgentId, agentPath: string) {
  if (agentId !== "opencode-wsl") {
    return agentPath;
  }

  const normalized = agentPath.replace(/\\/g, "/");
  const match = normalized.match(/^\/mnt\/([a-zA-Z])(?:\/(.*))?$/);
  if (!match) {
    return agentPath;
  }

  const [, driveLetter, remainder = ""] = match;
  const windowsRemainder = remainder.replace(/\//g, "\\");
  return `${driveLetter.toUpperCase()}:\\${windowsRemainder}`;
}

async function readJsonBody(
  request: IncomingMessage,
): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  for await (const chunk of request) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  if (chunks.length === 0) {
    return {};
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8")) as Record<
    string,
    unknown
  >;
}

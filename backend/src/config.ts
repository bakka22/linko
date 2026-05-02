import { existsSync } from "node:fs";

export type AgentId = "opencode" | "opencode-wsl" | "codex";

export type LaunchCandidate = {
  command: string;
  args: string[];
};

export type AgentConfig = {
  id: AgentId;
  label: string;
  launchCandidates: LaunchCandidate[];
  requiredPaths?: string[];
  cwd?: string;
  env?: NodeJS.ProcessEnv;
  initializeTimeoutMs?: number;
};

const codexWindowsAppPath =
  "C:\\Program Files\\WindowsApps\\OpenAI.Codex_26.422.8496.0_x64__2p2nqsd0c76g0\\app\\resources\\codex.exe";
const codexNpmShimPath =
  "C:\\Users\\compu50store\\AppData\\Roaming\\npm\\codex.cmd";
const codexResourcePath =
  "C:\\Program Files\\WindowsApps\\OpenAI.Codex_26.422.8496.0_x64__2p2nqsd0c76g0\\app\\resources\\codex";
const opencodeExePath = "C:\\Users\\compu50store\\.opencode\\bin\\opencode.exe";
const opencodeCmdPath =
  "C:\\Users\\compu50store\\AppData\\Roaming\\npm\\opencode.cmd";
const npxPath = "C:\\Program Files\\nodejs\\npx.cmd";
const wslExePath = "C:\\Windows\\System32\\wsl.exe";

export const agentConfigs: Record<AgentId, AgentConfig> = {
  opencode: {
    id: "opencode",
    label: "OpenCode",
    launchCandidates: [
      { command: opencodeExePath, args: ["acp"] },
      { command: opencodeCmdPath, args: ["acp"] },
    ],
    initializeTimeoutMs: 15000,
  },
  "opencode-wsl": {
    id: "opencode-wsl",
    label: "OpenCode (WSL)",
    launchCandidates: [
      {
        command: wslExePath,
        args: ["--", "/home/bakka/.opencode/bin/opencode", "acp"],
      },
    ],
    initializeTimeoutMs: 25000,
  },
  codex: {
    id: "codex",
    label: "Codex",
    launchCandidates: [{ command: npxPath, args: ["-y", "@zed-industries/codex-acp"] }],
    requiredPaths: [codexNpmShimPath, codexWindowsAppPath, codexResourcePath],
    env: {
      ...process.env,
      PATH: [
        "C:\\Program Files\\nodejs",
        "C:\\Users\\compu50store\\AppData\\Roaming\\npm",
        "C:\\Program Files\\WindowsApps\\OpenAI.Codex_26.422.8496.0_x64__2p2nqsd0c76g0\\app\\resources",
        process.env.PATH ?? "",
      ].join(";"),
    },
    initializeTimeoutMs: 90000,
  },
};

export function resolveLaunchCandidate(config: AgentConfig): LaunchCandidate | null {
  for (const candidate of config.launchCandidates) {
    if (existsSync(candidate.command)) {
      return candidate;
    }
  }
  return null;
}

export function describeAvailability(config: AgentConfig): {
  available: boolean;
  reason?: string;
  command?: string;
} {
  const candidate = resolveLaunchCandidate(config);
  if (!candidate) {
    return {
      available: false,
      reason: `No launcher found. Tried: ${config.launchCandidates
        .map((entry) => entry.command)
        .join(" | ")}`,
    };
  }

  if (config.requiredPaths?.length) {
    const hasBackingAgent = config.requiredPaths.some((entry) => existsSync(entry));
    if (!hasBackingAgent) {
      return {
        available: false,
        reason: `Launcher exists, but no backing Codex install was found. Tried: ${config.requiredPaths.join(
          " | ",
        )}`,
      };
    }
  }

  return {
    available: true,
    command: candidate.command,
  };
}

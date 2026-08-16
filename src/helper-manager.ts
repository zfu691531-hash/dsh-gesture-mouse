import { randomBytes } from "node:crypto";
import { execFile } from "node:child_process";
import { chmod, mkdir, rm, writeFile } from "node:fs/promises";
import { createServer, type Server, type Socket } from "node:net";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import type { Config } from "./config.js";
import { parseHelperMessage, type HelperMessage, type HelperState, type HelperStats, type PluginCommand } from "./protocol.js";
import type { GestureTrigger, RouteResult } from "./router.js";
import { TriggerRouter } from "./router.js";
import { PUBLIC_CONTRACT_VERSION } from "./public-contract.js";

const packageRoot = resolve(__dirname, "..");

export interface GestureStatus {
  contractVersion: typeof PUBLIC_CONTRACT_VERSION;
  platform: string;
  running: boolean;
  connected: boolean;
  helperPid?: number;
  helperAppPath: string;
  socketPath: string;
  state: HelperState;
  stats?: HelperStats;
  lastError?: { code: string; message: string };
  lastTrigger?: GestureTrigger;
  lastRoute?: RouteResult;
  limiter: ReturnType<TriggerRouter["gate"]["snapshot"]>;
}

export class HelperManager {
  private server?: Server;
  private socket?: Socket;
  private helperPid?: number;
  private expectedToken?: string;
  private tokenFile?: string;
  private lineBuffer = "";
  private state: HelperState = "disabled";
  private stats?: HelperStats;
  private lastError?: { code: string; message: string };
  private lastTrigger?: GestureTrigger;
  private lastRoute?: RouteResult;
  private readonly router: TriggerRouter;
  readonly helperAppPath: string;
  readonly socketPath: string;

  constructor(private readonly config: Config) {
    this.helperAppPath = config.helperAppPath.trim() || join(packageRoot, "native", "build", "GestureMouse.app");
    this.socketPath = config.socketPath.trim() || join(homedir(), ".dsh", "state", "dsh-gesture-mouse", "helper.sock");
    this.router = new TriggerRouter(config.routes);
  }

  async initialize(): Promise<void> {
    if (process.platform !== "darwin") return;
    await mkdir(dirname(this.socketPath), { recursive: true, mode: 0o700 });
    await rm(this.socketPath, { force: true });
    this.server = createServer((socket) => this.accept(socket));
    await new Promise<void>((resolveListen, reject) => {
      this.server!.once("error", reject);
      this.server!.listen(this.socketPath, () => resolveListen());
    });
    await chmod(this.socketPath, 0o600);
  }

  async start(): Promise<GestureStatus> {
    if (process.platform !== "darwin") {
      this.lastError = { code: "UNSUPPORTED_PLATFORM", message: "Camera gesture mouse requires macOS." };
      return this.status();
    }
    if (!this.server) await this.initialize();
    if (this.helperPid || this.socket) return this.status();

    this.expectedToken = randomBytes(32).toString("hex");
    this.tokenFile = join(dirname(this.socketPath), `token-${process.pid}`);
    await writeFile(this.tokenFile, this.expectedToken, { mode: 0o600 });
    this.lastError = undefined;

    await new Promise<void>((resolveOpen, reject) => {
      execFile(
        "/usr/bin/open",
        ["-n", this.helperAppPath, "--args", "--socket", this.socketPath, "--token-file", this.tokenFile!, "--sensitivity", String(this.config.sensitivity), "--fps", String(this.config.cameraFPS), "--confidence", String(this.config.minimumConfidence)],
        (error) => error ? reject(error) : resolveOpen(),
      );
    }).catch((error: unknown) => {
      this.lastError = {
        code: "HELPER_LAUNCH_FAILED",
        message: `${error instanceof Error ? error.message : String(error)}. Build it with: npm run build:helper`,
      };
    });
    return this.status();
  }

  async stop(): Promise<GestureStatus> {
    this.send({ v: 1, type: "command", command: "quit" });
    const pid = this.helperPid;
    await new Promise((resolveWait) => setTimeout(resolveWait, 400));
    if (pid && this.helperPid === pid) {
      try { process.kill(pid, "SIGTERM"); } catch { /* already exited */ }
    }
    this.socket?.destroy();
    this.socket = undefined;
    this.helperPid = undefined;
    this.state = "disabled";
    if (this.tokenFile) await rm(this.tokenFile, { force: true });
    this.tokenFile = undefined;
    return this.status();
  }

  async close(): Promise<void> {
    await this.stop();
    if (this.server) {
      await new Promise<void>((resolveClose) => this.server!.close(() => resolveClose()));
      this.server = undefined;
    }
    await rm(this.socketPath, { force: true });
  }

  pause() { this.send({ v: 1, type: "command", command: "pause" }); }
  resume() { this.send({ v: 1, type: "command", command: "resume" }); }

  testTrigger(gestureId: string, confidence = 1): RouteResult {
    const trigger = { gestureId, confidence, timestamp: Date.now() };
    this.lastTrigger = trigger;
    return (this.lastRoute = this.router.route(trigger));
  }

  status(): GestureStatus {
    return {
      contractVersion: PUBLIC_CONTRACT_VERSION,
      platform: process.platform,
      running: Boolean(this.helperPid || this.socket),
      connected: Boolean(this.socket),
      helperPid: this.helperPid,
      helperAppPath: this.helperAppPath,
      socketPath: this.socketPath,
      state: this.state,
      stats: this.stats,
      lastError: this.lastError,
      lastTrigger: this.lastTrigger,
      lastRoute: this.lastRoute,
      limiter: this.router.gate.snapshot(),
    };
  }

  private accept(socket: Socket): void {
    if (this.socket) this.socket.destroy();
    this.socket = socket;
    socket.setEncoding("utf8");
    socket.on("data", (chunk: string) => this.consume(chunk));
    socket.on("close", () => {
      if (this.socket === socket) this.socket = undefined;
      this.helperPid = undefined;
      this.state = "disabled";
    });
    socket.on("error", (error) => {
      this.lastError = { code: "IPC_ERROR", message: error.message };
    });
  }

  private consume(chunk: string): void {
    this.lineBuffer += chunk;
    while (true) {
      const newline = this.lineBuffer.indexOf("\n");
      if (newline < 0) break;
      const line = this.lineBuffer.slice(0, newline);
      this.lineBuffer = this.lineBuffer.slice(newline + 1);
      const message = parseHelperMessage(line);
      if (message) this.handle(message);
    }
  }

  private handle(message: HelperMessage): void {
    if (message.type === "hello") {
      if (!this.expectedToken || message.token !== this.expectedToken) {
        this.lastError = { code: "AUTH_FAILED", message: "Helper IPC token mismatch." };
        this.socket?.destroy();
        return;
      }
      this.helperPid = message.pid;
      this.send({ v: 1, type: "config", sensitivity: this.config.sensitivity, cameraFPS: this.config.cameraFPS, minimumConfidence: this.config.minimumConfidence });
      if (this.tokenFile) void rm(this.tokenFile, { force: true });
    } else if (message.type === "state") {
      this.state = message.state;
    } else if (message.type === "stats") {
      this.stats = message.stats;
      this.state = message.stats.state;
    } else if (message.type === "error") {
      this.lastError = { code: message.code, message: message.message };
    } else if (message.type === "trigger") {
      this.lastTrigger = { gestureId: message.gestureId, confidence: message.confidence, timestamp: message.timestamp };
      this.lastRoute = this.router.route(this.lastTrigger);
    }
  }

  private send(command: PluginCommand): void {
    if (this.socket?.writable) this.socket.write(`${JSON.stringify(command)}\n`);
  }
}

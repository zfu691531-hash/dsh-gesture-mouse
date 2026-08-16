import { defineTool } from "@deepseek-ai/dsh-tools";
import type { HelperManager } from "./helper-manager.js";

const STATUS_OUTPUT = {
  type: "object" as const,
  additionalProperties: false,
  properties: {
    contractVersion: { type: "integer" as const, enum: [1] as const, required: true as const },
    platform: { type: "string" as const, required: true as const },
    running: { type: "boolean" as const, required: true as const },
    connected: { type: "boolean" as const, required: true as const },
    helperPid: { type: "integer" as const },
    helperAppPath: { type: "string" as const, required: true as const },
    socketPath: { type: "string" as const, required: true as const },
    state: { type: "string" as const, enum: ["disabled", "noHand", "clutched", "pointing", "pinch", "scroll"] as const, required: true as const },
    stats: {
      type: "object" as const,
      additionalProperties: false,
      properties: {
        fps: { type: "number" as const, required: true as const },
        inferenceMs: { type: "number" as const, required: true as const },
        cameraAuthorized: { type: "boolean" as const, required: true as const },
        postEventAuthorized: { type: "boolean" as const, required: true as const },
        state: { type: "string" as const, enum: ["disabled", "noHand", "clutched", "pointing", "pinch", "scroll"] as const, required: true as const },
        framesProcessed: { type: "integer" as const, required: true as const },
      },
    },
    lastError: {
      type: "object" as const,
      additionalProperties: false,
      properties: {
        code: { type: "string" as const, required: true as const },
        message: { type: "string" as const, required: true as const },
      },
    },
    lastTrigger: {
      type: "object" as const,
      additionalProperties: false,
      properties: {
        gestureId: { type: "string" as const, required: true as const },
        confidence: { type: "number" as const, required: true as const },
        timestamp: { type: "number" as const, required: true as const },
      },
    },
    lastRoute: {
      type: "object" as const,
      additionalProperties: false,
      properties: {
        status: { type: "string" as const, enum: ["ignored", "accepted", "planned"] as const, required: true as const },
        reason: { type: "string" as const },
        mode: { type: "string" as const, enum: ["deterministic", "deepseek"] as const },
        action: { type: "string" as const },
        prompt: { type: "string" as const },
      },
    },
    limiter: {
      type: "array" as const,
      required: true as const,
      items: {
        type: "object" as const,
        additionalProperties: false,
        properties: {
          gestureId: { type: "string" as const, required: true as const },
          lastSeenAt: { type: "number" as const },
          lastRunAt: { type: "number" as const },
          runsLastMinute: { type: "integer" as const, required: true as const },
          dropped: { type: "integer" as const, required: true as const },
        },
      },
    },
  },
};

function renderStatus(value: ReturnType<HelperManager["status"]>) {
  const permissions = value.stats
    ? `camera=${value.stats.cameraAuthorized} postEvent=${value.stats.postEventAuthorized}`
    : "permissions=unknown";
  return [{
    type: "text" as const,
    text: `gesture helper: ${value.connected ? "connected" : value.running ? "starting" : "stopped"}\nstate: ${value.state}\n${permissions}${value.lastError ? `\nerror: ${value.lastError.code}: ${value.lastError.message}` : ""}`,
  }];
}

export function createTools(manager: HelperManager) {
  const status = defineTool({
    name: "gesture_status",
    description: "Report the macOS camera gesture helper, permissions, live state, performance stats, and trigger safety counters.",
    parameters: {},
    output: { schema: STATUS_OUTPUT, render: (_args, value) => renderStatus(value), presentationMeta: (_args, value) => value },
    isConcurrencySafe: () => true,
    async execute() { return manager.status(); },
  });

  const start = defineTool({
    name: "gesture_start",
    description: "Start the bundled macOS camera gesture helper. This is idempotent and may prompt for Camera and Accessibility permissions.",
    parameters: {},
    output: { schema: STATUS_OUTPUT, render: (_args, value) => renderStatus(value), presentationMeta: (_args, value) => value },
    isConcurrencySafe: () => false,
    async execute() { return manager.start(); },
  });

  const stop = defineTool({
    name: "gesture_stop",
    description: "Stop the camera gesture helper and release the camera. This is idempotent.",
    parameters: {},
    output: { schema: STATUS_OUTPUT, render: (_args, value) => renderStatus(value), presentationMeta: (_args, value) => value },
    isConcurrencySafe: () => false,
    async execute() { return manager.stop(); },
  });

  const testTrigger = defineTool({
    name: "gesture_test_trigger",
    description: "Inject a named special gesture into the safe routing pipeline without using the camera. DeepSeek routes are planned only in V0 and never start a model session.",
    parameters: {
      gestureId: { type: "string", required: true, description: "Configured named gesture id." },
      confidence: { type: "number", description: "Synthetic confidence from 0 to 1." },
    },
    output: {
      schema: {
        type: "object",
        additionalProperties: false,
        properties: {
          status: { type: "string", enum: ["ignored", "accepted", "planned"], required: true },
          reason: { type: "string" },
          mode: { type: "string", enum: ["deterministic", "deepseek"] },
          action: { type: "string" },
          prompt: { type: "string" },
        },
      },
      render: (_args, value) => [{ type: "text", text: `trigger ${value.status}${value.reason ? `: ${value.reason}` : ""}${value.mode ? ` (${value.mode})` : ""}` }],
      presentationMeta: (_args, value) => value,
    },
    isConcurrencySafe: () => false,
    async execute(args) { return manager.testTrigger(args.gestureId, args.confidence ?? 1); },
  });

  return { status, start, stop, testTrigger };
}

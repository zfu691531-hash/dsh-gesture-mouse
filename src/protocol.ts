export type HelperState = "disabled" | "noHand" | "clutched" | "pointing" | "pinch" | "scroll";

export interface HelperStats {
  fps: number;
  inferenceMs: number;
  cameraAuthorized: boolean;
  postEventAuthorized: boolean;
  state: HelperState;
  framesProcessed: number;
}

export type HelperMessage =
  | { v: 1; type: "hello"; token: string; pid: number; version: string }
  | { v: 1; type: "state"; state: HelperState; at: number }
  | { v: 1; type: "stats"; stats: HelperStats }
  | { v: 1; type: "trigger"; gestureId: string; confidence: number; timestamp: number }
  | { v: 1; type: "error"; code: string; message: string };

export type PluginCommand =
  | { v: 1; type: "command"; command: "start" | "stop" | "pause" | "resume" | "quit" }
  | { v: 1; type: "config"; sensitivity: number; cameraFPS: number; minimumConfidence: number };

export function parseHelperMessage(line: string): HelperMessage | undefined {
  try {
    const value = JSON.parse(line) as Partial<HelperMessage>;
    if (value.v !== 1 || typeof value.type !== "string") return undefined;
    return value as HelperMessage;
  } catch {
    return undefined;
  }
}

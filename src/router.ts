import type { TriggerRoute } from "./config.js";
import { TriggerGate } from "./rate-limiter.js";

export interface GestureTrigger {
  gestureId: string;
  confidence: number;
  timestamp: number;
}

export interface RouteResult {
  status: "ignored" | "accepted" | "planned";
  reason?: string;
  mode?: "deterministic" | "deepseek";
  action?: string;
  prompt?: string;
}

export class TriggerRouter {
  readonly gate = new TriggerGate();

  constructor(private readonly routes: TriggerRoute[]) {}

  route(trigger: GestureTrigger): RouteResult {
    const route = this.routes.find((item) => item.gestureId === trigger.gestureId);
    if (!route) return { status: "ignored", reason: "unconfigured" };
    const gate = this.gate.check(route, trigger.timestamp);
    if (!gate.allowed) return { status: "ignored", reason: gate.reason };

    if (route.mode === "deepseek") {
      const prompt = route.promptTemplate
        .replaceAll("{{gestureId}}", trigger.gestureId)
        .replaceAll("{{confidence}}", trigger.confidence.toFixed(3))
        .replaceAll("{{timestamp}}", new Date(trigger.timestamp).toISOString());
      // V0 deliberately plans the model action but does not start a session.
      return { status: "planned", mode: "deepseek", action: route.action, prompt };
    }
    // V0 exposes deterministic routing and safety gates; concrete DSH actions
    // are connected after the local camera loop passes its feasibility gates.
    return { status: "accepted", mode: "deterministic", action: route.action };
  }
}

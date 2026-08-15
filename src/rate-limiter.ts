import type { TriggerRoute } from "./config.js";

interface GestureHistory {
  lastSeenAt?: number;
  lastRunAt?: number;
  runs: number[];
  dropped: number;
}

export interface GateResult {
  allowed: boolean;
  reason?: "disabled" | "duplicate" | "cooldown" | "rate-limit";
}

export class TriggerGate {
  private readonly history = new Map<string, GestureHistory>();

  check(route: TriggerRoute, now = Date.now()): GateResult {
    const item = this.history.get(route.gestureId) ?? { runs: [], dropped: 0 };
    this.history.set(route.gestureId, item);
    item.runs = item.runs.filter((at) => now - at < 60_000);

    let reason: GateResult["reason"];
    if (!route.enabled) reason = "disabled";
    else if (item.lastSeenAt !== undefined && now - item.lastSeenAt < route.dedupeWindowMs) reason = "duplicate";
    else if (item.lastRunAt !== undefined && now - item.lastRunAt < route.cooldownMs) reason = "cooldown";
    else if (item.runs.length >= route.maxRunsPerMinute) reason = "rate-limit";

    item.lastSeenAt = now;
    if (reason) {
      item.dropped += 1;
      return { allowed: false, reason };
    }
    item.lastRunAt = now;
    item.runs.push(now);
    return { allowed: true };
  }

  snapshot() {
    return [...this.history.entries()].map(([gestureId, value]) => ({
      gestureId,
      ...(value.lastSeenAt === undefined ? {} : { lastSeenAt: value.lastSeenAt }),
      ...(value.lastRunAt === undefined ? {} : { lastRunAt: value.lastRunAt }),
      runsLastMinute: value.runs.length,
      dropped: value.dropped,
    }));
  }
}

import assert from "node:assert/strict";
import test from "node:test";
import { TriggerGate } from "../dist/rate-limiter.js";
import { TriggerRouter } from "../dist/router.js";

test("special gestures are disabled by default", () => {
  const gate = new TriggerGate();
  const result = gate.check({
    gestureId: "creator_start",
    enabled: false,
    mode: "deepseek",
    action: "session.create",
    promptTemplate: "",
    cooldownMs: 10_000,
    dedupeWindowMs: 3_000,
    maxRunsPerMinute: 3,
  }, 10_000);
  assert.deepEqual(result, { allowed: false, reason: "disabled" });
});

test("enabled gestures are deduplicated and rate limited", () => {
  const gate = new TriggerGate();
  const route = {
    gestureId: "creator_start",
    enabled: true,
    mode: "deepseek",
    action: "session.create",
    promptTemplate: "",
    cooldownMs: 10_000,
    dedupeWindowMs: 3_000,
    maxRunsPerMinute: 3,
  };
  assert.equal(gate.check(route, 10_000).allowed, true);
  assert.deepEqual(gate.check(route, 11_000), { allowed: false, reason: "duplicate" });
  assert.deepEqual(gate.check(route, 14_000), { allowed: false, reason: "cooldown" });
});

test("deepseek routes render a plan without starting a model session", () => {
  const router = new TriggerRouter([{
    gestureId: "creator_start",
    enabled: true,
    mode: "deepseek",
    action: "session.create",
    promptTemplate: "{{gestureId}}/{{confidence}}/{{timestamp}}",
    cooldownMs: 10_000,
    dedupeWindowMs: 3_000,
    maxRunsPerMinute: 3,
  }]);
  const result = router.route({ gestureId: "creator_start", confidence: 0.9, timestamp: 20_000 });
  assert.equal(result.status, "planned");
  assert.equal(result.mode, "deepseek");
  assert.match(result.prompt, /^creator_start\/0\.900\//);
});

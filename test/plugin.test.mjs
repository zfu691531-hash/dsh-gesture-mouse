import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { apply, Config, PUBLIC_CONTRACT_VERSION } from "../dist/index.js";

test("plugin registers four tools and stays stopped by default", async () => {
  const directory = await mkdtemp(join(tmpdir(), "dsh-gesture-mouse-"));
  const registered = [];
  let effectPromise;
  const context = {
    effect(callback) { effectPromise = callback(); },
    tools: {
      register(tool) {
        registered.push(tool);
        return () => {};
      },
    },
  };

  try {
    apply(context, Config({ socketPath: join(directory, "helper.sock") }));
    const cleanup = await effectPromise;
    assert.deepEqual(registered.map((tool) => tool.name), [
      "gesture_status",
      "gesture_start",
      "gesture_stop",
      "gesture_test_trigger",
    ]);
    const statusTool = registered.find((tool) => tool.name === "gesture_status");
    const status = await statusTool.execute({}, {});
    assert.equal(PUBLIC_CONTRACT_VERSION, 1);
    assert.equal(status.contractVersion, 1);
    assert.equal(status.running, false);
    assert.equal(status.connected, false);
    assert.equal(status.state, "disabled");
    await cleanup();
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});

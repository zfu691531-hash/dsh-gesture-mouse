import type { Context } from "@deepseek-ai/cordis";
import { Config as RawConfig } from "./config.js";
import { HelperManager } from "./helper-manager.js";
import { createTools } from "./tools.js";

export { PUBLIC_CONTRACT_VERSION } from "./public-contract.js";

export const name = "dsh-gesture-mouse";
export const inject: string[] = ["tools"];
export const Config = RawConfig;
export type Config = ReturnType<typeof RawConfig>;

export function apply(ctx: Context, config: Config): void {
  ctx.effect(async () => {
    const manager = new HelperManager(config);
    await manager.initialize();
    const tools = createTools(manager);
    const disposers = [
      ctx.tools.register(tools.status),
      ctx.tools.register(tools.start),
      ctx.tools.register(tools.stop),
      ctx.tools.register(tools.testTrigger),
    ];
    if (config.autoStart) await manager.start();

    return async () => {
      for (const dispose of disposers) dispose();
      await manager.close();
    };
  });
}

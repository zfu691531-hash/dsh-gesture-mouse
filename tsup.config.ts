import { defineConfig } from "tsup";

export default defineConfig({
  entry: ["src/index.ts", "src/rate-limiter.ts", "src/router.ts", "src/protocol.ts"],
  format: ["esm", "cjs"],
  dts: true,
  clean: true,
  sourcemap: true,
  shims: true,
  external: ["@deepseek-ai/cordis", "@deepseek-ai/dsh-tools"],
});

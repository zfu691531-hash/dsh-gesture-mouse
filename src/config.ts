import z from "@deepseek-ai/schemastery";

const Route = z.object({
  gestureId: z.string().required(),
  enabled: z.boolean().default(false),
  mode: z.union([z.const("deterministic"), z.const("deepseek")]).default("deterministic"),
  action: z.string().default("noop"),
  promptTemplate: z.string().default(""),
  cooldownMs: z.number().min(10_000).default(10_000),
  dedupeWindowMs: z.number().min(3_000).default(3_000),
  maxRunsPerMinute: z.number().min(1).max(3).default(3),
});

export const Config = z.object({
  autoStart: z.boolean().default(false),
  helperAppPath: z.string().default(""),
  socketPath: z.string().default(""),
  sensitivity: z.number().min(100).max(5_000).default(1_400),
  cameraFPS: z.number().min(10).max(60).default(30),
  minimumConfidence: z.number().min(0.1).max(1).default(0.45),
  routes: z.array(Route).default([]),
});

export type Config = ReturnType<typeof Config>;
export type TriggerRoute = Config["routes"][number];

# macOS 摄像头手势鼠标 — 设计提案 V1（DSH 插件入口版）

> **纠正声明（三次修订）**：第一版误将需求理解为"触控板/鼠标输入手势"；第二版纠正为"摄像头手势鼠标"，并提出"独立 App + 可选 adapter"；**本版（最终版）按用户确认落地为：产品安装与入口必须是 DSH 插件，插件包内附带 macOS Swift Helper 作为实时执行器；"简单的本地来，复杂的定制的 DeepSeek 来"——move/click/拖拽/滚动全由 Helper 本机实时完成，绝不经过 LLM；复杂/定制动作由"命名特殊手势"触发，经 DSH 插件路由到 deterministic 或 DeepSeek 推理。V1 生命周期严格绑定 DSH，脱离 DSH 独立运行留 V2。**
>
> 状态：设计提案，未实现代码。除本文档外未修改任何文件。

---

## 1. 产品目标

**把内置摄像头变成一台"隔空触控板"，空中手势承担鼠标全部高频操作——移动、单击、双击、按住拖拽、滚动——并达到可日常使用的精度与低误触率。**

- 核心指标优先级：**低误触（Midas touch 是生死线）> 低延迟 > 光标稳定 > 精度**。宁可慢一点，不能乱点。
- **实时鼠标操作全部由原生 Helper 在 Mac 本机完成，零 LLM 参与**；LLM 只出现在"命名特殊手势"的定制动作路径上（且必须显式配置、限速去重）。
- 使用场景：桌面/笔记本前无鼠标或不想碰鼠标时，双手离键即用；演示、无障碍替代。
- 明确不做（V1）：多手协同、手势控制第三方 App 内的复杂编辑、语音。

---

## 2. 手势词汇与状态机

### 2.1 手势词汇（全部基于手部关节点，无需 ML 分类器即可判定）

| 手势 | 判定特征（关节点） | 动作 |
|---|---|---|
| 张掌（五指张开） | 五指指尖均远离掌心 | **离合/暂停**：光标不响应；保持 ≥2s → 紧急停用 |
| 食指指向（其余握拳） | 仅食指伸出，其余指尖贴近掌心 | **光标激活**：移动手 → 移动光标 |
| 拇指-食指捏合 | 拇指指尖与食指指尖距离 < 阈值 | **点击**（快速捏合）；**按住拖拽**（保持） |
| 食指+中指伸出 | 两指伸出、其余握拳 | **滚动模式**：上下移手=垂直滚动，左右=水平滚动 |
| 握拳（五指全收） | 所有指尖贴近掌心 | 中性态：不激活、不滚动 |
| 无手 | 检测不到手 | 自动降帧率 → 停用 |
| （可配）命名特殊手势：捏合保持 + 食指指向 ≥1.5s | 组合状态持续检测 | **只发送结构化 trigger**（gestureId/confidence/timestamp）给 DSH 插件路由；触发前先离合冻结光标 300ms 防误操作 |

> 指距用**归一化坐标**（Vision 输出 0–1）计算；所有阈值可配置。

### 2.2 状态机（带防抖与迟滞，V1 完整状态集）

```
DISABLED ──恢复──▶ NO_HAND ──检测到手≥3帧──▶ CLUTCHED
CLUTCHED ──食指伸出且稳定≥200ms──▶ POINTING
POINTING ──捏合稳定≥80ms──▶ PINCH
PINCH ──释放≥40ms──▶ POINTING
POINTING ──食指+中指稳定≥200ms──▶ SCROLL
SCROLL ──中指收回≥150ms──▶ POINTING
任意 ──张掌稳定≥300ms──▶ CLUTCHED
任意 ──张掌保持≥2s / 菜单栏 / 快捷键(可选)──▶ PANIC
任意 ──无手≥500ms──▶ NO_HAND
任意 ──锁屏/切换用户──▶ DISABLED
```

**点击/拖拽判定**：`PINCH` 进入→离开间隔 <250ms = **单击**；进入后保持 ≥300ms = **按住**，按住期间移动 = **拖拽**，离开 = 释放；两次单击间隔 <300ms = **双击**（阈值实验校准）。

### 2.3 如何避免"移动手时误点"与 Midas touch

1. **光标只在 `POINTING`（及其派生 PINCH/SCROLL）状态响应**，`CLUTCHED`/`NO_HAND`/`PANIC` 一律不动光标。
2. **进入 `POINTING` 需"静止防抖"**：食指状态稳定 ≥200ms 且该窗口内指尖位移 < 死区阈值，才允许光标响应。
3. **点击与移动分离**：点击=捏合，移动=食指指向（不捏合）；**捏合进入后 120ms 冻结光标增量**，消除点击跳点。
4. **迟滞（hysteresis）**：进入阈值 < 离开阈值（如捏合进入 <0.06、离开 >0.10）。
5. **张掌离合随时可退出**；所有阈值进配置，出厂参数以 E3 误点率实验标定。

---

## 3. 光标映射：相对映射（触控板式）

| 维度 | 绝对映射（ROI→屏幕） | 相对映射（增量→光标，推荐） |
|---|---|---|
| 手感 | 手位置=光标位置，坐姿/距离耦合 | 像触控板，已有肌肉记忆 |
| 精度 | 视野远大于手移动范围，大屏精度差 | 由加速度曲线控制 |
| 漂移 | 无，但位置随坐姿跳变 | 增量累积不引入漂移 |
| 边缘/多显示器 | 手到画面边缘即屏幕边缘，无法跨越 | 天然可达，跨屏继续累积 |
| 左右手/镜像 | 需重校准 | 只需反转水平增量 |
| 校准 | 需频繁校准 | 只调灵敏度 |

**结论：V1 用相对映射**；绝对映射仅作"回到主屏中心"对齐工具。配套参数：**One Euro filter**（minCutoff 0.5–1.5Hz、beta 0.007–0.02 初值，E4 对比锁定）；非对称加速度曲线；死区 0.3–0.8px/帧（静止漂移 <3px/s）；左右手 V1 配置选择（镜像=水平取反）、V2 用 Vision chirality；多显示器边缘穿越 V2。

---

## 4. 技术路线与权限

```
AVFoundation 采集 (480p@30fps) → 背压（只处理最新帧）
  → Vision VNDetectHumanHandPoseRequest（单手, 0–1 归一化关节点）
  → 特征（指尖/捏合距离/手指伸展, 启发式阈值）
  → 手势状态机（§2.2）→ 相对映射 + One Euro + 加速度 + 死区
  → CoreGraphics 合成 CGEventPost（move/click/drag/scroll）
  → 命名特殊手势 → 结构化 trigger → IPC → DSH 插件路由
```

- 手部姿态：**Vision `VNDetectHumanHandPoseRequest`**（macOS 11+，CPU 可跑，Apple Silicon 有加速），`maximumHandCount=1`。
- 手指状态：V1 用关节点距离启发式；CoreML 轻量分类器留 V2（可选增强）。
- 合成事件：`CGEvent` + `CGEventPost(.cghidEventTap)`；滚动 `CGEvent(scrollWheelEvent2Source:units:.pixel,…)`。
- **权限**：
  - **摄像头（Camera TCC）**：必需，`NSCameraUsageDescription` + `AVCaptureDevice.requestAccess`；系统硬件指示灯天然可见。
  - **辅助功能（Accessibility / PostEvent）**：必需，合成鼠标事件=post event，用 `CGPreflightPostEventAccess` / `CGRequestPostEventAccess` 探测与引导。
  - **不需要 Screen Recording**（不读屏幕）；**不需要 Input Monitoring**（不监听键盘；快捷键停用默认不启用）。
  - 两项权限的实际 TCC 行为仍需最小原型在目标 macOS 上验证（类别可能随系统版本变化）。

---

## 5. 实时管线与延迟预算（建议目标，需真机测量）

| 阶段 | 预算 | 说明 |
|---|---|---|
| 采集帧回调 | <10ms | 480p@30fps（帧间隔 33ms） |
| 背压丢帧 | ~0 | 处理中直接丢弃新帧，只处理最新帧 |
| Vision 推理（后台线程） | 10–30ms | 低分辨率；Apple Silicon 快、Intel 慢（E5 实测） |
| 特征 + 状态机 | <2ms | 纯阈值计算 |
| One Euro + 加速度 + 死区 | <0.5ms | |
| CGEventPost 合成 | <2ms | 每帧合成一个事件 |
| **端到端（手→光标）** | **目标 p90 <80ms** | E1 真机测量 |
| trigger 路径（特殊手势→IPC→插件） | <10ms | 不经过合成事件，仅结构化元数据 |

- 背压：采集回调不阻塞、队列忙即丢帧。默认 640×480@30fps；Intel/暗光降 480×360@15fps（V2 自动自适应）。
- 能耗建议（E5 实测）：Apple Silicon ≤15% 单核；Intel ≤30% 单核。无手 ≥5s 降 5fps、≥60s 停采集每 2–3s 唤醒探测。

---

## 6. 安全与隐私

1. **本机处理**：帧只在 Helper 进程内存流转，**不写盘、不上传**；**IPC 只传结构化 trigger（gestureId/confidence/timestamp）与状态，绝不传图像或关节点**；日志不含图像。
2. **摄像头指示**：系统硬件指示灯 + 菜单栏状态（采集中/暂停/停用）+ 可选预览窗口（默认关）。
3. **紧急停用**：张掌保持 2s（软件兜底，Helper 本地执行，不进路由）+ 菜单栏一键；停用即暂停采集。
4. **自动停用**：锁屏/切换用户（NSWorkspace 会话通知，API 名实验验证）→ 立即停用并暂停采集；无手超时降帧率/停采集。
5. **权限撤销降级**：`CGPreflightPostEventAccess`/摄像头启动探测；合成权限被撤销 → 停合成、保识别与 UI，菜单栏提示；摄像头不可用 → 提示引导，进程存活不崩溃。
6. **Helper 生命周期兜底**：插件 dispose 时先发 IPC quit、超时强杀，**保证摄像头退出**；Helper 崩溃由插件记录诊断并进入 stopped 状态（不自动重启，防循环）。
7. **卸载**：移除插件、Helper 产物、配置与 socket，文档化 TCC 授权残留。

---

## 7. 最终架构与插件边界（DSH 插件 = 产品入口，Helper = 实时执行器）

### 7.1 分层与职责

```
┌─ DSH 插件（gesture-plugin，产品入口，Host 侧，运行在 DSH 进程内）────┐
│  · Helper 生命周期：经 LaunchServices 拉起（独立 TCC 身份）/ dispose 退出 │
│  · 配置管理（gestures.json schema）、状态、诊断                          │
│  · 权限引导（Camera + PostEvent 深链）                                   │
│  · 动作路由：trigger → deterministic | deepseek（限速/去重/显式配置）     │
│  · 模型工具表面：gesture_status / start / stop / test_trigger            │
└───────────────▲─────────────────────────────────────────────────────────┘
                │ unix socket IPC（token 校验；只传结构化 trigger/状态/控制）
┌───────────────┴─────────────────────────────────────────────────────────┐
│ 原生 Helper（macOS Swift，随插件包附带，LSUIElement 菜单栏入口）          │
│  · 摄像头采集 + Vision + 状态机 + 相对映射 + 合成鼠标事件（全部本机实时）  │
│  · move/click/doubleClick/drag/scroll/clutch/panic 绝不经过 LLM          │
│  · 命名特殊手势 → 只发 trigger（gestureId/confidence/timestamp）          │
└──────────────────────────────────────────────────────────────────────────┘
```

- **V1 生命周期严格绑定 DSH**：插件加载后建立 IPC；默认 `autoStart:false`，只有显式 `gesture_start` 才拉起 Helper。插件 dispose → Helper 退出、摄像头关闭。**脱离 DSH 独立运行（LaunchAgent）留 V2**。
- Helper 以独立 .app（LSUIElement）打包，插件经 **LaunchServices（`open`）** 拉起以获得**独立 TCC 授权**（裸 spawn 会继承父进程 DSH 的授权归属，权限引导体验差；spawn 仅作诊断 fallback）；dispose 经 IPC quit → 超时 SIGTERM/SIGKILL 兜底。

### 7.2 V0 私有 IPC（维护者实现细节，非公开契约）

> 其他插件不得依赖 socket 路径、消息形状、token、PID、状态名或 Swift 实现。
> 唯一受支持的跨组件接口见 [`public-contract-v1.md`](public-contract-v1.md)。

```jsonc
// Helper → 插件；每条都有 v:1
{ "v":1, "type":"hello", "token":"...", "pid":1234, "version":"0.1.0" }
{ "v":1, "type":"state", "state":"pointing", "at":1786812345000 }
{ "v":1, "type":"trigger", "gestureId":"panic", "confidence":0.92, "timestamp":1786812345000 }
{ "v":1, "type":"stats", "stats":{ "fps":29, "inferenceMs":18, "cameraAuthorized":true, "postEventAuthorized":true, "state":"pointing", "framesProcessed":900 } }
{ "v":1, "type":"error", "code":"CAMERA_SETUP", "message":"..." }

// 插件 → Helper
{ "v":1, "type":"command", "command":"start" | "stop" | "pause" | "resume" | "quit" }
{ "v":1, "type":"config", "sensitivity":1400, "cameraFPS":30, "minimumConfidence":0.45 }
```

token 每次启动随机生成，暂存在 mode `0600` 的 token file，Helper 鉴权后删除；IPC 不包含图像或关节点。

### 7.3 V0 配置 schema（Schemastery）

```ts
Config = z.object({
  autoStart: z.boolean().default(false),
  helperAppPath: z.string().default(""),
  socketPath: z.string().default(""),
  sensitivity: z.number().min(100).max(5000).default(1400),
  cameraFPS: z.number().min(10).max(60).default(30),
  minimumConfidence: z.number().min(0.1).max(1).default(0.45),
  routes: z.array(z.object({
    gestureId: z.string(),
    enabled: z.boolean().default(false),
    mode: z.union([z.const("deterministic"), z.const("deepseek")]),
    action: z.string().default("noop"),
    promptTemplate: z.string().default(""),
    cooldownMs: z.number().min(10000).default(10000),
    dedupeWindowMs: z.number().min(3000).default(3000),
    maxRunsPerMinute: z.number().min(1).max(3).default(3),
  })).default([]),
})
```

### 7.4 动作路由（trigger 到达插件后）

| 路由 | 行为 | 依赖 |
|---|---|---|
| **deterministic** | V0 通过安全门后返回 `accepted + action`，不执行外部动作 | 本地闭环达标后再接官方 DSH 能力 |
| **deepseek** | V0 渲染 `promptTemplate`（替换 `{{gestureId}}/{{confidence}}/{{timestamp}}`）并返回 `planned` | 需显式配置；V0 不启动模型会话 |

**限速/去重（强制，防误识别反复启动模型任务）**：per-gestureId `cooldownMs` + `dedupeWindowMs` + `maxRunsPerMinute`；不满足则丢弃并计数（`gesture_status` 可见）。**所有命名特殊手势默认 `enabled:false`**，必须用户在设置里显式启用；`panic` 是本地兜底，不进路由、不限速。

### 7.5 DSH 工具表面（模型可见，供诊断与用户显式触发）

| 工具 | 行为 |
|---|---|
| `gesture_status` | Helper 进程/摄像头/PostEvent 权限/状态机/帧率-延迟-漂移/配置摘要/每手势 enabled、最近 trigger、限速计数 |
| `gesture_start` | 拉起 Helper（幂等）；返回启动结果与权限状态 |
| `gesture_stop` | 停止 Helper、关摄像头（幂等） |
| `gesture_test_trigger {gestureId}` | 注入模拟 trigger 走限速、去重和模板渲染管线（不经摄像头）；V0 返回 accepted/planned/ignored，不执行外部动作 |

### 7.6 独立仓库目录结构

```
dsh-gesture-mouse/
├─ src/
│  ├─ index.ts                    # 生命周期与 DSH 工具注册
│  ├─ helper-manager.ts           # LaunchServices、IPC server、退出兜底
│  ├─ protocol.ts                 # 本机 JSONL 协议
│  ├─ router.ts                   # trigger → deterministic | deepseek 计划
│  ├─ rate-limiter.ts             # 强制限速与去重
│  ├─ config.ts                   # 配置 schema
│  └─ tools.ts                    # 四个 DSH 工具
├─ native/                        # Swift Helper，构建为独立 .app/LSUIElement
│  ├─ Sources/GestureMouse/       # Vision/状态机/滤波/鼠标/IPC/菜单栏
│  ├─ Info.plist
│  └─ Package.swift
├─ examples/cordis.patch.yml
├─ scripts/build-helper.sh
├─ scripts/doctor.sh
├─ scripts/check-no-secrets.sh
├─ cordis.patch.yml
├─ docs/gesture-design.md
└─ package.json
```

---

## 8. 分阶段计划

### V0 第一实现切片（1–2 天，先回答"能不能用"）

| 模块 | V0 实际工作 | V0 只做骨架 |
|---|---|---|
| Helper 采集+识别 | 480p@30fps + AVFoundation 丢弃迟到帧 + Vision 单手 + 状态机（NO_HAND/CLUTCHED/POINTING/PINCH/SCROLL）+ 相对映射 + One Euro + 合成 move/click/doubleClick/drag/scroll | 参数尚未经过真机手势标定 |
| IPC | hello/state/stats/error/trigger + cmd(start/stop/pause/resume/quit) 真实双向，socket 0600 + token 鉴权 | 重连与协议版本协商 |
| 插件 | Helper 启停（LaunchServices）+ `gesture_status`/`gesture_start`/`gesture_stop`/`gesture_test_trigger` 真实工作 | deterministic DSH 动作执行与 deepseek `session.prompt` 调用；V0 只做安全路由计划 |
| 安全 | 张掌离合、张掌保持 panic、菜单栏暂停、Camera/PostEvent 权限请求、dispose 退出兜底 | 锁屏自动停用、无手自适应降推理频率、完整权限引导 UI |
| 设置 UI | 不做，全部走配置文件 | — |

**V0 代码切片状态**：插件、Helper、IPC 与安全路由骨架已经构建并通过编译/单测；真实摄像头手势尚未启动，因此 E1/E2/E3/E5 仍待真人真机验证。deterministic `session.create` 与 deepseek `session.prompt` 明确留到本地闭环达标之后接通。

### V0 技术验证实验（与切片并行）

| 实验 | 指标 | 目标 |
|---|---|---|
| E1 端到端延迟 | 手动作→光标响应 | p90 <80ms |
| E2 静止抖动 | 静止手持时光标漂移 | <3px/s |
| E3 误点率 | 连续 10 分钟“只移动不点击”压力测试 | ≤1 次/10 分钟；目标为 0 |
| E4 滤波器对比 | 抖动/延迟权衡 | One Euro 优于或等同 Kalman/EMA |
| E5 CPU/能耗 | Intel + Apple Silicon，480p/360p @15/30fps | AS ≤15% 单核、Intel ≤30% 单核 |
| E6 环境 | 暗光/逆光/遮挡/肤色/手型 | ≥5 人，遮挡<30% 不失真 |
| E7 点击精度 | 随机目标点击成功率 | ≥90%（vs 鼠标基线） |

**V0 出口标准（实验侧）**：延迟、抖动、误点、CPU 四项达标；误点是硬门槛，不能用平均值掩盖危险误触。Intel 不达标则 V1 目标硬件定为 Apple Silicon，并在文档注明。

### V1 MVP（约 2 周）——最小可日常使用

1. 真机标定 move/click/doubleClick/drag/scroll/panic，补齐锁屏自动停用与无手自适应；本地闭环达标后接通 deepseek 路由（`session.prompt` + 已实现的限速去重）
2. 完整状态机与防抖/迟滞参数标定（E3/E4 数据）
3. 配置 schema 全量生效（camera/cursor/safety/gestures）；`gesture_test_trigger` 真实路由
4. 权限引导流程（Camera + PostEvent）+ 菜单栏状态 + 隐私基线（不落盘、日志无图像）
5. Helper 崩溃诊断与 dispose 兜底（IPC quit → 超时强杀 → 摄像头必关）
6. **不做**：CoreML、多显示器穿越、校准向导、独立运行（V2）

### V2 优化

- CoreML 手指分类、Vision chirality 左右手、多显示器边缘穿越、校准向导、预览窗口（默认关）
- **脱离 DSH 独立运行**（LaunchAgent）；如需 DSH 动作，通过稳定、公开的适配接口连接，不复制其他仓库内部代码
- Intel 性能与能耗自适应、deepseek 路由支持 `targetSession:"current"`（需 DSH 会话能力探测）

---

## 9. DSH/Codex 接口边界（虚拟鼠标零依赖，路由才依赖）

- **实时鼠标操作零 DSH/Codex 依赖**：合成走系统 CoreGraphics、识别走本机 Vision/AVFoundation，Helper 在 DSH 不在场时也不涉及这些接口（V1 只是生命周期上由插件托管）。
- **V0 路由边界**：deterministic 与 deepseek 两类路由目前只完成配置校验、模板渲染、限速和去重，尚不调用 `session.create` / `session.prompt` / `session.cancel`，也不依赖 `dsh-codex-collab`。
- **后续集成原则**：仅使用 DSH 官方能力或其他插件公开、版本化的契约；不跨仓库导入 `TaskManager`、`FileTaskStore` 等内部源码。触发模型或 Codex 任务必须显式启用并增加确认门控。
- 插件使用独立 INSERT 行并 fail-soft：Helper 不可用不影响 DSH 启动；DSH 退出 = Helper 退出（V1 语义）。
- Helper 与插件通过**与 DSH 无关的协议**解耦；插件只消费结构化 trigger，**不接触图像与关节点**。

---

## 10. 下一步

1. 通过 DSH 的 `gesture_start` 首次启动 Helper，完成 Camera 与 PostEvent 授权。
2. 完成 [`V0 Validation Gate`](validation-gate.md) 的 E1–E7、Intel/Apple Silicon 与 TCC 重启恢复验证。
3. 方向门通过前不增加外部 deterministic 动作、DeepSeek 调用或 capability adapter。
4. 方向门通过后，任何 adapter 必须定义新的版本化公开契约，禁止依赖私有 IPC/PID/Swift 内部。

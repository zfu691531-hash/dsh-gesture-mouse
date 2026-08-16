# V0 Validation Gate

No external deterministic action, DeepSeek invocation, or capability adapter may be added until
this gate is completed and reviewed.

## E1-E7

| ID | Measurement | Exit target |
|---|---|---|
| E1 | Hand motion to pointer response | p90 under 80 ms on each supported platform |
| E2 | Stationary-hand pointer drift | under 3 px/s |
| E3 | False clicks during movement-only stress test | at most 1 in 10 minutes; target 0 |
| E4 | One Euro vs Kalman/EMA | selected filter has measured jitter/latency advantage |
| E5 | CPU and energy | Apple Silicon ≤15% single core; Intel ≤30% single core, or Intel excluded explicitly |
| E6 | Lighting, skin tone, hand shape, and partial occlusion | results recorded for at least 5 people; limitations documented |
| E7 | Random-target click accuracy | at least 90%, with timing recorded against mouse baseline |

## Platform matrix

- Apple Silicon: at least one supported macOS version and built-in camera.
- Intel: at least one supported macOS version, or a documented decision to exclude Intel.
- Camera denial, Accessibility/PostEvent denial, camera disconnect, and permission revocation.
- DSH restart, macOS logout/login, Helper crash, and abnormal DSH termination.

## TCC restart and recovery

Verify all of the following without deleting unrelated TCC state:

1. First `gesture_start` requests Camera and PostEvent access explicitly.
2. Denial leaves DSH usable and `gesture_status` explains the missing permission.
3. Granting permission after denial recovers after a documented restart sequence.
4. DSH restart does not start the camera when `autoStart:false`.
5. Plugin disposal and DSH shutdown turn off the camera indicator.
6. Revoking either permission while running fails closed and does not synthesize unintended input.

## Evidence required

- Hardware model, chip, macOS version, camera, configuration, and build SHA.
- Raw aggregate measurements without camera frames or hand joint logs.
- Pass/fail result for every row and reproduction notes for failures.
- A decision record naming supported hardware and known limits.

Passing build/tests alone does not pass this gate.

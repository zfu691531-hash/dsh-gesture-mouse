# Public Contract v1

This document defines the only supported integration surface for other DSH components.
The machine-readable version is exported as `PUBLIC_CONTRACT_VERSION` and returned by
`gesture_status.contractVersion`.

## Supported public surface

### Package root

- `name`, `inject`, `Config`, and `apply` implement the Cordis plugin lifecycle.
- `PUBLIC_CONTRACT_VERSION` is currently `1`.
- `cordis.patch.yml` is the installable DSH bundle patch.

No unlisted package subpath is public.

### DSH tools

- `gesture_status`: read lifecycle, authorization, state, aggregate performance, last trigger,
  route-plan, and limiter information.
- `gesture_start`: idempotently start the bundled Helper and request required macOS permissions.
- `gesture_stop`: idempotently stop the Helper and release the camera.
- `gesture_test_trigger`: test route configuration and safety gates without using the camera.

Tool names, required parameters, output field meanings, and fail-soft behavior are covered by
contract v1. New optional fields may be added compatibly. Removing or changing existing semantics
requires a new public contract version and a semver-major package release.

### Configuration

The public configuration fields are:

- `autoStart`
- `helperAppPath`
- `socketPath`
- `sensitivity`
- `cameraFPS`
- `minimumConfidence`
- `routes[]`: `gestureId`, `enabled`, `mode`, `action`, `promptTemplate`, `cooldownMs`,
  `dedupeWindowMs`, and `maxRunsPerMinute`

Safety minima are contractual: cooldown at least 10 seconds, dedupe at least 3 seconds, and no
more than 3 runs per minute. Routes remain disabled unless explicitly enabled.

## Explicitly private implementation

Other plugins and applications must not depend on or inspect:

- Unix socket paths or JSONL message shapes;
- token files, authentication handshakes, or Helper PID values;
- Swift classes, state names, Vision thresholds, bundle layout, or executable paths inferred from
  the package contents;
- `dist/` chunks or any package subpath not listed in `package.json.exports`;
- timing, ordering, or retry behavior of the private Helper IPC.

These details may change in any patch release. They are documented in the design file only for
maintainers and security review, not as a cross-plugin API.

## Future capability adapters

V0 exposes no capability adapter and performs no external deterministic or model action. A future
adapter can be considered only after the validation gate passes. It must use a separately named,
versioned public contract; it must not reuse the private Helper IPC, PID, socket, or Swift internals.

## Failure semantics

- Missing Helper, denied permissions, camera loss, or IPC disconnect must not prevent DSH startup.
- `gesture_stop` and plugin disposal must attempt to release the camera.
- Camera frames and hand joint observations never cross the Helper process boundary or reach logs.
- A failed or suppressed special gesture route never falls back to an implicit model call.

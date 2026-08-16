# Security Policy

## Supported versions

Security fixes are provided for the latest released minor version.

## Reporting a vulnerability

Please use GitHub private vulnerability reporting:

https://github.com/zfu691531-hash/dsh-gesture-mouse/security/advisories/new

Do not include camera frames, personal paths, tokens, or other sensitive data in a public issue.

## Security and privacy boundaries

- Camera frames and Vision joint observations remain inside the Swift Helper process.
- Frames and joint coordinates are not written to disk, logged, or sent through IPC.
- The plugin receives only state, aggregate statistics, errors, and named trigger metadata.
- The Helper requests Camera and Accessibility/PostEvent permissions only.
- Startup is explicit by default (`autoStart: false`).
- Special gesture routes are disabled by default and always rate limited and deduplicated.
- The IPC socket is mode `0600` and requires a per-launch random token.
- DSH shutdown stops the Helper; failure to stop is handled by terminating only the authenticated Helper PID.
- Other plugins must use the versioned public contract and must not depend on private IPC, PID, token, socket, bundle, or Swift implementation details.

## Failure degradation

- Camera denied or unavailable: no capture; DSH remains usable and reports the failure.
- PostEvent denied: recognition may run, but no synthetic mouse events are emitted.
- Helper crash/disconnect: tools remain registered and report disconnected state.
- DSH shutdown: the Helper and camera are stopped.

## Data deletion

Runtime socket and token files live under `~/.dsh/state/dsh-gesture-mouse/` and are removed
on normal shutdown. Users can delete that directory after stopping the Helper. Camera and
Accessibility grants must be revoked separately in macOS System Settings.

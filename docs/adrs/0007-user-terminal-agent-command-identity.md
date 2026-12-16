# ADR-0007: User-terminal Agent command identity

Updated: 2026-12-16

- Shared environment snapshot:
  `crates/licoup/src/platform/user_shell_environment.rs` captures the
  user's login-shell environment once per process (bounded, sentinel-framed,
  process-environment fallback) and every conversation-execution launch site
  starts from that snapshot before applying its own functional injections;
  executable discovery consults the snapshot PATH before the scan manifest for
  ordinary targets. Codex first checks the approved desktop-bundled runtime,
  then uses the snapshot PATH as its terminal-selected fallback. Candidate
  priority does not modify the inherited launch environment.

- 2026-09-28: The Codex desktop-bundle exception is implemented. A saved local
  manual binary path takes precedence; otherwise automatic selection checks
  the official ChatGPT bundle, the terminal PATH, supplementary manifest
  locations, and finally the prior automatic route cache.

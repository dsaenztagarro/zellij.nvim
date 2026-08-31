# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-08-31

First tagged release.

### Added

- `on_created` option on `new_pane`, `run`, and `edit`: receives the id of the pane Zellij just created (e.g. `terminal_3`), parsed from Zellij's output and dispatched on the main loop with `vim.schedule` (so it is safe to call editor APIs from it).
- `write_chars(pane_id, chars, opts?)` and `write(pane_id, bytes, opts?)`: write characters or raw bytes into an existing pane addressed by id (`zellij action write-chars|write --pane-id`), without moving focus. Both return the `vim.system` handle so callers can `:wait()` to order successive writes.

### Changed

- Split the monolithic `lua/zellij.lua` into focused modules under `lua/zellij/`: `config` (state and defaults), `command` (pure argv builders), `actions` (the `vim.system` layer), and `init` (public façade and user commands). The public table returned by `require('zellij')` is unchanged.

### Breaking Changes

- **Internal helpers are no longer exported.** `_new_pane_callback`, `ok_notify`, and `err_notify` were implementation details hanging off the public module; they are now private to `lua/zellij/actions.lua`. If you called them directly, use the public API instead: configure notifications through `setup({ notifications = ... })`, and read created pane ids through the new `on_created` option.
- **Plugin internals were relocated** from `lua/zellij.lua` to `lua/zellij/*.lua`. Code that `require`d an internal path directly must update. `require('zellij')` and every documented function (`setup`, `new_pane`, `run`, `edit`, `new_tab`, `get_config`) are unaffected.

[0.1.0]: https://github.com/dsaenztagarro/zellij.nvim/releases/tag/v0.1.0

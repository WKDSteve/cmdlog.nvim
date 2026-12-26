# Integrations

Third-party plugins cmdlog notices when installed, and does nothing without.

## which-key.nvim

If `which-key.nvim` is installed, cmdlog feeds the same specs used for
`opts.keymaps` entry-points through `wk.add()`, so they also show up in
which-key's own registry/tree view. It adds no other keys: the keymaps are
already set, with a `desc`, by `cmdlog.bindings.keymaps.register()`, and
`wk.add()` receives the same key and command a second time. No-op when
which-key is not installed.

- **Module:** [`cmdlog/integrations/which_key.lua`](../lua/cmdlog/integrations/which_key.lua)
- **Config:** `opts.keymaps` — see [configuration.md](configuration.md)

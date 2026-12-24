---@module 'cmdlog.bindings.autocmds'
--- Descriptive catalog of autocmds cmdlog registers. Registers nothing itself —
--- it exists so docs/BINDINGS.md (and `require("cmdlog.bindings").catalog()`)
--- have a single place to read from. The live autocmds are created in
--- `core/tracker.lua` (only when `track_commands` is on) and `core/store.lua`
--- (with the first change it holds back), not here, so keep this list in sync
--- with those modules by hand.

local M = {}

---@type {events: string[], scope: string, desc: string}[]
M.catalog = {
  {
    events = { "CmdlineLeave" },
    scope = "augroup cmdlog_tracker (cleared on every setup)",
    desc = "Record every executed ':' command into project history, usage stats and the error log. "
      .. "Registered by cmdlog.core.tracker only when `track_commands` is true; the write itself is "
      .. "deferred with vim.schedule and collected before it is written (cmdlog_store).",
  },
  {
    events = { "VimLeavePre", "FocusLost", "VimSuspend" },
    scope = "augroup cmdlog_store (created with the first tracked change)",
    desc = "Write the tracking data that is still held back.",
  },
}

return M

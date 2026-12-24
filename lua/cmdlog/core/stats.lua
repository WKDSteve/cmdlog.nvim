---@module 'cmdlog.core.stats'
--- Tracks usage frequency and last-used timestamp per command, fed by
--- core/tracker.lua on every ':' command. Backs `:Cmdlog stats`.
local config = require("cmdlog.config")
local store = require("cmdlog.core.store")

local M = {}

---@type table<string, { count: integer, last_used: integer }>|nil
local cache = nil

-- Generous headroom over any real command-history size; a corrupt or
-- hand-edited stats.json with more entries than this is rejected outright,
-- not silently truncated. `M.record` makes room for a new command, so a file
-- this module wrote never exceeds it.
local MAX_ENTRIES = 20000

---@internal
--- A persisted stats.json is untrusted input (SEC-33): decoding as valid
--- JSON only means the file was well-formed, not that each entry has the
--- shape this module wrote -- `count`/`last_used` reach a `table.sort`
--- comparator and `os.date` below, and a JSON `null` decodes to a still-
--- truthy `vim.NIL`, not Lua `nil`. Rejects the whole load on the first bad
--- entry rather than trying to salvage individual ones.
---
--- Passed to `store.load_json` as its `validate` (ERR-11): a shape-invalid
--- file is well-formed JSON, so `json_decode` alone never flags it, and
--- without this hooked into the same backup path as a decode failure,
--- `M.record`'s next load-modify-save would silently overwrite it with a
--- near-empty file, no backup, no trace it was ever anything else.
---@param data any
---@return boolean ok
local function is_valid(data)
  if type(data) ~= "table" then return false end
  local n = 0
  for cmd, entry in pairs(data) do
    n = n + 1
    if n > MAX_ENTRIES then return false end
    if type(cmd) ~= "string" then return false end
    if type(entry) ~= "table" then return false end
    if type(entry.count) ~= "number" then return false end
    if type(entry.last_used) ~= "number" then return false end
  end
  return true
end

---@internal
---@return table<string, { count: integer, last_used: integer }>
local function load()
  if cache then return cache end
  cache = store.load_json(config.options.stats_path, {}, is_valid)
  return cache
end

---@internal
--- Drop the least recently used commands until one more fits.
---@param data table<string, { count: integer, last_used: integer }>
local function make_room(data)
  local excess = vim.tbl_count(data) - MAX_ENTRIES + 1
  if excess <= 0 then return end
  local cmds = vim.tbl_keys(data)
  table.sort(cmds, function(a, b)
    return data[a].last_used < data[b].last_used
  end)
  for i = 1, excess do
    data[cmds[i]] = nil
  end
end

--- Record one execution of `cmd`, bumping its count and last_used timestamp.
---@param cmd string
function M.record(cmd)
  if not cmd or cmd == "" then return end

  local data = load()
  if not data[cmd] then make_room(data) end
  local entry = data[cmd] or { count = 0, last_used = 0 }
  entry.count = entry.count + 1
  entry.last_used = os.time()
  data[cmd] = entry

  cache = data
  store.save_json(config.options.stats_path, data)
end

--- Return commands sorted by usage count (descending, ties broken by
--- most-recently-used first).
---@return string[]
function M.by_frequency()
  local data = load()
  local cmds = vim.tbl_keys(data)
  table.sort(cmds, function(a, b)
    if data[a].count ~= data[b].count then return data[a].count > data[b].count end
    return data[a].last_used > data[b].last_used
  end)
  return cmds
end

--- Human-readable "used N times, last used <date>" label for a command.
---@param cmd string
---@return string|nil
function M.describe(cmd)
  local entry = load()[cmd]
  if not entry then return nil end
  return ("used %dx, last %s"):format(entry.count, os.date("%Y-%m-%d %H:%M", entry.last_used))
end

return M

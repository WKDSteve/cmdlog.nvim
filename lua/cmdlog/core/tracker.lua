---@module 'cmdlog.core.tracker'
--- Single CmdlineLeave autocmd feeding project_history, stats and errors.
--- Kept in one place so every consumer observes exactly the same set of
--- executed ':' commands instead of each registering its own autocmd.
local config = require("cmdlog.config")
local project_history = require("cmdlog.core.project_history")
local stats = require("cmdlog.core.stats")
local errors = require("cmdlog.core.errors")
local autocmd = require("lib.nvim.bindings.autocmd")

local M = {}

local augroup = nil

--- Whether `cmd` matches any of `redact_patterns` and must therefore never
--- reach project history, stats or the error log. See DEFAULTS.lua for why
--- this exists: those stores are plaintext JSON under stdpath("data").
---
--- Each pattern is tried on the command as typed and on its lower-case form:
--- secrets sit in environment variables more often than not, and
--- `:!GITHUB_TOKEN=… gh …` does not contain "token".
---@internal
---@param cmd string
---@return boolean
local function is_redacted(cmd)
  local patterns = config.options.redact_patterns
  -- `false` is the documented, deliberate way to disable redaction
  -- (DEFAULTS.lua); any other non-table value is a config mistake, not an
  -- opt-out, and SEC-45 says over-redaction is the safe failure mode for a
  -- mistake here -- the consequence of guessing wrong the other way is a
  -- secret written to the plaintext stores under stdpath("data").
  if patterns == false then return false end
  if type(patterns) ~= "table" then return true end

  local lowered = cmd:lower()
  for _, pattern in ipairs(patterns) do
    local ok, matched = pcall(function()
      return cmd:find(pattern) or lowered:find(pattern)
    end)
    -- Same reasoning per-pattern: a malformed entry that cannot be
    -- evaluated must not be read as "no match".
    if not ok or matched then return true end
  end

  return false
end

--- Start tracking ':' commands. Safe to call multiple times (re-creates
--- the augroup, clearing any previous autocmd). With `track_commands = false`
--- it only clears, so a later `setup()` can switch tracking off.
---@return nil
function M.setup()
  augroup = autocmd.group("cmdlog_tracker", true)

  if not config.options.track_commands then return end

  autocmd.create("CmdlineLeave", function()
    if vim.fn.getcmdtype() ~= ":" then return end
    -- `v:event`, not the callback's args: a CmdlineLeave autocmd gets no `data`.
    if vim.v.event.abort then return end

    local cmd = vim.fn.getcmdline()
    if not cmd or cmd == "" then return end
    if is_redacted(cmd) then return end

    local errmsg_before = vim.v.errmsg
    -- A flagged command loses its flag when it runs through. v:errmsg cannot
    -- tell that apart from the same error once more unless it starts empty, so
    -- it is emptied for flagged commands only, and put back afterwards.
    local flagged = errors.is_known_bad(cmd) and not cmd:find("errmsg", 1, true)
    if flagged then vim.api.nvim_set_vvar("errmsg", "") end

    -- Deferred: project_history.record()/stats.record() each do a
    -- synchronous JSON-encode + disk write (see core/store.lua), and
    -- project_history.record() may also resolve the Git root (cached,
    -- but still a potential subprocess spawn on a cache miss). None of
    -- that needs to finish before CmdlineLeave returns control to the
    -- editor, so it's pushed onto the next event-loop tick instead of
    -- running inline on every ':' command.
    vim.schedule(function()
      project_history.record(cmd)
      stats.record(cmd)

      local errmsg = vim.v.errmsg
      if errmsg ~= "" and (flagged or errmsg ~= errmsg_before) then
        errors.record(cmd, errmsg)
      elseif flagged then
        errors.clear(cmd)
        vim.api.nvim_set_vvar("errmsg", errmsg_before)
      end
    end)
  end, {
    group = augroup,
    desc = "Record every executed ':' command into history, stats and errors",
  })
end

return M

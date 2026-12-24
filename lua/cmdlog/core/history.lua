---@module 'cmdlog.core.history'
--- Reads and mutates Neovim's built-in `:` command-line history.

local M = {}

--- Fetch raw Neovim command-line history
---
--- Read entry by entry with `histget()`: the output of `:history` is made for
--- the screen and shortens every entry wider than 'columns' to `abc...xyz`,
--- which a picker would then insert, favorite and fail to delete.
--- @return string[] Raw history (oldest to newest)
function M.get_command_history()
  local newest_first = {}

  -- negative index: the position counted from the newest entry; "" past the oldest
  for i = 1, vim.o.history do
    local cmd = vim.fn.histget(":", -i)
    if cmd == "" then break end
    newest_first[#newest_first + 1] = cmd
  end

  local entries = {}
  for i = #newest_first, 1, -1 do
    entries[#entries + 1] = newest_first[i]
  end

  return entries
end

--- Fetch Neovim command-line history entries that are Lua-mode commands:
--- `:lua ...`, `:lua= ...` and `:= ...` (the expression register / `:lua=`
--- shorthand). Plain `:lua` invocations already live in the regular `:`
--- history; this is a filtered view for quickly finding just those.
--- @return string[] Lua-mode entries (oldest to newest)
function M.get_lua_history()
  local entries = {}
  for _, cmd in ipairs(M.get_command_history()) do
    if cmd:match("^lua!?%s") or cmd:match("^lua!?=") or cmd:match("^=") then
      table.insert(entries, cmd)
    end
  end
  return entries
end

--- Deletes every entry matching `cmd` from Neovim's `:` command-line history.
--- Uses `histdel()`, which affects only the in-memory (and, on exit, shada-persisted)
--- history — nothing on disk is touched directly.
---@param cmd string
---@return boolean ok
function M.delete_entry(cmd)
  local pattern = "^" .. vim.fn.escape(cmd, "\\/.*$^~[]") .. "$"
  local ok, result = pcall(vim.fn.histdel, ":", pattern)
  return ok and result == 1
end

return M

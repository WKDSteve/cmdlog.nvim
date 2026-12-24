-- TESTS/tracker_known_bad_spec.lua — a command is flagged while it failed the last time it ran:
-- a successful run takes the flag away, a failing one (the same message as before too) keeps it.

return function(H)
  local config = require("cmdlog.config")
  local tracker = require("cmdlog.core.tracker")
  local errors = require("cmdlog.core.errors")

  local saved = {}
  local dir = vim.fn.tempname() .. "-cmdlog-known-bad"
  for _, key in ipairs({ "errors_path", "stats_path", "project_history_path" }) do
    saved[key] = config.options[key]
    config.options[key] = dir .. "/" .. key .. ".json"
  end
  saved.track = config.options.track_commands
  config.options.track_commands = true
  tracker.setup()

  local cmd = "call CmdlogSpecMaybe()"
  -- typed for real: the tracker listens to the command line, not to vim.cmd()
  local function run()
    local keys = vim.api.nvim_replace_termcodes(":" .. cmd .. "<CR>", true, false, true)
    pcall(vim.api.nvim_feedkeys, keys, "x", false)
    -- the tracker looks at the outcome on the next tick
    local looked = false
    vim.schedule(function()
      looked = true
    end)
    vim.wait(1000, function()
      return looked
    end, 5)
  end

  run()
  H.eq(errors.is_known_bad(cmd), true, "failed: flagged")
  run()
  H.eq(errors.is_known_bad(cmd), true, "failed again with the same message: still flagged")

  vim.cmd("function! CmdlogSpecMaybe()\nendfunction")
  run()
  H.eq(errors.is_known_bad(cmd), false, "ran through: not flagged any more")

  vim.cmd("delfunction CmdlogSpecMaybe")
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_tracker")
  require("cmdlog.core.store").flush_all()
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_store")
  config.options.track_commands = saved.track
  for _, key in ipairs({ "errors_path", "stats_path", "project_history_path" }) do
    config.options[key] = saved[key]
  end
  vim.fn.delete(dir, "rf")
end

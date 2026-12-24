-- TESTS/tracker_setup_spec.lua — `setup({ track_commands = false })` after a setup that tracked
-- stops the recording.

return function(H)
  local config = require("cmdlog.config")
  local tracker = require("cmdlog.core.tracker")
  local saved = config.options.track_commands

  local function count()
    local ok, found = pcall(vim.api.nvim_get_autocmds, { group = "cmdlog_tracker" })
    return ok and #found or 0
  end

  config.options.track_commands = true
  tracker.setup()
  H.eq(count(), 1, "tracking")

  require("cmdlog").setup({ track_commands = false })
  H.eq(count(), 0, "switched off: nothing listens any more")

  config.options.track_commands = saved
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_tracker")
  pcall(vim.api.nvim_del_user_command, "Cmdlog")
end

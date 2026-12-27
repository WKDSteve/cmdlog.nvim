-- TESTS/delete_shell_failure_spec.lua — deleting in the combined picker: when the shell history
-- file cannot be rewritten, deleting from Neovim's history must not hide that.

return function(H)
  local history = require("cmdlog.core.history")
  local shell = require("cmdlog.core.shell")
  local favorites = require("cmdlog.core.favorites")
  local picker_utils = require("cmdlog.ui.picker_utils")

  local saved = {
    delete = shell.delete_entry,
    raw = shell.get_shell_history,
    load = favorites.load,
    open = picker_utils.open_picker,
    mappings = package.loaded["cmdlog.ui.mappings"],
    notify = vim.notify,
  }
  local answer
  shell.delete_entry = function(_, _, on_done)
    on_done(false, answer)
  end
  shell.get_shell_history = function()
    return {}
  end
  favorites.load = function()
    return {}
  end
  picker_utils.open_picker = function() end
  local delete
  package.loaded["cmdlog.ui.mappings"] = function(_, delete_fn)
    delete = delete_fn
    return function() end
  end
  local messages = {}
  vim.notify = function(msg)
    messages[#messages + 1] = tostring(msg)
  end
  require("cmdlog.ui.history_sources").all({ unique = true, title = "t" })()

  local function run(err)
    answer = err
    messages = {}
    local cmd = "let g:cmdlog_delete_shell_failure = 1"
    vim.fn.histadd(":", cmd)
    delete(cmd, function() end, {})
    history.delete_entry(cmd)
    vim.wait(200, function()
      return #messages > 0
    end)
    return table.concat(messages, "\n")
  end

  H.ok(
    run("Vim:E482: Can't open file for writing"):find("E482", 1, true) ~= nil,
    "a failed rewrite is reported"
  )
  H.eq(run("not found in x"), "", "an entry that is not in the file is no failure")
  H.eq(run("no shell history file detected"), "", "no shell history at all is no failure")

  shell.delete_entry = saved.delete
  shell.get_shell_history = saved.raw
  favorites.load = saved.load
  picker_utils.open_picker = saved.open
  package.loaded["cmdlog.ui.mappings"] = saved.mappings
  vim.notify = saved.notify
end

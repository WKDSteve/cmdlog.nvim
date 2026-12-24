-- TESTS/delete_cancel_spec.lua — deleting in the combined picker: "No" to the question about the
-- shell history file keeps the entry everywhere, Neovim's history included.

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
  }
  local answer
  shell.delete_entry = function(_, _, on_done)
    on_done(answer[1], answer[2])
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
  require("cmdlog.ui.history_sources").all({ unique = true, title = "t" })()

  local cmd = "let g:cmdlog_delete_cancel = 1"
  local function run(shell_answer)
    answer = shell_answer
    vim.fn.histadd(":", cmd)
    local result
    delete(cmd, function(ok, err)
      result = { ok = ok, err = err }
    end, {})
    local kept = vim.tbl_contains(history.get_command_history(), cmd)
    history.delete_entry(cmd)
    return result, kept
  end

  local result, kept = run({ false, "cancelled" })
  H.eq(kept, true, "cancelled: still in Neovim's history")
  H.eq(result.ok, false, "cancelled: nothing was deleted")
  H.eq(result.err, "cancelled", "cancelled: reported as the user's answer")

  result, kept = run({ false, "not found in x" })
  H.eq(kept, false, "not in the shell file: deleted from Neovim's history")
  H.eq(result.ok, true)

  result, kept = run({ true })
  H.eq(kept, false, "confirmed: deleted from both")
  H.eq(result.ok, true)

  shell.delete_entry = saved.delete
  shell.get_shell_history = saved.raw
  favorites.load = saved.load
  picker_utils.open_picker = saved.open
  package.loaded["cmdlog.ui.mappings"] = saved.mappings
end

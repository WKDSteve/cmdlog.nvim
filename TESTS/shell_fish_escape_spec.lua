-- TESTS/shell_fish_escape_spec.lua — fish_history escapes exactly two things in a command: a
-- backslash as `\\` and a line break as `\n`. Quotes stay as they are.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  local file = vim.fn.tempname() .. "-fish_history"
  -- as fish writes `echo "C:\tmp"` and `printf 'a\n'`
  vim.fn.writefile({
    [[- cmd: echo "C:\\tmp"]],
    "  when: 1",
    [[- cmd: printf 'a\\n']],
    "  when: 2",
  }, file)
  config.options.shell_history_path = file
  vim.env.SHELL = "/usr/bin/fish"

  H.eq(
    table.concat(shell.get_shell_history(), "|"),
    [[echo "C:\tmp"|printf 'a\n']],
    "the command as it was typed, quotes in it or not"
  )

  local done
  shell.delete_entry([[echo "C:\tmp"]], { skip_confirm = true }, function(ok)
    done = ok
  end)
  H.eq(done, true, "and found again for deletion")
  H.eq(
    table.concat(vim.fn.readfile(file), "|"),
    [[- cmd: printf 'a\\n'|  when: 2]],
    "only its entry is gone"
  )

  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(file)
end

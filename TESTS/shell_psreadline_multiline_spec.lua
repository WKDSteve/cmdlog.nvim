-- TESTS/shell_psreadline_multiline_spec.lua — PSReadLine writes a multi-line command as several
-- lines, each but the last ending in a backtick. Deleting a command must neither take lines out
-- of another one nor leave the rest of its own behind.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  local dir = vim.fn.tempname() .. "-psreadline"
  vim.fn.mkdir(dir, "p")
  local file = dir .. "/ConsoleHost_history.txt"
  local lines = { "if ($a) {`", "  ls`", "}", "}", "gci" }
  vim.env.SHELL = "pwsh"
  config.options.shell_history_path = file

  local function delete(cmd)
    local done
    shell.delete_entry(cmd, { skip_confirm = true }, function(ok)
      done = ok
    end)
    return done, table.concat(vim.fn.readfile(file), "|")
  end

  vim.fn.writefile(lines, file)
  H.eq(
    table.concat(shell.get_shell_history(), "|"),
    "if ($a) {`\n  ls`\n}|}|gci",
    "one entry per command"
  )

  local done, left = delete("}")
  H.eq(done, true, "a command of its own is deleted")
  H.eq(left, "if ($a) {`|  ls`|}|gci", "the closing brace of the block stays")

  vim.fn.writefile(lines, file)
  done = delete("if ($a) {`")
  H.eq(done, false, "the first line alone names no command")

  done, left = delete("if ($a) {`\n  ls`\n}")
  H.eq(done, true, "a multi-line command is deleted")
  H.eq(left, "}|gci", "with all of its lines")

  -- the same without SHELL, the file told by its name (the usual case on Windows)
  vim.env.SHELL = nil
  vim.fn.writefile(lines, file)
  left = select(2, delete("}"))
  H.eq(left, "if ($a) {`|  ls`|}|gci", "known by the file name alone")

  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(dir, "rf")
end

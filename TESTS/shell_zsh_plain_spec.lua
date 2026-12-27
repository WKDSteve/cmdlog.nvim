-- TESTS/shell_zsh_plain_spec.lua — zsh writes one command per line unless EXTENDED_HISTORY is set
-- (it is off by default): no `: <time>:<duration>;` prefix, and a `;` is part of the command.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  local file = vim.fn.tempname() .. "-zsh_history"
  vim.fn.writefile({ "git status", "cd /tmp; ls", "for i in 1; do\\", "echo $i; done" }, file)
  config.options.shell_history_path = file
  vim.env.SHELL = "/bin/zsh"

  H.eq(
    table.concat(shell.get_shell_history(), "|"),
    "git status|cd /tmp; ls|for i in 1; do\\\necho $i; done",
    "every command, whole; the rest of a multi-line one is no command of its own"
  )

  local done
  shell.delete_entry("cd /tmp; ls", { skip_confirm = true }, function(ok)
    done = ok
  end)
  H.eq(done, true, "a command holding ';' is found for deletion")
  H.eq(
    table.concat(vim.fn.readfile(file), "|"),
    "git status|for i in 1; do\\|echo $i; done",
    "only its line is gone"
  )

  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(file)
end

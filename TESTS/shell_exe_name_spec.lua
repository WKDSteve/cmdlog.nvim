-- TESTS/shell_exe_name_spec.lua — on Windows `SHELL` names the executable with its `.exe`
-- (Git Bash: `...\usr\bin\bash.exe`); it is that shell, not an unknown one.

return function(H)
  local shell = require("cmdlog.core.shell")
  local saved = vim.env.SHELL

  for env, want in pairs({
    ["C:\\Program Files\\Git\\usr\\bin\\bash.exe"] = "bash",
    ["C:\\Program Files\\PowerShell\\7\\pwsh.EXE"] = "powershell",
    ["/usr/bin/zsh.exe"] = "zsh",
  }) do
    vim.env.SHELL = env
    H.eq(shell.get_shell_name(), want, env)
  end

  vim.env.SHELL = saved
end

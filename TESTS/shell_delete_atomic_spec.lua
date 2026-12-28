-- TESTS/shell_delete_atomic_spec.lua -- deleting from the shell history replaces the file, it does not cut and
-- refill it: a write that breaks off would leave a short history.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local uv = vim.uv or vim.loop
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  local file = vim.fn.tempname() .. "-bash_history"
  vim.fn.writefile({ "git status", "make", "ls" }, file)
  config.options.shell_history_path = file
  vim.env.SHELL = "/bin/bash"
  local before = uv.fs_stat(file)

  local done
  shell.delete_entry("make", { skip_confirm = true }, function(ok)
    done = ok
  end)

  H.eq(done, true, "the line is deleted")
  H.eq(
    table.concat(vim.fn.readfile(file, "b"), "|"),
    "git status|ls|",
    "the other lines, byte for byte"
  )
  H.ok(uv.fs_stat(file).ino ~= before.ino, "a new file took its place")
  H.eq(uv.fs_stat(file).mode, before.mode, "with the rights of the old one")
  H.eq(#vim.fn.glob(file .. ".*", true, true), 0, "no temp file is left")

  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(file)
end

-- TESTS/shell_zsh_meta_spec.lua -- zsh stores the bytes 0x83-0xA2 as 0x83 plus the byte xor 32: a command is
-- shown and found as it was typed, and the file keeps its bytes.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  -- "ă" is C4 83 and "€" is E2 82 AC: zsh writes the 83 as 83 A3, the 82 stays
  local metafied = "echo \196\131\163"
  local plain = "echo \196\131"
  -- not zsh's form (a raw 0x9C, as in "Ü" written by another program): stays as it is
  local foreign = "echo \195\156"

  for _, stamp in ipairs({ "", ": 1700000000:0;" }) do
    local file = vim.fn.tempname() .. "-zsh_history"
    vim.fn.writefile({ stamp .. metafied, stamp .. foreign, stamp .. "ls" }, file)
    config.options.shell_history_path = file
    vim.env.SHELL = "/bin/zsh"

    H.eq(
      table.concat(shell.get_shell_history(), "|"),
      table.concat({ plain, foreign, "ls" }, "|"),
      "as typed"
    )

    local done
    shell.delete_entry("ls", { skip_confirm = true }, function(ok)
      done = ok
    end)
    H.eq(done, true, "another command is deleted")
    H.eq(
      table.concat(vim.fn.readfile(file, "b"), "|"),
      table.concat({ stamp .. metafied, stamp .. foreign, "" }, "|"),
      "the rest keeps its bytes"
    )

    shell.delete_entry(plain, { skip_confirm = true }, function(ok)
      done = ok
    end)
    H.eq(
      table.concat(vim.fn.readfile(file, "b"), "|"),
      stamp .. foreign .. "|",
      "found by what is shown"
    )
    vim.fn.delete(file)
  end

  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
end

-- TESTS/shell_multiline_identity_spec.lua — multi-line commands that share their first line are
-- entries of their own: each is listed whole, and deleting one leaves the others in the file.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local saved = { path = config.options.shell_history_path, shell = vim.env.SHELL }

  local dir = vim.fn.tempname() .. "-identity"
  vim.fn.mkdir(dir, "p")

  local cases = {
    {
      name = "PSReadLine",
      shell = "pwsh",
      file = "ConsoleHost_history.txt",
      entries = {
        { "if ($a) {`", "  ls`", "}" },
        { "if ($a) {`", "  rm x`", "}" },
        { "if ($a) {`", "  ls`", "  pwd`", "}" },
      },
    },
    {
      name = "zsh",
      shell = "zsh",
      file = ".zsh_history",
      entries = {
        { "for f in *; do \\", "  echo $f; done" },
        { "for f in *; do \\", "  rm $f; done" },
        { "for f in *; do \\" },
      },
    },
    {
      name = "zsh, extended",
      shell = "zsh",
      file = ".zsh_history_extended",
      stamp = ": 1700000000:0;",
      entries = {
        { "for f in *; do \\", "  echo $f; done" },
        { "for f in *; do \\", "  rm $f; done" },
      },
    },
  }

  for _, case in ipairs(cases) do
    vim.env.SHELL = case.shell
    config.options.shell_history_path = dir .. "/" .. case.file

    local function raw(skip)
      local lines = {}
      for i, entry in ipairs(case.entries) do
        if i ~= skip then
          for j, line in ipairs(entry) do
            lines[#lines + 1] = (j == 1 and case.stamp or "") .. line
          end
        end
      end
      return lines
    end

    local want = {}
    for i, entry in ipairs(case.entries) do
      want[i] = table.concat(entry, "\n")
    end

    vim.fn.writefile(raw(), config.options.shell_history_path)
    H.eq(
      vim.inspect(shell.get_shell_history()),
      vim.inspect(want),
      case.name .. ": every entry is listed whole"
    )

    for i, cmd in ipairs(want) do
      vim.fn.writefile(raw(), config.options.shell_history_path)
      local done
      shell.delete_entry(cmd, { skip_confirm = true }, function(ok)
        done = ok
      end)
      H.eq(done, true, ("%s: entry %d is deleted"):format(case.name, i))
      H.eq(
        table.concat(vim.fn.readfile(config.options.shell_history_path), "|"),
        table.concat(raw(i), "|"),
        ("%s: entry %d alone is gone"):format(case.name, i)
      )
    end
  end

  -- fzf-lua takes one line per row: such an entry is one row there too, and comes back whole
  local picker_utils = require("cmdlog.ui.picker_utils")
  local previous = { picker = config.options.picker, fzf = package.loaded["fzf-lua"] }
  local rows, pick
  package.loaded["fzf-lua"] = {
    fzf_exec = function(entries, opts)
      rows = entries
      pick = opts.actions.default
    end,
  }
  local feed, fed = picker_utils.feed_cmdline, nil
  picker_utils.feed_cmdline = function(cmd)
    fed = cmd
  end
  config.options.picker = "fzf"
  local value = "if ($a) {`\n  ls`\n}"
  picker_utils.open_picker({ value }, {}, {})
  H.ok(not rows[1]:find("\n", 1, true), "fzf: the row is one line")
  pick({ rows[1] })
  H.eq(fed, value, "fzf: selecting the row recalls the whole entry")

  picker_utils.feed_cmdline = feed
  package.loaded["fzf-lua"] = previous.fzf
  config.options.picker = previous.picker
  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(dir, "rf")
end

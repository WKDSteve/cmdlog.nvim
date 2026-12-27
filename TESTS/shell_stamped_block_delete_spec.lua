-- TESTS/shell_stamped_block_delete_spec.lua — a history with date lines (bash, ksh, csh) can hold a
-- command of several lines below one date, listed line by line. Deleting such a line ("fi") must not
-- take every line that reads the same out of those commands.

return function(H)
  local config = require("cmdlog.config")
  local shell = require("cmdlog.core.shell")
  local history = require("cmdlog.core.history")
  local favorites = require("cmdlog.core.favorites")
  local picker_utils = require("cmdlog.ui.picker_utils")
  local confirm = require("cmdlog.ui.confirm")

  local saved = {
    path = config.options.shell_history_path,
    shell = vim.env.SHELL,
    ask = confirm.ask,
    load = favorites.load,
    open = picker_utils.open_picker,
    mappings = package.loaded["cmdlog.ui.mappings"],
    notify = vim.notify,
  }

  local dir = vim.fn.tempname() .. "-stamped"
  vim.fn.mkdir(dir, "p")
  local file = dir .. "/.bash_history"
  config.options.shell_history_path = file

  local loop = {
    "#100",
    "for f in a b; do",
    "  if a; then",
    "fi",
    "  if b; then",
    "fi",
    "done",
    "#200",
    "while c; do",
    "done",
  }

  local function joined(...)
    local lines = {}
    for _, part in ipairs({ ... }) do
      vim.list_extend(lines, part)
    end
    return lines
  end

  local function delete(lines, cmd, opts)
    vim.fn.writefile(lines, file)
    local result
    shell.delete_entry(cmd, opts or { skip_confirm = true }, function(ok, err)
      result = { ok = ok, err = err }
    end)
    return result, table.concat(vim.fn.readfile(file), "|")
  end

  local function text(lines)
    return table.concat(lines, "|")
  end

  for _, name in ipairs({ "bash", "ksh", "csh" }) do
    vim.env.SHELL = name

    for _, cmd in ipairs({ "fi", "done" }) do
      local result, left = delete(loop, cmd)
      H.eq(result.ok, false, name .. ": " .. cmd .. " inside blocks only is refused")
      H.ok(
        tostring(result.err):find("not deleted from", 1, true) ~= nil,
        name .. ": the refusal of " .. cmd .. " says so"
      )
      H.eq(left, text(loop), name .. ": " .. cmd .. " leaves the file as it was")
    end

    -- the same line alone below a date, between two dates and at the end of the file
    local lines = joined({ "#1", "fi" }, loop, { "#300", "fi" })
    local result, left = delete(lines, "fi")
    H.eq(result.ok, true, name .. ": the entries which are just fi are deleted")
    H.eq(left, text(loop), name .. ": and only they, each with its date")
    H.ok(
      tostring(result.err):find("2 matching line(s) left", 1, true) ~= nil,
      name .. ": the number of lines left is named"
    )
  end
  vim.env.SHELL = "bash"

  local result, left = delete({ "fi", "ls", "fi" }, "fi")
  H.eq(left, "ls", "without date lines every match goes")
  H.eq(result.err, nil, "without date lines there is nothing to note")

  result, left = delete(joined({ "fi", "ls", "fi" }, loop), "fi")
  H.eq(left, text(joined({ "ls" }, loop)), "lines above the first date are entries of their own")
  H.eq(result.ok, true, "and are deleted")

  -- the question says what stays; a refusal asks nothing
  local question
  confirm.ask = function(opts)
    question = opts.question
    opts.on_answer(true)
  end
  delete(joined(loop, { "#300", "fi" }), "fi", {})
  H.ok(
    tostring(question):find("Delete 1 occurrence(s)", 1, true) ~= nil
      and tostring(question):find("2 more stay", 1, true) ~= nil,
    "the question names both numbers"
  )
  question = nil
  delete(loop, "fi", {})
  H.eq(question, nil, "nothing to delete, no question")
  confirm.ask = saved.ask

  -- through the pickers: the shell one and the combined one, which also deletes from Neovim
  favorites.load = function()
    return {}
  end
  picker_utils.open_picker = function() end
  local delete_fn
  package.loaded["cmdlog.ui.mappings"] = function(_, fn)
    delete_fn = fn
    return function() end
  end
  local messages = {}
  vim.notify = function(msg)
    messages[#messages + 1] = tostring(msg)
  end
  local sources = require("cmdlog.ui.history_sources")

  local function through(cmd, lines, in_nvim)
    vim.fn.writefile(lines, file)
    vim.fn.histdel(":")
    if in_nvim then vim.fn.histadd(":", cmd) end
    messages = {}
    local got
    delete_fn(cmd, function(ok, err)
      got = { ok = ok, err = err }
    end, { skip_confirm = true })
    vim.wait(200, function()
      return #messages > 0
    end)
    return got, table.concat(messages, "\n")
  end

  local pickers = {
    shell = function()
      sources.single({ source = "shell", unique = false, title = "t" })()
    end,
    all = function()
      sources.all({ unique = true, title = "t" })()
    end,
  }
  local mixed = joined(loop, { "#300", "fi" })
  for name, open in pairs(pickers) do
    open()
    local got, said = through("fi", mixed, false)
    H.eq(got.ok, true, name .. " picker: a partial delete is a success")
    H.ok(said:find("2 matching line(s) left", 1, true) ~= nil, name .. " picker: and says the rest")

    got = through("fi", loop, false)
    H.eq(got.ok, false, name .. " picker: a refusal is no success")
    H.ok(
      tostring(got.err):find("not deleted from", 1, true) ~= nil,
      name .. " picker: the refusal reaches the caller"
    )
  end

  -- the combined picker still holds the last open(); make sure it is the combined one
  pickers.all()
  local got, said = through("fi", loop, true)
  H.eq(got.ok, true, "all picker: the Neovim entry is deleted")
  H.ok(
    said:find("Neovim's history only", 1, true) ~= nil
      and said:find("not deleted from", 1, true) ~= nil,
    "all picker: and the shell history is reported unchanged"
  )
  H.ok(
    not vim.tbl_contains(history.get_command_history(), "fi"),
    "all picker: it is gone from Neovim"
  )
  H.eq(text(vim.fn.readfile(file)), text(loop), "all picker: the file is as it was")

  favorites.load = saved.load
  picker_utils.open_picker = saved.open
  package.loaded["cmdlog.ui.mappings"] = saved.mappings
  vim.notify = saved.notify
  config.options.shell_history_path = saved.path
  vim.env.SHELL = saved.shell
  vim.fn.delete(dir, "rf")
end

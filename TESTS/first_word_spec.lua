-- TESTS/first_word_spec.lua — a path typed with a blank must not be cut to its first word.
--
-- `:Cmdlog export my favs.json` must not write (and so overwrite) a file "my". Driven through the real `:Cmdlog`
-- command; the favorites module and the risky test are recorders, so nothing is read or written.

return function(H)
  local calls = {} ---@type string[]
  local function record(op)
    return function(a)
      calls[#calls + 1] = op .. "|" .. tostring(a)
    end
  end

  local stubs = {
    ["cmdlog.core.favorites"] = { export = record("export"), import = record("import") },
    ["cmdlog.ui.risky_test"] = { report = record("risky") },
  }
  local registry = "cmdlog.bindings.usrcmds"
  local saved = {}
  for module, stub in pairs(stubs) do
    saved[module] = package.loaded[module]
    package.loaded[module] = stub
  end
  saved[registry] = package.loaded[registry]
  package.loaded[registry] = nil

  local notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function() end

  local ok, err = pcall(function()
    require(registry).register()

    ---@param cmd string
    ---@return string
    local function run(cmd)
      calls = {}
      -- A refusal may surface as an error of the command; the recorded calls are the verdict.
      pcall(vim.cmd, cmd)
      vim.wait(20)
      return table.concat(calls, " ; ")
    end

    H.eq(run("Cmdlog export favs.json"), "export|favs.json", "control: one word")
    H.eq(run("Cmdlog export my favs.json"), "export|my favs.json", "export: the whole path")
    H.eq(run("Cmdlog import my favs.json"), "import|my favs.json", "import: the whole path")
    H.eq(
      run("Cmdlog risky test git reset --hard"),
      "risky|git reset --hard",
      "a command line stays free text"
    )

    -- A route without an argument takes no word; a picker would fail on the missing UI if it ran.
    for _, cmd in ipairs({ "Cmdlog favorites now", "Cmdlog stats now" }) do
      local ran = false
      local module = "cmdlog.ui."
        .. (cmd:match("favorites") and "favorites" or "stats")
        .. "_picker"
      local before = package.loaded[module]
      package.loaded[module] = setmetatable({}, {
        __index = function()
          return function()
            ran = true
          end
        end,
      })
      run(cmd)
      package.loaded[module] = before
      H.ok(not ran, "surplus: nothing runs for " .. cmd)
    end
  end)

  vim.notify = notify
  for module in pairs(stubs) do
    package.loaded[module] = saved[module]
  end
  package.loaded[registry] = saved[registry]
  pcall(vim.api.nvim_del_user_command, "Cmdlog")
  H.ok(ok, tostring(err))
end

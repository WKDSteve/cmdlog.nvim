-- TESTS/export_overwrite_spec.lua — `:Cmdlog export <path>` asks before it replaces a file that is there.
--
-- Driven through the real `:Cmdlog` command and the real favorites module; only the dialog and the list of UIs
-- are replaced.

return function(H)
  local config = require("cmdlog.config")
  local saved_path = config.options.favorites_path
  local dir = vim.fs.normalize(vim.fn.tempname() .. "-cmdlog-ask")
  vim.fn.mkdir(dir, "p")
  local favorites = dir .. "/favorites.json"
  vim.fn.writefile({ '["git status"]' }, favorites)
  config.options.favorites_path = favorites

  local asked, answer = {}, false
  local saved_dialog = package.loaded["lib.nvim.ui.dialog"]
  package.loaded["lib.nvim.ui.dialog"] = {
    yesno = function(question, _, cb)
      asked[#asked + 1] = question
      cb(answer)
    end,
  }
  local uis = vim.api.nvim_list_uis
  local attached = { {} }
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.api.nvim_list_uis = function()
    return attached
  end
  local notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function() end

  require("cmdlog.bindings.usrcmds").register()

  local mine = dir .. "/mine.txt"
  ---@return string
  local function read(path)
    return table.concat(vim.fn.readfile(path), "\n")
  end
  ---@param cmd string
  local function run(cmd)
    asked = {}
    vim.fn.writefile({ "keep me" }, mine)
    vim.cmd(cmd)
  end

  local ok, err = pcall(function()
    run("Cmdlog export " .. mine)
    H.eq(#asked, 1, "no: asked once")
    H.eq(read(mine), "keep me", "no: the file is as it was")

    answer = true
    run("Cmdlog export " .. mine)
    H.eq(read(mine), '["git status"]', "yes: written")

    answer = false
    run("Cmdlog! export " .. mine)
    H.eq(#asked, 0, "bang: not asked")
    H.eq(read(mine), '["git status"]', "bang: written")

    attached = {}
    run("Cmdlog export " .. mine)
    H.eq(#asked, 0, "no UI: nobody to ask")
    H.eq(read(mine), "keep me", "no UI: the file is as it was")
    attached = { {} }

    run("Cmdlog export " .. dir .. "/new.json")
    H.eq(#asked, 0, "a new file: not asked")
    H.eq(read(dir .. "/new.json"), '["git status"]', "a new file: written")

    run("Cmdlog export")
    run("Cmdlog export")
    H.eq(#asked, 0, "the default path is the export's own file")
  end)

  vim.notify = notify
  vim.api.nvim_list_uis = uis
  package.loaded["lib.nvim.ui.dialog"] = saved_dialog
  config.options.favorites_path = saved_path
  pcall(vim.api.nvim_del_user_command, "Cmdlog")
  vim.fn.delete(dir, "rf")
  H.ok(ok, tostring(err))
end

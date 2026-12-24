-- TESTS/favorites_shape_spec.lua — favorites.json that is valid JSON but no list of commands
-- (edited by hand): the original is kept before the next save rewrites the file.

return function(H)
  local config = require("cmdlog.config")
  local favorites = require("cmdlog.core.favorites")
  local saved = config.options.favorites_path

  for name, case in pairs({
    object = { content = '{"favorites": ["git status"]}', want = "new" },
    mixed = { content = '["git status", null, 3]', want = "git status|new" },
  }) do
    local path = vim.fn.tempname() .. "-cmdlog-favorites-" .. name .. ".json"
    vim.fn.writefile({ case.content }, path)
    config.options.favorites_path = path

    favorites.toggle("new")

    H.eq(
      vim.fn.filereadable(path .. ".corrupt") == 1 and vim.fn.readfile(path .. ".corrupt")[1],
      case.content,
      name .. ": the original is kept"
    )
    H.eq(table.concat(favorites.load(), "|"), case.want, name .. ": only commands are favorites")

    vim.fn.delete(path)
    vim.fn.delete(path .. ".corrupt")
  end

  config.options.favorites_path = saved
end

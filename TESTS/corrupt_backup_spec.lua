-- TESTS/corrupt_backup_spec.lua — every broken version of a state file is kept beside it, and a
-- broken file without a copy is not replaced.

return function(H)
  local config = require("cmdlog.config")
  -- own instances: the other specs keep theirs
  local names = { "cmdlog.core.store", "cmdlog.core.favorites" }
  local shared = {}
  for _, name in ipairs(names) do
    shared[name] = package.loaded[name]
    package.loaded[name] = nil
  end
  local store = require("cmdlog.core.store")
  local favorites = require("cmdlog.core.favorites")
  local saved = vim.deepcopy(config.options)
  local dir = vim.fn.tempname() .. "-cmdlog-backups"
  vim.fn.mkdir(dir, "p")

  local function put(path, content)
    local f = assert(io.open(path, "wb"))
    f:write(content)
    f:close()
  end
  local function get(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
  end

  -- a lib.nvim without fs.quarantine
  local function without_quarantine(fn)
    local name = "lib.nvim.fs.quarantine"
    local loaded, preload = package.loaded[name], package.preload[name]
    package.loaded[name] = nil
    package.preload[name] = function()
      error("no such module")
    end
    local ok, err = pcall(fn)
    package.loaded[name], package.preload[name] = loaded, preload
    if not ok then error(err, 0) end
  end

  local passed, failure = pcall(function()
    -- two different broken versions, one after the other
    local path = dir .. "/stats.json"
    put(path, "{first")
    store.load_json(path, {})
    put(path, "{second")
    local _, err = store.load_json(path, {})
    H.eq(get(path .. ".corrupt"), "{first", "store: the first version is kept")
    H.eq(get(path .. ".corrupt.2"), "{second", "store: and so is the second")
    H.eq(tostring(err):sub(-10), ".corrupt.2", "store: the message names the file that holds it")
    store.load_json(path, {})
    H.eq(get(path .. ".corrupt.3"), nil, "store: the same bytes get no second copy")

    local favs = dir .. "/favorites.json"
    config.options.favorites_path = favs
    config.options.project_scoped = { enabled = false }
    put(favs, "{first")
    favorites.toggle("one")
    put(favs, "{second")
    favorites.toggle("two")
    H.eq(get(favs .. ".corrupt"), "{first", "favorites: the first version is kept")
    H.eq(get(favs .. ".corrupt.2"), "{second", "favorites: and so is the second")

    -- no copy, no write
    local tracked = dir .. "/tracked.json"
    local journal = store.journal(function()
      return tracked
    end)
    put(tracked, "{broken")
    put(favs, "{third")
    without_quarantine(function()
      journal.change(function(data)
        data.waiting = true
      end)
      H.eq(journal.flush(), false, "journal: the flush is refused")
      H.eq(get(tracked), "{broken", "journal: the broken file stays")
      favorites.toggle("three")
      H.eq(get(favs), "{third", "favorites: the broken file stays")
    end)
    H.eq(journal.flush(), true, "journal: the next flush")
    H.eq(get(tracked .. ".corrupt"), "{broken", "journal: keeps the broken version")
    H.eq(
      vim.json.decode(get(tracked) or "{}").waiting,
      true,
      "journal: and writes the change that waited"
    )
  end)

  config.options = saved
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_store")
  vim.fn.delete(dir, "rf")
  for _, name in ipairs(names) do
    package.loaded[name] = shared[name]
  end
  if not passed then error(failure, 0) end
end

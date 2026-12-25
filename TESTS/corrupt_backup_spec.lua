-- TESTS/corrupt_backup_spec.lua — every broken version of a state file is kept beside it, and a
-- broken file without a copy, or a file that cannot be read, is not replaced.

return function(H)
  local config = require("cmdlog.config")
  -- own instances: the other specs keep theirs
  local names = { "cmdlog.core.store", "cmdlog.core.favorites" }
  local shared = {}
  for _, name in ipairs(names) do
    shared[name] = package.loaded[name]
    package.loaded[name] = nil
  end
  -- a file that is there but cannot be read (no permission, held by another program)
  local locked = nil
  local fs_names = { "lib.nvim.fs.is_readable_file", "lib.nvim.fs.read" }
  local real_fs = {}
  for _, name in ipairs(fs_names) do
    real_fs[name] = require(name)
  end
  package.loaded["lib.nvim.fs.is_readable_file"] = function(path)
    return path ~= locked and real_fs["lib.nvim.fs.is_readable_file"](path)
  end
  package.loaded["lib.nvim.fs.read"] = function(path)
    if path == locked then return nil, "open failed: EACCES" end
    return real_fs["lib.nvim.fs.read"](path)
  end
  local store = require("cmdlog.core.store")
  local favorites = require("cmdlog.core.favorites")
  for _, name in ipairs(fs_names) do
    package.loaded[name] = real_fs[name]
  end
  local expand_path = require("lib.nvim.cross.fs.expand_path")
  local defaults = require("cmdlog.config.DEFAULTS")
  local default_favorites = defaults.favorites_path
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

    -- unreadable is not missing
    local held = dir .. "/held.json"
    local held_journal = store.journal(function()
      return held
    end)
    put(held, '{"old":true}')
    locked = expand_path(held)
    held_journal.change(function(data)
      data.new = true
    end)
    H.eq(held_journal.flush(), false, "journal: an unreadable file is not written")
    H.eq(get(held), '{"old":true}', "journal: and keeps its content")
    locked = nil
    H.eq(held_journal.flush(), true, "journal: readable again")
    local merged = vim.json.decode(get(held) or "{}")
    H.eq(merged.old and merged.new, true, "journal: both the old and the new entry are there")

    local held_favs = dir .. "/held-favorites.json"
    config.options.favorites_path = held_favs
    put(held_favs, '["old"]')
    locked = expand_path(held_favs)
    favorites.toggle("new")
    H.eq(get(held_favs), '["old"]', "favorites: an unreadable file is not written")

    -- the default file, unreadable, with the one of v1.x still there: not a reason to read the old one
    defaults.favorites_path = dir .. "/cmdlog/favorites.json"
    config.options.favorites_path = defaults.favorites_path
    vim.fn.mkdir(dir .. "/cmdlog", "p")
    vim.fn.mkdir(dir .. "/nvim-cmdlog", "p")
    put(defaults.favorites_path, '["today"]')
    put(dir .. "/nvim-cmdlog/favorites.json", '["v1"]')
    locked = expand_path(defaults.favorites_path)
    favorites.toggle("new")
    H.eq(get(defaults.favorites_path), '["today"]', "favorites: nor is the default file")
  end)

  locked = nil
  defaults.favorites_path = default_favorites
  config.options = saved
  pcall(vim.api.nvim_del_augroup_by_name, "cmdlog_store")
  vim.fn.delete(dir, "rf")
  for _, name in ipairs(names) do
    package.loaded[name] = shared[name]
  end
  if not passed then error(failure, 0) end
end

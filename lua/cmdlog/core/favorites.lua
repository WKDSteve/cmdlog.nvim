---@module 'cmdlog.core.favorites'
--- Manage favorites for cmdlog: load, save, toggle, and query.
--- All filesystem I/O goes through lib.nvim (fs.is_readable_file, fs.read,
--- fs.write.to_file) instead of plenary.path, so this module carries no
--- plenary.nvim dependency.
local config = require("cmdlog.config")
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local read_file = require("lib.nvim.fs.read")
local write_to_file = require("lib.nvim.fs.write.to_file")
local write_atomic = require("lib.nvim.fs.write.atomic")
local with_lock = require("lib.nvim.fs.with_lock")
local store = require("cmdlog.core.store")
local find_upward_dir = require("lib.nvim.fs.find_upward_dir")
local expand_path = require("lib.nvim.cross.fs.expand_path")
local notify = require("lib.nvim.notify.safe").create_safe("[cmdlog.nvim.favorites]")

local M = {}

--- Tiny deterministic string hash (djb2-ish), used to keep per-project
--- favorites filenames short while still unique per Git root path.
---@internal
---@param s string
---@return string
local function short_hash(s)
  local h = 5381
  for i = 1, #s do
    h = (h * 33 + s:byte(i)) % 0xFFFFFFFF
  end
  return string.format("%08x", h)
end

--- Resolves the effective favorites.json path for the current context.
--- Global by default; if `project_scoped.enabled` is set and a Git root is
--- found upward from cwd, a dedicated per-project file is used instead.
---@internal
---@return string
local function get_favorites_path()
  local opts = config.options
  local scoped = opts.project_scoped

  if type(scoped) == "table" and scoped.enabled then
    local root = find_upward_dir({ ".git" }, vim.fn.getcwd())
    if root then
      local base_dir = vim.fn.fnamemodify(expand_path(opts.favorites_path), ":h")
      local project_name = vim.fs.basename(root):gsub("[^%w%-_.]", "_")
      return base_dir .. "/projects/" .. project_name .. "-" .. short_hash(root) .. ".json"
    end
  end

  return opts.favorites_path
end

--- The file to read favorites from: `target`, or the default file of v1.x
--- (`stdpath("data")/nvim-cmdlog/favorites.json`) while the default file of
--- today does not exist yet. Without it, updating looked like losing every
--- favorite. Only read: the next save writes `target`, and from then on the
--- old file is ignored.
---@internal
---@param target string  the expanded favorites path
---@return string
local function readable_source(target)
  if not store.is_missing(target) then return target end
  local default = expand_path(require("cmdlog.config.DEFAULTS").favorites_path)
  if target ~= default then return target end
  local legacy = vim.fn.fnamemodify(default, ":h:h") .. "/nvim-cmdlog/favorites.json"
  return store.is_missing(legacy) and target or legacy
end

--- The commands in a decoded favorites file, and whether that is all it held: a list of strings.
--- Anything else (an object, a number or `null` in the list) is valid JSON, but not this file.
---@internal
---@param decoded any
---@return string[] commands, boolean clean
local function commands_of(decoded)
  if type(decoded) ~= "table" then return {}, false end
  local commands, clean = {}, true
  for key, value in pairs(decoded) do
    if type(key) ~= "number" or type(value) ~= "string" then clean = false end
  end
  for _, value in ipairs(decoded) do
    if type(value) == "string" then commands[#commands + 1] = value end
  end
  return commands, clean
end

local uv = vim.uv or vim.loop

-- How often load() looks at the file again for what another Neovim wrote.
local RECHECK_NS = 200 * 1000000

---@type table<string, { list: string[], stamp: string, checked: number }>
local favorites_cache = {}

-- The most recent M.toggle(): the command, the file it applied to, and the
-- position it was removed from (nil when it was added). Session-local (not
-- persisted) and single-level: only the last toggle can be undone.
---@type { path: string, cmd: string, at: integer|nil }|nil
local last_toggle = nil

---@internal
---@param target string  the expanded favorites path
---@return string[]|nil favorites  nil when there is a file that cannot be read
---@return string|nil err  set when `target` must not be rewritten: it is corrupt and has no backup
---@return boolean|nil corrupt  set when the file does not hold what was returned
local function read_favorites(target)
  local source = readable_source(target)
  if store.is_missing(source) then return {} end

  local content = read_file(source)
  if content == nil then return nil end
  if content == "" then return {} end

  local ok_json, decoded = pcall(vim.fn.json_decode, content)
  local commands, clean = commands_of(ok_json and decoded or nil)
  if not clean then
    -- A decode failure on an existing, non-empty file is not "first run":
    -- every write replaces the WHOLE file, so falling straight through
    -- to an empty list here means the very next favorite toggled silently
    -- replaces a corrupt favorites.json with a single-entry list -- every
    -- hand-curated favorite gone with no trace it ever existed. Back up the
    -- original bytes so that loss stays recoverable.
    local backup_path, backup_err = store.backup_corrupt(source, content)
    if not backup_path then
      notify.error(
        ("Favorites file '%s' is corrupt and could not be backed up: %s"):format(source, backup_err)
      )
      -- a save writes `target`: the old file of v1.x is not at risk
      if source == target then return commands, "corrupt and not backed up", true end
      return commands, nil, true
    end
    notify.error(
      ("Favorites file '%s' is corrupt; original kept at '%s'"):format(source, backup_path)
    )
    return commands, nil, true
  end

  return commands
end

---@internal
---@param target string
---@param list string[]
local function remember(target, list)
  favorites_cache[target] = { list = list, stamp = store.stamp(target), checked = uv.hrtime() }
end

--- Load favorites from disk (with caching, keyed by the resolved path so
--- switching projects doesn't leak favorites between them). The file is read
--- again once another Neovim has changed it.
---
--- The returned list is the live cache table, not a copy -- callers that
--- sort or otherwise mutate it in place (rather than reading it) must
--- `vim.deepcopy()` first, the way the picker modules already do, or they
--- corrupt the cache for the rest of the session and for the next `M.save()`.
--- @return string[] favorites or empty table
function M.load()
  -- expand_path, not vim.fn.expand (SEC-34): opts.favorites_path is a user
  -- config value, and expand()'s backtick-span/&shell semantics do not
  -- belong on it. Also the cache key of every write below.
  local target = expand_path(get_favorites_path())

  local cached = favorites_cache[target]
  if cached then
    if uv.hrtime() - cached.checked < RECHECK_NS then return cached.list end
    if store.stamp(target) == cached.stamp then
      cached.checked = uv.hrtime()
      return cached.list
    end
  end

  local list = read_favorites(target)
  if not list then return cached and cached.list or {} end
  remember(target, list)
  return list
end

---@internal
--- Read, change and write the favorites file under its lock, so that what
--- another Neovim saved in the meantime is part of the result.
---@param change fun(favorites: string[]): string[]|nil  the new list, nil to leave the file alone
---@return boolean ok  false when nothing was written because of a failure
local function update(change)
  local target = expand_path(get_favorites_path())
  local done, err = with_lock(target, function()
    local favs, unsafe = read_favorites(target)
    if not favs or unsafe then return nil, unsafe or "cannot read the file" end
    local new = change(favs)
    if not new then
      remember(target, favs)
      return true
    end
    local ok, werr = write_atomic(target, vim.fn.json_encode(new), { mkdirp = true })
    if not ok then return nil, werr end
    remember(target, new)
    return true
  end)

  if not done then
    notify.error(("Failed to write favorites to '%s': %s"):format(target, tostring(err)))
    return false
  end
  return true
end

--- Replace the favorites on disk with the given list.
--- @param favorites string[]
function M.save(favorites)
  update(function()
    return favorites
  end)
end

--- Toggle a command in favorites
--- @param cmd string
function M.toggle(cmd)
  -- What this session showed the user decides whether the toggle adds or
  -- removes: a favorite another Neovim added since must not be removed by a
  -- keypress that meant "add".
  local target = expand_path(get_favorites_path())
  local shown = favorites_cache[target] and favorites_cache[target].list or M.load()
  local add = not vim.tbl_contains(shown, cmd)

  update(function(favs)
    local new, found_at = {}, nil
    for i, entry in ipairs(favs) do
      if entry == cmd then
        found_at = found_at or i
      else
        new[#new + 1] = entry
      end
    end
    if add then
      if found_at then return nil end
      new[#new + 1] = cmd
    elseif not found_at then
      return nil
    end
    last_toggle = { path = target, cmd = cmd, at = found_at }
    return new
  end)
end

--- Undo the most recent M.toggle(): remove what it added, or put what it
--- removed back where it was. What was changed since (import, move) stays.
--- Single-level: only the last toggle is remembered, and only for the
--- project/global file it applied to.
--- @return boolean ok false if there's nothing to undo (or the resolved
---   favorites path has since changed, e.g. a project switch)
function M.undo_last_toggle()
  local toggled = last_toggle
  if not toggled then return false end
  if toggled.path ~= expand_path(get_favorites_path()) then return false end

  local ok = update(function(current)
    local favs = {}
    for _, entry in ipairs(current) do
      if entry ~= toggled.cmd then favs[#favs + 1] = entry end
    end
    if toggled.at then table.insert(favs, math.min(toggled.at, #favs + 1), toggled.cmd) end
    return favs
  end)

  if ok then last_toggle = nil end
  return ok
end

--- Move a favorite one slot up (`offset = -1`) or down (`offset = 1`) in
--- the persisted list order. No-op (returns false) if `cmd` isn't a
--- favorite or is already at that end of the list.
--- @param cmd string
--- @param offset -1|1
--- @return boolean ok
function M.move(cmd, offset)
  local moved = false
  local ok = update(function(favs)
    local idx = nil
    for i, entry in ipairs(favs) do
      if entry == cmd then
        idx = i
        break
      end
    end
    if not idx then return nil end

    local other = idx + offset
    if other < 1 or other > #favs then return nil end

    favs[idx], favs[other] = favs[other], favs[idx]
    moved = true
    return favs
  end)
  return ok and moved
end

--- Default export path: same directory/basename as the resolved favorites
--- file, with a `.export.json` suffix so it never collides with the live
--- file.
---@internal
---@return string
local function default_export_path()
  local base = (get_favorites_path():gsub("%.json$", ""))
  return base .. ".export.json"
end

--- Export the current favorites list to a JSON file for backup or transfer
--- between machines (e.g. laptop <-> workstation).
--- @param path? string Defaults to the favorites file's path + `.export.json`
--- @return boolean ok
function M.export(path)
  -- lib.nvim.cross.fs.expand_path, not vim.fn.expand: this runs on a path
  -- the user typed on the `:Cmdlog export` command line, and expand()'s
  -- Vim-command-line semantics (backtick spans run through &shell, leading
  -- `%`/`#`/<cfile> are cmdline specials) do not belong on user text (SEC-34).
  local target = expand_path(path and path ~= "" and path or default_export_path())
  -- Read now instead of M.load(), which answers an unreadable or broken file with an empty list:
  -- written over an earlier export, that would destroy the copy the export exists for.
  local source = expand_path(get_favorites_path())
  local favs, _, corrupt = read_favorites(source)
  if not favs or (corrupt and #favs == 0) then
    notify.error(
      ("Nothing exported: favorites file '%s' %s"):format(
        source,
        favs and "holds no readable favorites" or "cannot be read"
      )
    )
    return false
  end
  local encoded = vim.fn.json_encode(favs)

  local ok, err = write_to_file(target, encoded)
  if not ok then
    notify.error(("Failed to export favorites to '%s': %s"):format(target, tostring(err)))
    return false
  end

  notify.info(("Exported %d favorite(s) to '%s'"):format(#favs, target))
  return true
end

--- Import favorites from a JSON file (as produced by M.export or hand-
--- written), merging with the current list. Existing favorites are kept in
--- place; new ones are appended, deduplicated.
--- @param path string
--- @return boolean ok
function M.import(path)
  -- See M.export above (SEC-34): the composer's PATH argtype already ran
  -- this through lib.nvim.cross.fs.expand_path, so this is only the second
  -- layer of defense for a direct M.import() caller -- never vim.fn.expand.
  local target = expand_path(path)

  if not is_readable_file(target) then
    notify.error(("Cannot import: '%s' does not exist"):format(target))
    return false
  end

  local content = read_file(target)
  local ok_json, decoded = pcall(vim.fn.json_decode, content or "")
  if not ok_json or type(decoded) ~= "table" then
    notify.error(("Cannot import: '%s' is not valid JSON"):format(target))
    return false
  end
  -- an object has no list entries: it would "import" nothing and report success
  if not vim.islist(decoded) then
    notify.error(("Cannot import: '%s' is not a list of commands"):format(target))
    return false
  end

  local total = 0
  local ok = update(function(favs)
    local seen, merged = {}, {}
    for _, list in ipairs({ favs, decoded }) do
      for _, entry in ipairs(list) do
        if type(entry) == "string" and not seen[entry] then
          seen[entry] = true
          merged[#merged + 1] = entry
        end
      end
    end
    total = #merged
    return merged
  end)
  if not ok then return false end

  notify.info(("Imported favorites from '%s' (%d total)"):format(target, total))
  return true
end

--- Check if a command is a favorite
--- @param cmd string
--- @return boolean
function M.is_favorite(cmd)
  local favs = M.load()
  for _, entry in ipairs(favs) do
    if entry == cmd then return true end
  end
  return false
end

return M

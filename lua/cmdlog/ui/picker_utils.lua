---@module 'cmdlog.ui.picker_utils'
--- Picker abstraction (Telescope or fzf-lua).
---
--- Entries carry up to three independent decorations:
---   ★ / ✗   favorite marker, or "known bad" if the command previously failed
---           (`core.errors`)
---   [tags]  whatever `opts.label(entry)` returns — the favorites picker uses
---           it to show a command's tags
---   colour  commands matching `risky_patterns` are highlighted with
---           `CmdlogRiskyCommand` (`core.risky`)
---
--- `errors.is_known_bad` and `risky.is_risky` are deliberately both applied:
--- one means "this failed when you ran it", the other "this is destructive by
--- nature". A command can be either, both, or neither.
---
--- A fourth, Telescope-only decoration is `opts.sections` (see
--- `M.section_dividers`): non-selectable "── nvim history ──"-style header
--- rows spliced between origin blocks in the combined pickers (`all_picker`/
--- `all_unique_picker`), so it's obvious at a glance where the shell block
--- ends and the nvim block begins, without reading every `[nvim]`/`[shell]`
--- suffix. Meaningful only while the prompt is empty -- see the entry_maker
--- comment below.

local config = require("cmdlog.config")
local errors = require("cmdlog.core.errors")
local risky = require("cmdlog.core.risky")

---@class CmdlogSectionMarker
---@field __cmdlog_section string Label shown on the divider row, e.g. "nvim history"

local M = {}

--- Whether `entry` is a section-divider pseudo-entry inserted by
--- `M.open_picker` from `opts.sections`, rather than a real history/favorite
--- string. Checked by shape, not value, so it can never collide with an
--- actual command.
---@internal
---@param entry string|CmdlogSectionMarker
---@return boolean
local function is_section_marker(entry)
  if type(entry) ~= "table" then return false end
  ---@cast entry CmdlogSectionMarker
  return entry.__cmdlog_section ~= nil
end

--- Put `cmd` on a new `:` command line, for the user to look at and run. Control characters are
--- typed after CTRL-V, which inserts them: fed as they are, the CR or line break an entry can hold
--- would press Enter and run it (SEC-50: recalling reads, it does not run).
---@param cmd string
---@return nil
function M.feed_cmdline(cmd)
  vim.fn.feedkeys(":" .. cmd:gsub("%c", "\22%0"), "n")
end

---@internal
--- Builds the Telescope entry_maker: favorite/known-bad marker, optional
--- label suffix, and risky-command highlighting.
---@internal
---@param favs string[]
---@param opts table
---@return fun(entry: string|CmdlogSectionMarker): table
local function make_entry_maker(favs, opts)
  return function(entry)
    local row_label
    if type(entry) == "table" and entry.__cmdlog_cmd then
      entry, row_label = entry.__cmdlog_cmd, entry.__cmdlog_label
    end
    if is_section_marker(entry) then
      ---@cast entry CmdlogSectionMarker
      local text = ("── %s "):format(entry.__cmdlog_section)
      text = text .. string.rep("─", math.max(0, 40 - vim.fn.strdisplaywidth(text)))
      return {
        -- `value = false` is the whole trick: every action in ui/mappings.lua
        -- guards on `selected.value` before doing anything, so a divider
        -- is inert (select/favorite/tag/delete/etc. all silently no-op) with
        -- no per-action special-casing needed. An empty ordinal means the
        -- fuzzy sorter drops it out of view as soon as you start typing --
        -- it only means something while browsing the unfiltered list, which
        -- is also the only time the block boundaries it marks are stable.
        value = false,
        ordinal = "",
        display = function()
          return text, { { { 0, #text }, "CmdlogSectionDivider" } }
        end,
      }
    end
    ---@cast entry string

    local is_fav = vim.tbl_contains(favs, entry)
    local is_bad = errors.is_known_bad(entry)
    local marker = is_bad and "✗ " or (is_fav and "★ " or "   ")
    local suffix = row_label or (opts.label and opts.label(entry))
    suffix = suffix and ("  [" .. suffix .. "]") or ""

    return {
      value = entry,
      ordinal = entry,
      display = function(e)
        -- one row, one buffer line: a line break in an entry is shown as a sign
        local command = (e.value:gsub("\n", "⏎"))
        local text = marker .. command .. suffix
        -- A previously-failed command wins the colour: it is the more
        -- specific statement about this exact command.
        if is_bad then return text, { { { 0, #marker + #command }, "ErrorMsg" } } end
        if risky.is_risky(e.value) then
          return text, { { { 0, #marker + #command }, "CmdlogRiskyCommand" } }
        end
        return text
      end,
    }
  end
end

--- Builds a short "<key> action" legend from the configured mappings, shown
--- in the Telescope prompt title so the active keys are visible without
--- opening the docs. Generated from `config.options.mappings` rather than
--- hardcoded, since every mapping is user-configurable/disableable.
---
--- Delete, tag and cycle are bound in some pickers only, so they are listed
--- only when the picker says that it binds them (`opts.binds`).
---@internal
---@param binds? { delete?: boolean, tag?: boolean, cycle?: boolean }
---@return string
local function build_legend(binds)
  binds = binds or {}
  local mappings = config.options.mappings
  if not mappings.enabled then return "" end

  local candidates = {
    { mappings.select, "select" },
    { mappings.toggle_favorite, "fav" },
    { mappings.refresh, "refresh" },
    { binds.delete and mappings.delete, "del" },
    { binds.tag and mappings.tag, "tag" },
    { binds.cycle and mappings.cycle_source, "cycle" },
    { mappings.undo_favorite, "undo" },
  }

  local parts = {}
  for _, candidate in ipairs(candidates) do
    local key, label = candidate[1], candidate[2]
    if key then table.insert(parts, key .. " " .. label) end
  end

  return #parts > 0 and (" [" .. table.concat(parts, " | ") .. "]") or ""
end

--- Computes divider positions for `M.open_picker`'s `opts.sections`, given
--- the ordered list of origin blocks a combined picker concatenated into its
--- `entries` array (e.g. favorites, then nvim, then shell, then extra).
--- Returns `nil` when fewer than two blocks are actually non-empty — a
--- single-origin list has no boundary to mark.
---@param blocks { label: string, count: integer }[]
---@return { at: integer, label: string }[]|nil
function M.section_dividers(blocks)
  local non_empty = 0
  for _, block in ipairs(blocks) do
    if block.count > 0 then non_empty = non_empty + 1 end
  end
  if non_empty < 2 then return nil end

  local sections = {}
  local index = 1
  for _, block in ipairs(blocks) do
    if block.count > 0 then
      table.insert(sections, { at = index, label = block.label })
      index = index + block.count
    end
  end
  return sections
end

--- Opens a picker (Telescope or fzf-lua) based on configuration.
--- @param entries string[] List of entries (already combined if needed)
--- @param favs string[] List of favorite commands
--- @param opts table Options: prompt_title, fzf_prompt, attach_mappings, actions.
---   `opts.label(entry)` may return an extra string appended to the display
---   (Telescope only); `opts.labels[i]` is such a string for the i-th entry alone. `opts.sections` (as returned by `M.section_dividers`)
---   inserts non-selectable divider rows at the given 1-based indices into
---   `entries` (Telescope only). `opts.binds` names the picker-specific keys
---   `attach_mappings` binds (`{ delete, tag, cycle }`), for the title legend.
--- @return nil
function M.open_picker(entries, favs, opts)
  opts = opts or {}

  -- "fzf-lua" is accepted here too -- health.lua and @types already declare
  -- it valid, and :checkhealth otherwise certifies a config that throws on
  -- every :Cmdlog subcommand (ERR-22: an invalid value must degrade to a
  -- default, not be blessed by :checkhealth while the runtime rejects it).
  if config.options.picker == "fzf" or config.options.picker == "fzf-lua" then
    -- fzf-lua entries double as the selected value (see the default action
    -- below), so decorating them the way the Telescope entry_maker does
    -- would corrupt that value. Marker/tag/risky decoration is therefore
    -- Telescope-only.
    local fzf = require("fzf-lua")
    -- fzf-lua takes one line per row: an entry with a line break is shown with a sign there, and
    -- the row stands for the whole entry again in the preview and the default action
    local rows, whole = entries, {}
    for i, entry in ipairs(entries) do
      local row = entry:gsub("\n", "⏎")
      if row ~= entry then
        if rows == entries then rows = vim.list_extend({}, entries) end
        rows[i], whole[row] = row, entry
      end
    end
    local preview = require("cmdlog.ui.fzf-previewer").command_previewer()
    fzf.fzf_exec(rows, {
      prompt = opts.fzf_prompt or ":commands> ",
      -- `previewer = fn` no longer exists; the function form of the
      -- top-level `preview` key runs it as content, not as a shell
      -- command. `command_previewer()` returns a command string, so it
      -- needs the { fn, type = "cmd" } form (stringify_cmd, not
      -- stringify_data -- see fzf-lua/previewer/init.lua's normalize_spec).
      preview = {
        fn = function(items, ...)
          local row = type(items) == "table" and items[1] or items
          return preview(whole[row] or row, ...)
        end,
        type = "cmd",
      },
      actions = opts.actions or {
        -- Feeds the entry back onto the command-line, same as the
        -- Telescope backend's `mappings.select` (ui/mappings.lua) -- never
        -- vim.cmd(selected[1]). A history/favorites entry is not
        -- necessarily the user's own: extra_files and shell history fold
        -- foreign text in as a source, and README.md promises recall, not
        -- auto-exec (SEC-50: a preview -- and a picker's default action --
        -- reads, it does not run).
        ["default"] = function(selected)
          if selected[1] then M.feed_cmdline(whole[selected[1]] or selected[1]) end
        end,
      },
    })
    return
  end

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values

  -- Splice section-divider pseudo-entries into a *copy* of `entries` for the
  -- Telescope finder only -- `entries` itself stays untouched so the fzf
  -- branch above (and anything the caller does with it) never sees them.
  ---@type (string|CmdlogSectionMarker)[]
  local results = entries
  if (opts.sections and #opts.sections > 0) or opts.labels then
    results = {}
    local label_at = {}
    for _, section in ipairs(opts.sections or {}) do
      label_at[section.at] = section.label
    end
    for i, entry in ipairs(entries) do
      if label_at[i] then table.insert(results, { __cmdlog_section = label_at[i] }) end
      local label = opts.labels and opts.labels[i]
      table.insert(results, label and { __cmdlog_cmd = entry, __cmdlog_label = label } or entry)
    end
  end

  pickers
    .new({}, {
      prompt_title = (opts.prompt_title or ":commands") .. build_legend(opts.binds),
      default_text = opts.default_text,
      finder = finders.new_table({
        results = results,
        entry_maker = make_entry_maker(favs, opts),
      }),
      sorter = conf.generic_sorter({}),
      previewer = require("cmdlog.ui.telescope-previewer").command_previewer(),

      attach_mappings = function(prompt_bufnr, map)
        -- Let the caller register its own mappings (select/toggle_favorite/
        -- refresh/delete/tag via cmdlog.ui.mappings, which honours
        -- config.options.mappings).
        if opts.attach_mappings then return opts.attach_mappings(prompt_bufnr, map) end

        return true
      end,
    })
    :find()
end

return M

-- TESTS/preview_nul_output_spec.lua — output with NUL bytes (UTF-16 from a Windows tool) reaches
-- jobstart callbacks as line breaks inside a line; the preview must still show it.
-- No process is started: jobstart is a stand-in.

return function(H)
  local config = require("cmdlog.config")
  local saved = {
    execute = config.options.preview_execute,
    previewers = package.loaded["telescope.previewers"],
    module = package.loaded["cmdlog.ui.telescope-previewer"],
    jobstart = vim.fn.jobstart,
    jobstop = vim.fn.jobstop,
  }
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(spec)
      return spec
    end,
  }
  package.loaded["cmdlog.ui.telescope-previewer"] = nil

  local job_opts
  vim.fn.jobstart = function(_, opts)
    job_opts = opts
    return 1
  end
  vim.fn.jobstop = function()
    return 1
  end
  config.options.preview_execute = true

  local previewer = require("cmdlog.ui.telescope-previewer").command_previewer()
  local bufnr = vim.api.nvim_create_buf(false, true)
  previewer.define_preview({ state = { bufnr = bufnr } }, { value = "!tool" }, nil)

  job_opts.on_stdout(1, { "a\nb\n", "" })
  vim.wait(200, function()
    return vim.api.nvim_buf_line_count(bufnr) > 1
  end)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  H.eq(lines[#lines], "ab", "the line is shown without its NUL bytes")

  vim.api.nvim_buf_delete(bufnr, { force = true })
  config.options.preview_execute = saved.execute
  package.loaded["telescope.previewers"] = saved.previewers
  package.loaded["cmdlog.ui.telescope-previewer"] = saved.module
  vim.fn.jobstart = saved.jobstart
  vim.fn.jobstop = saved.jobstop
end

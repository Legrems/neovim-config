-- This file needs to have same structure as nvconfig.lua
-- https://github.com/NvChad/ui/blob/v2.5/lua/nvconfig.lua

---@type ChadrcConfig
local M = {}

M.base46 = {
  theme = "onedark",
  transparency = true,

  hl_override = {
    Comment = { italic = true },
    ["@comment"] = { italic = true },
  },
}

M.ui = {
  theme = "onedark",
  tabufline = {
    enabled = false,
    -- order = { "tabs", "buffers" },
  },
  statusline = {
    theme = "default",
    separator_style = "arrow",
    order = {
      "macro",
      "mode",
      "relativepath",
      "file",
      "git",
      "%=",
      "lsp_msg",
      "%=",
      "quickfix",
      "diagnostics",
      "lsp",
      "cwd",
      "cursor",
    },
    modules = {
      macro = function()
        local noice = require "noice"
        if noice.api.statusline.mode.has() then
          return "%#St_CommandMode#" .. noice.api.statusline.mode.get()
        end
        return ""
      end,
      relativepath = function()
        local stbufnr = vim.api.nvim_win_get_buf(vim.g.statusline_winid or 0)
        local path = vim.api.nvim_buf_get_name(stbufnr)

        if path == "" then
          return ""
        end

        return "%#St_file#  " .. vim.fn.expand "%:.:h" .. " /"
      end,
      -- Current position / total in the quickfix and location lists (hidden when empty)
      quickfix = function()
        local parts = {}

        local qf = vim.fn.getqflist { idx = 0, size = 0 }
        if qf.size > 0 then
          table.insert(parts, string.format("QF %d/%d", qf.idx, qf.size))
        end

        local ll = vim.fn.getloclist(vim.g.statusline_winid or 0, { idx = 0, size = 0 })
        if ll.size > 0 then
          table.insert(parts, string.format("LL %d/%d", ll.idx, ll.size))
        end

        if #parts == 0 then
          return ""
        end
        return "%#St_file# " .. table.concat(parts, "  ") .. " "
      end,
    },
  },
}

return M

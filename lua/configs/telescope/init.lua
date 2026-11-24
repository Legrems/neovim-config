local custom_actions = {}
local options -- forward-declared, used by grep_in_results for mappings
local actions = require "telescope.actions"
local lga_actions = require "telescope-live-grep-args.actions"
local action_state = require "telescope.actions.state"
local from_entry = require "telescope.from_entry"
local pickers = require "telescope.pickers"
local finders = require "telescope.finders"
local make_entry = require "telescope.make_entry"
local action_set = require "telescope.actions.set"
local conf = require("telescope.config").values
local builtin = require "telescope.builtin"

-- Usefull:
-- [[
-- https://github.com/JoosepAlviste/dotfiles/blob/master/config/nvim/lua/j/telescope_custom_pickers.lua
-- ]]

local entry_to_qf = function(entry)
  local text = entry.text

  if not text then
    if type(entry.value) == "table" then
      text = entry.value.text
    else
      text = entry.value
    end
  end

  return {
    bufnr = entry.bufnr,
    filename = from_entry.path(entry, false, false),
    lnum = vim.F.if_nil(entry.lnum, 1),
    col = vim.F.if_nil(entry.col, 1),
    text = text,
  }
end

local send_selected_to_list_without_closing_prompt = function(prompt_bufnr, mode, target)
  local picker = action_state.get_current_picker(prompt_bufnr)

  local qf_entries = {}
  for _, entry in ipairs(picker:get_multi_selection()) do
    table.insert(qf_entries, entry_to_qf(entry))
  end

  local prompt = picker:_get_prompt()
  -- actions.close(prompt_bufnr)

  vim.api.nvim_exec_autocmds("QuickFixCmdPre", {})
  if target == "loclist" then
    vim.fn.setloclist(picker.original_win_id, qf_entries, mode)
  else
    local qf_title = string.format([[%s (%s)]], picker.prompt_title, prompt)
    vim.fn.setqflist(qf_entries, mode)
    vim.fn.setqflist({}, "a", { title = qf_title })
  end
  vim.api.nvim_exec_autocmds("QuickFixCmdPost", {})
end

function custom_actions._multiopen(prompt_bufnr, cmd, cmd2, mode, list)
  -- actions.send_selected_to_loclist(prompt_bufnr)
  local picker = action_state.get_current_picker(prompt_bufnr)
  local multi = picker:get_multi_selection()
  local single = picker:get_selection()

  local str = ""

  if #multi > 0 then
    send_selected_to_list_without_closing_prompt(prompt_bufnr, mode, list)

    for i, j in ipairs(multi) do
      if i % 2 == 1 then
        str = str .. cmd .. " " .. j[1] .. " | "
      else
        str = str .. cmd2 .. " " .. j[1] .. " | "
      end
    end
  else
    str = cmd .. " " .. single[1]
  end

  -- To avoid populating qf or doing ":edit! file", close the prompt first
  actions.close(prompt_bufnr)
  vim.api.nvim_command(str)
end

function custom_actions.multi_selection_open(prompt_bufnr)
  return custom_actions._multiopen(prompt_bufnr, "edit", "edit", "a", "loclist")
end

function custom_actions.multi_selection_vsplit(prompt_bufnr)
  return custom_actions._multiopen(prompt_bufnr, "vsplit", "split", "a", "loclist")
end

function custom_actions.multi_selection_split(prompt_bufnr)
  return custom_actions._multiopen(prompt_bufnr, "split", "vsplit", "a", "loclist")
end

function custom_actions.multi_selection_vtab(prompt_bufnr)
  return custom_actions._multiopen(prompt_bufnr, "tabe", "tabe", "a", "loclist")
end

function custom_actions.to_live_grep_args(prompt_bufnr)
  local current_input = action_state.get_current_line()

  -- Close and reopen a prompt with live_grep_args
  actions.close(prompt_bufnr)
  require("telescope").extensions.live_grep_args.live_grep_args { default_text = current_input }
end

-- Scoped pickers: <C-f> (grep), <C-g> (filename), <C-e> (extension), <C-d> (folder) work from any of these pickers
-- and restrict the next picker to the files of the current results.
-- Each new picker gets them again, so they can be chained.

-- Files of the multi-selection, or of every current result if nothing is selected
local function collect_files(prompt_bufnr)
  local picker = action_state.get_current_picker(prompt_bufnr)
  local entries = picker:get_multi_selection()
  if vim.tbl_isempty(entries) then
    entries = {}
    for entry in picker.manager:iter() do
      table.insert(entries, entry)
    end
  end

  if vim.tbl_isempty(entries) and picker:_get_prompt() == "" then
    return vim.fn.systemlist { "rg", "--files", "--color=never" }, ""
  end

  local files, seen = {}, {}
  for _, entry in ipairs(entries) do
    -- vimgrep entries: filename / file entries: value
    local file = entry.filename or entry.value
    if type(file) == "string" and not seen[file] then
      seen[file] = true
      table.insert(files, file)
    end
  end
  return files, picker:_get_prompt()
end

local function attach_picker_mappings(map, picker_name)
  for mode, maps in pairs(options.pickers[picker_name].mappings) do
    for key, fn in pairs(maps) do
      map(mode, key, fn)
    end
  end
end

-- Grep restricted to `files`.
-- builtin.live_grep shows nothing on an empty prompt, so use a custom one:
-- empty prompt -> first line of each file, otherwise a regular grep.
-- `use_args`: parse the prompt like live_grep_args ("pattern" --flags ...)
local function grep_picker(files, title, default_text, use_args)
  local command_generator = function(prompt)
    local args = vim.deepcopy(conf.vimgrep_arguments)
    if not prompt or prompt == "" then
      vim.list_extend(args, { "--max-count=1", "--", "^" })
    elseif use_args then
      local lga_opts = options.extensions.live_grep_args
      vim.list_extend(args, require("telescope-live-grep-args.prompt_parser").parse(prompt, lga_opts.auto_quoting))
    else
      vim.list_extend(args, { "--", prompt })
    end
    return vim.list_extend(args, files)
  end

  local opts = { cwd = vim.loop.cwd() }
  pickers
    .new(opts, {
      prompt_title = title .. (use_args and " [args]" or ""),
      default_text = default_text,
      finder = finders.new_job(command_generator, make_entry.gen_from_vimgrep(opts), nil, opts.cwd),
      previewer = conf.grep_previewer(opts),
      sorter = require("telescope.sorters").highlighter_only(opts),
      attach_mappings = function(prompt_bufnr, map)
        vim.b[prompt_bufnr].scoped = true
        attach_picker_mappings(map, "live_grep")

        if use_args then
          -- Same mappings as live_grep_args (<C-k> quotes the prompt)
          for mode, maps in pairs(options.extensions.live_grep_args.mappings) do
            for key, fn in pairs(maps) do
              map(mode, key, fn)
            end
          end
        else
          -- <C-k>: switch to live_grep_args mode, same files, same prompt
          map("i", "<C-k>", function()
            local line = action_state.get_current_line()
            actions.close(prompt_bufnr)
            grep_picker(files, title, line, true)
          end)
        end
        return true
      end,
    })
    :find()
end

-- Fuzzy filename search restricted to `files`
local function files_picker(files, title, default_text)
  local opts = {}
  pickers
    .new(opts, {
      prompt_title = title,
      default_text = default_text,
      finder = finders.new_table { results = files, entry_maker = make_entry.gen_from_file(opts) },
      previewer = conf.file_previewer(opts),
      sorter = conf.file_sorter(opts),
      attach_mappings = function(prompt_bufnr, map)
        vim.b[prompt_bufnr].scoped = true
        attach_picker_mappings(map, "find_files")
        return true
      end,
    })
    :find()
end

local function scoped(open_picker, label)
  return function(prompt_bufnr)
    local files, query = collect_files(prompt_bufnr)
    if vim.tbl_isempty(files) then
      return
    end
    actions.close(prompt_bufnr)
    open_picker(files, string.format('%s in %d file(s) (from "%s")', label, #files, query))
  end
end

custom_actions.grep_in_results = scoped(grep_picker, "Grep")
custom_actions.files_in_results = scoped(files_picker, "Files")

-- Pick group(s) (extension, folder, ...) among `files`, then reopen `open_picker`
-- restricted to the files of the selected groups, keeping the query.
-- `group_of(file)` returns the list of groups a file belongs to.
local function group_picker(files, query, open_picker, label, group_title, group_of, describe)
  local by_group, groups = {}, {}
  for _, file in ipairs(files) do
    for _, group in ipairs(group_of(file)) do
      if not by_group[group] then
        by_group[group] = {}
        table.insert(groups, group)
      end
      table.insert(by_group[group], file)
    end
  end
  table.sort(groups, function(a, b)
    return #by_group[a] > #by_group[b] or (#by_group[a] == #by_group[b] and a < b)
  end)

  pickers
    .new({}, {
      prompt_title = string.format('%s in %d file(s) (from "%s")', group_title, #files, query),
      finder = finders.new_table {
        results = groups,
        entry_maker = function(group)
          return {
            value = group,
            ordinal = group,
            display = string.format("%-40s %d", group, #by_group[group]),
          }
        end,
      },
      sorter = conf.generic_sorter {},
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          local picker = action_state.get_current_picker(prompt_bufnr)
          local selected = picker:get_multi_selection()
          if vim.tbl_isempty(selected) then
            selected = { action_state.get_selected_entry() }
          end

          -- Union of the selected groups (a file can be in several folders)
          local filtered, seen, names = {}, {}, {}
          for _, entry in ipairs(selected) do
            table.insert(names, entry.value)
            for _, file in ipairs(by_group[entry.value]) do
              if not seen[file] then
                seen[file] = true
                table.insert(filtered, file)
              end
            end
          end

          actions.close(prompt_bufnr)
          open_picker(filtered, string.format("%s in %d file(s) (%s)", label, #filtered, describe(names)), query)
        end)
        return true
      end,
    })
    :find()
end

local function extension_of(file)
  local ext = vim.fn.fnamemodify(file, ":e")
  return { ext ~= "" and ext or "(none)" }
end

-- Every ancestor folder of a file: "a/b/c.lua" -> { "a/", "a/b/" }
local function folders_of(file)
  local folders, path = {}, ""
  local parts = vim.split(file, "/", { plain = true })
  for i = 1, #parts - 1 do
    path = path .. parts[i] .. "/"
    table.insert(folders, path)
  end
  return #folders > 0 and folders or { "./" }
end

-- <C-e>: extensions among the current results
local function extension_in_results(open_picker, label)
  return function(prompt_bufnr)
    local files, query = collect_files(prompt_bufnr)
    if vim.tbl_isempty(files) then
      return
    end
    actions.close(prompt_bufnr)
    group_picker(files, query, open_picker, label, "Extensions", extension_of, function(names)
      return "*." .. table.concat(names, ", *.")
    end)
  end
end

-- <C-d>: folders. From live_grep/find_files: every folder of the project.
-- From a scoped picker (after a <C-f>/<C-g>/<C-e>/<C-d>): only folders of the current results.
local function folder_in_results(open_picker, label)
  return function(prompt_bufnr)
    local files, query
    if vim.b[prompt_bufnr].scoped then
      files, query = collect_files(prompt_bufnr)
    else
      files = vim.fn.systemlist { "rg", "--files", "--color=never" }
      query = action_state.get_current_picker(prompt_bufnr):_get_prompt()
    end
    if vim.tbl_isempty(files) then
      return
    end
    actions.close(prompt_bufnr)
    group_picker(files, query, open_picker, label, "Folders", folders_of, function(names)
      return table.concat(names, ", ")
    end)
  end
end

custom_actions.grep_extension_in_results = extension_in_results(grep_picker, "Grep")
custom_actions.files_extension_in_results = extension_in_results(files_picker, "Files")
custom_actions.grep_folder_in_results = folder_in_results(grep_picker, "Grep")
custom_actions.files_folder_in_results = folder_in_results(files_picker, "Files")

options = {
  defaults = {
    vimgrep_arguments = {
      "rg",
      "-L",
      "--color=never",
      "--no-heading",
      "--with-filename",
      "--line-number",
      "--column",
      "--smart-case",
      "--pcre2",
    },
    prompt_prefix = "   ",
    selection_caret = "  ",
    entry_prefix = "  ",
    initial_mode = "insert",
    selection_strategy = "reset",
    sorting_strategy = "ascending",
    layout_strategy = "horizontal",
    layout_config = {
      horizontal = {
        prompt_position = "top",
        preview_width = 0.60,
        results_width = 0.8,
      },
      vertical = {
        mirror = false,
      },
      width = 0.90,
      height = 0.92,
      preview_cutoff = 200,
    },
    file_sorter = require("telescope.sorters").get_fuzzy_file,
    file_ignore_patterns = { "node_modules" },
    generic_sorter = require("telescope.sorters").get_generic_fuzzy_sorter,
    path_display = { "truncate" },
    winblend = 0,
    border = {},
    borderchars = { "─", "│", "─", "│", "╭", "╮", "╯", "╰" },
    color_devicons = true,
    set_env = { ["COLORTERM"] = "truecolor" }, -- default = nil,
    file_previewer = require("telescope.previewers").vim_buffer_cat.new,
    grep_previewer = require("telescope.previewers").vim_buffer_vimgrep.new,
    qflist_previewer = require("telescope.previewers").vim_buffer_qflist.new,
    -- Developer configurations: Not meant for general override
    buffer_previewer_maker = require("telescope.previewers").buffer_previewer_maker,
    mappings = {
      n = { ["q"] = actions.close },
    },
  },
  pickers = {
    buffers = {
      show_all_buffers = true,
      sort_lastused = true,
      mappings = {
        n = {
          ["d"] = "delete_buffer",
        },
        i = {
          ["<C-d>"] = "delete_buffer",
        },
      },
    },
    find_files = {
      mappings = {
        i = {
          -- Fuzzy refine ("Freeze the current list and start a fuzzy search in the frozen list")
          ["<C-i>"] = actions.to_fuzzy_refine,

          -- Send to qflist or loclist
          ["<C-l>"] = actions.smart_send_to_loclist,
          ["<C-Space>"] = actions.smart_send_to_qflist,

          -- Multi selection open
          ["<CR>"] = custom_actions.multi_selection_open,
          ["<C-v>"] = custom_actions.multi_selection_vsplit,
          ["<C-X>"] = custom_actions.multi_selection_split,
          ["<C-T>"] = custom_actions.multi_selection_tab,
          -- Scoped search inside the current results: grep / filename / extension
          ["<C-f>"] = custom_actions.grep_in_results,
          ["<C-g>"] = custom_actions.files_in_results,
          ["<C-e>"] = custom_actions.files_extension_in_results,
          ["<C-d>"] = custom_actions.files_folder_in_results,
        },
        n = i,
      },
    },
    live_grep = {
      mappings = {
        i = {
          -- Fuzzy refine ("Freeze the current list and start a fuzzy search in the frozen list")
          ["<C-i>"] = actions.to_fuzzy_refine,

          -- Send to qflist or loclist
          ["<C-l>"] = actions.smart_send_to_loclist,
          ["<C-Space>"] = actions.smart_send_to_qflist,

          -- To quote prompt -> Pass to live_grep_args
          ["<C-k>"] = custom_actions.to_live_grep_args,

          -- Scoped search inside the current results: grep / filename / extension
          ["<C-f>"] = custom_actions.grep_in_results,
          ["<C-g>"] = custom_actions.files_in_results,
          ["<C-e>"] = custom_actions.grep_extension_in_results,
          ["<C-d>"] = custom_actions.grep_folder_in_results,
        },
        n = i,
      },
    },
  },

  extensions_list = { "themes", "terms", "fzf", "macrothis", "live_grep_args", "advanced_git_search" },
  extensions = {
    fzf = {
      fuzzy = true,
      override_generic_sorter = true,
      override_file_sorter = true,
      case_mode = "smart_case",
    },
    live_grep_args = {
      auto_quoting = true,
      mappings = {
        i = {
          -- Fuzzy refine ("Freeze the current list and start a fuzzy search in the frozen list")
          ["<C-i>"] = actions.to_fuzzy_refine,

          -- Send to qflist or loclist
          ["<C-l>"] = actions.smart_send_to_loclist,
          ["<C-Space>"] = actions.smart_send_to_qflist,

          -- Quote prompt, for passing parameters to vimgrep
          -- ["<C-k>"] = lga_actions.quote_prompt { prefix = "test" },
          ["<C-k>"] = lga_actions.quote_prompt { prefix = "test" },

          -- Scoped search inside the current results: grep / filename / extension / folder
          ["<C-f>"] = custom_actions.grep_in_results,
          ["<C-g>"] = custom_actions.files_in_results,
          ["<C-e>"] = custom_actions.grep_extension_in_results,
          ["<C-d>"] = custom_actions.grep_folder_in_results,
        },
      },
    },
    advanced_git_search = {
      diff_plugin = "diffview",
    },
  },
}

return options

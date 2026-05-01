local M = {}

local function resolve_dim(value, total)
  if value <= 1 then
    return math.max(1, math.floor(total * value))
  end
  return math.floor(value)
end

local function default_width()
  return math.max(40, math.floor(vim.o.columns * 0.7))
end

local function default_height()
  return math.max(6, math.floor(vim.o.lines * 0.6))
end

local function last_editor_row()
  -- 1-indexed row just above the cmdline. Statusline/winbar are inside this range.
  return vim.o.lines - vim.o.cmdheight
end

local function gutter_width(win)
  local info = vim.fn.getwininfo(win)
  if info and info[1] then
    return info[1].textoff or 0
  end
  return 0
end

-- Scroll the source window if needed so that `line2` sits high enough on
-- screen to leave room for the float (and its borders + statusline padding).
-- The user explicitly opted in to letting the source view auto-scroll.
local function ensure_room_below(source_win, line2, height)
  if not line2 or not vim.api.nvim_win_is_valid(source_win) then
    return
  end
  local desired_anchor_row = last_editor_row() - height - 3
  if desired_anchor_row < 1 then
    return
  end

  local sp = vim.fn.screenpos(source_win, line2, 1)
  if sp and sp.row > 0 and sp.row <= desired_anchor_row then
    return
  end

  local source_top_screen = vim.fn.win_screenpos(source_win)[1]
  local desired_row_in_win = desired_anchor_row - source_top_screen + 1
  if desired_row_in_win < 1 then
    return
  end

  vim.api.nvim_win_call(source_win, function()
    local view = vim.fn.winsaveview()
    view.topline = math.max(1, line2 - desired_row_in_win + 1)
    vim.fn.winrestview(view)
  end)
end

local function place_below(source_win, line1, line2, start_col, height, width)
  if not line2 or not vim.api.nvim_win_is_valid(source_win) then
    return nil
  end
  local buf = vim.api.nvim_win_get_buf(source_win)
  local line2_text = vim.api.nvim_buf_get_lines(buf, line2 - 1, line2, false)[1] or ""
  local last_col = math.max(0, #line2_text - 1)
  local sp_anchor = vim.fn.screenpos(source_win, line2, last_col + 1)
  if not sp_anchor or sp_anchor.row == 0 then
    return nil
  end

  -- Reserve 1 row for the source statusline + 1 row so the float's bottom
  -- border does not land on the source's last visible content line.
  local space_below = last_editor_row() - sp_anchor.row - 3
  if space_below < 5 then
    return nil
  end

  -- Align the float's left edge with the selection start (line1, start_col).
  local sp_start = vim.fn.screenpos(source_win, line1 or line2, start_col or 1)
  local col
  if sp_start and sp_start.col > 0 then
    col = sp_start.col - 1
  else
    col = vim.fn.win_screenpos(source_win)[2] - 1 + gutter_width(source_win)
  end

  return {
    relative = "editor",
    anchor = "NW",
    row = sp_anchor.row,
    col = col,
    height = math.min(height, space_below),
    width = width,
  }
end

function M.open(window_config, line1, line2, start_col)
  local cfg = window_config or {}
  local width = cfg.width and resolve_dim(cfg.width, vim.o.columns) or default_width()
  local max_height = cfg.height and resolve_dim(cfg.height, vim.o.lines) or default_height()
  -- Start with a minimal content area; M.append grows this up to max_height.
  local initial_height = 1

  local source_win = vim.api.nvim_get_current_win()
  -- Scroll source as if the float will grow to max height so a later resize
  -- never gets pushed off-screen.
  ensure_room_below(source_win, line2 or line1, max_height)
  local placement = place_below(source_win, line1, line2 or line1, start_col, initial_height, width)
  local opts
  if placement then
    opts = vim.tbl_extend("force", placement, {
      style = "minimal",
      border = cfg.border or "rounded",
      title = cfg.title or " Claude Explain ",
      title_pos = "center",
    })
  else
    opts = {
      relative = "editor",
      width = width,
      height = initial_height,
      row = math.floor((vim.o.lines - max_height) / 2),
      col = math.floor((vim.o.columns - width) / 2),
      style = "minimal",
      border = cfg.border or "rounded",
      title = cfg.title or " Claude Explain ",
      title_pos = "center",
    }
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = cfg.filetype or "markdown"

  local win = vim.api.nvim_open_win(buf, false, opts)

  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].conceallevel = 2
  vim.wo[win].winhighlight = "Normal:Normal,FloatBorder:FloatBorder"

  local close = function()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  vim.keymap.set("n", "q", close, { buffer = buf, nowait = true, silent = true })
  vim.keymap.set("n", "<Esc>", close, { buffer = buf, nowait = true, silent = true })

  local source_buf = vim.api.nvim_win_get_buf(source_win)
  local group = vim.api.nvim_create_augroup("VimAgentExplainAutoClose_" .. win, { clear = true })
  -- Absorb the CursorMoved that fires right after `:'<,'>cmd<CR>` (cursor jumps
  -- to '< when leaving visual mode) by ignoring close events for 200ms.
  local opened_at = vim.uv.hrtime()
  local grace_ns = 200 * 1e6
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertEnter", "BufLeave" }, {
    group = group,
    buffer = source_buf,
    callback = function()
      if (vim.uv.hrtime() - opened_at) < grace_ns then
        return
      end
      vim.defer_fn(function()
        if not vim.api.nvim_win_is_valid(win) then
          pcall(vim.api.nvim_del_augroup_by_id, group)
          return
        end
        if vim.api.nvim_get_current_win() == win then
          return
        end
        close()
        pcall(vim.api.nvim_del_augroup_by_id, group)
      end, 100)
    end,
  })

  return { buf = buf, win = win, width = width, max_height = max_height }
end

local function visual_rows(buf, width)
  if not vim.api.nvim_buf_is_valid(buf) or not width or width <= 0 then
    return 0
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local total = 0
  for _, line in ipairs(lines) do
    local w = vim.fn.strdisplaywidth(line)
    total = total + math.max(1, math.ceil(w / width))
  end
  return total
end

function M.append(state, lines)
  if not state or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  local last = vim.api.nvim_buf_line_count(state.buf)
  local first_line = vim.api.nvim_buf_get_lines(state.buf, 0, 1, false)[1]
  local start = (last == 1 and (first_line == nil or first_line == "")) and 0 or last
  vim.api.nvim_buf_set_lines(state.buf, start, -1, false, lines)
  if vim.api.nvim_win_is_valid(state.win) then
    if state.max_height and state.width then
      local desired = math.max(1, math.min(visual_rows(state.buf, state.width), state.max_height))
      local cfg = vim.api.nvim_win_get_config(state.win)
      if cfg.height ~= desired then
        cfg.height = desired
        pcall(vim.api.nvim_win_set_config, state.win, cfg)
      end
    end
    local count = vim.api.nvim_buf_line_count(state.buf)
    vim.api.nvim_win_set_cursor(state.win, { count, 0 })
  end
end

function M.set_status(state, message)
  if not state or not vim.api.nvim_win_is_valid(state.win) then
    return
  end
  local cfg = vim.api.nvim_win_get_config(state.win)
  cfg.title = message
  cfg.title_pos = "center"
  vim.api.nvim_win_set_config(state.win, cfg)
end

return M

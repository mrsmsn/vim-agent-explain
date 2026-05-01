local M = {}

local SPINNER_CHARS = { "-", "\\", "|", "/" }
local SPINNER_INTERVAL_MS = 90
local DEFAULT_RUNNING_LABEL = "Asking Claude…"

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
  local max_width = cfg.width and resolve_dim(cfg.width, vim.o.columns) or default_width()
  local max_height = cfg.height and resolve_dim(cfg.height, vim.o.lines) or default_height()
  local running_label = cfg.running_label
  if running_label == nil then
    running_label = DEFAULT_RUNNING_LABEL
  end

  local function spinner_line(idx)
    local body
    if running_label and running_label ~= "" then
      body = string.format("%s %s", SPINNER_CHARS[idx], running_label)
    else
      body = SPINNER_CHARS[idx]
    end
    return string.format("  %s  ", body)
  end

  local initial_text = spinner_line(1)
  local initial_width = math.max(1, math.min(vim.fn.strdisplaywidth(initial_text), max_width))
  local running_blend = cfg.running_blend
  if running_blend == nil then
    running_blend = 20
  end

  local source_win = vim.api.nvim_get_current_win()
  -- Scroll source as if the float will grow to max height so a later resize
  -- never gets pushed off-screen.
  ensure_room_below(source_win, line2 or line1, max_height)
  -- Open as a small 3-row bordered translucent box hosting the spinner.
  local placement = place_below(source_win, line1, line2 or line1, start_col, 3, max_width)
  local border = cfg.border or "rounded"
  local opts
  if placement then
    opts = vim.tbl_extend("force", placement, {
      width = initial_width,
      height = 3,
      style = "minimal",
      border = border,
    })
  else
    opts = {
      relative = "editor",
      width = initial_width,
      height = 3,
      row = math.floor((vim.o.lines - max_height) / 2),
      col = math.floor((vim.o.columns - max_width) / 2),
      style = "minimal",
      border = border,
    }
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = cfg.filetype or "markdown"

  local win = vim.api.nvim_open_win(buf, false, opts)

  vim.wo[win].wrap = true
  -- linebreak=false: break at any character (fits Japanese / CJK better than
  -- breakat-based wrapping which only knows ASCII whitespace/punctuation).
  vim.wo[win].linebreak = false
  vim.wo[win].breakindent = true
  vim.wo[win].conceallevel = 2
  vim.wo[win].winhighlight = "Normal:Normal,FloatBorder:FloatBorder"
  vim.wo[win].winblend = running_blend

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "", initial_text, "" })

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

  local state = {
    buf = buf,
    win = win,
    max_width = max_width,
    max_height = max_height,
    is_running = true,
    original_border = cfg.border or "rounded",
    original_title = cfg.title or " Claude Explain ",
    spinner_index = 1,
  }

  state.spinner_timer = vim.uv.new_timer()
  state.spinner_timer:start(
    SPINNER_INTERVAL_MS,
    SPINNER_INTERVAL_MS,
    vim.schedule_wrap(function()
      if
        not state.is_running
        or not vim.api.nvim_win_is_valid(state.win)
        or not vim.api.nvim_buf_is_valid(state.buf)
      then
        M._stop_spinner(state)
        return
      end
      state.spinner_index = (state.spinner_index % #SPINNER_CHARS) + 1
      pcall(
        vim.api.nvim_buf_set_lines,
        state.buf,
        1,
        2,
        false,
        { spinner_line(state.spinner_index) }
      )
    end)
  )

  return state
end

function M._stop_spinner(state)
  if state and state.spinner_timer then
    pcall(function()
      state.spinner_timer:stop()
    end)
    pcall(function()
      state.spinner_timer:close()
    end)
    state.spinner_timer = nil
  end
end

local function exit_running(state)
  if not state or not state.is_running then
    return
  end
  state.is_running = false
  M._stop_spinner(state)
  if vim.api.nvim_buf_is_valid(state.buf) then
    vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, {})
  end
  if vim.api.nvim_win_is_valid(state.win) then
    vim.wo[state.win].winblend = 0
    local cfg = vim.api.nvim_win_get_config(state.win)
    cfg.border = state.original_border
    cfg.title = state.original_title
    cfg.title_pos = "center"
    pcall(vim.api.nvim_win_set_config, state.win, cfg)
  end
end

local MIN_WIDTH = 30

local function content_size(buf, max_width)
  if not vim.api.nvim_buf_is_valid(buf) then
    return MIN_WIDTH, 1
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local longest = 0
  for _, line in ipairs(lines) do
    local w = vim.fn.strdisplaywidth(line)
    if w > longest then
      longest = w
    end
  end
  local width = math.max(MIN_WIDTH, math.min(longest, max_width))
  local rows = 0
  for _, line in ipairs(lines) do
    local w = vim.fn.strdisplaywidth(line)
    rows = rows + math.max(1, math.ceil(w / math.max(1, width)))
  end
  return width, rows
end

function M.append(state, lines)
  if not state or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  exit_running(state)

  local last = vim.api.nvim_buf_line_count(state.buf)
  local first_line = vim.api.nvim_buf_get_lines(state.buf, 0, 1, false)[1]
  local start = (last == 1 and (first_line == nil or first_line == "")) and 0 or last
  vim.api.nvim_buf_set_lines(state.buf, start, -1, false, lines)

  if vim.api.nvim_win_is_valid(state.win) and state.max_width and state.max_height then
    local w, h = content_size(state.buf, state.max_width)
    h = math.min(h, state.max_height)
    local cfg = vim.api.nvim_win_get_config(state.win)
    -- Grow only; never shrink while content streams in.
    local new_w = math.max(cfg.width or 0, w)
    local new_h = math.max(cfg.height or 0, h)
    if cfg.width ~= new_w or cfg.height ~= new_h then
      cfg.width = new_w
      cfg.height = new_h
      pcall(vim.api.nvim_win_set_config, state.win, cfg)
    end
    if vim.api.nvim_buf_line_count(state.buf) > 0 then
      vim.api.nvim_win_set_cursor(state.win, { 1, 0 })
    end
  end
end

function M.set_status(state, message)
  if not state or not vim.api.nvim_win_is_valid(state.win) then
    return
  end
  exit_running(state)
  local cfg = vim.api.nvim_win_get_config(state.win)
  cfg.title = message
  cfg.title_pos = "center"
  pcall(vim.api.nvim_win_set_config, state.win, cfg)
end

return M

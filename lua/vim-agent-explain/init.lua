local window = require("vim-agent-explain.window")

local M = {}

M.config = {
  command = "claude",
  args = { "-p" },
  prompt = "explain this",
  window = {
    border = "rounded",
    title = " Claude Explain ",
    filetype = "markdown",
  },
  use_relative_path = true,
}

M._current = nil

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
end

local function resolve_lines(line1, line2)
  if not line1 or line1 == 0 then
    line1 = vim.api.nvim_win_get_cursor(0)[1]
  end
  line2 = (line2 == nil or line2 == 0) and line1 or line2
  if line1 > line2 then
    line1, line2 = line2, line1
  end
  return line1, line2
end

local function build_line_ref(line1, line2)
  if line1 == line2 then
    return tostring(line1)
  end
  return ("%d-%d"):format(line1, line2)
end

local function detect_start_col(line1, line2, range)
  if not range or range < 2 then
    return 1
  end
  local lt = vim.fn.getpos("'<")
  local gt = vim.fn.getpos("'>")
  if lt[2] == line1 and gt[2] == line2 then
    return math.max(1, lt[3])
  end
  return 1
end

local function buffer_path()
  local name = vim.api.nvim_buf_get_name(0)
  if name == nil or name == "" then
    return nil
  end
  if M.config.use_relative_path then
    return vim.fn.fnamemodify(name, ":.")
  end
  return name
end

function M.explain(opts)
  opts = opts or {}
  local path = buffer_path()
  if not path then
    vim.notify("[vim-agent-explain] save the buffer before requesting an explanation", vim.log.levels.ERROR)
    return
  end

  local line1, line2 = resolve_lines(opts.line1, opts.line2)
  local line_ref = build_line_ref(line1, line2)
  local target = ("@%s#%s"):format(path, line_ref)
  local start_col = detect_start_col(line1, line2, opts.range)

  if M._current and vim.api.nvim_win_is_valid(M._current.win) then
    vim.api.nvim_win_close(M._current.win, true)
  end

  local state = window.open(M.config.window, line1, line2, start_col)
  M._current = state
  window.append(state, { ("hello %s"):format(target) })
end

return M

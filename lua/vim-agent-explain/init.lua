local window = require("vim-agent-explain.window")
local job = require("vim-agent-explain.job")

local M = {}

local DEFAULT_PROMPTS = {
  en = "List the language constructs, syntax features, and idioms used in the selection "
    .. "in the form `- **name**: explanation`. "
    .. "Lead with a single concise sentence describing what the logic does.",
  ja = "選択範囲のコードで使われている言語機能・構文・イディオムを "
    .. "`- **名称**: 説明` 形式の箇条書きで列挙。"
    .. "ロジック自体の説明は先頭で簡潔に1文で書くこと。",
}

local function default_prompt(lang)
  return DEFAULT_PROMPTS[lang] or DEFAULT_PROMPTS.en
end

M.config = {
  command = "claude",
  args = { "-p", "--model", "haiku", "--no-session-persistence" },
  language = "en",
  prompt = nil,
  window = {
    border = "rounded",
    title = " Claude Explain ",
    filetype = "markdown",
  },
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

local function get_selection(line1, line2, range)
  local fallback = function()
    return vim.api.nvim_buf_get_lines(0, line1 - 1, line2, false)
  end
  if not range or range < 2 then
    return fallback()
  end
  local lt = vim.fn.getpos("'<")
  local gt = vim.fn.getpos("'>")
  if lt[2] ~= line1 or gt[2] ~= line2 then
    return fallback()
  end
  local mode = vim.fn.visualmode()
  if mode == nil or mode == "" then
    return fallback()
  end
  local ok, region = pcall(vim.fn.getregion, lt, gt, { type = mode })
  if ok and region and #region > 0 then
    return region
  end
  return fallback()
end

local function build_argv(prompt)
  local argv = { M.config.command }
  for _, a in ipairs(M.config.args or {}) do
    argv[#argv + 1] = a
  end
  argv[#argv + 1] = prompt
  return argv
end

function M.explain(opts)
  opts = opts or {}

  if vim.fn.executable(M.config.command) == 0 then
    vim.notify(
      ("[vim-agent-explain] %q not found on $PATH"):format(M.config.command),
      vim.log.levels.ERROR
    )
    return
  end

  local line1, line2 = resolve_lines(opts.line1, opts.line2)
  local snippet = table.concat(get_selection(line1, line2, opts.range), "\n")
  local filetype = vim.bo.filetype or ""
  local instruction = M.config.prompt or default_prompt(M.config.language or "en")
  local prompt = ("```%s\n%s\n```\n\n%s"):format(filetype, snippet, instruction)
  local start_col = detect_start_col(line1, line2, opts.range)

  if M._current then
    if vim.api.nvim_win_is_valid(M._current.win) then
      vim.api.nvim_win_close(M._current.win, true)
    end
    job.stop(M._current.job_id)
  end

  local state = window.open(M.config.window, line1, line2, start_col)
  M._current = state
  window.set_status(state, " Claude Explain (running) ")

  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(state.win),
    once = true,
    callback = function()
      job.stop(state.job_id)
      if M._current == state then
        M._current = nil
      end
    end,
  })

  local stderr_chunks = {}
  local stdout_buffer = job.make_line_buffer(function(lines)
    vim.schedule(function()
      window.append(state, lines)
    end)
  end)
  local stderr_buffer = job.make_line_buffer(function(lines)
    for _, l in ipairs(lines) do
      stderr_chunks[#stderr_chunks + 1] = l
    end
  end)

  state.job_id = job.run(build_argv(prompt), {
    on_stdout = function(_, data)
      stdout_buffer.push(data)
    end,
    on_stderr = function(_, data)
      stderr_buffer.push(data)
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        stdout_buffer.flush()
        stderr_buffer.flush()
        if code ~= 0 then
          local err = { "", ("**error: %s exited with %d**"):format(M.config.command, code) }
          for _, l in ipairs(stderr_chunks) do
            err[#err + 1] = l
          end
          window.append(state, err)
          window.set_status(state, " Claude Explain (error) ")
        else
          window.set_status(state, M.config.window.title or " Claude Explain ")
        end
      end)
    end,
  })
end

return M

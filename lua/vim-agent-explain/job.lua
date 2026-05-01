local M = {}

local function sanitize(line)
  -- Carriage-return-based line overwrites: keep only the final segment.
  local last_cr = line:find("\r[^\r]*$")
  if last_cr then
    line = line:sub(last_cr + 1)
  end
  -- Strip ANSI CSI sequences, e.g. \x1b[0m, \x1b[?25l.
  line = line:gsub("\27%[[%d;%?]*[%a@]", "")
  -- Strip ANSI OSC sequences, e.g. \x1b]0;title\x07.
  line = line:gsub("\27%][^\7\27]*[\7\27]\\?", "")
  -- Strip lone escapes (e.g. \x1bM reverse line feed).
  line = line:gsub("\27.", "")
  return line
end

-- jobstart's on_stdout/on_stderr emit chunks split on newlines. The last
-- element of `data` is a partial line that must be carried over to the next
-- call. This helper buffers partials, sanitizes ANSI / CR control codes, and
-- invokes `append_fn` with complete lines only. Call `flush()` once the
-- channel closes to drain the trailing partial.
function M.make_line_buffer(append_fn)
  local pending = ""
  return {
    push = function(data)
      if not data or #data == 0 then
        return
      end
      for i = 1, #data do
        data[i] = sanitize(data[i])
      end
      data[1] = pending .. data[1]
      pending = data[#data]
      data[#data] = nil
      if #data > 0 then
        append_fn(data)
      end
    end,
    flush = function()
      if pending ~= "" then
        append_fn({ pending })
        pending = ""
      end
    end,
  }
end

M._sanitize = sanitize

function M.run(cmd, opts)
  return vim.fn.jobstart(cmd, {
    stdout_buffered = false,
    stderr_buffered = false,
    on_stdout = opts.on_stdout,
    on_stderr = opts.on_stderr,
    on_exit = opts.on_exit,
  })
end

function M.stop(job_id)
  if job_id and job_id > 0 then
    pcall(vim.fn.jobstop, job_id)
  end
end

return M

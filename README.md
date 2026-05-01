# vim-agent-explain

Ask the `claude` CLI to explain the current line or visual selection from
inside Neovim. The result is shown in a floating window anchored to the
selection.

> **Status:** initial release. The CLI invocation is intentionally mocked —
> the floating window currently shows `hello @<file>#<line-ref>` so that the
> command wiring, range handling and window plumbing can be validated before
> wiring the real `claude -p` call.

## Requirements

- Neovim 0.10+
- A saved buffer (the buffer file name is used as the `@file` reference)
- `claude` CLI on `$PATH` (only enforced once the mock is replaced)

## Install (LazyVim / lazy.nvim)

```lua
-- ~/.config/nvim/lua/plugins/agent-explain.lua
return {
  "mrsmsn/vim-agent-explain",
  cmd = "AgentExplain",
  keys = {
    { "<leader>ae", "<Plug>(AgentExplain)", mode = "n", desc = "Agent: explain line" },
    { "<leader>ae", "<Plug>(AgentExplain)", mode = "x", desc = "Agent: explain range" },
  },
  opts = {},
}
```

`opts = {}` calls `require("vim-agent-explain").setup({})` with defaults.
Pass overrides as needed (see [Configuration](#configuration)).

## Usage

- `:AgentExplain` on a normal-mode cursor line sends `@path/to/file#42`.
- `:'<,'>AgentExplain` on a visual selection sends `@path/to/file#10-25`.
- Inside the floating window, press `q` or `<Esc>` to close.
- A 100ms-debounced timer triggered by
  `CursorMoved`/`CursorMovedI`/`InsertEnter`/`BufLeave` closes the float
  unless the float is the current window. `<C-w>w` into the float to read
  it without it auto-closing.
- Re-running `:AgentExplain` always closes the previous float first.

## Configuration

```lua
require("vim-agent-explain").setup({
  command = "claude",
  args    = { "-p" },                 -- claude --print non-interactive mode
  prompt  = "explain this",           -- appended after the @file#line reference
  window = {
    -- width / height: omit for adaptive defaults (~50% of editor width
    -- clamped to 40..80 columns, ~30% of editor height clamped to 6..15 rows).
    -- Pass a fraction (0..1) of editor size or an absolute integer to override.
    border   = "rounded",
    title    = " Claude Explain ",
    filetype = "markdown",
  },
  use_relative_path = true,           -- @./relative/path vs @/absolute/path
})
```

## Roadmap

- Replace the mock with `vim.fn.jobstart({ "claude", "-p", prompt }, ...)`,
  streaming `on_stdout` chunks into the floating window.
- `vim.fn.executable("claude")` pre-flight check.
- Cancellation via `q` while the job is running.
- Optional `--output-format json` consumption for richer metadata.

## License

[MIT](./LICENSE)

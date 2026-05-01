# vim-agent-explain

[![lint](https://github.com/mrsmsn/vim-agent-explain/actions/workflows/lint.yml/badge.svg)](https://github.com/mrsmsn/vim-agent-explain/actions/workflows/lint.yml)

A learning aid for Neovim: hand the current line or visual selection to
the `claude` CLI and get back a bullet-list breakdown of the language
constructs, syntax features, and standard library / framework idioms used
in the snippet. Business-logic summaries are explicitly skipped — the
focus is fast syntax comprehension for someone studying the language.
Output is streamed into a floating window anchored to the selection.

## Requirements

- Neovim 0.10+
- `claude` CLI on `$PATH`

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

- `:AgentExplain` on a normal-mode cursor line, or
  `:'<,'>AgentExplain` on a visual selection, sends a prompt like:

  ````
  ```lua
  local function double(x)
    return x * 2
  end
  ```

  List the language constructs, syntax features, and idioms used in the
  selection in the form `- **name**: explanation`. Lead with a single
  concise sentence describing what the logic does.
  ````

  And gets back something like:

  ```
  Doubles a number.

  - **local**: declares a function-scoped variable (here, `double`)
  - **function ... end**: function literal syntax; assigned to `double`
  - **return**: produces the function's result and exits
  - **`*`**: arithmetic multiplication on numbers
  ```

  Only the selected code and the buffer's filetype are sent — no `@path`
  reference, so Claude does not load the rest of the file. Combined with
  `--model haiku` and `--no-session-persistence`, round-trips stay snappy.
- Inside the floating window, press `q` or `<Esc>` to close.
- A 100ms-debounced timer triggered by
  `CursorMoved`/`CursorMovedI`/`InsertEnter`/`BufLeave` closes the float
  unless the float is the current window. `<C-w>w` into the float to read
  it without it auto-closing.
- Re-running `:AgentExplain` always closes the previous float first.

## Configuration

```lua
require("vim-agent-explain").setup({
  command  = "claude",
  args     = { "-p", "--model", "haiku", "--no-session-persistence" },
  language = "en",   -- "en" or "ja"; selects the built-in syntax-list prompt
  prompt   = nil,    -- override; nil uses the prompt for `language`
  window = {
    -- width / height: omit for adaptive defaults (~70% of editor width
    -- with a 40-column floor, ~60% of editor height with a 6-row floor).
    -- Pass a fraction (0..1) of editor size or an absolute integer to override.
    border        = "rounded",
    title         = " Claude Explain ",
    filetype      = "markdown",
    running_label = "Asking Claude…",  -- shown next to the spinner while waiting
    running_blend = 80,                -- winblend (0..100) while running; higher = more transparent
  },
})
```

To get Japanese explanations:

```lua
require("vim-agent-explain").setup({ language = "ja" })
```

To use a fully custom prompt (the `language` setting is ignored when
`prompt` is non-nil):

```lua
require("vim-agent-explain").setup({
  prompt = "Explain like I'm five. One paragraph.",
})
```

## Development

Static analysis runs on every push / PR via GitHub Actions
(`.github/workflows/lint.yml`):

- [`luacheck`](https://github.com/lunarmodules/luacheck) — Lua linter.
  Configured via `.luacheckrc` (LuaJIT std, `vim` global allow-listed).
- [`stylua`](https://github.com/JohnnyMorganz/StyLua) — Lua formatter.
  Configured via `stylua.toml` (2-space indent, double quotes).

To run locally:

```bash
# luacheck (install once via luarocks against Lua 5.1)
luarocks --lua-version=5.1 install luacheck
luacheck lua plugin

# stylua
brew install stylua            # or cargo install stylua
stylua --check lua plugin      # check only
stylua lua plugin              # auto-format
```

## Roadmap

- Optional `--output-format json` consumption for richer metadata.
- Inline replacement / clipboard copy commands (similar to vim-translator's
  `:TranslateR` / `:TranslateX`).
- Multi-session continuation (chat-style follow-ups against the same prompt).

## License

[MIT](./LICENSE)

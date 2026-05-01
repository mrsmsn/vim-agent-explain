if vim.g.loaded_vim_agent_explain == 1 then
  return
end
vim.g.loaded_vim_agent_explain = 1

vim.api.nvim_create_user_command("AgentExplain", function(opts)
  require("vim-agent-explain").explain({
    line1 = opts.line1,
    line2 = opts.line2,
    range = opts.range,
  })
end, {
  range = true,
  desc = "Ask Claude to explain the current line or visual range",
})

vim.keymap.set(
  "n",
  "<Plug>(AgentExplain)",
  "<cmd>AgentExplain<cr>",
  { silent = true, desc = "Agent: explain current line" }
)

vim.keymap.set(
  "x",
  "<Plug>(AgentExplain)",
  ":<C-u>'<,'>AgentExplain<cr>",
  { silent = true, desc = "Agent: explain visual range" }
)

std = "luajit"
cache = true
codes = true

globals = {
  "vim",
}

ignore = {
  "631", -- max_line_length
}

files["lua/"] = {}
files["plugin/"] = {}

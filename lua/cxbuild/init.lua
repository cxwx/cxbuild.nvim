-- cxbuild.nvim: auto-detect build system, pin per project, route actions
local M = {}

-- 同目录内自上而下优先; 跨目录就近优先(子目录覆盖上层, monorepo 子项目)
-- 无 git root 时命中即停, 免得捡到 $HOME 散落 Makefile
M.rules = {
  { id = "cmake", markers = { "CMakeLists.txt", "CMakePresets.json" } },
  { id = "meson", markers = { "meson.build" } },
  { id = "xmake", markers = { "xmake.lua" } },
  { id = "cargo", markers = { "Cargo.toml" } },
  { id = "bazel", markers = { "WORKSPACE", "WORKSPACE.bazel", "MODULE.bazel" } },
  { id = "zig",   markers = { "build.zig" } },
  { id = "go",    markers = { "go.mod" } },
  { id = "ninja", markers = { "build.ninja" } },
  { id = "make",  markers = { "GNUmakefile", "Makefile", "makefile" } },
  { id = "just",  markers = { "justfile", "Justfile" } },
  { id = "npm",   markers = { "package.json" } },
}

M.route = {}      -- setup{route=} 注入: { id = { action = "cmd<CR>" | "cmd " | function } }
M.fallback = {}   -- setup{fallback=} 注入: 无 marker 兜底 { { id=, ft={...} } }, 按 ft 命中首个
M.persist = true  -- pin 持久化到 <root>/cxbuild (可见文件, 好发现好删)

local pins = {}   -- [root] = id | false (已读过文件, 无 pin)

function M.setup(opts)
  opts = opts or {}
  if opts.rules then M.rules = opts.rules end
  M.route = opts.route or M.route
  M.fallback = opts.fallback or M.fallback
  M.persist = opts.persist ~= false
  M.command()
end

-- 候选列表: 就近目录优先, 同目录按 rules 优先; 每个 { id=, dir=, marker= }
function M.detect(bufnr)
  bufnr = bufnr or 0
  local name = vim.api.nvim_buf_get_name(bufnr)
  local dir = vim.uv.cwd() or "."
  if name ~= "" then dir = vim.fs.dirname(vim.fs.normalize(name)) or dir end
  local stop = vim.fs.root(dir, { ".git" })
  local out = {}
  local d = dir
  while d do
    for _, r in ipairs(M.rules) do
      for _, m in ipairs(r.markers) do
        if vim.uv.fs_stat(vim.fs.joinpath(d, m)) then
          out[#out + 1] = { id = r.id, dir = d, marker = m }
          break
        end
      end
    end
    if #out > 0 and not stop then break end  -- 无 git root: 找到即停
    if d == stop then break end              -- git root 收完(含)为止
    local parent = vim.fs.dirname(d)
    if parent == d then break end            -- 到文件系统根
    d = parent
  end
  if #out == 0 then  -- 兜底: 无 marker 按 ft 出伪 entry, id 照常 route/pin/pick
    local ft = vim.bo[bufnr].filetype
    for _, f in ipairs(M.fallback) do
      if vim.tbl_contains(f.ft, ft) then
        out[1] = { id = f.id, dir = dir, marker = "ft:" .. ft }
        break
      end
    end
  end
  return out
end

-- pin 键: 项目 git root, 无则 cwd
function M.pinkey()
  return vim.fs.root(0, { ".git" }) or vim.fs.normalize(vim.uv.cwd() or ".")
end

local function getpin(root)
  local p = pins[root]
  if p ~= nil then return p end  -- false = 文件已读过, 无 pin
  p = false
  if M.persist then
    local ok, lines = pcall(vim.fn.readfile, vim.fs.joinpath(root, "cxbuild"))
    local id = ok and type(lines) == "table" and lines[1] and vim.trim(lines[1]) or ""
    if id ~= "" then p = id end
  end
  pins[root] = p
  return p
end

-- 返回 current, pinned; pin 了但标记已删仍生效(给提示用)
function M.current()
  local root = M.pinkey()
  local pin = getpin(root)
  local det = M.detect()
  if pin then
    for _, e in ipairs(det) do
      if e.id == pin then return e, true end
    end
    return { id = pin, dir = root, marker = "pinned" }, true
  end
  return det[1], false
end

-- pin("make") / pin("clear"); 持久化: 写/删 <root>/cxbuild 单行文件
function M.pin(arg)
  local root = M.pinkey()
  if not arg or arg == "" or arg == "clear" then
    pins[root] = nil
    if M.persist then pcall(os.remove, vim.fs.joinpath(root, "cxbuild")) end
  else
    pins[root] = arg
    if M.persist then pcall(vim.fn.writefile, { arg }, vim.fs.joinpath(root, "cxbuild")) end
  end
  M.status()
end

function M.status()
  local c, pinned = M.current()
  if not c then return vim.notify("cxbuild: no build system detected", vim.log.levels.WARN) end
  vim.notify(("cxbuild: %s%s (%s @ %s)"):format(c.id, pinned and " [pin]" or "", c.marker, c.dir))
end

-- 路由语义: string 含 <CR> 后缀 → vim.cmd 立即执行; 不含 → feedkeys 留在 cmdline 补参数; function → 调用
function M.exec(action)
  local c = M.current()
  if not c then return vim.notify("cxbuild: no build system detected", vim.log.levels.WARN) end
  local cmd = (M.route[c.id] or {})[action]
  if type(cmd) == "function" then return cmd(c) end
  if not cmd then
    return vim.notify(("cxbuild: %s has no route for %s, add it in setup{route=}"):format(c.id, action), vim.log.levels.WARN)
  end
  if cmd:find("<CR>$") then
    vim.cmd((cmd:gsub("<CR>$", "")))
  else
    vim.api.nvim_feedkeys(":" .. cmd, "n", false)  -- 留在 cmdline 补 target/args
  end
end

function M.pick()
  local det = M.detect()
  if #det == 0 then return vim.notify("cxbuild: no build system detected", vim.log.levels.WARN) end
  local root = M.pinkey()
  vim.ui.select(det, {
    prompt = "cxbuild",
    format_item = function(e)
      return (getpin(root) == e.id and "* " or "  ") .. e.id .. "  " .. e.marker .. "  " .. e.dir
    end,
  }, function(e) if e then M.pin(e.id) end end)
end

function M.command()
  if vim.fn.exists(":CxBuild") == 2 then return end
  vim.api.nvim_create_user_command("CxBuild", function(o)
    local a = vim.trim(o.args)
    if a == "" then return M.pick() end
    M.pin(a)
  end, {
    nargs = "?",
    desc = "cxbuild: detect/switch build system",
    complete = function()
      local t = {}
      for _, e in ipairs(M.detect()) do t[#t + 1] = e.id end
      t[#t + 1] = "clear"
      return t
    end,
  })
end

return M

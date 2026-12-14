-- Pokemon Transfer core, started as:  lovec.exe <this folder> <job file>
-- (also runs under plain LuaJIT:  luajit main.lua <job file>)
local function here()
  local src = debug.getinfo(1, "S").source or ""
  return (src:gsub("^@", ""):match("^(.*)[/\\][^/\\]*$")) or "."
end

local function run(jobPath)
  local dir = here()
  if love and love.filesystem and love.filesystem.getSource then dir = love.filesystem.getSource() end
  local Extract
  if love and love.filesystem and love.filesystem.load then
    Extract = assert(love.filesystem.load("extract.lua"))()
  else
    Extract = assert(loadfile(dir .. "/extract.lua"))()
  end
  local job = assert(loadfile(jobPath))()
  local ok, err = pcall(Extract.run, job)
  if not ok then
    local f = io.open(job.report, "wb")
    if f then
      f:write("ERROR\t" .. tostring(err):gsub("[\r\n]+", " | ") .. "\n")
      f:close()
    end
    return 1
  end
  return 0
end

if love then
  function love.load(args)
    local code = 1
    if args and args[1] then code = run(args[1]) end
    love.event.quit(code)
  end
else
  os.exit(run(arg[1]))
end

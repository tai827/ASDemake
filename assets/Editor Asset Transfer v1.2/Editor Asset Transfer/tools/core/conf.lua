-- Pokemon Transfer core: runs with no window (started by PokemonTransfer.ps1).
function love.conf(t)
  t.identity = "pokemon-transfer"
  t.console = false
  for _, name in ipairs({ "window", "graphics", "audio", "sound", "joystick", "physics",
    "video", "touch", "mouse", "keyboard", "font", "image", "thread", "math", "data", "timer", "system" }) do
    t.modules[name] = false
  end
end

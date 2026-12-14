-- Pash's Modloader bundle, made by Mod Converter 1.1.0.
--
-- Every mod below sits unchanged in parts/<id>/. Each has an ON/OFF switch in
-- START > MODS > Tais Color Mod Bundle > MOD OPTIONS (and the launcher's mod settings).
-- A part runs only while its switch is ON and it is made for the game being
-- played. Switch changes take effect the next time the game starts.
local PARTS = {
  { id = "Sandslash", name = "Sandslash", label = "SANDSLASH", dir = "parts/Sandslash", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Shiny_Espeon", name = "Shiny Espeon", label = "SHINY ESPEON", dir = "parts/Shiny_Espeon", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Rapidash_Shiny", name = "Rapidash Shiny", label = "RAPIDASH SHINY", dir = "parts/Rapidash_Shiny", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Mareep_Line", name = "Mareep Line", label = "MAREEP LINE", dir = "parts/Mareep_Line", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Purple_Charizard", name = "Purple Charizard", label = "PURPLE CHARIZARD", dir = "parts/Purple_Charizard", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Medela_Pikachu", name = "Medela Pikachu", label = "MEDELA PIKACHU", dir = "parts/Medela_Pikachu", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Gen2_Ariados", name = "Gen2 Ariados", label = "GEN2 ARIADOS", dir = "parts/Gen2_Ariados", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Blue_Magcargo", name = "Blue Magcargo", label = "BLUE MAGCARGO", dir = "parts/Blue_Magcargo", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
  { id = "Spinarck_test", name = "Spinarck Test", label = "SPINARCK TEST", dir = "parts/Spinarck_test", entry = "main.lua", games = { "firered", "leafgreen", "ruby", "sapphire" }, gens = { 3 } },
}

return function(mod)
  local schema = {}
  for _, p in ipairs(PARTS) do
    schema[#schema + 1] = { key = "on_" .. p.id, type = "toggle", label = p.label, default = true }
  end
  mod.options:define(schema)

  -- the game being played; without engine access, fall back to generation
  local version
  do
    local ok, GameVersion = pcall(require, "src.core.GameVersion")
    if ok and type(GameVersion) == "table" and type(GameVersion.get) == "function" then
      local okV, v = pcall(GameVersion.get)
      if okV and type(v) == "string" then version = v end
    end
  end
  local function madeForThisGame(p)
    if version then
      for _, g in ipairs(p.games) do if g == version then return true end end
      return #p.games == 0
    end
    for _, gen in ipairs(p.gens) do if gen == mod.generation then return true end end
    return #p.gens == 0
  end

  -- What a part sees as `mod`: the bundle's mod, pointed at the part's folder.
  local function partApi(p)
    local dir = p.dir
    local function inside(rel)
      if rel == nil or rel == "" then return dir end
      return dir .. "/" .. rel
    end
    local api = setmetatable({}, { __index = mod })
    api.path = mod.path .. "/" .. dir
    -- What the part changed, so a part that crashes can be undone the way
    -- the loader undoes a crashing mod: records put back, handlers removed.
    local undo, removers = {}, {}
    local function track(remove)
      if type(remove) == "function" then removers[#removers + 1] = remove end
      return remove
    end
    -- own events / hooks tables: editor mods replace events.on on the table
    -- they are given, and that must not reach the next part
    api.events = setmetatable({
      on = function(_, name, callback, priority) return track(mod.events:on(name, callback, priority)) end,
    }, { __index = mod.events })
    api.hooks = setmetatable({
      wrap = function(_, name, callback, priority) return track(mod.hooks:wrap(name, callback, priority)) end,
    }, { __index = mod.hooks })
    local WRITES = { register = true, override = true, patch = true, remove = true }
    local function copy(v)
      if type(v) ~= "table" then return v end
      local out = {}
      for k, c in pairs(v) do out[k] = copy(c) end
      return out
    end
    api.content = setmetatable({}, { __index = function(t, name)
      local real = mod.content[name]
      if type(real) ~= "table" then return real end
      local view = setmetatable({}, { __index = function(v, method)
        local fn = real[method]
        if type(fn) ~= "function" then return fn end
        local call
        if WRITES[method] then
          call = function(_, id, ...)
            local ok, before = pcall(real.get, real, id)
            if ok then undo[#undo + 1] = { real = real, name = name, id = id, before = copy(before) } end
            return fn(real, id, ...)
          end
        else
          call = function(_, ...) return fn(real, ...) end
        end
        rawset(v, method, call)
        return call
      end })
      rawset(t, name, view)
      return view
    end })
    api._bundleUndo = function()
      for i = #removers, 1, -1 do pcall(removers[i]) end
      for i = #undo, 1, -1 do
        local u = undo[i]
        -- a record that didn't resolve before is left alone: removing it
        -- could delete a base-game record the registry can't see
        if u.before ~= nil then
          local ok, err = pcall(u.real.override, u.real, u.id, u.before)
          if not ok then ok = pcall(u.real.patch, u.real, u.id, u.before) end
          if not ok then mod.log:warn("could not undo the change to %s.%s: %s", tostring(u.name), tostring(u.id), tostring(err)) end
        end
      end
    end
    function api:read(rel) return mod:read(inside(rel)) end
    function api:list(rel) return mod:list(inside(rel)) end
    function api:info(rel) return mod:info(inside(rel)) end
    local assets = mod.assets
    api.assets = setmetatable({
      path = function(_, rel) return assets:path(inside(rel)) end,
      image = function(_, rel) return assets:image(inside(rel)) end,
      list = function(_, rel) return assets:list(inside(rel)) end,
      info = function(_, rel) return assets:info(inside(rel)) end,
    }, { __index = assets })
    -- a part's own options join the bundle's list, shown under its switch
    local prefix = p.id .. "__"
    api.options = {
      define = function(_, rows)
        for _, row in ipairs(rows) do
          local copy = {}
          for k, v in pairs(row) do copy[k] = v end
          copy.key = prefix .. row.key
          if copy.label then copy.label = "  " .. copy.label end
          if type(row.visible_if) == "table" and type(row.visible_if.key) == "string" then
            local cond = {}
            for k, v in pairs(row.visible_if) do cond[k] = v end
            cond.key = prefix .. cond.key
            copy.visible_if = cond
          else
            copy.visible_if = { key = "on_" .. p.id, equals = true }
          end
          schema[#schema + 1] = copy
        end
        mod.options:define(schema)
        return rows
      end,
      get = function(_, key) return mod.options:get(prefix .. key) end,
    }
    return api
  end

  for _, p in ipairs(PARTS) do
    if mod.options:get("on_" .. p.id) == false then
      mod.log:info("%s is switched off", p.name)
    elseif not madeForThisGame(p) then
      mod.log:info("%s is not made for this game", p.name)
    else
      local api = partApi(p)
      local body = mod:read(p.dir .. "/" .. p.entry)
      local ok, result = false, "missing " .. p.dir .. "/" .. p.entry
      if body then
        local chunk, err = load(body, "@" .. api.path .. "/" .. p.entry)
        if chunk then ok, result = pcall(chunk, api) else result = err end
        if ok and type(result) == "function" then ok, result = pcall(result, api) end
      end
      -- one broken part is undone, reported and skipped; the others still run
      if not ok then
        api._bundleUndo()
        mod.log:error("%s did not load (its changes were undone): %s", p.name, tostring(result))
      end
    end
  end
end
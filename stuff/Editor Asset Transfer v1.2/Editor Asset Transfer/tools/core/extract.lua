-- Pokemon Transfer: takes the Pokemon side of a content editor project
-- (Pokemon, forms, evolutions, moves, items, types, abilities and their
-- pictures) and writes it as a new, otherwise empty project. Maps, scripts,
-- trainers, wild encounters, text, shops, music and screens are left behind.
local M = {}

-- What each tick box takes. "bags" are the editor's record lists (the edited
-- list plus the saved gen3 copy of it); "keys" are whole project settings.
M.GROUPS = {
  pokemon = {
    bags = { "pokemon" },
    keys = { "gen3Forms", "gen3BattlePositions", "battle_sprite_scales", "gen3DexText", "pokedex",
      "gen3Breeding", "gen3Hatch", "breeding" },
    assets = { "^data/generated/gba/pokemon/" },
    cries = true,
  },
  moves = {
    bags = { "moves" },
    keys = { "gen3Animations", "gen3Effects", "moveEffects", "battle_anims", "gen3Split" },
  },
  items = {
    bags = { "items" },
    keys = { "gen3HealHp", "gen3HerbHeal", "gen3PpRestore", "gen3Repel", "gen3Revive", "gen3Vitamin", "gen3XItem" },
    assets = { "^data/generated/gba/items/" },
  },
  types = { keys = { "types", "type_matchups", "type_foresight" } },
  abilities = { keys = { "gen3Behaviors" } },
}
M.ORDER = { "pokemon", "moves", "items", "types", "abilities" }

-- The editor refuses to save a Gen 3 project ("cannot export legacy ... edits")
-- when one of its older lists holds values without the switch that marks the
-- list as a Gen 3 workspace. The switches the copied parts need:
--   types, type_matchups -> gen3Workbench = true   (set by opening the Types tab)
--   audio (cries)        -> gen3AudioWorkspace      (set by opening the Audio tab)
--   pokemon/moves/items  -> gen3ContentWorkspaces   (set when the mod is opened)
-- moveEffects and type_foresight have no Gen 3 form at all.
local GEN3 = { firered = true, leafgreen = true, emerald = true, ruby = true, sapphire = true }
local function isGen3(game) return GEN3[tostring(game or ""):lower()] == true end
local NO_GEN3_FORM = { "moveEffects", "type_foresight" }

local function copy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local out = {}
  seen[v] = out
  for k, child in pairs(v) do out[copy(k, seen)] = copy(child, seen) end
  return out
end

local function count(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

local function empty(v)
  return v == nil or (type(v) == "table" and next(v) == nil)
end

-- ---- writing Lua ----------------------------------------------------------
local KEYWORDS = {}
for word in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%a+") do
  KEYWORDS[word] = true
end

local function quote(s)
  return '"' .. s:gsub('[%c"\\\127]', function(c)
    if c == "\n" then return "\\n" end
    if c == "\r" then return "\\r" end
    if c == "\t" then return "\\t" end
    if c == '"' then return '\\"' end
    if c == "\\" then return "\\\\" end
    return string.format("\\%03d", c:byte())
  end) .. '"'
end

local function number(n)
  if n ~= n then return "(0/0)" end
  if n == math.huge then return "math.huge" end
  if n == -math.huge then return "(-math.huge)" end
  if n % 1 == 0 and n > -1e15 and n < 1e15 then return string.format("%d", n) end
  return string.format("%.17g", n)
end

local function scalar(v)
  local t = type(v)
  if t == "string" then return quote(v) end
  if t == "number" then return number(v) end
  if t == "boolean" then return tostring(v) end
  error("cannot write a " .. t .. " value")
end

local function keyText(k)
  if type(k) == "string" and k:match("^[%a_][%w_]*$") and not KEYWORDS[k] then return k end
  return "[" .. scalar(k) .. "]"
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta == "number" end
    if ta == "number" or ta == "string" then return a < b end
    return tostring(a) < tostring(b)
  end)
  return keys
end

local function isList(t)
  local n = #t
  if n == 0 then return false end
  for k in pairs(t) do
    if type(k) ~= "number" or k % 1 ~= 0 or k < 1 or k > n then return false end
  end
  return true
end

-- A rough count of the constants a value needs (LuaJIT allows 65536 a function).
local function weight(v)
  if type(v) ~= "table" then return 1 end
  local n = 1
  for k, child in pairs(v) do n = n + 1 + weight(child) end
  return n
end

local function literal(v, indent, out)
  if type(v) ~= "table" then out[#out + 1] = scalar(v); return end
  if next(v) == nil then out[#out + 1] = "{}"; return end
  local inner = indent .. "  "
  out[#out + 1] = "{\n"
  if isList(v) then
    for i = 1, #v do
      out[#out + 1] = inner
      literal(v[i], inner, out)
      out[#out + 1] = ",\n"
    end
  else
    for _, k in ipairs(sortedKeys(v)) do
      out[#out + 1] = inner .. keyText(k) .. " = "
      literal(v[k], inner, out)
      out[#out + 1] = ",\n"
    end
  end
  out[#out + 1] = indent .. "}"
end

local SPLIT = 20000

-- An expression for v. Big tables are built child by child, each in its own
-- function, so no function gets near the constant limit.
local function expression(v, indent, out)
  if type(v) ~= "table" or weight(v) <= SPLIT then
    out[#out + 1] = "(function() return "
    literal(v, indent, out)
    out[#out + 1] = " end)()"
    return
  end
  local inner = indent .. "  "
  out[#out + 1] = "(function()\n" .. inner .. "local t = {}\n"
  local keys = sortedKeys(v)
  local i = 1
  while i <= #keys do
    -- at most 2000 children a function
    out[#out + 1] = inner .. "t = (function(t)\n"
    local last = math.min(#keys, i + 1999)
    for j = i, last do
      local k = keys[j]
      out[#out + 1] = inner .. "  t[" .. scalar(k) .. "] = "
      expression(v[k], inner .. "  ", out)
      out[#out + 1] = "\n"
    end
    out[#out + 1] = inner .. "  return t\n" .. inner .. "end)(t)\n"
    i = last + 1
  end
  out[#out + 1] = inner .. "return t\n" .. indent .. "end)()"
end

function M.serialize(project)
  local out = {
    "-- Auto-generated by the Gen1Recomp content editor.  Edit in the editor\n",
    "-- and save again to regenerate this file. Manual edits are overwritten.\n",
    "-- (First written by Pokemon Transfer.)\n",
    "return (function()\n  local p = {}\n",
  }
  for _, k in ipairs(sortedKeys(project)) do
    assert(type(k) == "string" and k:match("^[%a_][%w_]*$"), "bad project key " .. tostring(k))
    out[#out + 1] = "  p." .. k .. " = "
    expression(project[k], "  ", out)
    out[#out + 1] = "\n"
  end
  out[#out + 1] = "  return p\nend)()\n"
  return table.concat(out)
end

-- ---- the transfer ---------------------------------------------------------
local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

local function walkStrings(v, fn, seen)
  if type(v) == "string" then fn(v); return end
  if type(v) ~= "table" then return end
  seen = seen or {}
  if seen[v] then return end
  seen[v] = true
  for k, child in pairs(v) do
    if type(k) == "string" then fn(k) end
    walkStrings(child, fn, seen)
  end
end

--- Build the new project table. Returns project, info.
-- info = { counts = {..}, assets = { rel, ... }, notes = { text, ... } }
function M.build(source, job)
  local groups = job.groups or {}
  local info = { counts = {}, assets = {}, notes = {} }
  local p = {
    id = job.id,
    name = job.name or job.id,
    profile = source.profile or "content",
    game = job.game or source.game or source.version,
    deleted = { pokemon = {}, items = {}, trainers = {} },
  }
  local srcGen3, srcModes, srcExact = source.gen3 or {}, source.gen3Modes or {}, source.gen3Exact or {}
  local srcWork = source.gen3ContentWorkspaces or {}
  local taken = {}   -- bag -> the ids taken (for the cross-check below)

  for _, groupName in ipairs(M.ORDER) do
    local group = M.GROUPS[groupName]
    if groups[groupName] then
      for _, bag in ipairs(group.bags or {}) do
        local edited, saved = source[bag], srcGen3[bag]
        local ids = {}
        if not empty(edited) then p[bag] = copy(edited); for id in pairs(edited) do ids[id] = true end end
        if not empty(saved) then
          p.gen3 = p.gen3 or {}; p.gen3Modes = p.gen3Modes or {}; p.gen3Exact = p.gen3Exact or {}
          p.gen3[bag] = copy(saved)
          p.gen3Modes[bag] = copy(srcModes[bag] or {})
          p.gen3Exact[bag] = copy(srcExact[bag] or {})
          for id in pairs(saved) do ids[id] = true end
        end
        if srcWork[bag] then
          p.gen3ContentWorkspaces = p.gen3ContentWorkspaces or {}
          p.gen3ContentWorkspaces[bag] = srcWork[bag]
        end
        local removed = (source.deleted or {})[bag]
        if not empty(removed) then p.deleted[bag] = copy(removed) end
        taken[bag] = ids
        local new = 0
        for id in pairs(ids) do
          local rec = type(edited) == "table" and edited[id]
          local isNew
          if type(rec) == "table" and rec._isNew ~= nil then isNew = rec._isNew
          else isNew = (srcModes[bag] or {})[id] == "register" end
          if isNew then new = new + 1 end
        end
        info.counts[bag] = { total = count(ids), new = new }
      end
      for _, key in ipairs(group.keys or {}) do
        local v = source[key]
        if v ~= nil and not (type(v) == "table" and next(v) == nil) then
          p[key] = copy(v)
          info.counts[key] = type(v) == "table" and count(v) or 1
        end
      end
      if group.assets and type(source.gen3Assets) == "table" then
        local n = 0
        for path, asset in pairs(source.gen3Assets) do
          for _, pattern in ipairs(group.assets) do
            if type(path) == "string" and path:match(pattern) then
              p.gen3Assets = p.gen3Assets or {}
              p.gen3Assets[path] = copy(asset)
              n = n + 1
              break
            end
          end
        end
        info.counts["assets:" .. groupName] = n
      end
      if group.cries then
        local cries = (source.audio or {}).cries
        local savedCries = (source.gen3Audio or {}).cries
        if not empty(cries) or not empty(savedCries) then
          p.audio = { cries = copy(cries or {}), songs = {}, sfx = {}, mapSongs = {} }
          p.gen3Audio = { cries = copy(savedCries or {}), songs = {}, sounds = {}, mapSongs = {} }
          if source.gen3AudioWorkspace or not empty(cries) then p.gen3AudioWorkspace = source.gen3AudioWorkspace or 1 end
          info.counts.cries = math.max(count(cries), count(savedCries))
        end
      end
    end
  end

  if isGen3(p.game) then
    for _, key in ipairs(NO_GEN3_FORM) do
      if p[key] ~= nil then p[key] = nil; info.counts[key] = nil end
    end
    if not empty(p.types) or not empty(p.type_matchups) then p.gen3Workbench = true end
  end

  -- every file of the mod the copied records point at
  local seenAsset = {}
  walkStrings(p, function(s)
    if s:match("^assets/") and not s:find("..", 1, true) and not seenAsset[s] then
      seenAsset[s] = true
      info.assets[#info.assets + 1] = s
    end
  end)
  table.sort(info.assets)

  -- things the copied Pokemon need that were left behind (a group unticked)
  local function newIds(bag)
    local out = {}
    for id, mode in pairs(srcModes[bag] or {}) do if mode == "register" then out[id] = true end end
    for id, rec in pairs(type(source[bag]) == "table" and source[bag] or {}) do
      if type(rec) == "table" and rec._isNew then out[id] = true end
    end
    return out
  end
  local used = {}
  walkStrings({ p.pokemon, (p.gen3 or {}).pokemon, p.gen3Forms, p.moves, (p.gen3 or {}).moves }, function(s) used[s] = true end)
  local labels = { moves = "new moves", items = "new items", pokemon = "new Pokemon" }
  for _, bag in ipairs({ "moves", "items", "pokemon" }) do
    if not taken[bag] then
      local missing = {}
      for id in pairs(newIds(bag)) do if used[id] then missing[#missing + 1] = id end end
      table.sort(missing)
      if #missing > 0 then
        local shown = {}
        for i = 1, math.min(#missing, 12) do shown[i] = missing[i] end
        info.notes[#info.notes + 1] = ("%d %s are used by what was copied but were not copied (%s%s). Tick that box too, or the editor will report them as unknown.")
          :format(#missing, labels[bag], table.concat(shown, ", "), #missing > 12 and ", ..." or "")
      end
    end
  end
  if not groups.types and (p.pokemon or p.moves) then
    local missing = {}
    for id, rec in pairs(type(source.types) == "table" and source.types or {}) do
      if used[id] and type(rec) == "table" and rec._isNew then missing[#missing + 1] = id end
    end
    table.sort(missing)
    if #missing > 0 then
      info.notes[#info.notes + 1] = ("The new type%s %s %s used by what was copied but types were not copied.")
        :format(#missing > 1 and "s" or "", table.concat(missing, ", "), #missing > 1 and "are" or "is")
    end
  end
  if job.game and (source.game or source.version) and job.game ~= (source.game or source.version) then
    info.notes[#info.notes + 1] = ("The new mod is for %s; the Pokemon were made in %s. Check in the editor that moves, items and abilities the other game doesn't have are not used.")
      :format(job.game, tostring(source.game or source.version))
  end
  return p, info
end

--- The editor's own save rule for the lists this tool fills: nil when the
-- project would save, else the name of the list it would refuse.
function M.saveProblem(project)
  if not isGen3(project.game or project.version) then return nil end
  local function hasValues(v)
    if type(v) ~= "table" then return v ~= nil end
    for _, child in pairs(v) do if hasValues(child) then return true end end
    return false
  end
  for _, key in ipairs(NO_GEN3_FORM) do if hasValues(project[key]) then return key end end
  if not project.gen3Workbench then
    for _, key in ipairs({ "types", "type_matchups" }) do if hasValues(project[key]) then return key end end
  end
  if not project.gen3AudioWorkspace and hasValues(project.audio) then return "audio" end
  return nil
end

local function writeFile(path, body)
  local f, err = io.open(path, "wb")
  if not f then error("cannot write " .. path .. ": " .. tostring(err), 0) end
  f:write(body)
  f:close()
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local body = f:read("*a")
  f:close()
  return body
end

local function same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- Swap whole strings (keys and values) by a lookup table, in place.
local function rewriteStrings(v, lookup, seen)
  if type(v) ~= "table" or next(lookup) == nil then return end
  seen = seen or {}
  if seen[v] then return end
  seen[v] = true
  local moved
  for k, child in pairs(v) do
    if type(child) == "string" then
      if lookup[child] then v[k] = lookup[child] end
    else
      rewriteStrings(child, lookup, seen)
    end
    if type(k) == "string" and lookup[k] then moved = moved or {}; moved[#moved + 1] = k end
  end
  for _, k in ipairs(moved or {}) do
    local value = v[k]
    v[k] = nil
    v[lookup[k]] = value
  end
end

-- ---- adding to a mod that already exists -----------------------------------
-- Lowest number a new record of each kind can take (after the game's own).
local FLOOR = { pokemon = 439, moves = 354, items = 376 }
local BAGS = { "pokemon", "moves", "items" }
-- Settings merged entry by entry; an entry the target already has is kept.
local MERGE_KEYS = { "gen3BattlePositions", "battle_sprite_scales", "pokedex", "gen3Hatch", "breeding",
  "gen3Effects", "moveEffects", "battle_anims", "gen3HealHp", "gen3HerbHeal", "gen3PpRestore", "gen3Repel",
  "gen3Revive", "gen3Vitamin", "gen3XItem", "type_matchups", "type_foresight", "gen3Split" }

--- What to add to `target` so it gains the Pokemon side of `source`.
-- Nothing of the target's own is renumbered or removed. Returns add, info.
-- add = { records = { bag = { id = rec } }, merge = { key = { k = v } },
--         deep = { { path = {..}, entries = {..} } }, set = { key = value } }
function M.merge(source, target, job)
  local replace = job.replace and true or false
  local n, built = M.build(source, { id = source.id, name = source.name, groups = job.groups,
    game = target.game or target.version or source.game or source.version })
  -- (the note about the two games is added once, at the end)
  for i = #built.notes, 1, -1 do
    if built.notes[i]:find("^The new mod is for ") then table.remove(built.notes, i) end
  end
  local add = { records = {}, merge = {}, deep = {}, set = {} }
  local info = { bags = {}, other = {}, notes = built.notes, keptIds = {}, renumbered = {}, files = {} }
  local maps = {}        -- bag -> { [index in the source] = index in the target, or false = left out }
  local renames = {}     -- string -> string (asset keys that moved with a renumbered record)
  local srcWork = source.gen3ContentWorkspaces or {}

  local function tally(key)
    info.other[key] = info.other[key] or { added = 0, kept = 0 }
    return info.other[key]
  end

  -- Pokemon, moves, items
  for _, bag in ipairs(BAGS) do
    local incoming = n[bag]
    if incoming == nil and not empty((n.gen3 or {})[bag]) then
      error(("The source mod keeps its %s in an older layout. Open it in the content editor, Save once, then try again."):format(bag), 0)
    end
    if not srcWork[bag] and not empty((source.gen3 or {})[bag]) and incoming ~= nil then
      error(("The source mod keeps its %s in an older layout. Open it in the content editor, Save once, then try again."):format(bag), 0)
    end
    if incoming then
      local own = type(target[bag]) == "table" and target[bag] or {}
      local saved = type((target.gen3 or {})[bag]) == "table" and target.gen3[bag] or {}
      local used, top = {}, FLOOR[bag]
      for _, list in ipairs({ saved, own }) do
        for id, rec in pairs(list) do
          local index = type(rec) == "table" and tonumber(rec.index)
          if index then used[index] = id; top = math.max(top, index) end
        end
      end
      for _, rec in pairs(incoming) do top = math.max(top, tonumber(rec.index) or 0) end
      local map, out = {}, {}
      local stat = { added = 0, new = 0, replaced = 0, kept = 0, same = 0, renumbered = 0 }
      for _, id in ipairs(sortedKeys(incoming)) do
        local rec = incoming[id]
        local index = tonumber(rec.index)
        local existing = own[id]
        if existing == nil then existing = saved[id] end
        if existing ~= nil then
          local theirs = type(existing) == "table" and tonumber(existing.index)
          if same(existing, rec) then
            stat.same = stat.same + 1
            if index then map[index] = index end
          elseif replace then
            -- keeps the number the target already uses for it
            if index then map[index] = theirs or index end
            if theirs then rec.index = theirs end
            out[id] = rec
            stat.replaced = stat.replaced + 1
          else
            if index then map[index] = false end
            stat.kept = stat.kept + 1
            info.keptIds[#info.keptIds + 1] = id
          end
        else
          if index then
            local owner = used[index]
            if owner ~= nil and owner ~= id and rec._isNew then
              top = top + 1
              map[index] = top
              rec.index = top
              used[top] = id
              stat.renumbered = stat.renumbered + 1
              info.renumbered[#info.renumbered + 1] = ("%s %d -> %d"):format(id, index, top)
            else
              map[index] = index
              used[index] = id
            end
          end
          out[id] = rec
          stat.added = stat.added + 1
          if rec._isNew then stat.new = stat.new + 1 end
        end
      end
      if next(out) then add.records[bag] = out end
      maps[bag] = map
      info.bags[bag] = stat
    end
  end
  for _, rec in pairs(add.records.pokemon or {}) do
    local to = type(rec.spriteSource) == "number" and maps.pokemon[rec.spriteSource]
    if to then rec.spriteSource = to end
  end

  local function moved(bag, index)
    local map = maps[bag]
    if not map or map[index] == nil then return index end
    return map[index]
  end

  -- one entry of an entry-by-entry setting
  local function offer(bucket, existing, key, value, stat)
    if existing ~= nil and (not replace or same(existing, value)) then
      stat.kept = stat.kept + 1
      return false
    end
    bucket[key] = value
    stat.added = stat.added + 1
    return true
  end
  local function tableOf(v) return type(v) == "table" and v or {} end

  -- pictures registered by number (icons, animation frames, item pictures)
  if n.gen3Assets then
    local theirs, bucket, stat = tableOf(target.gen3Assets), {}, tally("gen3Assets")
    for _, key in ipairs(sortedKeys(n.gen3Assets)) do
      local bag = "pokemon"
      local pre, num, post = key:match("^(data/generated/gba/pokemon/.*/)(%d+)(%.rgba)$")
      if not pre then
        bag = "items"
        pre, num, post = key:match("^(data/generated/gba/items/.*/)(%d+)(%.rgba)$")
      end
      local newKey = key
      if pre then
        local to = moved(bag, tonumber(num))
        if to == false then newKey = nil else newKey = pre .. to .. post end
      end
      if newKey then
        if offer(bucket, theirs[newKey], newKey, n.gen3Assets[key], stat) and newKey ~= key then renames[key] = newKey end
      end
    end
    if next(bucket) then add.merge.gen3Assets = bucket end
  end

  -- settings keyed by a Pokemon's or move's number
  local function byNumber(key, bag, path, values, theirs, text)
    if empty(values) then return end
    local bucket, stat = {}, tally(key)
    for _, k in ipairs(sortedKeys(values)) do
      local index = text and tonumber(k) or k
      local to = type(index) == "number" and moved(bag, index) or index
      if to ~= false then
        local newKey = to
        if text and type(to) == "number" then newKey = tostring(to) end
        offer(bucket, tableOf(theirs)[newKey], newKey, values[k], stat)
      end
    end
    if next(bucket) then add.deep[#add.deep + 1] = { path = path, entries = bucket } end
  end
  byNumber("gen3DexText", "pokemon", { "gen3DexText" }, n.gen3DexText, target.gen3DexText, false)
  -- cries go where the target keeps its sounds: its Audio workspace once it has
  -- one, otherwise the saved list the editor builds that workspace from
  do
    local cries = (n.audio or {}).cries
    if empty(cries) then cries = (n.gen3Audio or {}).cries end
    if target.gen3AudioWorkspace then
      byNumber("cries", "pokemon", { "audio", "cries" }, cries, tableOf(target.audio).cries, true)
    else
      byNumber("cries", "pokemon", { "gen3Audio", "cries" }, cries, tableOf(target.gen3Audio).cries, true)
    end
  end
  if type(n.gen3Breeding) == "table" then
    if target.gen3Breeding == nil then
      local config = copy(n.gen3Breeding)
      if type(config.eggMoves) == "table" then
        local eggs = {}
        for k, v in pairs(config.eggMoves) do
          local to = type(k) == "number" and moved("pokemon", k) or k
          if to ~= false then eggs[to] = v end
        end
        config.eggMoves = eggs
      end
      add.set.gen3Breeding = config
      tally("gen3Breeding").added = 1
    else
      byNumber("eggMoves", "pokemon", { "gen3Breeding", "eggMoves" }, n.gen3Breeding.eggMoves,
        tableOf(target.gen3Breeding).eggMoves, false)
    end
  end
  if n.gen3Animations then
    local theirs, bucket, stat = tableOf(target.gen3Animations), {}, tally("gen3Animations")
    for _, key in ipairs(sortedKeys(n.gen3Animations)) do
      local num = type(key) == "string" and key:match("^moves/(%d+)$")
      local newKey = key
      if num then
        local to = moved("moves", tonumber(num))
        if to == false then newKey = nil else newKey = "moves/" .. to end
      end
      if newKey then offer(bucket, theirs[newKey], newKey, n.gen3Animations[key], stat) end
    end
    if next(bucket) then add.merge.gen3Animations = bucket end
  end

  -- forms: a Pokemon the target already has a forms list for gains the missing forms
  if n.gen3Forms then
    local theirs, bucket, stat = tableOf(target.gen3Forms), {}, tally("gen3Forms")
    stat.joined = 0
    for _, parent in ipairs(sortedKeys(n.gen3Forms)) do
      local family, existing = n.gen3Forms[parent], theirs[parent]
      if existing == nil or (replace and not same(existing, family)) then
        bucket[parent] = family
        stat.added = stat.added + 1
      elseif type(existing) == "table" and type(existing.forms) == "table" and type(family) == "table"
        and type(family.forms) == "table" and not same(existing, family) then
        local have, joined = {}, nil
        for _, row in ipairs(existing.forms) do if type(row) == "table" and row.species then have[row.species] = true end end
        for _, row in ipairs(family.forms) do
          if type(row) == "table" and row.species and not have[row.species] then
            joined = joined or copy(existing)
            joined.forms[#joined.forms + 1] = row
          end
        end
        if joined then bucket[parent] = joined; stat.joined = stat.joined + 1 else stat.kept = stat.kept + 1 end
      else
        stat.kept = stat.kept + 1
      end
    end
    if next(bucket) then add.merge.gen3Forms = bucket end
  end

  -- types: a new type takes a free slot (18-63) when the target uses its number
  if n.types then
    local theirs, bucket, stat = tableOf(target.types), {}, tally("types")
    local taken = {}
    for id, rec in pairs(theirs) do if type(rec) == "table" and tonumber(rec.index) then taken[tonumber(rec.index)] = id end end
    for _, rec in pairs(n.types) do if type(rec) == "table" and tonumber(rec.index) then taken[tonumber(rec.index)] = taken[tonumber(rec.index)] or true end end
    for _, id in ipairs(sortedKeys(n.types)) do
      local rec, existing = n.types[id], theirs[id]
      if existing ~= nil then
        if replace and not same(existing, rec) then
          if type(existing) == "table" and existing.index and type(rec) == "table" then rec.index = existing.index end
          bucket[id] = rec
          stat.added = stat.added + 1
        else
          stat.kept = stat.kept + 1
        end
      else
        local index = type(rec) == "table" and tonumber(rec.index)
        local ok = true
        if index and type(taken[index]) == "string" and taken[index] ~= id then
          local free
          for i = 18, 63 do if taken[i] == nil then free = i; break end end
          if free then
            rec.index = free
            taken[free] = id
            info.notes[#info.notes + 1] = ("Type %s moved from slot %d to %d (the target uses %d for %s)."):format(id, index, free, index, taken[index])
          else
            ok = false
            info.notes[#info.notes + 1] = ("Type %s was left out: the target has no free type slot."):format(id)
          end
        end
        if ok then bucket[id] = rec; stat.added = stat.added + 1 end
      end
    end
    if next(bucket) then add.merge.types = bucket end
  end

  -- custom abilities / effects: left out when the target uses the same number for another one
  if n.gen3Behaviors then
    local theirs, bucket, stat = tableOf(target.gen3Behaviors), {}, tally("gen3Behaviors")
    for _, id in ipairs(sortedKeys(n.gen3Behaviors)) do
      local rec, clash = n.gen3Behaviors[id], nil
      if theirs[id] == nil and type(rec) == "table" and rec.index ~= nil then
        for other, r in pairs(theirs) do
          if type(r) == "table" and r.kind == rec.kind and r.index == rec.index then clash = other end
        end
      end
      if clash then
        stat.kept = stat.kept + 1
        info.notes[#info.notes + 1] = ("Custom %s '%s' was left out: the target's '%s' uses the same number (%s)."):format(
          tostring(rec.kind or "behavior"), tostring(rec.name or id), tostring(tableOf(theirs[clash]).name or clash), tostring(rec.index))
      else
        offer(bucket, theirs[id], id, rec, stat)
      end
    end
    if next(bucket) then add.merge.gen3Behaviors = bucket end
  end

  for _, key in ipairs(MERGE_KEYS) do
    local value = n[key]
    if value ~= nil then
      local stat = tally(key)
      if type(value) == "table" and (target[key] == nil or type(target[key]) == "table") then
        local theirs, bucket = tableOf(target[key]), {}
        for _, k in ipairs(sortedKeys(value)) do offer(bucket, theirs[k], k, value[k], stat) end
        if next(bucket) then add.merge[key] = bucket end
      elseif target[key] == nil or (replace and not same(target[key], value)) then
        add.set[key] = value
        stat.added = stat.added + 1
      else
        stat.kept = stat.kept + 1
      end
    end
  end
  if (add.merge.types or add.merge.type_matchups) and isGen3(target.game or target.version) and target.gen3Workbench ~= true then
    add.set.gen3Workbench = true
  end
  if n.gen3Split and target.gen3Split ~= true then
    info.notes[#info.notes + 1] = "The physical/special split is now switched on in the target (the copied moves were made with it)."
  end
  rewriteStrings(add, renames)

  -- files: never written over. A different file of the same name goes in its own folder.
  local relocate, seenFile = {}, {}
  local folder = "assets/transfer/" .. tostring(source.id or "source"):gsub("[^%w_%-]", "_") .. "/"
  local counts = { copy = 0, reuse = 0, moved = 0, missing = 0 }
  local list, missing = {}, {}
  local rels = {}
  walkStrings(add, function(s)
    if s:match("^assets/") and not s:find("..", 1, true) and not seenFile[s] then seenFile[s] = true; rels[#rels + 1] = s end
  end)
  table.sort(rels)
  for _, rel in ipairs(rels) do
    local body = job.sourceDir and readFile(job.sourceDir .. "/" .. rel)
    if job.sourceDir and not body then
      counts.missing = counts.missing + 1
      missing[#missing + 1] = rel
    elseif not job.targetDir then
      list[#list + 1] = rel .. "\t" .. rel
      counts.copy = counts.copy + 1
    else
      local dest, try = rel, 0
      while true do
        local there = readFile(job.targetDir .. "/" .. dest)
        if there == nil then
          list[#list + 1] = rel .. "\t" .. dest
          counts.copy = counts.copy + 1
          if dest ~= rel then counts.moved = counts.moved + 1 end
          break
        elseif there == body then
          counts.reuse = counts.reuse + 1
          break
        end
        try = try + 1
        dest = folder .. (try > 1 and (try .. "/") or "") .. rel:sub(#"assets/" + 1)
      end
      if dest ~= rel then relocate[rel] = dest end
    end
  end
  rewriteStrings(add, relocate)
  info.files = { list = list, missing = missing, counts = counts }

  local from, to = source.game or source.version, target.game or target.version
  if from and to and from ~= to then
    info.notes[#info.notes + 1] = ("The target mod is for %s; the Pokemon were made in %s. Check in the editor that moves, items and abilities the other game doesn't have are not used.")
      :format(tostring(to), tostring(from))
  end
  return add, info
end

local APPLY = [[
-- Pokemon Transfer: the records above are added to the project when it loads.
-- Saving the project in the content editor folds them in for good.
do
  local function sub(t, k)
    if type(t[k]) ~= "table" then t[k] = {} end
    return t[k]
  end
  for bag, records in pairs(__pt_add.records) do
    local t = sub(__pt_target, bag)
    for id, rec in pairs(records) do t[id] = rec end
  end
  for key, entries in pairs(__pt_add.merge) do
    local t = sub(__pt_target, key)
    for k, v in pairs(entries) do t[k] = v end
  end
  for _, part in ipairs(__pt_add.deep) do
    local t = __pt_target
    for _, k in ipairs(part.path) do t = sub(t, k) end
    for k, v in pairs(part.entries) do t[k] = v end
  end
  for key, value in pairs(__pt_add.set) do __pt_target[key] = value end
end
return __pt_target
]]

--- The target's project file with the additions wrapped round it. The
-- target's own text is kept byte for byte (split saves keep working).
function M.wrap(original, add)
  local out = { "local __pt_target = (function(...)\n", original, "\nend)(...)\nlocal __pt_add = " }
  expression(add, "", out)
  out[#out + 1] = "\n"
  out[#out + 1] = APPLY
  return table.concat(out)
end

local function runMerge(job, source)
  local original = readFile(job.target)
  if not original then error("cannot read the target project: " .. tostring(job.target), 0) end
  local chunk, err = loadfile(job.target)
  if not chunk then error("cannot read the target project: " .. tostring(err), 0) end
  local target = chunk()
  if type(target) ~= "table" then error("the target project file did not return a project", 0) end
  local add, info = M.merge(source, target, job)

  local before = 0
  for _ in pairs(target) do before = before + 1 end
  local body = M.wrap(original, add)
  -- the new file has to load (from the target's own place, for split saves) with everything in it
  local check, checkErr = (loadstring or load)(body, "@" .. job.target)
  if not check then error("the changed project does not load: " .. tostring(checkErr), 0) end
  local back = check()
  local after = 0
  for _ in pairs(back) do after = after + 1 end
  if after < before then error("the changed project lost parts of the target", 0) end
  local problem = M.saveProblem(back)
  if problem and problem ~= M.saveProblem(target) then
    error("the changed project would not save in the editor (" .. problem .. ")", 0)
  end
  for bag, records in pairs(add.records) do
    for id in pairs(records) do
      if type(back[bag]) ~= "table" or back[bag][id] == nil then error("the changed project is missing " .. tostring(id), 0) end
    end
  end
  for _, key in ipairs({ "maps", "layeredMaps", "trainers", "text", "map_scripts" }) do
    if count(back[key]) ~= count(target[key]) then error("the changed project changed the target's " .. key, 0) end
  end
  if job.outProject then writeFile(job.outProject, body) end

  local report = {}
  report[#report + 1] = "GAME\t" .. tostring(source.game or source.version or "")
  report[#report + 1] = "TARGETGAME\t" .. tostring(target.game or target.version or "")
  for _, bag in ipairs(BAGS) do
    local s = info.bags[bag]
    if s then
      report[#report + 1] = ("MERGE\t%s\t%d\t%d\t%d\t%d\t%d\t%d"):format(bag, s.added, s.new, s.replaced, s.kept, s.same, s.renumbered)
    end
  end
  table.sort(info.keptIds)
  if #info.keptIds > 0 then
    local shown = {}
    for i = 1, math.min(#info.keptIds, 40) do shown[i] = info.keptIds[i] end
    report[#report + 1] = "KEPT\t" .. table.concat(shown, ", ") .. (#info.keptIds > 40 and (", ... (" .. #info.keptIds .. ")") or "")
  end
  if #info.renumbered > 0 then
    local shown = {}
    for i = 1, math.min(#info.renumbered, 12) do shown[i] = info.renumbered[i] end
    report[#report + 1] = "RENUMBERED\t" .. table.concat(shown, ", ") .. (#info.renumbered > 12 and ", ..." or "")
  end
  for _, key in ipairs(sortedKeys(info.other)) do
    local s = info.other[key]
    report[#report + 1] = ("OTHER\t%s\t%d\t%d\t%d"):format(key, s.added, s.kept, s.joined or 0)
  end
  local c = info.files.counts
  for i = 1, math.min(#info.files.missing, 20) do report[#report + 1] = "MISSING\t" .. info.files.missing[i] end
  report[#report + 1] = ("MERGEFILES\t%d\t%d\t%d\t%d"):format(c.copy, c.reuse, c.moved, c.missing)
  for _, note in ipairs(info.notes) do report[#report + 1] = "NOTE\t" .. note end
  report[#report + 1] = "OK"
  if job.assetList then writeFile(job.assetList, table.concat(info.files.list, "\n") .. (#info.files.list > 0 and "\n" or "")) end
  writeFile(job.report, table.concat(report, "\n") .. "\n")
  return add, info
end

--- job = { source, sourceDir, outProject, assetList, report, groups,
--          id, name, game            -- a new mod
--          target, targetDir, replace -- or: add to this project }
function M.run(job)
  local chunk, err = loadfile(job.source)
  if not chunk then error("cannot read the project: " .. tostring(err), 0) end
  local source = chunk()
  if type(source) ~= "table" then error("the project file did not return a project", 0) end
  if job.target then return runMerge(job, source) end
  local project, info = M.build(source, job)

  local body = M.serialize(project)
  -- the file has to load again, and give back what was put in
  local check, checkErr = (loadstring or load)(body, "=new project")
  if not check then error("the new project does not load: " .. tostring(checkErr)) end
  local back = check()
  for _, bag in ipairs({ "pokemon", "moves", "items" }) do
    if count(back[bag]) ~= count(project[bag]) then error("the new project lost " .. bag .. " records") end
  end
  local problem = M.saveProblem(back)
  if problem then error("the new project would not save in the editor (" .. problem .. ")", 0) end
  if job.outProject then writeFile(job.outProject, body) end

  local report, missing = {}, 0
  report[#report + 1] = "GAME\t" .. tostring(source.game or source.version or "")
  report[#report + 1] = "SOURCEID\t" .. tostring(source.id or "")
  for _, bag in ipairs({ "pokemon", "moves", "items" }) do
    local c = info.counts[bag]
    if c then report[#report + 1] = ("COUNT\t%s\t%d\t%d"):format(bag, c.total, c.new) end
  end
  local families, forms = 0, 0
  for _, family in pairs(project.gen3Forms or {}) do
    families = families + 1
    forms = forms + math.max(0, count(type(family) == "table" and family.forms or nil) - 1)
  end
  if families > 0 then report[#report + 1] = ("COUNT\tforms\t%d\t%d"):format(families, forms) end
  local evolutions = 0
  for _, rec in pairs(project.pokemon or {}) do evolutions = evolutions + count(type(rec) == "table" and rec.evolutions or nil) end
  if project.pokemon then report[#report + 1] = ("COUNT\tevolutions\t%d\t0"):format(evolutions) end
  for _, key in ipairs({ "types", "type_matchups", "gen3Behaviors", "gen3BattlePositions", "gen3DexText", "gen3Animations", "cries" }) do
    if info.counts[key] then report[#report + 1] = ("COUNT\t%s\t%d\t0"):format(key, info.counts[key]) end
  end
  local list = {}
  for _, rel in ipairs(info.assets) do
    if job.sourceDir and not exists(job.sourceDir .. "/" .. rel) then
      missing = missing + 1
      if missing <= 20 then report[#report + 1] = "MISSING\t" .. rel end
    else
      list[#list + 1] = rel .. "\t" .. rel
    end
  end
  report[#report + 1] = ("FILES\t%d\t%d"):format(#list, missing)
  for _, note in ipairs(info.notes) do report[#report + 1] = "NOTE\t" .. note end
  report[#report + 1] = "OK"
  if job.assetList then writeFile(job.assetList, table.concat(list, "\n") .. (#list > 0 and "\n" or "")) end
  writeFile(job.report, table.concat(report, "\n") .. "\n")
  return project, info
end

return M

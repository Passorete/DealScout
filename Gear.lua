-- DealScout: equipo (armas y armaduras). Cuánto vale una pieza según su nivel y sus estadísticas
--
-- Un peto verde "del oso" y el mismo peto "del águila" llevan el mismo número de objeto, pero para quien compra son
-- cosas distintas. Sus precios se guardan juntos, así que no dicen si UNA variante está barata: la más barata de todas
-- (casi siempre una combinación que nadie quiere) parecía un chollo. Aquí cada variante se compara con lo que piden hoy
-- por piezas parecidas (mismo hueco y tipo, nivel cercano y estadísticas que sirven a los mismos jugadores) y con la
-- igual o mejor más barata, que es a la que habría que rebajar para venderla.
-- Los precios guardados no cambian: las variantes solo están en memoria, con los datos del último escaneo completo.
local _, ns = ...
local L = ns.L
local Gear = ns.Module("Gear")
local abs, ceil, exp, floor, max, min = math.abs, math.ceil, math.exp, math.floor, math.max, math.min

-- Piezas parecidas: hasta NEAR niveles de diferencia y entre 0,6 y 1,6 veces sus puntos útiles. Cada nivel vale un 5%.
-- (medido con las 1.355 piezas verdes de estadísticas fijas de una casa de subastas de Forever)
local NEAR, PER_LEVEL, ALIKE_LO, ALIKE_HI, MIN_ALIKE = 8, 0.05, 0.6, 1.6, 6
-- Igual o mejor: la pueden llevar los mismos jugadores, con al menos el 95% de los puntos y el 85% de la armadura
local BETTER, ARMOR_OK = 0.95, 0.85
-- Una pieza le sirve a un grupo si al menos esta parte de sus puntos es para él. Con estadísticas fijas se exige menos:
-- la hicieron para algo, y lo que haga de especial no sale entre sus estadísticas
local USEFUL, USEFUL_FIXED = 0.65, 0.5
local OTHER_OK = 0.1 -- con sufijo: si no se reconoce más que esta parte de sus puntos, no se sabe para quién es
-- Ventas al día de cada anuncio barato. Lo medido entre escaneos cuenta también lo que se cancela para volver a
-- publicarlo, así que vale la mitad; con pocas medidas manda PRIOR, que pesa como PRIOR_W anuncios mirados un día
local PRIOR, PRIOR_W, REAL_SALES, MAX_TURN = 0.3, 20, 0.5, 0.5
local MAX_AGE = 12 * 3600 -- con un escaneo más viejo ya no se compara
local LOAD_MAX, LOAD_STALL, LOAD_STEP, LOAD_BATCH = 20, 4, 0.25, 200 -- segundos y objetos por fotograma: ver Gear:Load

------------------------------------------------------------------------
-- Tipos de pieza, estadísticas y quién las quiere
------------------------------------------------------------------------
local ARMOR = { INVTYPE_HEAD = "head", INVTYPE_SHOULDER = "shoulder", INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest",
  INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands" }
local OTHER = { INVTYPE_CLOAK = "cloak", INVTYPE_NECK = "neck", INVTYPE_FINGER = "finger", INVTYPE_SHIELD = "shield",
  INVTYPE_HOLDABLE = "held" }
-- subclase de arma -> tipo (abalorios, reliquias, cañas de pescar... no tienen con qué compararse)
local WEAPON = { [0] = "1h", [4] = "1h", [7] = "1h", [9] = "1h", [13] = "1h", [1] = "2h", [5] = "2h", [6] = "2h", [8] = "2h",
  [10] = "staff", [15] = "dagger", [2] = "ranged", [3] = "ranged", [18] = "ranged", [16] = "thrown", [19] = "wand" }

-- Quién usa cada tipo (1 = es lo suyo; menos = puede, pero prefiere otra cosa)
local ANYONE = { melee = 1, hunter = 1, caster = 1, tank = 1 }
local USES = {
  cloak = ANYONE, neck = ANYONE, finger = ANYONE,
  shield = { tank = 1, caster = 1, melee = 0.8 }, held = { caster = 1 },
  ["2h"] = { melee = 1, hunter = 0.9, caster = 0.75 }, ["1h"] = { melee = 1, caster = 1, hunter = 0.8, tank = 0.8 },
  staff = { caster = 1, melee = 0.8, hunter = 0.8 }, dagger = { melee = 1, caster = 1, hunter = 0.8 },
  ranged = { hunter = 1, melee = 0.8 }, thrown = { melee = 1 }, wand = { caster = 1 },
}
-- Armaduras por material (1 tela, 2 cuero, 3 malla, 4 placas). Al nivel 40 cazadores y chamanes pasan del cuero a la
-- malla, y guerreros y paladines de la malla a las placas
local CLOTH, PLATE = { caster = 1 }, { melee = 1, tank = 1, caster = 0.8 }
local MATERIAL = {
  { CLOTH, CLOTH },
  { { melee = 1, caster = 1, hunter = 1 }, { melee = 1, caster = 1 } },
  { { melee = 1, tank = 1, caster = 0.75 }, { hunter = 1, melee = 1, caster = 1 } },
  { PLATE, PLATE },
}
-- Puntos que vale cada punto de daño por segundo del arma
local DPS = { ["2h"] = { melee = 6, hunter = 1 }, staff = { melee = 2, hunter = 1 }, ["1h"] = { melee = 5, hunter = 1, tank = 4 },
  dagger = { melee = 4, hunter = 1 }, ranged = { hunter = 6, melee = 1 }, thrown = { melee = 4 }, wand = { caster = 3 } }

-- Estadística del juego -> nombre corto y puntos: lo que "cuesta" en un objeto (2 de poder de ataque = 1 de fuerza).
-- Así se pueden sumar y comparar piezas distintas
local STAT = {}
local function Stat(short, points, ...)
  for i = 1, select("#", ...) do STAT["ITEM_MOD_" .. (select(i, ...)) .. "_SHORT"] = { short, points } end
end
Stat("str", 1, "STRENGTH")
Stat("agi", 1, "AGILITY")
Stat("sta", 1, "STAMINA")
Stat("int", 1, "INTELLECT")
Stat("spi", 1, "SPIRIT")
Stat("ap", 0.5, "ATTACK_POWER")
Stat("rap", 0.5, "RANGED_ATTACK_POWER")
Stat("sp", 0.86, "SPELL_POWER", "SPELL_DAMAGE_DONE")
Stat("heal", 0.45, "SPELL_HEALING_DONE")
Stat("mp5", 2.5, "MANA_REGENERATION", "POWER_REGEN0")
Stat("def", 1, "DEFENSE_SKILL_RATING", "DODGE_RATING", "PARRY_RATING", "BLOCK_RATING", "BLOCK_VALUE")
Stat("hit", 1, "HIT_RATING", "HIT_MELEE_RATING", "HIT_RANGED_RATING")
Stat("crit", 1, "CRIT_RATING", "CRIT_MELEE_RATING", "CRIT_RANGED_RATING")
Stat("hitS", 1, "HIT_SPELL_RATING")
Stat("critS", 1, "CRIT_SPELL_RATING")
Stat("haste", 1, "HASTE_RATING")
Stat("exp", 1, "EXPERTISE_RATING")
Stat("pen", 0.8, "SPELL_PENETRATION")
Stat("bonusArm", 0.1, "EXTRA_ARMOR")
local DPS_KEY, ARMOR_KEY = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", "RESISTANCE0_NAME"

-- Grupos de compradores y cuánto les interesa cada estadística
local GROUPS = {
  { id = "melee", name = L["cuerpo a cuerpo"],
    want = { str = 1, agi = 1, ap = 1, crit = 1, hit = 1, haste = 1, exp = 1, sta = 0.7, other = 1 } },
  { id = "hunter", name = L["cazadores"],
    want = { agi = 1, rap = 1, ap = 1, crit = 1, hit = 1, haste = 1, sta = 0.7, int = 0.5, str = 0.2, other = 1 } },
  { id = "caster", name = L["lanzadores de hechizos"],
    want = { int = 1, sp = 1, heal = 1, mp5 = 1, haste = 1, crit = 0.8, critS = 1, hit = 0.8, hitS = 1, pen = 0.8, sta = 0.7,
      spi = 0.5, other = 1 } },
  { id = "tank", name = L["tanques"],
    want = { def = 1, sta = 1, bonusArm = 1, str = 0.8, agi = 0.7, hit = 0.5, exp = 0.5, other = 1 } },
}

------------------------------------------------------------------------
-- Una pieza
------------------------------------------------------------------------
-- ¿Se compara el equipo por nivel y estadísticas? En retail cada pieza ya se guarda por su nivel de objeto
function Gear.On()
  return ns.isForever and ns.settings.gearStats ~= false
end

-- Lo fijo de cualquier objeto: { name, q = calidad, lvl = nivel, req = el que pide, ilvl = nivel de objeto, cls, sub, loc,
-- kind = hueco y tipo si se puede comparar }. nil si el juego aún no lo tiene cargado
local infos = {}
function Gear.Info(itemID)
  if not itemID then return nil end
  local b = infos[itemID]
  if b then return b end
  local ok, name, _, q, ilvl, req, _, _, _, loc, _, _, cls, sub = pcall(C_Item.GetItemInfo, itemID)
  if not ok or type(name) ~= "string" or name == "" or type(q) ~= "number" then return nil end
  req, ilvl = tonumber(req) or 0, tonumber(ilvl) or 0
  -- las que no piden nivel: el de objeto menos 5, que es lo que suelen pedir las demás
  b = { name = ns.CleanName(name) or name, q = q, lvl = req > 1 and req or max(1, ilvl - 5), req = req, ilvl = ilvl, cls = cls, sub = sub, loc = loc }
  if cls == Enum.ItemClass.Armor then
    b.kind = ARMOR[loc] and MATERIAL[sub] and ARMOR[loc] .. sub or OTHER[loc]
  elseif cls == Enum.ItemClass.Weapon then
    b.kind = WEAPON[sub]
  end
  infos[itemID] = b
  return b
end

-- Nombre completo de una variante ("Botas de Tirahuesos del bandido"), que es lo que la distingue de las demás. nil si no
-- lleva sufijo o aún no se sabe. El número del sufijo no sirve: WoW Forever lo pone entre los bonus del enlace, el clásico en
-- otro campo, y el buscador usa otro distinto. name = cómo la llama el juego fuera del enlace, si se sabe.
-- (ns.SuffixFromLink mira un campo que va vacío: por eso el precio guardado de un objeto junta todas sus variantes)
function Gear.Variant(itemID, link, name)
  local b = Gear.Info(itemID)
  if not b then return nil end
  local full = ns.LinkName(link)
  if not full or full == b.name then full = ns.CleanName(name) end
  return full and full ~= b.name and full:find(b.name, 1, true) and full or nil
end

-- La variante que es una fila del buscador
function Gear.RowVariant(itemKey)
  local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, itemKey)
  return ok and type(info) == "table" and Gear.Variant(itemKey.itemID, nil, info.itemName) or nil
end

-- Estadísticas escritas en el tooltip de una pieza ("+12 Aguante"), con las mismas claves que da GetItemStats
local labels
local function TooltipStats(link)
  if not labels then
    labels = {}
    for k in pairs(STAT) do if type(_G[k]) == "string" then labels[_G[k]:lower()] = k end end
    for i = 1, 6 do
      local k = "RESISTANCE" .. i .. "_NAME"
      if type(_G[k]) == "string" then labels[_G[k]:lower()] = k end
    end
  end
  local t = {}
  local ok, tip = pcall(C_TooltipInfo and C_TooltipInfo.GetHyperlink, link)
  for _, line in ipairs(ok and type(tip) == "table" and tip.lines or {}) do
    local n, what = (ns.CleanName(line.leftText) or ""):match("%+(%d+) ([^%+]+)$")
    if n then
      what = what:gsub("%.$", ""):lower()
      t[labels[what] or what] = tonumber(n)
    end
  end
  return t
end

-- Estadísticas de una pieza: { [clave] = valor }. var = lleva sufijo: si el juego solo da su armadura o su daño, es que no
-- cuenta las del sufijo y se leen de su tooltip
local function RawStats(link, var)
  local ok, t = pcall(C_Item and C_Item.GetItemStats or GetItemStats, link)
  t = ok and type(t) == "table" and t or {}
  if not var then return t end
  for k in pairs(t) do if k ~= DPS_KEY and k ~= ARMOR_KEY then return t end end
  local tip = TooltipStats(link)
  for k, v in pairs(t) do tip[k] = v end
  return tip
end

-- Puntos de cada estadística, total (all), armadura y daño por segundo. other = lo que no se reconoce
local function Points(link, var)
  local s = { all = 0, arm = 0, dps = 0 }
  for k, v in pairs(RawStats(link, var)) do
    if type(v) == "number" and v > 0 then
      local d = STAT[k]
      if k == DPS_KEY then s.dps = v
      elseif k == ARMOR_KEY then s.arm = v
      elseif d and d[1] ~= "def" then s[d[1]] = max(s[d[1]] or 0, v * d[2]) -- lo mismo dicho dos veces cuenta una
      elseif d then s.def = (s.def or 0) + v
      elseif type(k) == "string" and k:find("^RESISTANCE") then s.res = (s.res or 0) + v
      else s.other = (s.other or 0) + v end
    end
  end
  -- "+75 de sanación y +25 de daño" es un solo sufijo de sanación (y el poder con hechizos vale para las dos cosas)
  if s.sp and s.heal then s[s.sp < s.heal and "sp" or "heal"] = nil end
  for k, v in pairs(s) do if k ~= "all" and k ~= "arm" and k ~= "dps" then s.all = s.all + v end end
  return s
end

-- "+12 Aguante, +11 Fuerza" (con los nombres del propio juego)
function Gear.StatText(link, var)
  local parts = {}
  for k, v in pairs(RawStats(link, var)) do
    local name = (STAT[k] or tostring(k):find("^RESISTANCE[1-6]")) and _G[k]
    if type(name) == "string" and type(v) == "number" and v > 0 then parts[#parts + 1] = { v, string.format("+%d %s", v, name) } end
  end
  table.sort(parts, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] < b[2] end)
  for i, p in ipairs(parts) do parts[i] = p[2] end
  return table.concat(parts, ", ", 1, min(#parts, 5))
end

-- Ficha de una pieza para compararla: sus puntos útiles para cada grupo al que le sirve (e.melee, e.hunter, e.caster,
-- e.tank). var = su variante (Gear.Variant). e.useless = no le sirve a nadie; e.unknown = no se sabe; e.bare = no se le ve
-- ninguna estadística. nil si no es una pieza comparable
function Gear.Entry(itemID, var, link)
  local b = Gear.Info(itemID)
  if not (b and b.kind) then return nil end
  local e = { id = itemID, var = var, link = link, lvl = b.lvl, kind = b.kind }
  local s = Points(link or "item:" .. itemID, var)
  e.bare = s.all == 0 or nil
  if e.bare and (var or s.dps == 0) or var and (s.other or 0) > OTHER_OK * s.all then e.unknown = true return e end
  local uses = USES[b.kind] or MATERIAL[b.sub][b.lvl < 40 and 1 or 2]
  local any = false
  for _, g in ipairs(GROUPS) do
    local share = uses[g.id]
    if share then
      local good = s.dps * (DPS[b.kind] and DPS[b.kind][g.id] or 0)
      local all = s.all + good
      for stat, w in pairs(g.want) do good = good + (s[stat] or 0) * w end
      if all > 0 and good / all * share >= (var and USEFUL or USEFUL_FIXED) then e[g.id], any = good * share, true end
    end
  end
  e.arm = s.arm > 0 and s.arm or nil
  if not any then
    -- con estadísticas fijas, algo que no se reconoce (resistencias, efectos) puede ser justo su gracia
    if not var and (s.other or s.res) then e.unknown = true else e.useless = true end
  end
  return e
end

function Gear.Name(e)
  local b = Gear.Info(e.id)
  return e.var or (b and b.name) or ns.ItemName(e.id)
end

------------------------------------------------------------------------
-- Las piezas del escaneo completo
------------------------------------------------------------------------
-- Anuncio x (el número i del escaneo) de una pieza: se apunta en su variante. Si el juego aún no ha cargado el objeto, el
-- enlace viene sin nombre y no se sabe cuál es: se vuelve a mirar después de cargarlo (Gear:Load)
function Gear:Add(agg, link, name, x, i)
  local w = i and self.waiting
  if w and (not link or link:find("|h[]|h", 1, true) or not self.Info(agg.itemID)) then
    local n = #w.i + 1
    w.i[n], w.agg[n], w.x[n] = i, agg, x
    return
  end
  local var = self.Variant(agg.itemID, link, name)
  if not var then return end
  agg.vars = agg.vars or {}
  local v = agg.vars[var]
  if not v then
    v = { link = link, list = {} }
    agg.vars[var] = v
  end
  v.list[#v.list + 1] = x
end

function Gear:Begin()
  self.waiting = self.On() and { i = {}, agg = {}, x = {} } or nil
end

-- (dentro de la tarea del escaneo) El juego no tiene en memoria todos los objetos: sin cargar no se sabe su nivel, su
-- calidad, sus estadísticas ni lo que paga un vendedor (y de eso sale el depósito). Se piden los que faltan y se espera un
-- poco: LOAD_MAX segundos como mucho, o LOAD_STALL sin que llegue ninguno. Los que no lleguen se quedan sin comparar (y en
-- los siguientes escaneos no se les espera otra vez).
-- ids = { [itemID] = true si es equipo } (en retail son muchísimos: solo el equipo), num = subastas del escaneo
function Gear:Load(ids, num, progress)
  local cached, request = C_Item.IsItemDataCachedByID, C_Item.RequestLoadItemDataByID
  self.missing = self.missing or {}
  local t0, left, sent = GetTime(), {}, 0
  if type(cached) == "function" and type(request) == "function" then
    for id, gear in pairs(ids) do
      if (gear or ns.isForever) and cached(id) == false then
        pcall(request, id)
        if not self.missing[id] then left[#left + 1] = id end
        sent = sent + 1
        if sent % LOAD_BATCH == 0 then coroutine.yield() end
      end
    end
  end
  local total, few, moved, checked = #left, #left, GetTime(), GetTime()
  while #left > 0 do
    coroutine.yield()
    local now = GetTime()
    if now - checked >= LOAD_STEP then
      checked = now
      local n = 0
      for i = 1, #left do
        if not cached(left[i]) then n = n + 1 left[n] = left[i] end
      end
      for i = #left, n + 1, -1 do left[i] = nil end
      if n < few then few, moved = n, now end
      progress(total - n, total)
      if now - moved > LOAD_STALL or now - t0 > LOAD_MAX then break end
    end
  end
  for _, id in ipairs(left) do self.missing[id] = true end
  self.loaded = { asked = total, left = #left, secs = GetTime() - t0 }

  -- con el objeto ya cargado se sabe qué variante es
  local w = self.waiting
  self.waiting = nil
  if not w or #w.i == 0 then return end
  for k = 1, #w.i do
    if k % 200 == 0 and ns.ShouldYield() then coroutine.yield() end
    -- (si se ha cerrado la casa de subastas, lo que falta se queda sin variante)
    if not ns.ahOpen or (C_AuctionHouse.GetNumReplicateItems() or 0) ~= num then return end
    local ok, link = pcall(C_AuctionHouse.GetReplicateItemLink, w.i[k])
    local okN, name = pcall(C_AuctionHouse.GetReplicateItemInfo, w.i[k])
    self:Add(w.agg[k], ok and link or nil, okN and name or nil, w.x[k])
  end
end

local function ByPrice(a, b) return a.p < b.p end

-- Precio de la más barata (e.p) y de la siguiente (e.p2). list = sus anuncios, ya ordenados por precio
local function SetPrice(e, list)
  e.p, e.p2 = list[1].p, list[1].q > 1 and list[1].p or list[2] and list[2].p
  return e
end

-- Lo que dice el historial guardado del objeto, con todas sus variantes juntas: días de datos, si hoy está más caro que
-- de costumbre (rate < 1) y lo que se vende (S unidades de U anuncios mirados un día)
local function Past(key, agg)
  local st, rec = ns.PriceDB:GetStats(key), ns.Prices()[key]
  local h = { days = st and st.days or 0, S = 0, U = 0 }
  local today = st and st.mv and ns.PriceDB.ComputeScanValue(agg.list, agg.sorted)
  if today and today > 0 then h.rate = st.mv / today end
  local vk, snap = rec and rec.vk, rec and rec.s
  if vk and snap and snap.l then
    local units = 0
    for i = 2, #snap.l, snap.f == 4 and 4 or 2 do units = units + snap.l[i] end
    local S, T = ns.PriceDB.Decay(vk, time())
    h.S, h.U = S, T * units
  end
  return h
end

-- (dentro de la tarea del escaneo) Prepara las piezas para compararlas: por tipo y de más barata a más cara.
-- data = { [clave] = anuncios de un objeto, ya ordenados por precio }
function Gear:Build(data, ids)
  local pool = { neutral = ns.IsNeutral() and true or false, t = time(), kinds = {}, past = {}, vars = {}, n = 0,
    rolled = 0, unloaded = 0, unknown = 0, useless = 0 }
  local function Put(agg, var, link, list)
    local e = Gear.Entry(agg.itemID, var, link)
    if not e then return nil end
    SetPrice(e, list)
    if e.unknown then pool.unknown = pool.unknown + 1
    elseif e.useless then pool.useless = pool.useless + 1
    else
      local kind = pool.kinds[e.kind] or {}
      pool.kinds[e.kind] = kind
      kind[#kind + 1], pool.n = e, pool.n + 1
    end
    if var then
      pool.vars[e.id] = pool.vars[e.id] or {}
      if not e.useless then pool.vars[e.id][var] = e end -- (son miles: las inútiles no se guardan)
      pool.sample, pool.rolled = pool.sample or link, pool.rolled + 1
    end
    return e
  end
  local function One(key, agg)
    local b = Gear.Info(agg.itemID)
    if not b then pool.unloaded = pool.unloaded + 1 return end
    if not b.kind or b.q < 2 then return end
    if agg.vars then
      for var, v in pairs(agg.vars) do
        table.sort(v.list, ByPrice)
        v.e = Put(agg, var, v.link, v.list)
      end
    else
      agg.e = Put(agg, nil, nil, agg.list)
    end
    pool.past[agg.itemID] = Past(key, agg)
  end
  local n = 0
  for key, agg in pairs(data) do
    if ids[agg.itemID] then
      pcall(One, key, agg)
      n = n + 1
      if n % 20 == 0 and ns.ShouldYield() then coroutine.yield() end
    end
  end
  for _, list in pairs(pool.kinds) do table.sort(list, ByPrice) end
  self.pool = pool
end

-- Piezas del último escaneo completo de esta casa de subastas. nil si no lo hay o es viejo
function Gear:Pool()
  local p = self.pool
  return p and p.neutral == (ns.IsNeutral() and true or false) and time() - p.t < MAX_AGE and p or nil
end

-- ¿Ese objeto sale con sufijos distintos? (su precio guardado los mezcla)
function Gear:Mixed(itemID)
  local p = self.On() and self:Pool()
  return p and p.vars[itemID] ~= nil or false
end

-- La ficha de una variante que estaba en el último escaneo completo (las que no quiere nadie no se guardan)
function Gear:Seen(itemID, var)
  local p = var and self.On() and self:Pool()
  return p and p.vars[itemID] and p.vars[itemID][var] or nil
end

------------------------------------------------------------------------
-- Comparar
------------------------------------------------------------------------
local function Same(o, e) return o.id == e.id and o.var == e.var end

-- La pieza igual o mejor más barata para el grupo g, sin contar la propia (list va de más barata a más cara)
local function Rival(e, g, list)
  local pts, arm = e[g] * BETTER, (e.arm or 0) * ARMOR_OK
  for i = 1, #list do
    local o = list[i]
    if (o[g] or 0) >= pts and o.lvl <= e.lvl + 1 and (o.arm or 0) >= arm and not Same(o, e) then return o end
  end
end

local function Median(t)
  if #t == 0 then return nil end
  table.sort(t)
  return t[ceil(#t / 2)]
end

-- Precio al que se pueden vender las parecidas para el grupo g: { p, n = cuántas, days = días de historial, turn = parte
-- que se vende cada día }. nil si hay menos de MIN_ALIKE
local function Alike(e, g, list, past)
  local xs, pts = {}, e[g]
  for i = 1, #list do
    local o = list[i]
    local q = o[g]
    if q and q >= pts * ALIKE_LO and q <= pts * ALIKE_HI and abs(o.lvl - e.lvl) <= NEAR and not Same(o, e) then
      xs[#xs + 1] = { p = o.p * exp(PER_LEVEL * (e.lvl - o.lvl)), h = past[o.id] }
    end
  end
  local n = #xs
  if n < MIN_ALIKE then return nil end
  table.sort(xs, ByPrice)
  local bait = xs[ceil(n / 2)].p * ns.PriceDB.BAIT_X -- más caro que esto no lo compra nadie de verdad
  while xs[n].p > bait do n = n - 1 end
  -- el tercio de abajo: las más caras se quedan sin vender y las más baratas pueden ser otros chollos
  local r = { p = xs[ceil(n * 0.35)].p, n = n }
  local days, rate, S, U, seen = {}, {}, PRIOR * PRIOR_W, PRIOR_W, {}
  for i = 1, n do
    local h = xs[i].h
    if h and not seen[h] then
      seen[h] = true
      days[#days + 1], rate[#rate + 1] = h.days, h.rate
      S, U = S + h.S, U + h.U
    end
  end
  r.p = r.p * min(1, Median(rate) or 1) -- si hoy están más caras que estos días, no se cuenta con ese precio
  r.days, r.turn = Median(days) or 0, min(MAX_TURN, REAL_SALES * S / U)
  return r
end

-- A cuánto se puede vender la pieza e, para el grupo que más pague: { sell = precio, rival = la igual o mejor más barata,
-- alike = precio de las parecidas, n, days, turn, group }. Si nada llega a atLeast (opcional), nil y la rival que lo impide
function Gear:Quote(e, atLeast)
  local pool = self:Pool()
  local list = pool and pool.kinds[e.kind]
  if not list then return nil end
  local best, wall
  for _, g in ipairs(GROUPS) do
    if e[g.id] then
      local rival = Rival(e, g.id, list)
      local cap = min(rival and rival.p or math.huge, e.p2 or math.huge) -- (p2: otra subasta de la misma pieza)
      if atLeast and cap < atLeast then
        if rival and (not wall or rival.p > wall.p) then wall = rival end
      else
        local like = Alike(e, g.id, list, pool.past)
        if like then
          local sell = min(like.p, cap < math.huge and cap - ns.Undercut(cap) or like.p)
          if not best or sell > best.sell then
            best = { sell = ns.RoundPrice(sell), rival = rival, alike = floor(like.p + 0.5), n = like.n, days = like.days,
              turn = like.turn, group = g.name }
          end
        end
      end
    end
  end
  return best, wall
end

-- La igual o mejor más barata para el grupo que menos alternativas tiene. nil si algún grupo no tiene ninguna
function Gear:Rival(e)
  local pool = self:Pool()
  local list = pool and pool.kinds[e.kind]
  local worst
  for _, g in ipairs(list and GROUPS or {}) do
    if e[g.id] then
      local rival = Rival(e, g.id, list)
      if not rival then return nil end
      if not worst or rival.p > worst.p then worst = rival end
    end
  end
  return worst
end

------------------------------------------------------------------------
-- Filtro y chollos
------------------------------------------------------------------------
local function QualityName(q)
  local name = _G["ITEM_QUALITY" .. q .. "_DESC"]
  return type(name) == "string" and name or tostring(q)
end
Gear.QualityName = QualityName

-- ¿Hay una calidad o un nivel mínimos en Ajustes?
function Gear.Limits(s)
  return (s.gearMinQuality or 1) > 1 or (s.gearMinLevel or 0) > 1
end

-- Motivo por el que una pieza no interesa por su calidad o su nivel (Ajustes). nil = pasa
function Gear:Below(itemID, s)
  local b = self.Info(itemID)
  if not b then return Gear.Limits(s) and L["el juego aún no ha dado sus datos"] or nil end
  if b.q < max(1, s.gearMinQuality or 1) then return string.format(L["calidad: %s"], QualityName(b.q)) end
  if b.lvl < (s.gearMinLevel or 0) then
    return string.format(L["nivel %d: tu mínimo es %d"], b.lvl, s.gearMinLevel)
  end
end

local function BeatenBy(o)
  return string.format(L["hay una igual o mejor por %s: %s"], ns.Money(o.p), Gear.Name(o))
end

-- Chollo de una pieza por su nivel y sus estadísticas, o nil y el motivo por el que no lo es.
-- El beneficio es lo que se espera de media: lo que da si se vende en el plazo de Ajustes; si no se vende, la mitad (habría
-- que rebajarla) o lo que pague el NPC; y se quitan los depósitos que se pierden mientras tanto
function Gear:Deal(key, e, s)
  if e.unknown then return nil, L["el juego no ha dado sus estadísticas"] end
  if e.useless then
    local stats = Gear.StatText(e.link or "item:" .. e.id, e.var)
    return nil, L["casi nadie quiere sus estadísticas"] .. (stats ~= "" and " (" .. stats .. ")" or "")
  end
  local q, wall = self:Quote(e, e.p / s.dealMaxPct)
  if not q then
    if wall then return nil, BeatenBy(wall) end
    return nil, e.p2 and e.p2 * s.dealMaxPct < e.p and string.format(L["hay otra igual por %s"], ns.Money(e.p2))
      or L["no hay piezas parecidas con las que compararla"]
  end
  if q.days < s.minDays and not s.allowNoHistory then
    return nil, string.format(L["aún no hay %d días de precios de piezas parecidas"], s.minDays)
  end
  local days = max(1, s.liquidityDays or 1)
  local stay = 1 - q.turn          -- probabilidad de que un día no se venda (y se pierda el depósito)
  local sale = 1 - stay ^ days     -- de que se venda en el plazo
  local vendor = ns.VendorPrice(e.id) or 0
  local lost = vendor * (ns.Scanner.depRate or ns.DepositRate(ns.DefaultDuration())) * stay * sale / q.turn
  local net = ns.NetSale(q.sell, true)
  local back = sale * net + (1 - sale) * max(vendor, net / 2) - lost
  local minProfit, budget = ns.Scanner.minProfit or ns.MinProfit(), ns.Scanner.budget or ns.DealBudget()
  local limit = floor(min(q.sell * s.dealMaxPct, back / (1 + s.minMargin), back - minProfit, budget))
  if e.p > limit then
    if e.p > q.sell * s.dealMaxPct then
      return nil, string.format(L["las parecidas se venden a unos %s: no está barata"], ns.Money(q.sell))
    elseif back - e.p < e.p * s.minMargin then
      return nil, string.format(L["vendiéndola a %s no queda ganancia: comisión, depósitos y riesgo de no venderla"], ns.Money(q.sell))
    elseif back - e.p < minProfit then
      return nil, string.format(L["se ganarían unos %s: menos de tu mínimo (%s)"], ns.Money(floor(back - e.p)), ns.Money(minProfit))
    end
    return nil, string.format(L["cuesta más de lo que metes en un objeto (%s)"], ns.Money(floor(budget)))
  end
  local conf = (q.n >= 2 * MIN_ALIKE and q.days >= s.minDays) and "media" or "baja"
  if conf == "baja" and (s.minConfLevel or 2) > 1 then
    return nil, string.format(L["solo hay %d piezas parecidas: precio poco fiable"], q.n)
  elseif (s.minConfLevel or 2) > 2 then
    return nil, L["tu fiabilidad mínima es alta y el precio sale de compararla con otras"]
  end
  local profit = floor(back - e.p)
  return {
    key = key, itemID = e.id, variant = e.var, link = e.link, name = Gear.Name(e), source = "equipo",
    qty = 1, avail = 1, best = e.p, cost = e.p, limit = limit, maxQty = 1, days = q.days, mv = q.sell, sellAt = q.sell,
    value = floor(back), wall = q.rival and q.rival.p, profit = profit, realProfit = profit, realQty = 1,
    margin = profit / e.p, conf = conf, velKnown = false, warn = {}, why = {},
    lostDep = lost >= 1 and floor(lost + 0.5) or nil,
    gear = { alike = q.alike, n = q.n, group = q.group, rival = q.rival and Gear.Name(q.rival), sale = sale, wait = days },
  }
end

-- Lo que se ganaría con una pieza si ahora se ofrece a p. nil si no sería un chollo
function Gear:Worth(key, e, p, s)
  if self:Below(e.id, s) then return nil end
  local d = self:Deal(key, setmetatable({ p = p, p2 = false }, { __index = e }), s)
  return d and d.profit
end

-- Ficha de un objeto sin sufijo, con su precio de hoy si está a la venta (se guarda en agg.e). false si no se puede comparar
function Gear:Fixed(agg)
  if agg.e == nil then
    local e = self.On() and not agg.vars and self.Entry(agg.itemID)
    if e and agg.list and agg.list[1] then SetPrice(e, agg.list) end
    agg.e = e or false
  end
  return agg.e
end

-- Las variantes de un objeto por separado. Devuelve los chollos y, si old (el que salía con todas mezcladas) no es uno de
-- ellos, el motivo
local function JudgeVariants(key, agg, old, s)
  local found, kept, why = {}, false, nil
  for var, v in pairs(agg.vars) do
    local e = v.e
    if not e then
      table.sort(v.list, ByPrice)
      e = Gear.Entry(agg.itemID, var, v.link)
      if e then SetPrice(e, v.list) end
    end
    local cheapest = v.list[1].p == agg.list[1].p -- la que salía
    local d, no
    if e then d, no = Gear:Deal(key, e, s) end
    if d then
      d.listing = v.list[1]
      found[#found + 1] = d
      kept = kept or cheapest
    elseif cheapest then
      why = no
      if old then old.name, old.link = var, v.link end
    end
  end
  if kept then return found end
  return found, why or L["su precio mezclaba variantes con sufijos distintos"]
end

-- Chollos de equipo de un objeto. old = el que sale por su historial de siempre (o nil). Devuelve los buenos y, si old
-- no se queda, el motivo
function Gear:Judge(key, agg, old, s)
  local why = self:Below(agg.itemID, s)
  if why then return {}, why end
  if not self.On() then return { old } end
  local st = ns.PriceDB:GetStats(key)
  if not old then
    if st and st.vel == 0 then return {} end -- medido: no se vende
    local status = s.avoidLosers and ns.Ledger:Status(key)
    if status == "pierde" or status == "atascado" then return {} end
  end
  if agg.vars then return JudgeVariants(key, agg, old, s) end
  local e = self:Fixed(agg)
  if not e or self.Info(agg.itemID).q ~= 2 then return { old } end -- raras y épicas: solo por su propio precio
  -- casi todas las verdes sin estadísticas las llevan en el sufijo: si no se ve, su precio mezcla cosas distintas
  if e.bare then return {}, L["no se ven sus estadísticas: no se sabe lo que vale"] end
  if not old then
    -- con pocos días de historial propio: por comparación, como una variante
    return { (st and st.days or 0) < s.minDays and self:Deal(key, e, s) or nil }
  end
  if old.sp then return { old } end -- hay ventas de verdad medidas: eso manda
  if e.useless then return {}, (select(2, self:Deal(key, e, s))) end
  local rival = self:Rival(e)
  local deal = rival and ns.Scanner:Resell(old, rival.p - ns.Undercut(rival.p), s) or not rival and old
  if deal then return { deal } end
  return {}, BeatenBy(rival)
end

-- ¿Vale para el plan de inversión, o como producto que fabricar? Ahí solo se mira el precio guardado de cada objeto, que
-- mezcla las variantes. Devuelve también la pieza igual o mejor más barata, si la hay
function Gear:ForPlan(agg, st, s)
  if self:Below(agg.itemID, s) then return false end
  if not self.On() then return true end
  if agg.vars or self:Mixed(agg.itemID) then return false end
  local e = self:Fixed(agg)
  if not e or self.Info(agg.itemID).q ~= 2 then return true end
  if e.bare or e.useless and not st.sp then return false end
  return true, not st.sp and self:Rival(e) or nil
end

------------------------------------------------------------------------
-- Para la ficha, el tooltip y Vender
------------------------------------------------------------------------
-- Una pieza cualquiera (de tus bolsas, de un enlace...): { e, info, quote }. nil si no es equipo comparable. name = su
-- nombre completo, por si el enlace no lo lleva.
-- (los tooltips se rehacen varias veces por segundo: se recuerda la última)
local seen = {}
function Gear:Describe(itemID, link, name)
  if not (self.On() and itemID and ns.IsGear(itemID)) then return nil end
  local id, pool = link or itemID, self:Pool() or false
  if seen.id == id and seen.pool == pool then return seen.d end
  local info = self.Info(itemID)
  if not info or not info.kind or info.q < 2 then return nil end
  local e = self.Entry(itemID, link and self.Variant(itemID, link, name), link)
  local d = { e = e, info = info, quote = not (e.unknown or e.useless) and self:Quote(e) or nil }
  if not e.unknown then seen.id, seen.pool, seen.d = id, pool, d end -- (sin estadísticas: quizá aún se están cargando)
  return d
end

-- A quién le sirve una pieza: "cuerpo a cuerpo, tanques"
function Gear.ForWhom(e)
  local t = {}
  for _, g in ipairs(GROUPS) do if e[g.id] then t[#t + 1] = g.name end end
  return table.concat(t, ", ")
end

-- Precio de venta orientativo de una pieza
function Gear:Reference(itemID, link)
  local d = self:Describe(itemID, link)
  return d and d.quote and d.quote.sell
end

-- Para el informe de errores: cuántas piezas se han podido comparar y un ejemplo de lo que da el juego
function Gear:Report(add)
  if not self.On() then return add(L["Equipo por nivel y estadísticas: desactivado"]) end
  local p, l = self:Pool(), self.loaded
  if not p then return add(L["Equipo por nivel y estadísticas: sin escaneo completo en esta sesión"]) end
  add(L["Equipo por nivel y estadísticas: %d piezas comparables - inútiles: %d - sin estadísticas: %d - sin datos del juego: %d - con sufijo: %d"],
    p.n, p.useless, p.unknown, p.unloaded, p.rolled)
  if l then add(L["Datos pedidos al juego: %d objetos, no llegaron %d (%.1f s)"], l.asked, l.left, l.secs) end
  if p.sample then
    local parts = {}
    for k, v in pairs(RawStats(p.sample, true)) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(parts)
    add(L["Ejemplo: %s -> %s"], p.sample:match("item:[%-%d:]+") or "?", table.concat(parts, ", "))
  end
end

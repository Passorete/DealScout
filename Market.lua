-- DealScout: buscar en el mercado guardado, como en la casa de subastas pero desde cualquier sitio (v1.2.0)
-- Los datos son los de siempre: tus escaneos y los de otros jugadores (Sync.lua). Aquí solo se ordenan para buscarlos
-- por nombre y categoría. La página está en UI.lua (UI:BuildMarket).
local _, ns = ...
local Market = ns.Module("Market")

local FRESH = 24 * 3600 -- "a la venta": visto como mucho 24 h antes del último análisis
local PET_CLASS = 17

------------------------------------------------------------------------
-- Texto: buscar sin distinguir mayúsculas ni acentos ("pocion" encuentra "Poción")
------------------------------------------------------------------------
local PLAIN = {}
for base, list in pairs({
  a = "á à â ä ã å Á À Â Ä Ã Å", e = "é è ê ë É È Ê Ë", i = "í ì î ï Í Ì Î Ï", o = "ó ò ô ö õ Ó Ò Ô Ö Õ",
  u = "ú ù û ü Ú Ù Û Ü", n = "ñ Ñ", c = "ç Ç",
}) do
  for ch in list:gmatch("%S+") do PLAIN[ch] = base end
end

function Market.Fold(s)
  return ((s or ""):gsub("\195[\128-\191]", PLAIN):lower())
end

-- Palabras de una búsqueda: todas tienen que estar, en cualquier orden. "Entre comillas" = el texto seguido.
function Market.Words(text)
  text = Market.Fold(text)
  local out = {}
  text = text:gsub('"([^"]*)"', function(q)
    if q ~= "" then out[#out + 1] = q end
    return " "
  end)
  for w in text:gsub('"', " "):gmatch("%S+") do out[#out + 1] = w end
  return out
end

------------------------------------------------------------------------
-- Categorías: las del juego, con sus nombres en el idioma del cliente
------------------------------------------------------------------------
function Market.ClassName(class, sub)
  local f, g = C_Item and C_Item.GetItemClassInfo or GetItemClassInfo, nil
  if sub then
    g = C_Item and C_Item.GetItemSubClassInfo or GetItemSubClassInfo
    local ok, name = pcall(g, class, sub)
    return ok and type(name) == "string" and name ~= "" and name or nil
  end
  local ok, name = pcall(f, class)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

------------------------------------------------------------------------
-- Índice: un apunte por objeto con precio guardado. Se rehace cuando llegan precios nuevos (PriceDB.rev).
------------------------------------------------------------------------
local index, indexSig = {}, nil

local function NameOf(e, rec)
  if e.species then
    local f = C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID
    local ok, name
    if f and not rec.nm then ok, name = pcall(f, e.species) end
    return rec.nm or (ok and type(name) == "string" and name) or nil
  end
  if rec.nm then return rec.nm end
  return ns.CleanName(C_Item.GetItemNameByID(e.itemID)) or ns.db.names[e.itemID]
end

local function Entry(key, rec)
  local e = { key = key, rec = rec }
  e.species = tonumber(key:match("^p:(%d+)$"))
  if e.species then
    e.itemID, e.class = 82800, PET_CLASS
  else
    e.itemID = tonumber(key:match("^(%d+)"))
    if not e.itemID then return nil end
    e.suffix, e.ilvl = tonumber(key:match(":(%-?%d+)")), tonumber(key:match("@(%d+)"))
    local ok, _, _, _, _, _, class, sub = pcall(C_Item.GetItemInfoInstant, e.itemID)
    if ok then e.class, e.sub = class, sub end
  end
  return e
end

-- Los nombres se saben por tus escaneos; los de lo que solo han visto otros hay que pedírselos al juego, poco a poco
local queue, asked, loading = {}, {}, false
local function LoadNames()
  if loading then return end
  loading = true
  local function Step()
    for _ = 1, 25 do
      local id = table.remove(queue)
      if not id then loading = false return end
      ns.ItemName(id) -- lo pide y, cuando llega, lo guarda y avisa a la interfaz
    end
    C_Timer.After(0.25, Step)
  end
  Step()
end
function Market:NamesPending() return #queue end

local function BuildIndex()
  local prices, extra = ns.Prices(), ns.PriceDB.Extra()
  local sig = tostring(prices) .. ":" .. (extra and extra.t or 0) .. ":" .. (ns.PriceDB.rev or 0) .. ":" .. ns.Today()
  if sig == indexSig then return end
  local new, n = {}, 0
  -- copia de las claves: mientras se cede el control pueden llegar objetos nuevos de otros jugadores
  local keys = {}
  for key in pairs(prices) do keys[#keys + 1] = key end
  for _, key in ipairs(keys) do
    local rec = prices[key]
    local e = rec and Entry(key, rec)
    if e then new[#new + 1] = e end
    n = n + 1
    if n % 500 == 0 or ns.ShouldYield() then coroutine.yield() end
  end
  -- lo que solo tiene subastas con puja, o solo tuyas, no está entre los precios
  for key, x in pairs(extra and extra.items or {}) do
    if not prices[key] then
      local e = Entry(key, { h = {}, nm = x.nm })
      if e then new[#new + 1] = e end
    end
  end
  index, indexSig = new, sig
end

------------------------------------------------------------------------
-- Buscar
------------------------------------------------------------------------
-- opts = { text, src = nil | "own" | "shared", class, sub, gone = incluir lo que ya no está a la venta }
-- cb(res): res = { rows = {{ e, last, st }...}, classes = { [clase] = { n, subs = { [sub] = n } } }, total, t }
-- Una búsqueda nueva anula la anterior.
function Market:Query(opts, cb)
  if self.task then self.task.cancelled = true end
  local res = { rows = {}, classes = {}, total = 0 }
  self.task = ns.RunAsync(function()
    BuildIndex()
    local src, words, idText = opts.src, Market.Words(opts.text), tonumber(opts.text)
    -- 1) lo último visto de cada objeto y cuándo fue el último análisis
    local found, newest, lastFull = {}, 0, 0
    local extra = src ~= "shared" and ns.PriceDB.Extra() or nil
    if extra then newest, lastFull = extra.t, extra.t - 600 end -- (los precios de ese escaneo se guardan poco antes)
    for i, e in ipairs(index) do
      local last = ns.PriceDB.Latest(e.rec, src)
      local x = extra and extra.items[e.key]
      if last or x then
        found[#found + 1] = { e = e, last = last, x = x }
        if last then newest = math.max(newest, last.t) end
      end
      if src ~= "shared" and e.rec.s then lastFull = math.max(lastFull, e.rec.s.t) end
      if i % 500 == 0 or ns.ShouldYield() then coroutine.yield() end
    end
    res.t = newest > 0 and newest or nil
    -- lo que no salió en tu último escaneo completo (ni ha visto nadie después) ya no está a la venta
    local cut = opts.gone and 0 or math.max(newest - FRESH, lastFull)
    -- 2) nombre y categoría
    for i, r in ipairs(found) do
      local e = r.e
      -- sin nadie que la venda a precio fijo ahora: solo quedan las de puja o las tuyas
      if r.x and (not r.last or r.last.t < math.max(cut, lastFull)) then
        r.only, r.last = true, { t = extra.t, min = r.x.mp or r.x.bp, qty = 0 }
      end
      if r.last.t >= cut then
        res.total = res.total + 1
        if not e.fold then
          e.name = NameOf(e, e.rec)
          if e.name then e.fold = Market.Fold(e.name)
          elseif not e.species and not asked[e.itemID] then
            asked[e.itemID] = true
            queue[#queue + 1] = e.itemID
          end
        end
        local ok = true
        if idText and e.itemID == idText then ok = true
        elseif #words > 0 then
          for _, w in ipairs(words) do
            if not (e.fold and e.fold:find(w, 1, true)) then ok = false break end
          end
        end
        if ok then
          if e.class then
            local c = res.classes[e.class] or { n = 0, subs = {} }
            res.classes[e.class] = c
            c.n = c.n + 1
            if e.sub then c.subs[e.sub] = (c.subs[e.sub] or 0) + 1 end
          end
          if (not opts.class or e.class == opts.class) and (not opts.sub or e.sub == opts.sub) then
            res.rows[#res.rows + 1] = r
          end
        end
      end
      if i % 500 == 0 or ns.ShouldYield() then coroutine.yield() end
    end
    -- 3) valor de mercado, ventas... solo de lo encontrado
    for i, r in ipairs(res.rows) do
      r.st = ns.PriceDB:GetStats(r.e.key, src)
      if i % 200 == 0 or ns.ShouldYield() then coroutine.yield() end
    end
    -- orden: el nombre exacto, los que empiezan por lo escrito y el resto; dentro de cada grupo, por nombre
    local q = Market.Fold(opts.text):gsub('"', ""):gsub("^%s+", ""):gsub("%s+$", "")
    for _, r in ipairs(res.rows) do
      local f = r.e.fold
      r.rank = (q == "" or not f) and 3 or f == q and 1 or f:sub(1, #q) == q and 2 or 3
      r.sort = f or "\255" -- los que aún no tienen nombre, al final
    end
    table.sort(res.rows, function(a, b)
      if a.rank ~= b.rank then return a.rank < b.rank end
      if a.sort ~= b.sort then return a.sort < b.sort end
      return a.e.key < b.e.key
    end)
    if #queue > 0 then LoadNames() end
    if opts.each then
      for i, r in ipairs(res.rows) do
        opts.each(r)
        if i % 200 == 0 or ns.ShouldYield() then coroutine.yield() end
      end
    end
  end, function()
    self.task = nil
    cb(res)
  end, function() self.task = nil end)
end

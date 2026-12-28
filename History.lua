-- DealScout: historial de análisis (mini base de datos) y exportación a JSON
-- Todo se guarda en SavedVariables: WTF/Account/<CUENTA>/SavedVariables/DealScout.lua
-- (el juego lo escribe al salir o con /reload). tools/dealscout_export.py lo pasa a JSON/SQLite.
local _, ns = ...
local L = ns.L
local History = ns.Module("History")

local MAX_SCANS, MAX_CRAFTS, TOP = 300, 150, 40
local floor = math.floor

local function F(n) return n and floor(n + 0.5) or nil end

function History:OnInit()
  ns.realm.history = ns.realm.history or {}
  local h = ns.realm.history
  h.scans = h.scans or {}
  h.crafts = h.crafts or {}
end

-- Guarda el resumen de un escaneo completo + los mejores chollos + el análisis de recetas
function History:RecordScan(auctions, items, deals)
  local h = ns.realm.history
  local top, potential = {}, 0
  for i, d in ipairs(deals) do
    potential = potential + (d.realProfit or d.profit or 0)
    if i <= TOP then
      top[#top + 1] = {
        k = d.key, id = d.itemID, sp = d.species, sf = d.suffix, il = d.ilvl, n = ns.ItemName(d.itemID, d.name),
        lk = d.variant and d.link and d.link:match("item:[%-%d:]+") or nil, -- variante de una pieza (d.variant = su nombre)
        q = d.qty, b = d.best, c = F(d.cost), mv = F(d.mv), v = F(d.value), l = d.limit,
        p = F(d.profit), rp = F(d.realProfit), rq = d.realQty, mq = d.maxQty, s = d.source, r = d.recipe,
        cr = d.crafter, cf = d.conf,
      }
    end
  end
  table.insert(h.scans, {
    t = time(), a = auctions, i = items, d = #deals, pot = F(potential), top = top,
    char = UnitName("player"), ah = ns.IsNeutral() and "neutral" or "faccion",
  })
  while #h.scans > MAX_SCANS do table.remove(h.scans, 1) end

  local rows = ns.Crafting:BuildRows("now", true)
  if #rows > 0 then
    local snap = {}
    for i = 1, math.min(TOP, #rows) do
      local r = rows[i]
      snap[#snap + 1] = { id = r.id, n = r.r.n, o = r.r.o, c = r.char, cost = F(r.ev.cost),
        v = F(r.ev.value), p = F(r.ev.profit), m = floor(r.ev.margin * 100) }
    end
    table.insert(h.crafts, { t = time(), top = snap })
    while #h.crafts > MAX_CRAFTS do table.remove(h.crafts, 1) end
  end
  ns.UI:RefreshHistory()
end

-- Recupera los chollos de un escaneo anterior (al comprar se vuelve a comprobar el precio real)
function History:LoadScan(scan)
  local deals = {}
  for _, d in ipairs(scan.top or {}) do
    deals[#deals + 1] = {
      key = d.k, itemID = d.id, species = d.sp, suffix = d.sf, ilvl = d.il, link = d.lk,
      variant = d.lk and d.n or nil, name = d.n, qty = d.q, best = d.b, cost = d.c,
      mv = d.mv, value = d.v, limit = d.l, profit = d.p, realProfit = d.rp, realQty = d.rq, maxQty = d.mq,
      conf = d.cf, source = (d.s or "") .. "*",
      recipe = d.r, crafter = d.cr,
    }
  end
  ns.Scanner.deals = deals
  ns.UI:ShowTab("deals")
  ns.UI:SetStatus(L["Chollos del escaneo del "] .. date("%d/%m %H:%M", scan.t) .. L[" (* = antiguo, se comprueba al comprar)."])
end

------------------------------------------------------------------------
-- ¿Acertó DealScout? Para cada chollo guardado de hace 3-30 días se mira el valor real de los días
-- siguientes: acierto si revenderlo (tras comisión) daba al menos un 5% sobre lo que costaba.
-- Si un tipo de chollo falla mucho, el escaneo exige más descuento a ese tipo automáticamente.
-- (los de equipo por nivel y estadísticas no cuentan: el precio guardado mezcla todas las variantes de la pieza)
------------------------------------------------------------------------
function History:Calibration()
  local today = ns.Today()
  local scans = ns.realm.history.scans
  local ahType = ns.ahNeutral and "neutral" or "faccion"
  local sig = today .. ":" .. #scans .. ":" .. ahType
  if self.calib and self.calibSig == sig then return self.calib end
  local res, total = {}, { n = 0, hits = 0 }
  for _, sc in ipairs(scans) do
    local scanDay = math.floor(sc.t / 86400)
    local age = today - scanDay
    if age >= 3 and age <= 30 and (sc.ah or "faccion") == ahType then
      local prices = sc.ah == "neutral" and ns.realm.pricesNeutral or ns.realm.prices
      local cut = sc.ah == "neutral" and ns.settings.neutralCut or ns.settings.ahCut
      for _, d in ipairs(sc.top or {}) do
        local rec = d.k and d.b and prices[d.k]
        local src = (d.s or "?"):gsub("%*$", "")
        if rec and src ~= "vigilancia" and src ~= "tienda" and src ~= "equipo" then
          local sum, n = 0, 0
          -- un día a más de 2,5 veces lo normal es de anuncios para bots: no "demuestra" que el chollo acertó
          local hiLim = (d.mv and d.mv > 0) and d.mv * ns.PriceDB.BAIT_X or math.huge
          for day = scanDay + 1, scanDay + 4 do
            local h = rec.h[day]
            local v = h and (h.v or h.bm)
            if v and v <= hiLim then sum, n = sum + v, n + 1 end
          end
          if n > 0 then
            local hit = (sum / n) * (1 - cut) >= d.b * 1.05
            local r = res[src] or { n = 0, hits = 0 }
            res[src] = r
            r.n, total.n = r.n + 1, total.n + 1
            if hit then r.hits, total.hits = r.hits + 1, total.hits + 1 end
          end
        end
      end
    end
  end
  res._total = total
  self.calib, self.calibSig = res, sig
  return res
end

-- Factor (0.6-1) que endurece el límite de compra de los tipos de chollo que fallan
function History:SourceFactor(source)
  local c = self:Calibration()[source]
  if not c or c.n < 8 then return 1 end
  local rate = c.hits / c.n
  if rate >= 0.7 then return 1 end
  return math.max(0.6, 0.6 + 0.4 * rate / 0.7)
end

function History:Stats()
  local items, recipes, chars = 0, 0, 0
  for _ in pairs(ns.Prices()) do items = items + 1 end
  for _, ch in pairs(ns.realm.chars or {}) do
    chars = chars + 1
    for _ in pairs(ch.recipes or {}) do recipes = recipes + 1 end
  end
  return items, #ns.realm.history.scans, recipes, chars
end

------------------------------------------------------------------------
-- JSON
------------------------------------------------------------------------
local ESC = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local function Str(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return '"' .. s:gsub('[%c"\\]', function(c) return ESC[c] or string.format("\\u%04x", c:byte()) end) .. '"'
end

local function Encode(v, out)
  local t = type(v)
  if t == "table" then
    local n, count = #v, 0
    for _ in pairs(v) do count = count + 1 end
    if n > 0 and n == count then
      out[#out + 1] = "["
      for i = 1, n do
        if i > 1 then out[#out + 1] = "," end
        Encode(v[i], out)
      end
      out[#out + 1] = "]"
    else
      out[#out + 1] = "{"
      local first = true
      for k, val in pairs(v) do
        if type(val) ~= "function" then
          if not first then out[#out + 1] = "," end
          first = false
          out[#out + 1] = Str(tostring(k))
          out[#out + 1] = ":"
          Encode(val, out)
        end
      end
      out[#out + 1] = "}"
    end
  elseif t == "string" then
    out[#out + 1] = Str(v)
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "null"
    elseif v == floor(v) then out[#out + 1] = string.format("%.0f", v)
    else out[#out + 1] = string.format("%.4f", v) end
  elseif t == "boolean" then
    out[#out + 1] = v and "true" or "false"
  else
    out[#out + 1] = "null"
  end
  return out
end

function History.ToJSON(v)
  return table.concat(Encode(v, {}))
end

-- withPrices = incluir el valor de mercado actual de todos los objetos (texto grande)
function History:Export(withPrices)
  local r = ns.realm
  local data = {
    addon = "DealScout", realm = ns.scope, auctionHouse = ns.AHLabel(), forever = ns.isForever, exported = time(),
    settings = ns.settings, history = r.history, ledger = { buys = r.ledger.buys, sales = r.ledger.sales },
    characters = {}, watchlist = ns.db.watchlist,
  }
  for name, ch in pairs(r.chars or {}) do
    local learned = {}
    for id, rec in pairs(ch.recipes or {}) do
      if rec.l then learned[#learned + 1] = { id = id, name = rec.n, out = rec.o, prof = rec.p, sub = rec.s } end
    end
    data.characters[name] = { professions = ch.profs, learnedRecipes = learned }
  end
  if withPrices then
    local prices = {}
    for key, _ in pairs(ns.Prices()) do
      local mv, days, min, qty = ns.PriceDB:GetMarketValue(key)
      if mv then
        local id = tonumber(key)
        prices[#prices + 1] = { key = key, name = id and C_Item.GetItemNameByID(id) or nil,
          market = mv, days = days, min = min, qty = qty }
      end
    end
    data.prices = prices
  end
  return History.ToJSON(data)
end

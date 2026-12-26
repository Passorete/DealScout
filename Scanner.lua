-- DealScout: escaneo de TODO el mercado + búsquedas puntuales + lista de vigilancia
local _, ns = ...
local L = ns.L
local Scanner = ns.Module("Scanner")

local FULL_SCAN_COOLDOWN = 15 * 60
local PET_CAGE = 82800

Scanner.deals = {}

local function Sorts()
  return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
end

------------------------------------------------------------------------
-- ESCANEO COMPLETO: una sola petición devuelve todas las subastas del reino
------------------------------------------------------------------------
function Scanner:FullScanCooldown()
  return math.max(0, FULL_SCAN_COOLDOWN - (time() - (ns.db.lastFullScan or 0)))
end

function Scanner:StartFullScan(force)
  if not ns.ahOpen then ns.Print(L["Abre la casa de subastas primero."]) return end
  if self.fullScanning or self.quickScanning then ns.Print(L["Ya hay un escaneo en curso (Mayús+clic en el botón para pararlo)."]) return end
  local cd = self:FullScanCooldown()
  if cd > 0 and not force then
    ns.Print(string.format(L["Blizzard solo permite un escaneo COMPLETO cada 15 min (faltan %d:%02d). "] ..
      L["Mientras tanto usa el 'Escaneo rápido', que no tiene límite."], math.floor(cd / 60), cd % 60))
    return
  end
  self.fullScanning, self.replicateReady = true, false
  self.scanNeutral = ns.ahNeutral -- la casa del escaneo manda aunque la cierres a mitad
  self.scanToken = {}
  self.scanStart = time()
  self.lastError = nil
  ns.db.lastFullScan = time()
  local base = C_AuctionHouse.GetNumReplicateItems and (C_AuctionHouse.GetNumReplicateItems() or 0) or 0
  local ok, err = pcall(C_AuctionHouse.ReplicateItems)
  if not ok then self:Abort(L["el juego no permitió el escaneo completo ("] .. tostring(err) .. ")") return end
  ns.UI:SetStatus(L["Escaneo completo de la casa "] .. ns.AHLabel() .. L[" pedido al servidor..."])
  self:Activity("esperando", 0, L["Esperando los datos del servidor..."])
  self:PollReplicate(self.scanToken, base, -1, 0)
end

-- Al abrir la casa de subastas: escaneo completo automático (ajuste autoScan). Se espera un momento por si lo pide
-- antes otro addon (se aprovecha el suyo). Si aún no han pasado los 15 min, los datos son recientes: no se hace nada.
function Scanner:AutoScan()
  if ns.settings.autoScan == false then return end
  local token = {}
  self.autoToken = token
  C_Timer.After(2, function()
    if self.autoToken ~= token or not ns.ahOpen or self.fullScanning or self.quickScanning then return end
    if self:FullScanCooldown() > 0 then return end
    self:StartFullScan()
  end)
end

-- Algunos clientes no avisan cuando llegan los datos: se mira cada segundo si ya están
function Scanner:PollReplicate(token, base, lastN, ticks)
  C_Timer.After(1, function()
    if not self.fullScanning or self.replicateReady or self.scanToken ~= token then return end
    local n = C_AuctionHouse.GetNumReplicateItems() or 0
    -- datos nuevos: hay subastas y no son la copia vieja que ya había antes de pedirlos
    if n > 0 and (base == 0 or n ~= base) then
      if n == lastN then return self:DataReady() end -- estable dos segundos seguidos
      lastN = n
    end
    self:Activity("esperando", 0, string.format(L["Esperando los datos del servidor...%s"],
      n > 0 and string.format(L[" (%d recibidas)"], n) or ""))
    self:PollReplicate(token, base, lastN, ticks + 1)
  end)
end

function Scanner:DataReady()
  if not self.fullScanning or self.replicateReady then return end
  self.replicateReady = true
  ns.db.fullScanFails = 0
  local token = self.scanToken
  self:Activity("esperando", 0, L["Datos recibidos, empezando a leer..."])
  -- Pequeña espera para que llegue todo el lote
  C_Timer.After(0.5, function()
    if self.fullScanning and self.scanToken == token then self:ProcessFullScan() end
  end)
end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
  if Scanner.fullScanning then
    if not Scanner.replicateReady then Scanner:DataReady() end
    return
  end
  -- Escaneo completo pedido por OTRO addon (p. ej. Auctionator al abrir la subasta): se aprovecha
  if not (ns.settings.useOtherScans and ns.ahOpen) or Scanner.quickScanning then return end
  if time() - (ns.db.lastFullScan or 0) < 600 then return end -- es el nuestro (o ya se aprovechó)
  ns.db.lastFullScan = time() -- el límite de 15 min ya está gastado
  Scanner.fullScanning, Scanner.replicateReady = true, false
  Scanner.scanNeutral, Scanner.scanToken, Scanner.scanStart, Scanner.lastError = ns.ahNeutral, {}, time(), nil
  ns.Print(L["Aprovechando el escaneo completo que ha pedido otro addon."])
  Scanner:DataReady()
end)

local ABORT = "DEALSCOUT_ABORT:"

function Scanner:ProcessFullScan()
  local num = C_AuctionHouse.GetNumReplicateItems() or 0
  if num == 0 then return self:Abort(L["el servidor devolvió 0 subastas"]) end
  local me = UnitName("player")
  local data, extra = {}, {}
  local watch = ns.db.watchlist
  local s = ns.settings
  local gearCache = {}
  local distinct, errors = 0, 0
  local deals, opps, velKnown = {}, {}, 0
  local craft
  local Activity = function(phase, frac, text) Scanner:Activity(phase, frac, text) end
  ns.UI:SetStatus(string.format(L["Leyendo %d subastas de todo el mercado..."], num))
  Scanner:PrepareBudget()
  Scanner.cut = {} -- lo que quite el filtro, con su motivo
  local byStats = ns.Gear.On()
  if byStats then ns.Gear:Begin() end
  -- Tiempo que le queda a cada subasta: sirve para no contar como venta lo que caduca.
  -- Si el cliente no lo ofrece (o falla), se mide igual descontando lo que caduca de media.
  local TL = C_AuctionHouse.GetReplicateItemTimeLeft
  if TL and not pcall(TL, 0) then TL = nil end
  -- Tramos reales del cliente (Forever 1.60.1 y retail: <30 min, 30 min-2 h, 2-12 h y >12 h).
  -- 1 = le quedan menos de 2 h, 2 = entre 2 y 12 h; ese tramo y el largo se guardan para PriceDB.
  local bands, ids = ns.TimeLeftBands()
  local CLASS = {}
  for _, b in pairs(ids) do
    local r = bands[b]
    CLASS[b] = r[2] <= 2.01 and 1 or (r[2] <= 12.01 and 2 or false)
  end
  ns.PriceDB.longTail = bands[ids[4]]
  ns.PriceDB.midTail = ns.MidTail(bands[ids[3]])
  Scanner.timeLeftKnown = TL ~= nil
  -- GetReplicateItemTimeLeft devuelve un número sin tipo en la documentación: el enum va de 0 a 3, pero
  -- la API antigua del clásico iba de 1 a 4. Se guarda el valor tal cual y al terminar de leer se mira qué
  -- valores han salido (en un mercado entero siempre hay subastas a punto de caducar: 0 en un caso, 4 en otro).
  local bandSeen = {}

  -- Una subasta (si algo raro falla, se salta esa y se sigue)
  local function ReadOne(i)
    local name, _, count, _, _, _, _, minBid, _, buyout, bidAmount, _, _, owner, _, _, itemID =
      C_AuctionHouse.GetReplicateItemInfo(i)
    if not (itemID and count and count > 0) then return end
    -- Las tuyas y las que solo admiten puja no dicen a cuánto se puede comprar o vender: se apuntan aparte (página
    -- Mercado) y no cuentan para el precio normal, los chollos ni las ventas
    local mine, fixed = owner == me, buyout and buyout > 0
    local bid = math.max(tonumber(bidAmount) or 0, tonumber(minBid) or 0)
    if not fixed and bid <= 0 then return end
    local link
    -- Mascotas y equipo (sufijos aleatorios "del oso"...) necesitan el enlace
    if itemID == PET_CAGE or gearCache[itemID] ~= false then
      if gearCache[itemID] == nil then gearCache[itemID] = itemID ~= PET_CAGE and ns.IsGear(itemID) end
      if itemID == PET_CAGE or gearCache[itemID] then link = C_AuctionHouse.GetReplicateItemLink(i) end
    end
    if itemID == PET_CAGE and not link then return end
    local key, species, suffix, ilvl = ns.KeyFor(itemID, link)
    if mine or not fixed then
      local x = extra[key]
      if not x then
        x = { nm = (suffix and ns.LinkName(link)) or ns.CleanName(name) }
        extra[key] = x
      end
      local k = mine and "m" or "b"
      local p = math.floor((fixed and buyout or bid) / count)
      x[k .. "n"], x[k .. "q"] = (x[k .. "n"] or 0) + 1, (x[k .. "q"] or 0) + count
      x[k .. "p"] = math.min(x[k .. "p"] or p, p)
      return
    end
    local agg = data[key]
    if not agg then
      agg = { list = {}, itemID = itemID, species = species, suffix = suffix, ilvl = ilvl,
        name = (suffix and link and link:match("|h%[(.-)%]|h")) or name }
      data[key] = agg
      distinct = distinct + 1
    end
    if not agg.name and name then agg.name = name end
    local e
    if TL then
      local b = TL(i)
      if b then
        agg.tl = true
        e = b
        bandSeen[b] = true
      end
    end
    -- o = vendedor: sirve para reconocer bajadas trampa y a quien las hace (ver Trap.lua)
    local x = { p = math.floor(buyout / count), q = count, e = e, o = owner }
    agg.list[#agg.list + 1] = x
    if byStats and gearCache[itemID] then ns.Gear:Add(agg, link, name, x, i) end
  end

  -- Buscar chollos con el valor de mercado ANTERIOR a este escaneo
  local function EvalOne(key, agg)
    local st = ns.PriceDB:GetStats(key)
    if st and st.vel then velKnown = velKnown + 1 end
    for _, deal in ipairs(Scanner:FindDeals(key, agg, watch[key], s, craft)) do deals[#deals + 1] = deal end
  end

  local cut = ns.Cut()
  local function OppOne(key, agg)
    local o = Scanner:BuildOpp(key, agg, craft, cut)
    if o then opps[#opps + 1] = o end
  end

  Activity("leyendo", 0, string.format(L["Leyendo subastas: 0 / %d"], num))
  self.task = ns.RunAsync(function()
    -- 1) Leer todas las subastas (0-60%)
    for i = 0, num - 1 do
      if not pcall(ReadOne, i) then errors = errors + 1 end
      if i % 1000 == 0 or ns.ShouldYield() then
        if i % 1000 == 0 then
          Activity("leyendo", 0.6 * i / num, string.format(L["Leyendo subastas: %d / %d"], i, num))
        end
        coroutine.yield()
        -- Datos a medias estropearían las ventas/día (lo no leído parecería vendido): mejor parar
        if not ns.ahOpen then error(ABORT .. L["cerraste la casa de subastas mientras se leían (no se ha guardado nada a medias)"]) end
        if (C_AuctionHouse.GetNumReplicateItems() or 0) ~= num then
          error(ABORT .. L["otro addon pidió otro escaneo completo a la vez; vuelve a intentarlo en 15 min o usa el rápido"])
        end
      end
    end
    if ns.isForever or ns.Gear.Limits(s) then
      ns.Gear:Load(gearCache, num, function(n, total)
        Activity("datos", 0.6, string.format(L["Cargando datos de los objetos: %d / %d"], n, total))
      end)
    end
    -- A partir de aquí ya está todo en memoria: se puede cerrar la casa de subastas sin problema

    -- Tramo de tiempo restante -> 1 (caduca en < 2 h), 2 (caduca en horas) o nada (le queda mucho).
    -- En la misma pasada se ordena cada objeto por precio UNA sola vez (antes se reordenaba 4 veces por objeto).
    local off = 0
    if TL then
      off = (bandSeen[4] and not bandSeen[0]) and 1 or 0
      if ns.db and ns.db.tlOffset ~= off then
        ns.db.tlOffset = off
        ns.Log("api", L["Tiempo restante del escaneo: tramos "] .. (off == 1 and L["1-4 (como el clásico)"] or L["0-3 (enum)"]))
      end
    end
    local byPrice = function(x, y) return x.p < y.p end
    local k = 0
    for _, agg in pairs(data) do
      local list = agg.list
      if TL then
        for j = 1, #list do
          local x = list[j]
          if x.e then x.e = CLASS[x.e - off] or nil end
        end
      end
      table.sort(list, byPrice)
      agg.sorted = true
      k = k + 1
      if k % 1000 == 0 and ns.ShouldYield() then coroutine.yield() end
    end

    -- 2) Chollos (60-80%)
    Activity("chollos", 0.6, string.format(L["Buscando chollos en %d objetos..."], distinct))
    if byStats then ns.Gear:Build(data, gearCache) end
    if s.craftDeals then
      local ok, res = pcall(ns.Crafting.GetCraftLimits, ns.Crafting, data)
      craft = ok and res or nil
    end
    local n = 0
    for key, agg in pairs(data) do
      if not pcall(EvalOne, key, agg) then errors = errors + 1 end
      n = n + 1
      if n % 500 == 0 or ns.ShouldYield() then
        Activity("chollos", 0.6 + 0.2 * n / math.max(1, distinct), string.format(L["Buscando chollos: %d / %d"], n, distinct))
        coroutine.yield()
      end
    end

    -- 3) Plan de inversión (80-88%)
    Activity("plan", 0.8, L["Preparando plan de inversión..."])
    n = 0
    for key, agg in pairs(data) do
      if not pcall(OppOne, key, agg) then errors = errors + 1 end
      n = n + 1
      if n % 500 == 0 or ns.ShouldYield() then
        Activity("plan", 0.8 + 0.08 * n / math.max(1, distinct), L["Preparando plan de inversión..."])
        coroutine.yield()
      end
    end
    table.sort(opps, function(x, y) return x.pot > y.pot end)
    for i = #opps, 601, -1 do opps[i] = nil end
    ns.Portfolio:SetOpps(opps)

    -- 4) Guardar precios (88-100%)
    Activity("guardando", 0.88, L["Guardando precios..."])
    ns.PriceDB:StoreScan(data, function(k)
      Activity("guardando", 0.88 + 0.12 * k / math.max(1, distinct), string.format(L["Guardando precios: %d / %d"], k, distinct))
    end)
    ns.PriceDB:StoreExtra(extra)
    -- compartir los precios de este escaneo con otros jugadores (Sync.lua; se manda poco a poco)
    if ns.Sync then pcall(ns.Sync.OnFullScan, ns.Sync, data) end

    table.sort(deals, function(x, y) return (x.realProfit or x.profit or 0) > (y.realProfit or y.profit or 0) end)
    Scanner.deals = deals
    Scanner.lastScanItems = distinct
    Scanner.velKnownCount = velKnown
    Scanner.scanErrors = errors
    -- registrar ANTES de dar el escaneo por terminado (así sabe de qué casa de subastas era)
    pcall(ns.History.RecordScan, ns.History, num, distinct, deals)
    Scanner:SaveDeals(num)
    if ns.Trap then pcall(ns.Trap.AfterScan, ns.Trap) end
  end, function()
    Scanner.fullScanning, Scanner.task, Scanner.phase = false, nil, nil
    ns.UI:SetScanProgress(nil)
    ns.UI:SetStatus(string.format(L["Escaneo completo en %ds: %d subastas, %d objetos, |cff62d58c%d chollos|r%s."],
      time() - (Scanner.scanStart or time()), num, distinct, #Scanner.deals,
      errors > 0 and string.format(L[" (%d subastas raras ignoradas)"], errors) or ""))
    if #Scanner.deals > 0 then ns.Alert() end
    ns.UI:RefreshDeals()
    ns.Track("ScanDone", "full", time() - (Scanner.scanStart or time()), num, distinct, #Scanner.deals,
      { errors = errors, tl = Scanner.timeLeftKnown, velKnown = Scanner.velKnownCount })
    -- con los precios recién guardados, mirar también en cuáles de tus subastas te han rebajado
    ns.Seller:QueryOwned(true)
  end, function(err)
    local msg = tostring(err)
    Scanner:Abort(msg:match(ABORT .. "(.*)$") or (L["error inesperado: "] .. msg))
  end)
end

-- Oportunidad para el plan de inversión a partir de los anuncios de un objeto (niveles de precio
-- hasta el 92% del mercado o por debajo de lo que te deja fabricar con él). nil si no hay.
function Scanner:BuildOpp(key, agg, craft, cut)
  local st = ns.PriceDB:GetStats(key)
  local mv = st and st.mv
  local c = craft and craft[key]
  local th = math.max(mv and mv * 0.92 or 0, c and c.limit or 0)
  if th <= 0 then return nil end
  if not agg.sorted then table.sort(agg.list, function(x, y) return x.p < y.p end); agg.sorted = true end
  if not agg.list[1] or agg.list[1].p > th then return nil end
  -- lo que quita el filtro tampoco entra en el plan (salvo como material para fabricar)
  local ok, rival = true, nil
  if mv and not agg.species then
    if ns.IsGear(agg.itemID) then ok, rival = ns.Gear:ForPlan(agg, st, ns.settings)
    else ok = not self:Junk(agg.itemID, st, ns.settings) end
  end
  if not ok then
    if not c then return nil end
    mv, th = nil, c.limit
  end
  local l, levels, lastP, pot = {}, 0, nil, 0
  local v = c and c.be or (mv and mv * (1 - cut)) or 0
  for _, x in ipairs(agg.list) do
    if x.p > th then break end
    if x.p ~= lastP then
      levels = levels + 1
      if levels > 40 then break end
      l[#l + 1] = x.p
      l[#l + 1] = x.q
      lastP = x.p
    else
      l[#l] = l[#l] + x.q
    end
    if v > x.p then pot = pot + (v - x.p) * x.q end
  end
  local wall
  for _, x in ipairs(agg.list) do if x.p > th then wall = x.p break end end
  if #l == 0 or pot <= 0 then return nil end
  -- nivel de hoy: el de sus anuncios o, si es equipo, el de la pieza igual o mejor más barata
  local today = ns.PriceDB.LevelReference(agg.trap and ns.Trap.Clean(agg.list, agg.trap) or agg.list)
  if rival then today = math.min(today or rival.p, rival.p) end
  return { key = key, id = agg.itemID, n = agg.name, sp = agg.species, sf = agg.suffix,
    l = l, pot = math.floor(pot), w = wall, il = agg.ilvl, tr = today,
    c = c and { be = c.be, limit = c.limit, recipe = c.recipe, crafter = c.crafter, out = c.out, per = c.per } }
end

local CONF_LEVEL = { baja = 1, media = 2, alta = 3 }
-- Chollo de vendedor: al menos un 10% (si no, son clics y huecos de bolsa por casi nada)
local VENDOR_MIN_MARGIN = 0.10

-- Parte de las ventas del objeto que te llevarás tú: hay más vendedores rebajando a la vez
local DEMAND_SHARE = 0.5
-- Sin ventas medidas todavía: se supone que cada día se vende 1 de cada 20 unidades a la venta
-- (prudente: las cifras antiguas, que contaban lo caducado, daban 1 de cada 4)
local UNKNOWN_TURNOVER = 0.05
Scanner.DEMAND_SHARE, Scanner.UNKNOWN_TURNOVER = DEMAND_SHARE, UNKNOWN_TURNOVER

-- Presupuesto y mínimos del escaneo: se fijan al empezar (según tu oro y el perfil de Ajustes)
function Scanner:PrepareBudget()
  self.budget = ns.DealBudget()
  self.money = ns.Liquid()
  self.minProfit = ns.MinProfit()
  self.minVendorProfit = ns.MinVendorProfit()
  -- Depósito de revender (fracción del precio del NPC por unidad) con la duración de 24 h o la fijada.
  -- Si DealScout elige otra al vender es porque pierde menos: esto es lo peor (prudente para comprar).
  self.depRate = ns.DepositRate((ns.Seller and ns.Seller:FixedDuration()) or ns.DefaultDuration())
end

-- Decide si los anuncios de un objeto contienen un chollo.
-- craft = límites de materiales para tus recetas (Crafting:GetCraftLimits)
--
-- Reglas para no "tirarse un triple":
--  * la reventa se calcula con el precio PRUDENTE (valor de mercado, precio real de venta medido,
--    nivel de los últimos días si está bajando y nivel de hoy) y además por debajo del MURO: el
--    anuncio más barato que queda después de comprar, que es al que tendrás que rebajar para vender;
--  * si comprarías TODO lo que hay a la venta nadie marca el precio: solo vale lo vendido de verdad;
--  * margen real mínimo tras comisión; liquidez: solo lo que se vende DE VERDAD en los días que
--    aceptas esperar (y la mitad, porque compites con otros vendedores). Sin ventas medidas: muy poco;
--  * nunca más de lo que te permite tu oro en un objeto (Ajustes: perfil);
--  * fuera: mercados casi vacíos, precios hundiéndose, equipo con datos pobres, objetos con los
--    que ya perdiste oro, y los tipos de chollo que el historial muestra que fallan se endurecen.
function Scanner:EvaluateListings(key, agg, watchEntry, s, craft)
  local PriceDB = ns.PriceDB
  local st = PriceDB:GetStats(key)
  local cut = ns.Cut()
  if not agg.sorted then table.sort(agg.list, function(x, y) return x.p < y.p end); agg.sorted = true end
  -- Bajada TRAMPA (Trap.lua): el nivel de hoy se mide SIN su tramo barato, para que no rebaje la reventa
  local trap = ns.Trap and ns.Trap:ForScan(key, agg, st)
  local isTrap = trap and trap.level == "trampa"
  local trapBuy = false
  local todayRef = PriceDB.LevelReference(trap and ns.Trap.Clean(agg.list, trap) or agg.list)
  local mv, days = st and st.mv, st and st.days or 0
  local limit, source, resale, why, c = nil, nil, nil, {}, nil
  local budget = self.budget or ns.DealBudget()
  local minProfit = self.minProfit or ns.MinProfit()
  local gear = not agg.species and ns.IsGear(agg.itemID)

  if watchEntry and watchEntry.maxPrice then
    limit, source = watchEntry.maxPrice, "vigilancia"
    resale = mv and PriceDB.Resale(st, todayRef)
  else
    if s.avoidLosers then
      local status = ns.Ledger:Status(key)
      if status == "pierde" or status == "atascado" then return nil end
    end
    local usable = true
    if gear and not s.includeGear then usable = false end
    if usable and mv and days >= s.minDays then
      source = "mercado"
      if (st.listings and st.listings < 2) then usable = false end                  -- mercado casi vacío
      if gear and PriceDB.Confidence(st) == "baja" then usable = false end          -- equipo: datos pobres
      if st.trend and st.trend < -(s.maxDrop or 0.25) then usable = false end       -- desplome: no cazar cuchillos
      if st.disp and st.disp > (s.maxDisp or 0.6) then usable = false end           -- precio caótico
      if st.vel == 0 then usable = false end                                        -- medido: no se vende
    elseif usable and s.allowNoHistory and #agg.list >= 8 and todayRef then
      source, st, days = "escaneo", nil, 0
    else
      usable = false
    end
    if usable then
      if source == "escaneo" then
        resale = todayRef
        limit = resale * math.min(s.dealMaxPct, 0.5)  -- sin historial: solo descuentos enormes
      else
        resale, why = PriceDB.Resale(st, todayRef)
        limit = resale * s.dealMaxPct
        if st.cv and st.cv > 0.5 then limit = limit * 0.85 end
      end
      limit = limit * ns.History:SourceFactor(source)
      -- Contraataque: en una trampa clara se puede comprar el cebo (lo que él quiere llevarse barato) aunque no
      -- llegue al descuento de un chollo normal; el margen mínimo de Ajustes sigue mandando más abajo.
      if isTrap and source == "mercado" and s.trapBuy ~= false then
        local tl = math.min(trap.top, resale * ns.Trap.BUY_PCT)
        if tl > limit then limit, trapBuy = tl, true end
      end
    end
    c = craft and craft[key]
    if c and (not limit or c.limit > limit) then
      limit, source, resale = c.limit, "fabricar", nil
    else
      c = nil
    end
    if not limit then return nil end
  end

  -- Niveles de precio agrupados, del más barato al más caro
  local levels = {}
  for i = 1, #agg.list do
    local l = agg.list[i]
    local last = levels[#levels]
    if last and last.p == l.p then last.q = last.q + l.q else levels[#levels + 1] = { p = l.p, q = l.q } end
  end
  local avail, availCost, best = 0, 0, nil
  for _, lv in ipairs(levels) do
    if lv.p > limit then break end
    avail, availCost = avail + lv.q, availCost + lv.p * lv.q
    best = best or lv.p
  end
  if avail == 0 then return nil end

  -- Liquidez: cuánto venderás de verdad en los días que aceptas esperar
  local sellable, velKnown = nil, true
  if source == "fabricar" then
    local out = PriceDB:GetStats(tostring(c.out))
    local per = c.per or 1
    if out and out.vel then
      sellable = math.floor(out.vel * s.liquidityDays * DEMAND_SHARE * per)
    else
      velKnown = false
      sellable = math.floor(2 * per + 0.5) -- sin ventas medidas del producto: material para un par de piezas
    end
  elseif source == "mercado" or source == "escaneo" then
    if st and st.vel then
      sellable = math.floor(st.vel * s.liquidityDays * DEMAND_SHARE)
    else
      velKnown = false
      local listed = st and st.qty or avail
      sellable = gear and 1 or math.max(1, math.floor(listed * UNKNOWN_TURNOVER * s.liquidityDays * DEMAND_SHARE))
    end
  end
  if not s.capByLiquidity then sellable = nil end
  if sellable and sellable < 1 then return nil end -- no se vende a tiempo

  local buy
  if source == "vigilancia" then
    -- Tu precio: todo lo que haya por debajo (la reventa solo es informativa)
    local wall
    for _, lv in ipairs(levels) do if lv.p > limit then wall = lv.p break end end
    local sellAt = resale and (wall and math.min(resale, wall - ns.Undercut(wall)) or resale)
    local value = sellAt and ns.NetSale(sellAt, gear) -- equipo: de uno en uno, comisión exacta
    buy = { qty = avail, cost = availCost, maxP = limit, sellAt = sellAt, value = value, wall = wall,
      profit = value and (value * avail - availCost) or 0 }
  elseif source == "fabricar" then
    -- El material se gasta fabricando: solo importa no pasar de lo que se vende del producto
    local q, cost, maxP = 0, 0, nil
    for _, lv in ipairs(levels) do
      if lv.p > limit then break end
      local take = math.min(lv.q, (sellable or math.huge) - q, math.floor((budget - cost) / lv.p))
      if take <= 0 then break end
      q, cost, maxP = q + take, cost + take * lv.p, lv.p
    end
    buy = { qty = q, cost = cost, maxP = maxP, value = c.be, profit = c.be * q - cost }
  else
    -- Se compran niveles de precio ENTEROS: si dejas parte de un nivel, ese resto es tu competencia
    -- al mismo precio que pagaste. Para cada opción se mira el MURO que queda (el siguiente nivel),
    -- se revende justo por debajo y se elige la opción con más beneficio que cumpla el margen y
    -- quepa en tu presupuesto.
    local cumQ, cumC = 0, 0
    local noWallCap = st and (st.sp or (st.recent and st.recent * 0.9)) or nil
    local overBudget = false
    -- Depósito que se pierde al revender: lo que no se vende el primer día caduca y se vuelve a publicar
    -- (pagando otro depósito que se pierde). Con q unidades y perDay ventas tuyas al día, cada unidad
    -- falla de media (q/perDay - 1)/2 veces.
    local depUnit = (ns.VendorPrice(agg.itemID) or 0) * (self.depRate or ns.DepositRate(ns.DefaultDuration()))
    local perDay
    if st and st.vel then
      perDay = st.vel * DEMAND_SHARE
    elseif gear then
      perDay = 1 / math.max(1, s.liquidityDays)
    else
      perDay = math.max(0.1, (st and st.qty or avail) * UNKNOWN_TURNOVER * DEMAND_SHARE)
    end
    local function LostDeposit(q)
      if depUnit <= 0 or perDay <= 0 then return 0 end
      return depUnit * q * math.max(0, (q / perDay - 1) / 2)
    end
    for j, lv in ipairs(levels) do
      if lv.p > limit then break end
      cumQ, cumC = cumQ + lv.q, cumC + lv.p * lv.q
      if sellable and cumQ > sellable then break end -- más de lo que el mercado absorbe
      if cumC > budget then overBudget = true break end
      local wall = levels[j + 1] and levels[j + 1].p or nil
      -- trampa: lo que quede del tramo barato se lo lleva el tramposo; tu competencia será el muro de siempre
      if isTrap and lv.p <= trap.top then wall = trap.wall end
      local sellAt
      if wall then
        sellAt = math.min(resale, wall - ns.Undercut(wall))
      else
        -- te quedarías con todo lo que hay a la venta: nadie marca el precio
        sellAt = noWallCap and math.min(resale, noWallCap) or resale * 0.8
      end
      sellAt = ns.RoundPrice(sellAt)
      local value = ns.NetSale(sellAt, gear) -- equipo: de uno en uno, comisión exacta
      local lost = LostDeposit(cumQ)
      local profit = value * cumQ - cumC - lost
      if profit / cumC >= s.minMargin and (not buy or profit > buy.profit) then
        buy = { qty = cumQ, cost = cumC, maxP = lv.p, sellAt = sellAt, value = value, profit = profit, wall = wall,
          noWall = wall == nil, lostDep = lost }
      end
    end
    if not buy then return nil end
    buy.overBudget = overBudget
  end
  if buy.qty == 0 then return nil end
  if source ~= "vigilancia" then
    if buy.profit < minProfit then return nil end
    -- fabricar tiene su propio margen (Ajustes: margen al comprar materiales)
    local needMargin = source == "fabricar" and (s.craftMargin / (1 - s.craftMargin)) or s.minMargin
    if buy.cost > 0 and buy.profit / buy.cost < needMargin * 0.95 then return nil end
  end

  -- Una sola oferta enorme y barata sin ventas medidas: puede que el precio esté cambiando
  local warn, dominated = {}, false
  if source == "mercado" or source == "escaneo" then
    local totalQty = 0
    for i = 1, #agg.list do totalQty = totalQty + agg.list[i].q end
    if totalQty > 0 and buy.qty / totalQty > 0.4 and not (st and st.sp) then
      dominated = true
      warn[#warn + 1] = L["una sola oferta barata domina el mercado hoy y aún no hay ventas medidas"]
    end
  end
  if not velKnown and source ~= "vigilancia" then
    warn[#warn + 1] = source == "fabricar" and L["aún no se sabe cuánto se vende lo que fabricas: solo para un par"]
      or L["aún no se sabe cuánto se vende: DealScout compra poco hasta medirlo (haz escaneos cada 15-30 min)"]
  end
  if buy.noWall then
    warn[#warn + 1] = L["te quedarías con todo lo que hay a la venta: precio de reventa sin competencia que lo confirme"]
  end
  if buy.overBudget then
    warn[#warn + 1] = string.format(L["hay más barato, pero no se mete más de %s en un objeto (tu oro y el perfil)"],
      ns.Money(budget))
  end
  if avail > buy.qty and source == "mercado" and not buy.overBudget then
    warn[#warn + 1] = string.format(L["hay %d uds baratas pero solo compensa comprar %d (se venden pocas o el resto sería tu competencia)"], avail, buy.qty)
  end

  local trapNote
  if trap then
    trapNote = ns.Trap.Note(trap)
    if trapBuy and buy.maxP and buy.maxP <= trap.top then
      trapNote = trapNote .. L[". Compra el cebo antes que él: cuando vuelva a subir el precio, tú vendes al normal"]
      local t = ns.Trap.Store()
      if t and self.fullScanning then t.buy = t.buy + 1 end
    else
      trapBuy = false
    end
  end

  local conf = (source == "escaneo" or dominated) and "baja" or PriceDB.Confidence(st)
  if (not velKnown or buy.noWall) and conf == "alta" then conf = "media" end
  -- fiabilidad mínima del perfil (los de fabricar y vigilancia van por su cuenta)
  -- "escaneo" (sin historial) ya es una opción arriesgada que se activa a propósito: no se filtra aquí
  if source == "mercado" and (CONF_LEVEL[conf] or 1) < (s.minConfLevel or 2) then return nil end

  return {
    key = key, itemID = agg.itemID, species = agg.species, suffix = agg.suffix, ilvl = agg.ilvl, name = agg.name,
    qty = buy.qty, avail = avail, best = best, cost = buy.cost, days = days,
    mv = c and c.be / (1 - cut) or mv, value = buy.value, sellAt = buy.sellAt, wall = buy.wall, why = why,
    limit = math.floor(buy.maxP or limit), profit = buy.profit, realProfit = buy.profit, realQty = buy.qty,
    margin = buy.cost > 0 and buy.profit / buy.cost or nil,
    maxQty = buy.qty, -- comprar exactamente lo planeado
    vel = st and st.vel, trend = st and st.trend, cv = st and st.cv, sp = st and st.sp, velH = st and st.velH,
    conf = conf, warn = warn, velKnown = velKnown, noWall = buy.noWall, overBudget = buy.overBudget,
    lostDep = buy.lostDep and buy.lostDep >= 1 and math.floor(buy.lostDep + 0.5) or nil,
    source = source, recipe = c and c.recipe, crafter = c and c.crafter, craftOut = c and c.out,
    trapNote = trapNote, trapBuy = trapBuy or nil, trapLevel = trap and trap.level or nil,
  }
end

-- Chollo de VENDEDOR (riesgo cero): subastas más baratas de lo que paga cualquier NPC por el objeto.
-- Compras en la subasta y se lo vendes al vendedor: no depende del mercado ni de la competencia.
-- taken (opcional): anuncios que ya son otro chollo mejor
function Scanner:EvaluateVendor(key, agg, s, taken)
  if agg.species then return nil end
  local vp = ns.VendorPrice(agg.itemID)
  if not vp then return nil end
  if not agg.sorted then table.sort(agg.list, function(x, y) return x.p < y.p end); agg.sorted = true end
  local qty, cost, profit, maxP, best = 0, 0, 0, nil, nil
  -- riesgo cero: puedes meter todo tu oro (pero no más del que tienes)
  local money = math.max(self.money or ns.Liquid(), 5000)
  for _, l in ipairs(agg.list) do
    if l.p * (1 + VENDOR_MIN_MARGIN) > vp then break end
    if not (taken and taken[l]) then
      local take = math.min(l.q, math.floor((money - cost) / l.p))
      if take <= 0 then break end
      qty, cost = qty + take, cost + l.p * take
      profit = profit + (vp - l.p) * take
      maxP, best = l.p, best or l.p
    end
  end
  if qty == 0 or profit < (self.minVendorProfit or ns.MinVendorProfit()) then return nil end
  return {
    key = key, itemID = agg.itemID, suffix = agg.suffix, ilvl = agg.ilvl, name = agg.name,
    qty = qty, avail = qty, best = best, cost = cost, days = 0,
    mv = vp, value = vp, sellAt = vp, limit = maxP, profit = profit, realProfit = profit, realQty = qty,
    margin = cost > 0 and profit / cost or nil, maxQty = qty, conf = "alta", warn = {}, why = {},
    source = "tienda", vendor = true,
  }
end

------------------------------------------------------------------------
-- Filtro: lo que no interesa aunque su precio parezca un chollo
------------------------------------------------------------------------
local LOW_LEVEL = 10 -- por debajo de este nivel casi nadie compra consumibles

-- Motivo por el que un objeto que no es equipo no interesa, o nil. Si se han medido ventas de verdad, eso manda
function Scanner:Junk(itemID, st, s)
  if s.skipJunk == false or (st and st.sp) then return nil end
  local b = ns.Gear.Info(itemID)
  if not b then return nil end
  if b.q == 0 then return L["objeto gris: solo lo quiere un vendedor"] end
  if b.cls == 12 then return L["objeto de misión"] end
  if b.cls == 13 then return L["llave"] end
  local lvl = math.max(b.lvl, b.ilvl - 5)
  if ns.isForever and b.cls == 0 and lvl < LOW_LEVEL then
    return string.format(L["consumible de nivel %d sin ventas medidas"], lvl)
  end
end

-- El mismo chollo si solo se puede revender a sellAt. nil si así ya no compensa
function Scanner:Resell(deal, sellAt, s)
  sellAt = ns.RoundPrice(sellAt)
  if sellAt >= (deal.sellAt or 0) then return deal end
  local value = ns.NetSale(sellAt, ns.IsGear(deal.itemID))
  local profit = value * deal.qty - deal.cost - (deal.lostDep or 0)
  if deal.limit > sellAt * (deal.trapBuy and ns.Trap.BUY_PCT or s.dealMaxPct) or profit < deal.cost * s.minMargin
    or profit < (self.minProfit or ns.MinProfit()) then return nil end
  deal.sellAt, deal.value, deal.profit, deal.realProfit, deal.margin = sellAt, value, profit, profit, profit / deal.cost
  return deal
end

-- Chollos de un objeto. Lo que vigilas y los materiales para fabricar salen tal cual; lo demás pasa el filtro, y el equipo
-- se compara por nivel y estadísticas (Gear.lua). Lo que se quita queda apuntado con su motivo.
function Scanner:FindDeals(key, agg, watchEntry, s, craft)
  local deal = self:EvaluateListings(key, agg, watchEntry, s, craft)
  local found, why = { deal }, nil
  if not watchEntry and not agg.species and (not deal or deal.source == "mercado" or deal.source == "escaneo") then
    if ns.IsGear(agg.itemID) then
      if s.includeGear then found, why = ns.Gear:Judge(key, agg, deal, s) end
    elseif deal then
      why = self:Junk(agg.itemID, ns.PriceDB:GetStats(key), s)
      if why then found = {} end
    end
    -- lo que vende sin límite un vendedor (NPC) no se puede revender más caro
    local npc = deal and found[1] == deal and not deal.sp and ns.db.vendor and ns.db.vendor[agg.itemID]
    if npc and not self:Resell(deal, npc, s) then
      found, why = {}, string.format(L["un vendedor (NPC) lo vende a %s"], ns.Money(npc))
    end
  end
  if why and deal and self.cut then
    self.cut[#self.cut + 1] = { key = key, itemID = deal.itemID, link = deal.link, name = deal.name, qty = deal.qty,
      best = deal.best, mv = deal.mv, profit = deal.realProfit, why = why }
  end

  -- Chollo de vendedor (riesgo cero): se prefiere si da al menos el 80% del beneficio del otro
  local taken
  for i = #found, 1, -1 do
    local x = found[i].listing -- chollo de UNA subasta concreta (una variante de equipo)
    found[i].listing = nil
    if x and s.vendorDeals and (ns.VendorPrice(agg.itemID) or 0) - x.p >= found[i].profit * 0.8 then
      table.remove(found, i)
    elseif x then
      taken = taken or {}
      taken[x] = true
    end
  end
  local vdeal = s.vendorDeals and self:EvaluateVendor(key, agg, s, taken)
  local d = found[1]
  if vdeal and (not d or taken) then
    found[#found + 1] = vdeal
  elseif vdeal and d.source ~= "vigilancia" and vdeal.profit >= (d.realProfit or d.profit or 0) * 0.8 then
    found[1] = vdeal
  end
  for _, f in ipairs(found) do
    if not f.vendor and not f.species then f.vendorFloor = ns.VendorPrice(f.itemID) end -- red de seguridad si no se vende
  end
  return found
end

------------------------------------------------------------------------
-- Chollos del último escaneo guardados: se ven aunque cierres la casa de subastas o hagas /reload
------------------------------------------------------------------------
local function SavedKey() return ns.IsNeutral() and "lastDealsNeutral" or "lastDeals" end

function Scanner:SaveDeals(auctions, quick)
  local list = {}
  for i = 1, math.min(300, #self.deals) do list[i] = self.deals[i] end
  local prev = ns.realm[SavedKey()]
  local cut = self.cut or {}
  if quick then
    -- escaneo rápido: se guarda la lista, pero se conserva la ficha del último escaneo completo
    local seen = {}
    for _, c in ipairs(cut) do seen[c.key] = true end
    for _, c in ipairs(prev and prev.cut or {}) do if not seen[c.key] then cut[#cut + 1] = c end end
    ns.realm[SavedKey()] = { t = prev and prev.t, list = list, auctions = prev and prev.auctions,
      items = prev and prev.items, secs = prev and prev.secs, quick = quick, cut = cut }
  else
    ns.realm[SavedKey()] = { t = time(), list = list, auctions = auctions, items = self.lastScanItems,
      secs = self.scanStart and (time() - self.scanStart) or nil, quick = prev and prev.quick, cut = cut }
  end
  table.sort(cut, function(x, y) return (x.profit or 0) > (y.profit or 0) end)
  for i = #cut, 101, -1 do cut[i] = nil end
  self.cut = nil
  self.restored = self.restored or {}
  self.restored[SavedKey()] = true
  self.dealsKey = SavedKey()
end

-- Último escaneo de esta casa de subastas: {t, list, auctions, items, secs}
function Scanner:LastScan()
  return ns.realm and ns.realm[SavedKey()]
end

-- Si la lista está vacía (recién conectado, /reload...), recupera los chollos guardados una vez
function Scanner:RestoreDeals()
  self.restored = self.restored or {}
  local k = SavedKey()
  if self.fullScanning then return end
  -- la lista es de la otra casa (neutral o de tu facción): ahí esos precios no valen
  if self.dealsKey and self.dealsKey ~= k then
    self.deals = {}
    self.restored[k] = nil
  end
  self.dealsKey = k
  if self.restored[k] or #self.deals > 0 then return end
  self.restored[k] = true
  local saved = ns.realm and ns.realm[k]
  if not saved or not saved.list then return end
  for i, d in ipairs(saved.list) do
    d.old = true
    self.deals[i] = d
  end
end

function Scanner:RemoveDeal(deal)
  for i, d in ipairs(self.deals) do
    if d == deal then table.remove(self.deals, i) break end
  end
  -- también de la lista guardada: si no, lo comprado o descartado vuelve a salir tras un /reload
  local saved = self:LastScan()
  for i, d in ipairs(saved and saved.list or {}) do
    if d == deal then table.remove(saved.list, i) break end
  end
end

------------------------------------------------------------------------
-- Cola de peticiones puntuales (respeta el límite de Blizzard)
------------------------------------------------------------------------
local jobs, current = {}, nil

-- Al cerrar la casa de subastas
function Scanner:Reset()
  wipe(jobs)
  current = nil
  self.watchScanning = false
  if self.quickScanning then
    self:Abort(L["cerraste la casa de subastas"])
  elseif self.fullScanning and not self.replicateReady then
    self:Abort(L["cerraste la casa de subastas antes de que llegaran los datos"])
  end
  -- si ya estaba leyendo, el propio escaneo se detiene; si ya había leído todo, termina sin problema
end

-- job.front: lo que acabas de pedir con un clic pasa delante de los análisis en cola (en orden de llegada).
-- job.tag: una petición nueva con la misma etiqueta sustituye a las que aún no han salido.
function Scanner:Enqueue(job)
  if job.front then
    local i = 1
    while jobs[i] and jobs[i].front do i = i + 1 end
    table.insert(jobs, i, job)
  else
    -- lo que has pedido tú va antes que lo que DealScout mira por su cuenta (low)
    local i = #jobs + 1
    while not job.low and jobs[i - 1] and jobs[i - 1].low do i = i - 1 end
    table.insert(jobs, i, job)
  end
  self:Next()
end

function Scanner:DropJobs(tag)
  for i = #jobs, 1, -1 do if jobs[i].tag == tag then table.remove(jobs, i) end end
end

-- Blizzard: "Search queries are restricted to 100 calls per minute" (documentación de SendSearchQuery).
-- Se deja margen (90) y se cuentan también las de explorar.
local SEARCH_LIMIT, SEARCH_WINDOW = 90, 60
local sent = {}
function Scanner:SearchWait()
  local now = GetTime()
  while sent[1] and now - sent[1] >= SEARCH_WINDOW do table.remove(sent, 1) end
  if #sent < SEARCH_LIMIT then return 0 end
  return SEARCH_WINDOW - (now - sent[1]) + 0.05
end

function Scanner:Next()
  if current or #jobs == 0 or not ns.ahOpen then return end
  if self.quickScanning and self.phase == "rapido" then return end -- la lista se está recorriendo
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(0.3, function() Scanner:Next() end)
    return
  end
  local wait = self:SearchWait()
  if wait > 0 then
    if self.quickScanning then self.lastActivity = time() end -- esperar el límite de Blizzard no es estar atascado
    if not self.waitingLimit then
      self.waitingLimit = true
      C_Timer.After(wait, function() Scanner.waitingLimit = nil Scanner:Next() end)
    end
    return
  end
  sent[#sent + 1] = GetTime()
  current = table.remove(jobs, 1)
  local token = {}
  current.token = token
  local ok
  if current.kind == "ui" then
    ok = pcall(current.run)
  elseif current.kind == "browse" then
    ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = current.text, sorts = Sorts(), filters = {}, itemClassFilters = {},
    })
  else
    ok = pcall(C_AuctionHouse.SendSearchQuery, current.itemKey, Sorts(), true)
  end
  if not ok then return Scanner:Finish(nil, nil, nil, "timeout") end
  C_Timer.After(current.timeout or 5, function()
    if current and current.token == token then Scanner:TimedOut() end
  end)
end

-- Sin respuesta: el juego descarta mensajes cuando se juntan varios. Se repite una vez y, si tampoco llega,
-- se avisa con "timeout" (no es lo mismo que "no hay nadie vendiendo").
function Scanner:TimedOut()
  local job = current
  if not job.retried then
    job.retried = true
    current = nil
    table.insert(jobs, 1, job)
    return self:Next()
  end
  if job.kind == "search" then
    -- puede que los datos estén aunque el aviso llegara con otra clave
    local ok, res = pcall(Scanner.CollectItems, job.itemKey)
    if ok and res and #res > 0 then return self:Finish(res, false, job.itemKey) end
  end
  self:Finish(nil, nil, nil, "timeout")
end

function Scanner:Finish(...)
  local job = current
  current = nil
  if self.quickScanning then self.lastActivity = time() end -- también avanza con las búsquedas de antes del escaneo
  -- un fallo en quien pidió la búsqueda no puede dejar parada la cola (ni las búsquedas de detrás)
  if job and job.cb then
    local ok, err = pcall(job.cb, ...)
    if not ok then
      if ns.LogError then pcall(ns.LogError, L["búsqueda"], err) end
      geterrorhandler()(err)
    end
  end
  self:Next()
end

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() Scanner:Next() end)

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
  if current and (current.kind == "browse" or current.kind == "ui") then
    Scanner:Finish(C_AuctionHouse.GetBrowseResults())
  end
end)

-- Normaliza resultados: {auctionID, unit, qty, ownQty, total, own, link}, ordenados por precio
local function CollectCommodity(itemID)
  local out = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice then
      out[#out + 1] = {
        auctionID = r.auctionID, unit = r.unitPrice, qty = r.quantity,
        ownQty = r.numOwnerItems or 0, own = (r.numOwnerItems or 0) >= r.quantity,
        total = r.unitPrice * r.quantity,
        owner = type(r.owners) == "table" and r.owners[1] or nil,
      }
    end
  end
  table.sort(out, function(a, b) return a.unit < b.unit end)
  return out
end

------------------------------------------------------------------------
-- Precio de las subastas de OBJETOS (no materiales) con varias unidades.
-- En el WoW normal casi siempre son de 1 unidad. En WoW Forever hay montones (p. ej. 37 libranzas) y
-- el campo buyoutAmount de la búsqueda es el precio POR UNIDAD (comprobado con datos reales: el
-- escaneo completo, que da el total del montón, coincide con buyoutAmount x cantidad).
-- Modo "unit": buyoutAmount = por unidad.  Modo "total": buyoutAmount = total del montón.
-- La ventana de Blizzard (código compartido por retail y Forever 1.60.1) también lo trata como precio por
-- unidad: al pinchar una subasta de la lista de vender copia su buyoutAmount en la casilla "por unidad", y al
-- comprar manda PlaceBid(auctionID, buyoutAmount). Por si un parche lo cambia, se vuelve a comprobar solo
-- contra el último escaneo completo.
------------------------------------------------------------------------
function Scanner:ItemPriceMode()
  local m = ns.db and ns.db.itemPriceMode
  if m == "unit" or m == "total" then return m end
  return "unit"
end

-- Votos: cada subasta de varias unidades se compara con los precios por unidad del último escaneo completo
local function VoteMode(itemKey, raws)
  local rec = ns.Prices and ns.Prices()[tostring(itemKey.itemID)]
  local snap = rec and rec.s
  if not snap or not snap.l or not snap.t or time() - snap.t > 3 * 3600 then return end
  local levels = {}
  -- la foto guarda 4 números por nivel si el juego dio el tiempo restante (precio, cantidad, caducan...)
  local stride = snap.f == 4 and 4 or 2
  for i = 1, #snap.l, stride do levels[snap.l[i]] = true end
  local function Near(p)
    p = math.floor(p)
    return levels[p] or levels[p - 1] or levels[p + 1]
  end
  local db = ns.db
  db.itemModeVotes = db.itemModeVotes or { unit = 0, total = 0 }
  local v = db.itemModeVotes
  for _, r in ipairs(raws) do
    if r.q > 1 then
      local asUnit, asTotal = Near(r.raw), Near(r.raw / r.q)
      if asUnit and not asTotal then v.unit = v.unit + 1 elseif asTotal and not asUnit then v.total = v.total + 1 end
    end
  end
  local current = Scanner:ItemPriceMode()
  local other = current == "unit" and "total" or "unit"
  -- solo se cambia con pruebas claras (mucho más de un lado que del otro)
  if v[other] >= 8 and v[other] >= 4 * (v[current] + 1) then
    db.itemPriceMode = other
    ns.Log("api", L["Precio de las subastas de objetos: cambio a modo"], other, L["(votos unit"], v.unit, "total", v.total, ")")
    ns.Print(L["Ajuste automático: el precio de las subastas de objetos con varias unidades se lee ahora como "] ..
      (other == "unit" and L["precio por unidad."] or L["precio del montón entero."]))
  end
end

-- Cómo se compra una fila de varias unidades de un OBJETO:
--  "one": cada compra se lleva 1 unidad (WoW Forever: el escaneo completo muestra que esos objetos son
--         subastas sueltas de 1 unidad y la búsqueda solo las agrupa; un clic = 1 unidad)
--  "all": una compra se lleva la fila entera (si la ventana de Blizzard manda el total, se aprende solo)
function Scanner:ItemBuyMode()
  if self:ItemPriceMode() == "unit" and (ns.db and ns.db.itemBidMode) ~= "total" then return "one" end
  return "all"
end

-- Lo que devolvió la búsqueda (para aprender cómo paga la ventana de Blizzard los montones)
Scanner.itemAuctions = setmetatable({}, { __mode = "v" })

local function CollectItems(itemKey)
  local out, raws = {}, {}
  local unitMode = Scanner:ItemPriceMode() == "unit"
  local bidMode = ns.db and ns.db.itemBidMode -- "raw" (como la ventana de Blizzard) o "total"
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r and r.buyoutAmount and r.buyoutAmount > 0 then
      local q = math.max(1, r.quantity or 1)
      local unit = unitMode and r.buyoutAmount or math.floor(r.buyoutAmount / q)
      local total = unitMode and r.buyoutAmount * q or r.buyoutAmount
      local a = {
        auctionID = r.auctionID, unit = unit, qty = q, raw = r.buyoutAmount,
        ownQty = r.containsOwnerItem and q or 0, own = r.containsOwnerItem,
        total = total, link = r.itemLink,
        owner = type(r.owners) == "table" and r.owners[1] or nil,
        -- lo que se manda al servidor al comprar: lo mismo que manda la ventana de Blizzard
        bid = (bidMode == "total") and total or r.buyoutAmount,
      }
      out[#out + 1] = a
      raws[#raws + 1] = { raw = r.buyoutAmount, q = q }
      if r.auctionID then Scanner.itemAuctions[r.auctionID] = a end
    end
  end
  pcall(VoteMode, itemKey, raws)
  table.sort(out, function(a, b) return a.unit < b.unit end)
  return out
end

Scanner.CollectItems = CollectItems

-- Cuando compras desde la ventana de Blizzard, se apunta qué cantidad manda por un montón
if C_AuctionHouse and C_AuctionHouse.PlaceBid and hooksecurefunc then
  pcall(hooksecurefunc, C_AuctionHouse, "PlaceBid", function(auctionID, amount)
    if ns.Buyer and ns.Buyer.ownBid then return end
    if ns.Buyer and ns.Buyer.NoteForeignBid then pcall(ns.Buyer.NoteForeignBid, ns.Buyer, auctionID, amount) end
    local a = auctionID and Scanner.itemAuctions[auctionID]
    if not a or not amount then return end
    ns.Log("api", string.format(L["Compra desde Blizzard: subasta %s, %d uds, buyoutAmount %d, enviado %d"],
      tostring(auctionID), a.qty, a.raw or 0, amount))
    if a.qty > 1 and ns.db then
      local learned
      if amount == a.raw then learned = "raw" elseif amount == (a.raw or 0) * a.qty then learned = "total" end
      if learned and ns.db.itemBidMode ~= learned then
        ns.db.itemBidMode = learned
        ns.Log("api", L["Aprendido cómo se compran los montones:"], learned)
      end
    end
  end)
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if current and current.kind == "search" and current.itemKey.itemID == itemID then
    Scanner:Finish(CollectCommodity(itemID), true, current.itemKey)
  end
end)

-- ¿La respuesta es de la variante pedida? (otra ventana puede estar buscando el mismo objeto con otro sufijo)
local function SameKey(want, got)
  if not got or got.itemID ~= want.itemID then return false end
  for _, k in ipairs({ "itemSuffix", "itemLevel", "battlePetSpeciesID" }) do
    local w = want[k] or 0
    if w ~= 0 and (got[k] or 0) ~= w then return false end
  end
  return true
end

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if current and current.kind == "search" and SameKey(current.itemKey, itemKey) then
    Scanner:Finish(CollectItems(itemKey), false, itemKey)
  end
end)

-- opts (opcional): { front = true, low = true, tag = "..." } (ver Enqueue)
function Scanner:Search(itemKey, cb, opts)
  self:Enqueue({ kind = "search", itemKey = itemKey, cb = cb, front = opts and opts.front, tag = opts and opts.tag,
    low = opts and opts.low })
end

function Scanner:Browse(text, cb, opts)
  self:Enqueue({ kind = "browse", text = text, cb = cb, front = opts and opts.front, tag = opts and opts.tag })
end

-- Búsqueda que se ve en la ventana de Blizzard: run() la lanza; cb recibe la lista al llegar
function Scanner:BrowseUI(run, cb)
  self:Enqueue({ kind = "ui", run = run, cb = cb, front = true, tag = "ui" })
end

-- Subastas de UNA variante de equipo (info.variant = su nombre completo, ver Gear.Variant). El buscador da una fila por
-- variante: se mira la que se llama así o, si el juego no dice cómo se llaman, las de precio más parecido al del chollo. Solo
-- valen las subastas que son de esa variante: nunca se compra otra.
local VARIANT_TRIES = 6
function Scanner:FindVariant(info, cb, opts)
  local Gear, want = ns.Gear, info.variant
  local function Try(rows, i)
    local row = i <= VARIANT_TRIES and rows[i]
    if not row then return cb(nil) end
    self:Search(row.key, function(results, _, _, err)
      if err then return cb(nil, nil, nil, err) end
      local out = {}
      for _, r in ipairs(results or {}) do
        if Gear.Variant(info.itemID, r.link, row.name) == want then out[#out + 1] = r end
      end
      if #out > 0 then return cb(out, false, row.key) end
      Try(rows, i + 1)
    end, opts)
  end
  if info.itemKey then return Try({ { key = info.itemKey, name = Gear.RowVariant(info.itemKey) } }, 1) end
  local name = ns.KnownName(info.itemID)
  if not name then return cb(nil) end
  self:Browse(name, function(results, _, _, err)
    if err then return cb(nil, nil, nil, err) end
    local rows = {}
    for _, r in ipairs(results or {}) do
      if r.itemKey and r.itemKey.itemID == info.itemID then
        local var = Gear.RowVariant(r.itemKey)
        if not var or var == want then
          rows[#rows + 1] = { key = r.itemKey, name = var, d = var and -1 or math.abs((r.minPrice or 0) - (info.best or 0)) }
        end
      end
    end
    table.sort(rows, function(x, y) return x.d < y.d end)
    Try(rows, 1)
  end, opts)
end

-- Encuentra las subastas reales de un objeto (para comprar o comparar precios).
-- cb(results, isCommodity, itemKey, err) ; results = nil si no se encontró nada (err = "timeout" si no contestó)
function Scanner:FindAuctions(info, cb, opts)
  if info.variant then return self:FindVariant(info, cb, opts) end
  local itemID, species, suffix, ilvl = info.itemID, info.species, info.suffix, info.ilvl
  -- con sufijo se busca por el nombre base (el buscador encuentra todas las variantes)
  local name = (suffix and C_Item.GetItemNameByID(itemID)) or ns.CleanName(info.name) or ns.KnownName(itemID)

  local function viaBrowse()
    if not name then cb(nil) return end
    self:Browse(name, function(results, _, _, err)
      if err then return cb(nil, nil, nil, err) end
      local best
      for _, r in ipairs(results or {}) do
        local k = r.itemKey
        if k.itemID == itemID and (not species or k.battlePetSpeciesID == species)
          and (not suffix or k.itemSuffix == suffix) and (not ilvl or k.itemLevel == ilvl) then
          if not best or (r.minPrice or 0) < (best.minPrice or 0) then best = r end
        end
      end
      if best then self:Search(best.itemKey, cb, opts) else cb(nil) end
    end, opts)
  end

  if info.itemKey then
    self:Search(info.itemKey, cb, opts)
  elseif species or suffix or ns.IsGear(itemID) then
    viaBrowse() -- equipo y mascotas dependen de nivel/especie: buscar por nombre
  else
    self:Search(C_AuctionHouse.MakeItemKey(itemID), function(results, isCommodity, key)
      if results and #results > 0 then cb(results, isCommodity, key) else viaBrowse() end
    end, opts)
  end
end

------------------------------------------------------------------------
-- Estado del escaneo, parada limpia y vigilante anti-atascos
------------------------------------------------------------------------
function Scanner:Activity(phase, frac, text)
  if phase ~= self.phase then
    ns.Log("escaneo", string.format(L["Fase %s (%d%%): %s"], tostring(phase), math.floor((frac or 0) * 100), tostring(text)))
  end
  self.phase, self.lastActivity, self.lastFrac, self.lastText = phase, time(), frac, text
  ns.UI:SetScanProgress(frac, text)
end

-- Detiene cualquier escaneo en curso sin dejar nada colgado
function Scanner:Abort(reason)
  if not (self.fullScanning or self.quickScanning) then
    ns.Print(L["No hay ningún escaneo en marcha."])
    return
  end
  ns.Track("ScanAbort", self.fullScanning and "full" or "quick", reason)
  if self.task then self.task.cancelled = true end
  self.task = nil
  self.fullScanning, self.replicateReady, self.quickScanning, self.phase = false, false, false, nil
  self.scanToken = {} -- invalida los temporizadores de ese escaneo
  self.quick = nil
  -- solo se tiran las búsquedas de este escaneo: un análisis o la vigilancia que esperaban en la cola siguen
  self:DropJobs("quick")
  if current and current.tag == "quick" then current = nil end
  self.lastError = reason
  ns.UI:SetScanProgress(nil)
  local cd = self:FullScanCooldown()
  local tail = cd > 0 and string.format(L[" Próximo escaneo completo en %d:%02d; el rápido lo puedes usar ya."],
    math.floor(cd / 60), cd % 60) or ""
  ns.UI:SetStatus(L["|cffffb35cEscaneo detenido:|r "] .. tostring(reason) .. "." .. tail)
  ns.Print(L["Escaneo detenido: "] .. tostring(reason) .. "." .. tail)
  self:Next()
end

-- Vigilante: si un escaneo pasa demasiado tiempo sin avanzar, se desatasca solo
function Scanner:Watchdog()
  local sc = self
  if not (sc.fullScanning or sc.quickScanning) then return end
  local idle = time() - (sc.lastActivity or time())
  local limit = (sc.phase == "esperando") and 75 or 60
  if idle > limit then
    if sc.phase == "esperando" then
      ns.db.fullScanFails = (ns.db.fullScanFails or 0) + 1
      local why = L["el servidor no envió los datos. Lo normal es que el escaneo completo (1 cada 15 min por cuenta)"] ..
        L[" lo haya gastado otro addon, como Auctionator con su escaneo automático, o tú hace menos de 15 min"]
      if ns.db.fullScanFails >= 2 then
        why = why .. L[". Usa el escaneo rápido: también guarda precios, así que DealScout funciona igualmente"]
      end
      sc:Abort(why)
    else
      sc:Abort(string.format(L["llevaba %d s sin avanzar (%s)"], idle, sc.lastText or sc.phase or "?"))
    end
  else
    ns.UI:SetScanProgress(sc.lastFrac or 0, sc.lastText) -- refresca los segundos
  end
end
C_Timer.NewTicker(5, function() Scanner:Watchdog() end)

-- /dealscout diag
function Scanner:Diagnose()
  local cd = self:FullScanCooldown()
  ns.Print(string.format(L["Escaneo completo: %s  -  fase: %s  -  datos recibidos: %s  -  próximo permitido en %d:%02d"],
    self.fullScanning and L["EN CURSO"] or L["parado"], tostring(self.phase), tostring(self.replicateReady),
    math.floor(cd / 60), cd % 60))
  ns.Print(string.format(L["Escaneo rápido: %s  -  último progreso: %s (%s)  -  sin avanzar desde hace %ds"],
    self.quickScanning and L["EN CURSO"] or L["parado"], self.lastFrac and (math.floor(self.lastFrac * 100) .. "%") or "-",
    tostring(self.lastText), self.lastActivity and (time() - self.lastActivity) or 0))
  ns.Print(L["Casa de subastas abierta: "] .. tostring(ns.ahOpen) .. L["  -  subastas en la copia del servidor: "] ..
    tostring(C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems() or "?") ..
    L["  -  búsquedas en cola: "] .. #jobs .. (current and L[" (+1 en curso)"] or ""))
  local B = ns.Buyer
  ns.Print(string.format(L["Compra: estado %s  -  objeto: %s  -  último error de compra: %s"], tostring(B.state),
    B.deal and ns.ItemName(B.deal.itemID, B.deal.name) or "-", tostring(B.lastError or L["ninguno"])))
  ns.Print(L["Último error: "] .. tostring(self.lastError or L["ninguno"]) ..
    (self.scanErrors and self.scanErrors > 0 and (L["  -  subastas raras ignoradas en el último: "] .. self.scanErrors) or ""))
end

------------------------------------------------------------------------
-- ESCANEO RÁPIDO (sin límite de 15 min)
-- Recorre la lista de la casa de subastas página a página (como al buscar a mano): da el precio
-- más barato y la cantidad de cada objeto. Con eso se eligen los candidatos más prometedores y se
-- comprueba cada uno con su búsqueda real, que pasa por todas las comprobaciones anti-"triples".
-- No actualiza el historial de precios ni las ventas/día (para eso hace falta el escaneo completo).
------------------------------------------------------------------------
local QUICK_CANDIDATES = 60
-- Si la búsqueda vacía no devuelve nada, se recorre por categorías (Enum.ItemClass)
local QUICK_CLASSES = { 0, 1, 2, 3, 4, 5, 7, 8, 9, 12, 15, 16, 17, 19 }

local function BrowseKey(k)
  if k.battlePetSpeciesID and k.battlePetSpeciesID > 0 then return "p:" .. k.battlePetSpeciesID end
  local key = tostring(k.itemID)
  if k.itemSuffix and k.itemSuffix > 0 then key = key .. ":" .. k.itemSuffix end
  if not ns.isForever and k.itemLevel and k.itemLevel > 0 and ns.IsGear(k.itemID) then key = key .. "@" .. k.itemLevel end
  return key
end

function Scanner:StartQuickScan()
  if not ns.ahOpen then ns.Print(L["Abre la casa de subastas primero."]) return end
  if self.fullScanning or self.quickScanning then ns.Print(L["Ya hay un escaneo en curso."]) return end
  -- lo que estaba en marcha (vigilancia, análisis de precios, ficha) espera y sigue al terminar de leer la lista
  if current then
    table.insert(jobs, 1, current)
    current = nil
  end
  self.quickScanning = true
  self.scanNeutral = ns.ahNeutral
  self.scanToken = {}
  self.scanStart = time()
  self.lastError = nil
  local last = self:LastScan()
  self.quick = { results = {}, count = 0, expected = (last and last.items) or 15000, byClass = false, classIdx = 0 }
  self:Activity("rapido", 0, L["Escaneo rápido: pidiendo la lista de la casa de subastas..."])
  self:QuickQuery(nil)
end

function Scanner:QuickQuery(classID)
  local q = self.quick
  if not q then return end
  q.classID, q.firstPage, q.pending, q.wantMore = classID, true, nil, false
  local query = { searchString = "", sorts = Sorts(), filters = {}, itemClassFilters = classID and { { classID = classID } } or {} }
  if C_AuctionHouse.IsThrottledMessageSystemReady() then
    if not pcall(C_AuctionHouse.SendBrowseQuery, query) then return self:Abort(L["el juego rechazó la búsqueda"]) end
  else
    q.pending = query
  end
  -- Si la búsqueda vacía no responde, se pasa a recorrer por categorías
  if not classID then
    local token = self.scanToken
    C_Timer.After(15, function()
      local qq = Scanner.quick
      if Scanner.quickScanning and Scanner.scanToken == token and qq and not qq.byClass and qq.count == 0 then
        qq.byClass, qq.classIdx = true, 1
        Scanner:QuickQuery(QUICK_CLASSES[1])
      end
    end)
  end
end

function Scanner:QuickContinue()
  local q = self.quick
  if not q or self.phase ~= "rapido" then return end
  local frac = 0.5 * math.min(1, q.count / math.max(1, q.expected))
  self:Activity("rapido", frac, string.format(L["Escaneo rápido: %d objetos leídos%s"], q.count,
    q.byClass and string.format(L[" (categoría %d/%d)"], q.classIdx, #QUICK_CLASSES) or ""))
  if C_AuctionHouse.HasFullBrowseResults() then
    for _, r in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
      if r.itemKey and r.minPrice and r.minPrice > 0 then
        local key = BrowseKey(r.itemKey)
        local old = q.results[key]
        if not old or r.minPrice < old.min then
          q.results[key] = { itemKey = r.itemKey, min = r.minPrice, qty = r.totalQuantity or 0 }
        end
      end
    end
    if q.byClass then
      q.classIdx = q.classIdx + 1
      if QUICK_CLASSES[q.classIdx] then return self:QuickQuery(QUICK_CLASSES[q.classIdx]) end
    elseif not next(q.results) then
      q.byClass, q.classIdx = true, 1
      return self:QuickQuery(QUICK_CLASSES[1])
    end
    return self:QuickStore()
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady() then
    if not pcall(C_AuctionHouse.RequestMoreBrowseResults) then return self:Abort(L["el juego rechazó pedir más resultados"]) end
  else
    q.wantMore = true
  end
end

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
  local q = Scanner.quick
  if Scanner.quickScanning and Scanner.phase == "rapido" and q and q.firstPage then
    q.firstPage = false
    q.count = q.count + #(C_AuctionHouse.GetBrowseResults() or {})
    Scanner:QuickContinue()
  end
end)

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added)
  local q = Scanner.quick
  if Scanner.quickScanning and Scanner.phase == "rapido" and q then
    q.count = q.count + (type(added) == "table" and #added or 0)
    Scanner:QuickContinue()
  end
end)

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  local q = Scanner.quick
  if not (Scanner.quickScanning and Scanner.phase == "rapido" and q) then return end
  if q.pending then
    local query = q.pending
    q.pending = nil
    if not pcall(C_AuctionHouse.SendBrowseQuery, query) then return Scanner:Abort(L["el juego rechazó la búsqueda"]) end
  elseif q.wantMore then
    q.wantMore = false
    if not pcall(C_AuctionHouse.RequestMoreBrowseResults) then return Scanner:Abort(L["el juego rechazó pedir más resultados"]) end
  end
end)

-- Guarda precio más barato y cantidad de todo lo leído (precios aunque no haya escaneo completo)
function Scanner:QuickStore()
  local q = self.quick
  local total = 0
  for _ in pairs(q.results) do total = total + 1 end
  self:Activity("guardando-rapido", 0.5, string.format(L["Guardando precios: 0 / %d"], total))
  self.task = ns.RunAsync(function()
    ns.PriceDB:StoreBrowse(q.results, function(k)
      Scanner:Activity("guardando-rapido", 0.5 + 0.1 * k / math.max(1, total), string.format(L["Guardando precios: %d / %d"], k, total))
    end)
  end, function()
    Scanner.task = nil
    if Scanner.quickScanning and Scanner.quick == q then Scanner:QuickCandidates() end
  end, function(err)
    Scanner:Abort(L["error al guardar los precios del escaneo rápido: "] .. tostring(err))
  end)
end

-- Dos variantes de la misma pieza son dos chollos distintos, aunque su clave de precio sea la misma
local function DealID(d) return d.variant and d.key .. "/" .. d.variant or d.key end

-- Elige los candidatos más prometedores y comprueba cada uno con su búsqueda real
function Scanner:QuickCandidates()
  local q = self.quick
  local s, cut = ns.settings, ns.Cut()
  self:PrepareBudget()
  self.cut = {}
  local craft = s.craftDeals and select(2, pcall(ns.Crafting.GetCraftLimits, ns.Crafting)) or nil
  if type(craft) ~= "table" then craft = nil end
  local watch = ns.db.watchlist
  local cands = {}
  for key, r in pairs(q.results) do
    local score = 0
    local isPet = key:find("^p:") ~= nil
    local vp = (not isPet) and s.vendorDeals and ns.VendorPrice(r.itemKey.itemID) or nil
    if vp and r.min < vp then score = (vp - r.min) * math.min(r.qty, 100) end
    -- equipo con sufijo: su precio guardado mezcla variantes. Se compara con las piezas del último escaneo completo: sin él
    -- no se gasta una búsqueda en ellas
    local gear = not isPet and ns.Gear.On() and ns.IsGear(r.itemKey.itemID)
    local mixed = gear and ns.Gear:Mixed(r.itemKey.itemID)
    local piece = mixed and s.includeGear and ns.Gear:Seen(r.itemKey.itemID, ns.Gear.RowVariant(r.itemKey))
    if piece then score = math.max(score, 2 * (ns.Gear:Worth(tostring(r.itemKey.itemID), piece, r.min, s) or 0)) end
    local st = not mixed and ns.PriceDB:GetStats(key)
    if st and st.mv and st.days >= s.minDays then
      local resale = ns.PriceDB.Resale(st) or st.mv
      -- hasta el 92% del mercado: también sirve para el plan de inversión (estrategias seguras)
      if r.min <= resale * 0.92 and not (gear and not ns.Gear:Pool() and ns.Gear.RowVariant(r.itemKey)) then
        local units = math.min(r.qty, st.vel and math.max(1, st.vel * s.liquidityDays * DEMAND_SHARE) or 2)
        local sc = (resale * (1 - cut) - r.min) * units
        if r.min <= resale * s.dealMaxPct then sc = sc * 2 end -- los chollos claros, primero
        score = math.max(score, sc)
      end
    end
    local w = watch[key]
    if w and w.maxPrice and r.min <= w.maxPrice then score = math.max(score, 1e12) end
    local c = craft and craft[key]
    if c and r.min <= c.limit then score = math.max(score, (c.be - r.min) * math.min(r.qty, 50)) end
    if score > 0 then cands[#cands + 1] = { key = key, r = r, score = score } end
  end
  table.sort(cands, function(x, y) return x.score > y.score end)
  for i = #cands, QUICK_CANDIDATES + 1, -1 do cands[i] = nil end

  local total = #cands
  q.opps = {}
  if total == 0 then return self:QuickFinish({}, 0) end
  self:Activity("comprobando", 0.6, string.format(L["Comprobando candidatos: 0 / %d"], total))
  local found, done, checkedKeys = {}, 0, {}
  local token = self.scanToken
  for _, cnd in ipairs(cands) do
    local key, r = cnd.key, cnd.r
    local gear = ns.Gear.On() and not key:find("^p:") and ns.IsGear(r.itemKey.itemID)
    local row = gear and ns.Gear.RowVariant(r.itemKey) or nil -- la variante, si el juego dice cómo se llama la fila
    if gear then key = tostring(r.itemKey.itemID) end -- la clave con la que el escaneo completo guarda su precio
    self:Search(r.itemKey, function(results, _, _, err)
      if not Scanner.quickScanning or Scanner.scanToken ~= token then return end
      done = done + 1
      if not err then checkedKeys[DealID({ key = key, variant = row })] = true end
      if results and #results > 0 then
        local k = r.itemKey
        local agg = { itemID = k.itemID, list = {},
          species = (k.battlePetSpeciesID and k.battlePetSpeciesID > 0) and k.battlePetSpeciesID or nil,
          suffix = (k.itemSuffix and k.itemSuffix > 0) and k.itemSuffix or nil,
          ilvl = key:match("@(%d+)$") and tonumber(key:match("@(%d+)$")) or nil }
        for _, x in ipairs(results) do
          local qn = x.qty - (x.ownQty or 0)
          if qn > 0 then
            local l = { p = x.unit, q = qn, o = x.owner }
            agg.list[#agg.list + 1] = l
            if gear then ns.Gear:Add(agg, x.link, row, l) end
          end
        end
        for var in pairs(agg.vars or {}) do checkedKeys[DealID({ key = key, variant = var })] = true end
        local okO, opp = pcall(Scanner.BuildOpp, Scanner, key, agg, craft, cut)
        if okO and opp and q.opps then q.opps[#q.opps + 1] = opp end
        local ok, list = pcall(Scanner.FindDeals, Scanner, key, agg, watch[key], s, craft)
        for _, deal in ipairs(ok and list or {}) do
          deal.itemKey, deal.quick = k, true
          found[#found + 1] = deal
        end
      end
      Scanner:Activity("comprobando", 0.6 + 0.4 * done / total, string.format(L["Comprobando candidatos: %d / %d (%d chollos)"], done, total, #found))
      if done == total then Scanner:QuickFinish(found, total, checkedKeys) end
    end, { tag = "quick" })
  end
end

-- checkedKeys: objetos que han contestado (los que ya no son un chollo se quitan de la lista)
function Scanner:QuickFinish(found, checked, checkedKeys)
  local q = self.quick
  local read = q and q.count or 0
  -- juntar con la lista actual (los nuevos sustituyen a los del mismo objeto)
  local byKey = {}
  for key in pairs(checkedKeys or {}) do byKey[key] = true end
  for _, d in ipairs(found) do byKey[DealID(d)] = true end
  local merged = {}
  for _, d in ipairs(found) do merged[#merged + 1] = d end
  for _, d in ipairs(self.deals) do if not byKey[DealID(d)] then merged[#merged + 1] = d end end
  table.sort(merged, function(x, y) return (x.realProfit or x.profit or 0) > (y.realProfit or y.profit or 0) end)
  self.deals = merged
  self:SaveDeals(nil, { t = time(), items = read, checked = checked, found = #found })
  -- Plan de inversión: las oportunidades comprobadas sustituyen a las del mismo objeto
  if q and q.opps and #q.opps > 0 then
    local fresh, merged = {}, {}
    for _, o in ipairs(q.opps) do fresh[o.key] = true merged[#merged + 1] = o end
    for _, o in ipairs((ns.Portfolio:Opps())) do if not fresh[o.key] then merged[#merged + 1] = o end end
    table.sort(merged, function(x, y) return (x.pot or 0) > (y.pot or 0) end)
    for i = #merged, 601, -1 do merged[i] = nil end
    ns.Portfolio:SetOpps(merged)
  end
  self.quickScanning, self.phase, self.quick = false, nil, nil
  ns.UI:SetScanProgress(nil)
  ns.UI:SetStatus(string.format(L["Escaneo rápido en %ds: %d objetos, %d candidatos comprobados, |cff62d58c%d chollos|r."],
    time() - (self.scanStart or time()), read, checked, #found))
  if #found > 0 then ns.Alert() end
  if ns.Trap then pcall(ns.Trap.AfterScan, ns.Trap) end
  ns.UI:RefreshDeals()
  ns.Track("ScanDone", "quick", time() - (self.scanStart or time()), nil, read, #found, { checked = checked })
  self:Next() -- lo que esperaba en la cola
end

------------------------------------------------------------------------
-- Lista de vigilancia: compra "lo que sea" a tu precio
------------------------------------------------------------------------
-- info (opcional, desde la ficha): el objeto exacto. Sin enlace, el ID solo no distingue mascotas (todas son la misma
-- jaula) ni objetos con sufijo. Si ya lo vigilabas, conserva tu precio máximo.
function Scanner:AddWatch(input, maxPrice, info)
  local key, itemID, species, suffix, ilvl = ns.KeyFromLink(input)
  if info and info.key then
    key, itemID, species, suffix, ilvl = info.key, info.itemID, info.species, info.suffix, info.ilvl or ilvl
    local old = ns.db.watchlist[key]
    maxPrice = maxPrice or (old and old.maxPrice)
  end
  if not key then
    itemID = tonumber(input)
    if itemID then key = tostring(itemID) end
  end
  if not key then ns.Print(L["Usa un enlace de objeto (mayús+clic) o un ID de objeto."]) return end
  local name = ns.LinkName(input) or ns.ItemName(itemID, info and info.name)
  ns.db.watchlist[key] = { itemID = itemID, species = species, suffix = suffix, ilvl = ilvl, name = name,
    maxPrice = maxPrice }
  ns.Print(L["Vigilando"], name, maxPrice and (L["hasta "] .. ns.Money(maxPrice)) or L["(por % de mercado)"])
  ns.UI:RefreshWatch()
end

function Scanner:RemoveWatch(key)
  ns.db.watchlist[key] = nil
  ns.UI:RefreshWatch()
end

-- Escaneo rápido de la lista (sin esperar los 15 min del escaneo completo)
function Scanner:ScanWatchlist()
  if not ns.ahOpen then ns.Print(L["Abre la casa de subastas primero."]) return end
  if self.watchScanning then return end
  local entries = {}
  for key, e in pairs(ns.db.watchlist) do entries[#entries + 1] = { key = key, e = e } end
  if #entries == 0 then ns.Print(L["La lista de vigilancia está vacía."]) return end
  self.watchScanning = true
  self:PrepareBudget() -- con el oro que llevas ahora, no con el del último escaneo
  local found, done = 0, 0
  local s = ns.settings
  local craft
  if s.craftDeals then
    local ok, res = pcall(ns.Crafting.GetCraftLimits, ns.Crafting)
    craft = ok and res or nil
  end
  for _, it in ipairs(entries) do
    local key, e = it.key, it.e
    self:FindAuctions({ itemID = e.itemID, species = e.species, suffix = e.suffix, ilvl = e.ilvl, name = e.name },
      function(results, isCommodity, itemKey)
      done = done + 1
      ns.UI:SetStatus(string.format(L["Vigilancia: %d / %d"], done, #entries))
      if results then
        local agg = { itemID = e.itemID, species = e.species, suffix = e.suffix, ilvl = e.ilvl, name = e.name, list = {} }
        for _, r in ipairs(results) do
          local q = r.qty - (r.ownQty or 0)
          if q > 0 then agg.list[#agg.list + 1] = { p = r.unit, q = q, o = r.owner } end
        end
        local ok, deal = pcall(Scanner.EvaluateListings, Scanner, key, agg, e, s, craft)
        if not ok then
          if ns.LogError then pcall(ns.LogError, "vigilancia", deal) end
          deal = nil
        end
        if deal then
          deal.itemKey = itemKey
          for i = #Scanner.deals, 1, -1 do
            if Scanner.deals[i].key == key then table.remove(Scanner.deals, i) end
          end
          table.insert(Scanner.deals, 1, deal)
          found = found + 1
        end
      end
      if done == #entries then
        Scanner.watchScanning = false
        ns.UI:SetStatus(string.format(L["Vigilancia terminada: |cff62d58c%d chollos|r."], found))
        if found > 0 then ns.Alert() end
        ns.UI:RefreshDeals()
      end
    end)
  end
end

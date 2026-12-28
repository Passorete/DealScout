-- DealScout: núcleo (base de datos, eventos, utilidades, comandos, tooltip)
local ADDON, ns = ...
local L = ns.L
ns.name = ADDON
do
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  ns.version = meta and meta(ADDON, "Version") or "?"
end

local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame

-- Versión del juego: WoW Forever (1.60.x, interfaz 16xxx) o retail
ns.tocVersion = select(4, GetBuildInfo()) or 0
ns.isForever = ns.tocVersion >= 16000 and ns.tocVersion < 20000

------------------------------------------------------------------------
-- Ajustes por defecto
------------------------------------------------------------------------
ns.defaults = {
  profile       = "normal",  -- prudente / normal / arriesgado / custom (lo eliges en Ajustes)
  dealMaxPct    = 0.65,    -- chollo si el precio <= 65% de lo que se vende de verdad
  minProfit     = 0,       -- beneficio mínimo por chollo (0 = automático según tu oro)
  minDays       = 3,       -- días mínimos de historial para fiarse del precio
  includeGear   = true,    -- incluir armas y armaduras
  gearStats     = true,    -- equipo: comparar cada pieza por su nivel y sus estadísticas (Gear.lua; solo Forever)
  gearMinLevel  = ns.isForever and 15 or 0, -- equipo: nivel mínimo (lo de nivel más bajo casi nadie lo compra)
  gearMinQuality = ns.isForever and 2 or 1, -- equipo: calidad mínima (1 blanco, 2 verde, 3 azul, 4 morado)
  skipJunk      = true,    -- fuera lo gris, lo de misiones y los consumibles de nivel bajo sin ventas medidas
  maxBuyPrice   = 0,       -- tope por compra (0 = sin tope; ya se limita con maxShare)
  maxShare      = 0.25,    -- como mucho este % de tu oro en un solo objeto
  maxDrop       = 0.25,    -- no comprar si el precio ha caído más de esto en los últimos días
  maxDisp       = 0.60,    -- no comprar objetos con el precio caótico (cada día uno distinto)
  minConfLevel  = 2,       -- fiabilidad mínima de un chollo: 1 baja, 2 media, 3 alta
  undercut      = 100,     -- rebaja frente a la competencia (1 plata)
  sellFloorPct  = 0.80,    -- nunca vender por debajo del 80% del mercado
  sellNoCompPct = 1.50,    -- sin competencia: 150% del mercado
  sellMaxPct    = 2.50,    -- tope: 250% del mercado (más caro solo lo compran bots: ver PriceDB.BAIT_X)
  postDuration  = 0,       -- 0 = la mejor para cada objeto; 1-3 = fija (Forever: 2h/8h/24h; retail: 12h/24h/48h)
  ahCut         = 0.05,    -- comisión de la casa de subastas de facción
  neutralCut    = 0.15,    -- comisión de la casa neutral (Forever: Gadgetzan, Bahía del Botín, Vista Eterna)
  alertSound    = true,
  autoShow      = true,
  autoScan      = true,    -- escaneo completo al abrir la casa de subastas (si ya han pasado los 15 min)
  craftDeals    = true,    -- buscar materiales baratos para tus recetas
  craftMargin   = 0.15,    -- margen mínimo al comprar materiales para fabricar
  minMargin     = 0.20,    -- margen mínimo REAL (tras comisión y rebajar al muro) para dar un chollo
  allowNoHistory = false,  -- chollos con solo el escaneo de hoy (arriesgado)
  avoidLosers   = true,    -- no recomendar objetos con los que ya has perdido oro o que no vendes
  liquidityDays = 5,       -- días que aceptas esperar para revender lo comprado
  capByLiquidity = true,   -- no comprar más de lo que se vende en esos días
  sellHorizon   = 3,       -- días de margen para vender lo que publicas (para el precio óptimo)
  sellBelowCost = false,   -- permitir vender por debajo de lo que pagaste (registro de compras)
  vendorDeals   = true,    -- chollos 100% seguros: subastas más baratas de lo que paga un vendedor NPC
  minVendorProfit = 0,     -- beneficio mínimo de un chollo de vendedor (0 = automático)
  showMinimap   = true,    -- botón en el minimapa
  scanReadySound = true,   -- aviso cuando vuelve a estar disponible el escaneo completo
  useOtherScans = true,    -- aprovechar el escaneo completo que haga otro addon (Auctionator...)
  skinAH        = true,    -- rediseñar la ventana de la casa de subastas con el estilo de DealScout
  uiScale       = 1,       -- tamaño de la ventana de DealScout (0,8 a 1,15)
  compactNav    = false,   -- menú lateral plegado (solo iconos)
  shareStats    = false,   -- estadísticas anónimas para DealScout Companion (solo si el jugador las activa)
  antiTrap      = true,    -- detectar bajadas de precio TRAMPA y no seguirlas (Trap.lua)
  trapBuy       = true,    -- en una trampa clara, proponer comprar el cebo si el margen da
  syncRealm     = true,    -- compartir precios con todo el reino por un canal oculto (Sync.lua)
  syncGuild     = true,    -- compartir precios con la hermandad
}

------------------------------------------------------------------------
-- Reglas de la casa de subastas de cada versión del juego (ver docs/CASA_DE_SUBASTAS_FOREVER.md).
-- Lo que no está documentado del todo se comprueba con el propio cliente o se aprende al usarlo.
------------------------------------------------------------------------
-- Duraciones: índice que piden PostItem/PostCommodity -> horas.
--   WoW Forever: 2 h, 8 h y 24 h (como el clásico: no hay 48 h).  Retail: 12 h, 24 h y 48 h.
-- Orden de confianza: lo aprendido al publicar (tiempo que le queda a tu subasta recién puesta) >
-- el texto del propio cliente ("24 horas") > lo documentado para esta versión.
local DEFAULT_HOURS = ns.isForever and { 2, 8, 24 } or { 12, 24, 48 }
local DURATION_TEXT = { "AUCTION_DURATION_ONE", "AUCTION_DURATION_TWO", "AUCTION_DURATION_THREE" }
local KNOWN_HOURS = { 2, 8, 12, 24, 48 }

local function ClientHours()
  local t = {}
  for i, g in ipairs(DURATION_TEXT) do
    local txt = _G[g]
    local h = type(txt) == "string" and tonumber(txt:match("(%d+)"))
    if not h or (i > 1 and h <= t[i - 1]) then return nil end
    t[i] = h
  end
  -- Forever no tiene subastas de más de 24 h: si el texto dice otra cosa es el de retail sin adaptar
  if ns.isForever and t[3] > 24 then return nil end
  return t
end

function ns.DurationHours(idx)
  local learned = ns.db and ns.db.durHours and ns.db.durHours[idx]
  if learned then return learned end
  local c = ClientHours()
  return (c and c[idx]) or DEFAULT_HOURS[idx] or 24
end

function ns.DurationLabel(idx)
  if (idx or 0) == 0 then return "auto" end
  return ns.DurationHours(idx) .. "h"
end

-- La de 24 h (o la del medio si no hay de 24 h)
function ns.DefaultDuration()
  for i = 1, 3 do if ns.DurationHours(i) == 24 then return i end end
  return 2
end

-- Al publicar: horas reales que da el servidor a cada duración
function ns.LearnDuration(idx, hours)
  if not (ns.db and idx and hours and hours > 0) then return end
  local best
  for _, h in ipairs(KNOWN_HOURS) do
    if not best or math.abs(h - hours) < math.abs(best - hours) then best = h end
  end
  ns.db.durHours = ns.db.durHours or {}
  if ns.db.durHours[idx] ~= best then
    ns.db.durHours[idx] = best
    if ns.Log then ns.Log("api", string.format(L["Duración %d comprobada al publicar: %d h (medido %.1f h)"], idx, best, hours)) end
  end
end

-- Tramos de "tiempo restante" de las subastas (horas mínimas y máximas de cada tramo).
-- Textos del propio cliente de Forever 1.60.1: <30 min, 30 min-2 h, "2-12 hr" y "más de 12 h" (hasta 24 h,
-- la duración más larga). Retail: igual, pero el último llega a 48 h. Si el cliente da GetTimeLeftBandInfo,
-- manda lo que diga.
local BAND_DEFAULT = ns.isForever and { { 0, 0.5 }, { 0.5, 2 }, { 2, 12 }, { 12, 24 } }
  or { { 0, 0.5 }, { 0.5, 2 }, { 2, 12 }, { 12, 48 } }
function ns.TimeLeftBands()
  local bands = {}
  local E = Enum and Enum.AuctionHouseTimeLeftBand or {}
  local ids = { E.Short or 0, E.Medium or 1, E.Long or 2, E.VeryLong or 3 }
  local info = C_AuctionHouse and C_AuctionHouse.GetTimeLeftBandInfo
  for i, b in ipairs(ids) do
    local lo, hi
    if info then
      local ok, mn, mx = pcall(info, b)
      if ok and type(mn) == "number" and type(mx) == "number" and mx > mn then lo, hi = mn / 3600, mx / 3600 end
    end
    bands[b] = { lo or BAND_DEFAULT[i][1], hi or BAND_DEFAULT[i][2] }
  end
  return bands, ids
end

-- Tramo "2-12 h" para medir ventas: lo que había en él con un hueco de h horas entre escaneos pudo
-- caducar en la fracción (h - 2) / (alto - 2). Lo publicado con la duración más corta que cae en el tramo
-- (Forever: 8 h) entra por debajo de su borde alto, así que se toma esa duración como borde (más prudente:
-- cuenta más caducadas y menos ventas). Retail: 12 h -> el tramo entero.
function ns.MidTail(band)
  if not band then return nil end
  local lo, hi = band[1], band[2]
  for i = 1, 3 do
    local d = ns.DurationHours(i)
    if d and d > lo + 0.01 and d < hi then hi = d end
  end
  return { lo, hi }
end

-- Segundos hasta el reinicio semanal, que es cuando empieza el mantenimiento semanal
-- (C_DateAndTime.GetSecondsUntilWeeklyReset, en el cliente de Forever 1.60.1). nil si no se puede saber.
function ns.SecondsUntilWeeklyReset()
  local f = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
  if not f then return nil end
  local ok, sec = pcall(f)
  if ok and type(sec) == "number" and sec > 0 and sec <= 7 * 86400 + 3600 then return sec end
end

-- Actualización de la casa de subastas de la que avisa el juego al publicar (AUCTION_HOUSE_POST_WARNING, texto
-- CONFIRM_AUCTION_POSTING_TEXT: en el mantenimiento semanal; lo no vendido "vuelve antes" y pierde el depósito).
-- No dice la hora. Se guardan tres pistas (horas absolutas) en ns.db.ahUpdate:
--   reset: el reinicio semanal del juego cuando avisó (el mantenimiento semanal empieza a esa hora)
--   hi:    antes del final de la subasta que pidió confirmar (si no, no "volvería antes")
--   lo:    después del final de la última publicada SIN aviso mientras tanto
-- Si el reinicio cae entre lo y hi, se usa (sure = true). Si no, el reinicio no es la hora y se toma la
-- mitad del hueco que queda. Devuelve nil si no hay ninguna pendiente.
function ns.AHUpdateInfo()
  local u = ns.db and ns.db.ahUpdate
  if not u or not u.hi then return nil end
  local now = time()
  local lo, hi = math.max(now, u.lo or now), u.hi
  if hi <= now or (u.lo and u.lo >= hi) then
    -- ya pasó (o las pistas se contradicen: se olvida)
    ns.db.ahUpdate = nil
    return nil
  end
  local at, sure
  if u.reset and u.reset >= (u.lo or 0) - 60 and u.reset <= hi + 60 then
    if u.reset <= now then ns.db.ahUpdate = nil return nil end -- ya pasó
    at, sure = u.reset, true
  else
    at = (lo + hi) / 2
  end
  return { h = (at - now) / 3600, sure = sure, minH = (lo - now) / 3600, maxH = (hi - now) / 3600 }
end

function ns.AHUpdateHours()
  local i = ns.AHUpdateInfo()
  return i and i.h
end

-- "faltan unas 2.5 h" / "será en menos de 8.0 h" / "será entre 8.0 y 24.0 h"
function ns.AHUpdateText(i, capital)
  if not i then return "" end
  local t
  if i.sure then t = string.format(L["faltan unas %.1f h (reinicio semanal del juego)"], i.h)
  elseif i.minH > 0.05 then t = string.format(L["será entre %.1f y %.1f h"], i.minH, i.maxH)
  else t = string.format(L["será en menos de %.1f h"], i.maxH) end
  return capital and (t:sub(1, 1):upper() .. t:sub(2)) or t
end

-- Lo que dice cada publicación: con aviso (warned) o aceptada sin él, con una duración de h horas
function ns.NoteAHUpdate(h, warned)
  local now, u = time(), ns.db.ahUpdate
  local stamp = now + h * 3600
  if warned then
    -- si lo anterior se contradice con este aviso (una más larga se aceptó sin él), manda el aviso nuevo
    if not u or (u.lo and u.lo >= stamp) then u = {} end
    u.hi = u.hi and math.min(u.hi, stamp) or stamp
    local sec = ns.SecondsUntilWeeklyReset()
    if sec then u.reset = now + sec end
    ns.db.ahUpdate = u
  elseif u and u.hi and stamp < u.hi then
    u.lo = math.max(u.lo or 0, stamp)
  end
end

-- Depósito estimado (solo si el cliente no lo calcula): % del precio de venta al vendedor por duración.
-- Forever (facción): 5% 2 h, 20% 8 h, 60% 24 h; la neutral, 5 veces más. Retail: 15% por cada 12 h.
-- Se devuelve al vender; se pierde si caduca o la cancelas. Mínimo 1 cobre.
function ns.DepositRate(idx)
  local h = ns.DurationHours(idx)
  local rate = ns.isForever and 0.025 * h or 0.15 * h / 12
  if ns.isForever and ns.IsNeutral and ns.IsNeutral() then rate = rate * 5 end
  return rate
end

-- Medido en 10 publicaciones reales de Forever (05/12/2026): el juego cobra exactamente
-- floor(precio NPC x cantidad x 5% / 20% / 60%) en 2 h / 8 h / 24 h. (+1e-6: que 0.025*24 en coma flotante no
-- deje un depósito entero 1 cobre por debajo)
function ns.EstimateDeposit(itemID, idx, qty)
  local vp = ns.VendorPrice and ns.VendorPrice(itemID) or 0
  return math.max(1, math.floor(vp * (qty or 1) * ns.DepositRate(idx) + 1e-6))
end

-- ¿Admite el juego precios con cobres? Lo dice el propio cliente (C_AuctionHouse.SupportsCopperValues; la
-- ventana de Blizzard esconde la casilla de cobre si no). Si no, todo precio va en platas enteras: la ventana
-- de Blizzard redondea hacia arriba a la plata (AuctionHouseUtil.SanitizeAuctionHousePrice).
function ns.CopperOK()
  local f = C_AuctionHouse and C_AuctionHouse.SupportsCopperValues
  if f then
    local ok, v = pcall(f)
    if ok and type(v) == "boolean" then return v end
  end
  return true
end

-- Paso mínimo de precio: 1 cobre, o 1 plata si el juego no admite cobres
function ns.PriceStep() return ns.CopperOK() and 1 or 100 end

-- Rebaja frente al siguiente vendedor: la de Ajustes en lo caro, un 2% en lo barato
-- (bajar 1 plata un objeto de 30 cobres sería regalarlo). Nunca menos que el paso mínimo de precio.
function ns.Undercut(p)
  local step = ns.PriceStep()
  local u = math.max(step, (ns.settings and ns.settings.undercut) or 100)
  return math.max(step, math.min(u, math.floor((p or 0) * 0.02)))
end

-- Precio limpio, HACIA ABAJO (para no pasarse de un precio: rebajas, referencias):
-- a la plata desde 1 oro; por debajo, exacto al cobre. Si el juego no admite cobres, siempre a la plata.
function ns.RoundPrice(p)
  p = math.floor((p or 0) + 0.5)
  if not ns.CopperOK() then return math.max(100, math.floor(p / 100) * 100) end
  if p >= 10000 then return math.floor(p / 100) * 100 end
  return math.max(1, p)
end

-- Lo mismo HACIA ARRIBA (para suelos: no quedar ni un cobre por debajo de lo que te costó o paga el NPC)
function ns.RoundPriceUp(p)
  p = math.ceil((p or 0) - 1e-6)
  if not ns.CopperOK() or p >= 10000 then return math.max(100, math.ceil(p / 100) * 100) end
  return math.max(1, p)
end

-- Precio escrito a mano: exacto al cobre; si el juego no admite cobres, a la plata hacia arriba
-- (lo mismo que haría la ventana de Blizzard)
function ns.SanitizePrice(p)
  if not p or p <= 0 then return nil end
  if not ns.CopperOK() then return math.max(100, math.ceil(p / 100) * 100) end
  return math.max(1, math.floor(p + 0.5))
end

------------------------------------------------------------------------
-- Perfiles de riesgo (Ajustes). Cada uno fija de golpe los ajustes que deciden qué es un chollo,
-- cuánto comprar y a qué precio vender. Cambiar uno de esos ajustes a mano pasa a "Personalizado".
-- profitPct: beneficio mínimo automático por chollo = este % de tu oro (entre 5 plata y 10 oro).
------------------------------------------------------------------------
ns.PROFILES = {
  { id = "prudente", name = L["Prudente"], profitPct = 0.015,
    desc = L["Solo chollos muy claros de cosas que se venden a diario. Poco oro por objeto. Ganas menos, casi nunca pierdes."],
    v = { dealMaxPct = 0.55, minMargin = 0.30, minDays = 5, liquidityDays = 3, maxShare = 0.15, maxDrop = 0.15,
          maxDisp = 0.35, minConfLevel = 3, includeGear = false, allowNoHistory = false, craftMargin = 0.25,
          sellFloorPct = 0.90, sellHorizon = 2 } },
  { id = "normal", name = L["Normal"], profitPct = 0.015,
    desc = L["Buen descuento sobre lo que se vende de verdad, sin meter más de 1/4 de tu oro en un objeto. Recomendado."],
    v = { dealMaxPct = 0.65, minMargin = 0.20, minDays = 3, liquidityDays = 5, maxShare = 0.25, maxDrop = 0.25,
          maxDisp = 0.60, minConfLevel = 2, includeGear = true, allowNoHistory = false, craftMargin = 0.15,
          sellFloorPct = 0.80, sellHorizon = 3 } },
  { id = "arriesgado", name = L["Arriesgado"], profitPct = 0.01,
    desc = L["Más chollos y más oro por objeto, aunque tarden en venderse o haya poco historial. Más beneficio, más riesgo."],
    v = { dealMaxPct = 0.75, minMargin = 0.15, minDays = 2, liquidityDays = 10, maxShare = 0.40, maxDrop = 0.40,
          maxDisp = 1.00, minConfLevel = 1, includeGear = true, allowNoHistory = true, craftMargin = 0.10,
          sellFloorPct = 0.70, sellHorizon = 5 } },
}
ns.PROFILE_KEYS = {}
for k in pairs(ns.PROFILES[2].v) do ns.PROFILE_KEYS[k] = true end

function ns.Profile(id)
  id = id or (ns.settings and ns.settings.profile)
  for _, p in ipairs(ns.PROFILES) do if p.id == id then return p end end
  return nil
end

function ns.ApplyProfile(id)
  local p = ns.Profile(id)
  if not p then return end
  for k, v in pairs(p.v) do ns.settings[k] = v end
  ns.settings.profile = p.id
end

-- ¿Coinciden los ajustes con algún perfil? (si no: "custom")
function ns.DetectProfile(settings)
  settings = settings or ns.settings
  for _, p in ipairs(ns.PROFILES) do
    local same = true
    for k, v in pairs(p.v) do
      local cur = settings[k]
      if type(v) == "number" then
        if type(cur) ~= "number" or math.abs(cur - v) > 1e-6 then same = false break end
      elseif cur ~= v then same = false break end
    end
    if same then return p.id end
  end
  return "custom"
end

-- Bolsas del personaje: 0 (mochila) hasta la última equipada. Retail: 5 (con la de componentes); clásico: 4.
function ns.LastBag()
  return tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or tonumber(NUM_BAG_SLOTS) or 4
end

-- Oro disponible del personaje (para ajustar las compras a lo que de verdad puedes pagar)
function ns.Liquid()
  return (GetMoney and GetMoney()) or 0
end

local function Clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- Beneficio mínimo por chollo: el de Ajustes, o automático según tu oro
function ns.MinProfit()
  local v = ns.settings.minProfit or 0
  if v > 0 then return v end
  local p = ns.Profile() or ns.Profile("normal")
  return math.floor(Clamp(math.max(ns.Liquid(), 10000) * p.profitPct, 500, 100000))
end

function ns.MinVendorProfit()
  local v = ns.settings.minVendorProfit or 0
  if v > 0 then return v end
  return math.floor(Clamp(ns.Liquid() * 0.004, 200, 10000))
end

-- Lo máximo que se mete en UN objeto: un % de tu oro (y el tope por compra si lo pusiste).
-- Nunca menos de 50 plata para que con poco oro también salgan cosas.
function ns.DealBudget()
  local b = ns.Liquid() * (ns.settings.maxShare or 0.25)
  local cap = ns.settings.maxBuyPrice or 0
  b = math.max(b, 5000)
  return cap > 0 and math.min(b, cap) or b -- tu tope manda siempre, también por debajo de 50 plata
end

------------------------------------------------------------------------
-- Utilidades
------------------------------------------------------------------------
function ns.Print(...)
  -- durante el informe, los diagnósticos se recogen en vez de salir por el chat
  if ns.printSink then
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local text = table.concat(parts, " ")
    ns.printSink[#ns.printSink + 1] = ns.LogClean and ns.LogClean(text) or text
    return
  end
  print("|cff6cc4ffDealScout:|r", ...)
  if ns.Log then pcall(ns.Log, "chat", ...) end
end

-- Estadísticas anónimas: nunca pueden romper nada (y no hacen nada si el jugador no las activó)
function ns.Track(method, ...)
  local T = ns.Telemetry
  if T and T[method] and T.Enabled and T:Enabled() then pcall(T[method], T, ...) end
end

function ns.Money(copper)
  if not copper then return "|cff93a3b6-|r" end
  copper = math.floor(copper + 0.5)
  if copper < 0 then return "-" .. GetMoneyString(-copper, true) end
  return GetMoneyString(copper, true)
end

-- Acepta "12g 34s 5c", "12o 34p 5c" (oro/plata/cobre) o "12.5" (oro)
function ns.ParseMoney(text)
  if not text then return nil end
  text = text:lower():gsub("%s+", "")
  if text == "" then return nil end
  local plain = tonumber((text:gsub(",", ".")))
  if plain then return math.floor(plain * 10000 + 0.5) end
  local total, found = 0, false
  for num, unit in text:gmatch("([%d%.]+)([gospc])") do
    local n = tonumber(num)
    if n then
      found = true
      if unit == "g" or unit == "o" then total = total + n * 10000
      elseif unit == "s" or unit == "p" then total = total + n * 100
      else total = total + n end
    end
  end
  return found and math.floor(total + 0.5) or nil
end

function ns.Today()
  return math.floor(time() / 86400)
end

-- Clave de precio: itemID, o "p:<especie>" para mascotas de duelo
-- Sufijo aleatorio de un enlace (item:id:enchant:gem1:gem2:gem3:gem4:SUFIJO:...)
function ns.SuffixFromLink(link)
  local fields = link and link:match("item:([%-%d:]+)")
  if not fields then return nil end
  local i = 0
  for part in (fields .. ":"):gmatch("([^:]*):") do
    i = i + 1
    if i == 8 then
      local n = tonumber(part)
      return (n and n ~= 0) and n or nil
    end
  end
end

-- Nivel de objeto del equipo. Solo en retail, donde el mismo objeto existe con varios niveles
-- (en Forever cada objeto tiene un nivel fijo y no hace falta separarlos).
function ns.GearLevel(itemID, link)
  if ns.isForever or not link or not (C_Item and C_Item.GetDetailedItemLevelInfo) then return nil end
  if not ns.IsGear(itemID) then return nil end
  local ok, ilvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
  if ok and type(ilvl) == "number" and ilvl > 0 then return math.floor(ilvl) end
end

-- Devuelve clave, especie de mascota, sufijo, nivel de objeto
-- Formato: "id", "id:sufijo", "id@nivel", "id:sufijo@nivel" o "p:especie"
function ns.KeyFor(itemID, link)
  if link then
    local species = link:match("battlepet:(%d+)")
    if species then return "p:" .. species, tonumber(species), nil, nil end
    local suffix = ns.SuffixFromLink(link)
    local ilvl = ns.GearLevel(itemID, link)
    local key = tostring(itemID)
    if suffix then key = key .. ":" .. suffix end
    if ilvl then key = key .. "@" .. ilvl end
    return key, nil, suffix, ilvl
  end
  return tostring(itemID), nil, nil, nil
end

-- Devuelve clave, itemID, especie, sufijo, nivel de objeto
function ns.KeyFromLink(link)
  if not link then return nil end
  local species = link:match("battlepet:(%d+)")
  if species then return "p:" .. species, 82800, tonumber(species), nil, nil end
  local id = tonumber(link:match("item:(%d+)"))
  if id then
    local key, _, suffix, ilvl = ns.KeyFor(id, link)
    return key, id, nil, suffix, ilvl
  end
end

function ns.IsGear(itemID)
  local classID = select(6, C_Item.GetItemInfoInstant(itemID))
  return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- Precio al que te compra un objeto cualquier vendedor (NPC). nil si no se sabe o no se vende.
function ns.VendorPrice(itemID)
  if not itemID or not ns.db then return nil end
  local cached = ns.db.sellPrice[itemID]
  if cached ~= nil then return cached > 0 and cached or nil end
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local r = { pcall(C_Item.GetItemInfo, itemID) }
  -- r[1] = ok, r[2] = nombre ... r[12] = precio de venta (11.º valor de GetItemInfo)
  if not r[1] or not r[2] then return nil end -- aún no cargado: se sabrá más adelante
  local price = tonumber(r[12]) or 0
  ns.db.sellPrice[itemID] = price
  return price > 0 and price or nil
end

-- Nombres de objetos: caché guardada + carga asíncrona (el juego no siempre tiene el objeto en memoria)
local pendingNames, refreshQueued = {}, false
local function QueueRefresh()
  if refreshQueued then return end
  refreshQueued = true
  C_Timer.After(0.5, function()
    refreshQueued = false
    if ns.UI and ns.UI.RefreshAll then ns.UI:RefreshAll() end
  end)
end

function ns.RememberName(itemID, name)
  if itemID and name and name ~= "" and ns.db then
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    ns.db.names[itemID] = name
  end
end

-- Nombre sin colores ni iconos (en retail el enlace lleva dentro el icono de calidad, |A...|a)
function ns.CleanName(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", ""):gsub("|T.-|t", "")
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  return name ~= "" and name or nil
end

function ns.LinkName(link)
  return type(link) == "string" and ns.CleanName(link:match("|h%[(.-)%]|h")) or nil
end

-- Nombre de verdad o nil (ItemName devuelve "cargando..." si el juego aún no lo tiene: no sirve para buscar)
function ns.KnownName(itemID)
  if not itemID then return nil end
  local name = C_Item.GetItemNameByID(itemID)
  if not name and ns.db then name = ns.db.names[itemID] end
  if not name and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  return ns.CleanName(name)
end

function ns.ItemName(itemID, fallback)
  if fallback and fallback ~= "" then return fallback end
  if not itemID then return "?" end
  local name = C_Item.GetItemNameByID(itemID)
  if name then
    if ns.db and ns.db.names[itemID] ~= name then ns.db.names[itemID] = name end
    return name
  end
  local cached = ns.db and ns.db.names[itemID]
  if not pendingNames[itemID] then
    pendingNames[itemID] = true
    if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  end
  return cached or (L["|cff93a3b6cargando "] .. itemID .. "...|r")
end

local function OnItemLoaded(itemID)
  if itemID and pendingNames[itemID] then
    pendingNames[itemID] = nil
    ns.RememberName(itemID, C_Item.GetItemNameByID(itemID))
    QueueRefresh()
  end
end
ns.OnItemLoaded = OnItemLoaded

function ns.Alert()
  if ns.settings.alertSound then
    PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master")
  end
end

-- Ejecuta funciones largas repartidas en varios frames (coroutines en paralelo)
local runner = CreateFrame("Frame")
local tasks = {}
local sliceStart = 0
local SLICE_MS = 12 -- tiempo máximo de trabajo por fotograma (para no congelar el juego)
local function Now() return debugprofilestop and debugprofilestop() or 0 end

-- ¿Toca ceder el control? (solo dentro de una tarea en segundo plano)
function ns.ShouldYield()
  local co, main = coroutine.running()
  if not co or main then return false end
  return debugprofilestop ~= nil and (Now() - sliceStart) > SLICE_MS
end

local function Step()
  for i = #tasks, 1, -1 do
    local t = tasks[i]
    if t.cancelled then
      table.remove(tasks, i)
    else
      sliceStart = Now()
      local ok, err = coroutine.resume(t.co)
      if not ok then
        table.remove(tasks, i)
        -- nunca dejar una tarea "colgada": se avisa a quien la lanzó
        if ns.LogError and not tostring(err):find("DEALSCOUT_ABORT", 1, true) then
          local stack = debugstack and select(2, pcall(debugstack, t.co, 1, 10, 0))
          pcall(ns.LogError, "tarea", err, type(stack) == "string" and stack or nil)
        end
        if t.fail then pcall(t.fail, err) else geterrorhandler()(err) end
      elseif coroutine.status(t.co) == "dead" then
        table.remove(tasks, i)
        if t.done then t.done() end
      end
    end
  end
  if #tasks == 0 then runner:SetScript("OnUpdate", nil) end
end

-- Devuelve la tarea (se puede cancelar con task.cancelled = true)
function ns.RunAsync(fn, onDone, onError)
  local task = { co = coroutine.create(fn), done = onDone, fail = onError }
  table.insert(tasks, task)
  runner:SetScript("OnUpdate", Step)
  return task
end

------------------------------------------------------------------------
-- Eventos
------------------------------------------------------------------------
local handlers = {}
function ns.On(event, fn)
  if not handlers[event] then
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
      return
    end
    -- Algunos eventos no existen en todas las versiones del juego
    if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if list then
    -- un fallo en un módulo no impide que los demás reciban el evento
    local errs
    for i = 1, #list do
      local ok, err = pcall(list[i], ...)
      if not ok then
        if ns.LogError then pcall(ns.LogError, event, err) end
        errs = errs or {}
        errs[#errs + 1] = err
      end
    end
    if errs then for _, err in ipairs(errs) do geterrorhandler()(err) end end
  end
end)

ns.modules = {}
function ns.Module(name)
  local m = {}
  ns[name] = m
  table.insert(ns.modules, m)
  return m
end

------------------------------------------------------------------------
-- Base de datos
------------------------------------------------------------------------
local function InitDB()
  -- Antes se llamaba Choyos: si se ha copiado su archivo de SavedVariables como DealScout.lua, se recuperan sus datos
  if DealScoutDB == nil and type(ChoyosDB) == "table" then DealScoutDB = ChoyosDB end
  ChoyosDB = nil
  local fresh = DealScoutDB == nil
  DealScoutDB = DealScoutDB or {}
  local db = DealScoutDB
  db.settings = db.settings or {}
  for k, v in pairs(ns.defaults) do
    if db.settings[k] == nil then db.settings[k] = v end
  end
  -- Ajustes de seguridad nuevos para quien ya tenía el addon (v1.5)
  if (db.settingsVersion or 1) < 2 then
    if not fresh then
      if db.settings.minDays and db.settings.minDays < 3 then db.settings.minDays = 3 end
      ns.safetyUpgrade = true
    end
    db.settingsVersion = 2
  end
  -- v1.13: perfiles y beneficio mínimo automático según tu oro. Los valores de fábrica antiguos
  -- (5 oro de beneficio mínimo, 50 plata de vendedor, 7 días) estaban pensados para retail.
  if db.settingsVersion < 3 then
    local st = db.settings
    if st.minProfit == 50000 then st.minProfit = 0 end
    if st.minVendorProfit == 5000 then st.minVendorProfit = 0 end
    if st.liquidityDays == 7 then st.liquidityDays = 5 end
    st.profile = ns.DetectProfile(st)
    if not fresh then ns.profileUpgrade = st.profile end
    db.settingsVersion = 3
  end
  -- v1.14: la duración pasa a elegirse sola para cada objeto. En Forever los nombres antiguos estaban mal
  -- (decía 24h y eran 8h; decía 48h y eran 24h).
  if db.settingsVersion < 4 then
    if not fresh and (db.settings.postDuration or 2) ~= 0 then ns.durationUpgrade = true end
    db.settings.postDuration = 0
    db.settingsVersion = 4
  end
  -- v1.15: se publica como la ventana de Blizzard 1.60.1 (objetos al precio por unidad). Lo aprendido como
  -- "total" se vuelve a comprobar en la próxima publicación de varias unidades.
  if db.settingsVersion < 5 then
    if not fresh then ns.postUpgrade = true end
    db.settingsVersion = 5
  end
  -- v1.17: el tope de venta de fábrica pasa de 300% a 250% del mercado. Por encima de 2,5 veces lo normal solo
  -- compran bots (y DealScout ya no cuenta esos precios para nada). Quien lo cambió a mano conserva su valor.
  if db.settingsVersion < 6 then
    if db.settings.sellMaxPct and math.abs(db.settings.sellMaxPct - 3.0) < 1e-6 then db.settings.sellMaxPct = 2.5 end
    db.settingsVersion = 6
  end
  db.watchlist = db.watchlist or {}
  db.names = db.names or {}
  -- Precios de venta a vendedor (NPC): se renuevan en cada versión del juego (los parches los cambian)
  local build = select(2, GetBuildInfo()) or "?"
  if db.sellPriceBuild ~= build then db.sellPrice, db.sellPriceBuild = {}, build end
  db.sellPrice = db.sellPrice or {}
  db.ignoreSell = db.ignoreSell or {}
  db.realms = db.realms or {}
  -- Ámbito = reino + facción (en Forever cada facción tiene su propia casa de subastas)
  local realm = GetRealmName() or "?"
  local faction = UnitFactionGroup("player") or "Neutral"
  local scope = realm .. "-" .. faction
  if db.realms[realm] and db.realms[realm].prices and not db.realms[scope] then
    db.realms[scope], db.realms[realm] = db.realms[realm], nil -- migrar datos antiguos
  end
  local r = db.realms[scope] or {}
  db.realms[scope] = r
  r.prices = r.prices or {}
  r.pricesNeutral = r.pricesNeutral or {}
  db.lastFullScan = db.lastFullScan or r.lastFullScan or 0 -- el límite de 15 min es por cuenta
  r.ledger = r.ledger or {}
  r.ledger.buys = r.ledger.buys or {}
  r.ledger.sales = r.ledger.sales or {}
  r.ledger.posts = r.ledger.posts or {}
  r.ledger.seen = r.ledger.seen or {}

  ns.db = db
  ns.settings = db.settings
  ns.realm = r
  ns.scope = scope
  ns.faction = faction
end

------------------------------------------------------------------------
-- Casa de subastas neutral (Forever): otra base de precios y 15% de comisión
------------------------------------------------------------------------
ns.ahNeutral = false
-- Tanaris (Gadgetzan), Vega de Tuercespina (Bahía del Botín), Cuna del Invierno (Vista Eterna)
local NEUTRAL_MAPS = { [1446] = true, [1434] = true, [1452] = true, [71] = true, [210] = true, [224] = true, [83] = true }

function ns.DetectNeutralAH()
  if ns.forceNeutral ~= nil then return ns.forceNeutral end
  if not C_Map or not C_Map.GetBestMapForUnit then return false end
  local id = C_Map.GetBestMapForUnit("player")
  for _ = 1, 6 do
    if not id or id == 0 then break end
    if NEUTRAL_MAPS[id] then return true end
    local info = C_Map.GetMapInfo(id)
    id = info and info.parentMapID
  end
  return false
end

-- Casa neutral o de facción: la del escaneo en curso si lo hay (aunque cierres la subasta a mitad)
function ns.IsNeutral()
  local sc = ns.Scanner
  if sc and (sc.fullScanning or sc.quickScanning) and sc.scanNeutral ~= nil then return sc.scanNeutral end
  return ns.ahNeutral
end

function ns.Cut()
  return ns.IsNeutral() and ns.settings.neutralCut or ns.settings.ahCut
end

-- Lo que te llega de una venta. Medido en 62 facturas reales de Forever: comisión = floor(5% del importe de
-- cada factura), así que por debajo de 20 cobres no se cobra comisión. Un objeto se vende de uno en uno (una
-- factura por unidad): se calcula exacto al cobre. Un material puede venderse en una compra de varias unidades
-- (una factura por todas): se toma el caso prudente, el 5% sin redondear (como mucho 1 cobre menos por factura).
function ns.NetSale(p, single)
  local cut = ns.Cut()
  if single then return p - math.floor(p * cut + 1e-9) end
  return p * (1 - cut)
end

-- Precio mínimo para que te llegue al menos "net" por unidad (el inverso de ns.NetSale)
function ns.PriceForNet(net, single)
  local cut = ns.Cut()
  if not single or net <= 0 then return net / (1 - cut) end
  local p = math.max(1, math.ceil(net / (1 - cut) - 1e-9))
  while p > 1 and ns.NetSale(p - 1, true) >= net do p = p - 1 end
  return p
end

-- Tabla de precios de la casa de subastas actual
function ns.Prices()
  return ns.IsNeutral() and ns.realm.pricesNeutral or ns.realm.prices
end

function ns.AHLabel()
  local name = ns.ahNeutral and L["Neutral"] or (ns.faction == "Alliance" and L["Alianza"] or ns.faction == "Horde" and L["Horda"] or ns.faction)
  return string.format(L["%s (%d%% comisión)"], name, math.floor(ns.Cut() * 100 + 0.5))
end

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  InitDB()
  for _, m in ipairs(ns.modules) do
    if m.OnInit then m:OnInit() end
  end
  if ns.safetyUpgrade then
    ns.Print(L["Lógica de compra más prudente activada: muro de precios, precio real de venta, margen mínimo 20%,"] ..
      L[" 3 días de historial y aprendizaje de tus pérdidas. Puedes ajustarlo en Ajustes."])
  end
  if ns.profileUpgrade or ns.velReset then
    local p = ns.Profile(ns.profileUpgrade)
    ns.Print("v" .. tostring(ns.version or "") .. L[": compras ajustadas a tu oro y ventas medidas de verdad."] ..
      (ns.velReset and L[" Las ventas/día antiguas contaban lo que caducaba y se han descartado: se vuelven a medir"] ..
        L[" en cada escaneo (haz 2 escaneos completos separados 15-30 min para que empiece a saberlo)."] or "") ..
      L[" Perfil: "] .. (p and p.name or L["Personalizado"]) .. L[" (Ajustes)."])
  end
  if ns.durationUpgrade then
    ns.Print(L["Vender: la duración de cada subasta ahora se elige sola ("] ..
      (ns.isForever and L["2h, 8h o 24h: en Forever no hay 48h"] or "12h, 24h o 48h") ..
      L[") según lo que se vende y el depósito. Puedes fijarla con el botón Duración. Y ya puedes poner el precio en oro, plata y cobre."])
  end
  if ns.postUpgrade then
    ns.Print("v" .. tostring(ns.version or "") .. L[": DealScout publica igual que la ventana de Blizzard (objetos de"] ..
      L[" varias unidades al precio por unidad, confirmación cuando el juego la pide) y los chollos descuentan el"] ..
      L[" depósito que se pierde si la reventa tarda."])
  end
end)

ns.ahOpen = false
ns.On("AUCTION_HOUSE_SHOW", function()
  ns.ahOpen = true
  local neutral = ns.DetectNeutralAH()
  if neutral ~= ns.ahNeutral and ns.Scanner then
    wipe(ns.Scanner.deals)
    ns.Scanner.restored = nil -- al cambiar de casa, recuperar los chollos guardados de la otra
  end
  ns.ahNeutral = neutral
  if ns.UI then ns.UI:OnAHShow() end
  ns.Scanner:AutoScan()
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
  ns.ahOpen = false
  ns.ahNeutral = false -- fuera de la casa de subastas, el tooltip usa los precios de tu facción
  if ns.Scanner then ns.Scanner:Reset() end
  if ns.UI then ns.UI:OnAHHide() end
end)

------------------------------------------------------------------------
-- Tooltip: valor de mercado en cualquier objeto
------------------------------------------------------------------------
local function AddTooltipInfo(tooltip, data)
  if not ns.PriceDB or not tooltip or not tooltip.AddDoubleLine then return end
  local link
  if tooltip.GetItem then link = select(2, tooltip:GetItem()) end
  local key = link and ns.KeyFromLink(link) or (data and data.id and tostring(data.id))
  if not key then return end
  local st = ns.PriceDB:GetStats(key)
  -- equipo: a cuánto se pueden vender hoy las piezas de su nivel y sus estadísticas (Gear.lua)
  local gear = link and ns.Gear and ns.Gear:Describe(tonumber(link:match("item:(%d+)")), link)
  local q = gear and gear.quote
  if not st or not st.mv then
    if q then
      tooltip:AddDoubleLine(string.format(L["|cff6cc4ffDealScout|r por nivel y estadísticas (%d piezas)"], q.n), ns.Money(q.sell), 1, 1, 1, 1, 1, 1)
    end
    return
  end
  tooltip:AddDoubleLine(L["|cff6cc4ffDealScout|r mercado"], ns.Money(st.mv), 1, 1, 1, 1, 1, 1)
  if q then
    tooltip:AddDoubleLine(string.format(L["  por nivel y estadísticas (%d piezas)"], q.n), ns.Money(q.sell), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if st.min then
    tooltip:AddDoubleLine(st.minShared and L["  mínimo último escaneo (de otro jugador)"] or L["  mínimo último escaneo"],
      ns.Money(st.min), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if st.vel then
    tooltip:AddDoubleLine(st.velShared and L["  ventas medidas (por otros jugadores)"] or L["  ventas medidas"], (st.vel < 1 and st.vel > 0) and string.format(L["%.1f /día"], st.vel)
      or string.format(L["%d /día"], math.floor(st.vel + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if st.trend then
    tooltip:AddDoubleLine(L["  tendencia"], string.format("%+d%%", math.floor(st.trend * 100 + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  tooltip:AddDoubleLine(L["  días de datos"], tostring(st.days), 0.8, 0.8, 0.8, 1, 1, 1)
  if (st.shared or 0) > 0 then
    tooltip:AddDoubleLine(L["  precios de otros jugadores"], (st.ownDays or 0) == 0 and
      string.format(L["%d días (ninguno tuyo)"], st.shared) or string.format(L["%d días"], st.shared), 0.8, 0.8, 0.8, 0.6, 0.8, 1)
  end
  -- Bajada trampa activa: se ve también al vender con Auctionator o con la ventana de Blizzard
  local tp = ns.Trap and ns.settings.antiTrap ~= false and ns.Trap:Active(key)
  if tp then
    tooltip:AddLine(string.format(L["  %s%s: %s (lo normal es %s). No la sigas."],
      tp.lv == 2 and L["BAJADA TRAMPA"] or L["bajada sospechosa"], tp.o and (L[" de "] .. tp.o) or "",
      ns.Money(tp.top), ns.Money(tp.n)), 0.75, 0.5, 1)
  end
  tooltip:AddLine(L["  clic derecho en listas de DealScout / Alt+clic: análisis completo"], 0.5, 0.7, 1)
end

if TooltipDataProcessor and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    pcall(AddTooltipInfo, tooltip, data)
  end)
elseif GameTooltip and GameTooltip.HookScript then
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    pcall(tt.HookScript, tt, "OnTooltipSetItem", function(tooltip) pcall(AddTooltipInfo, tooltip, nil) end)
  end
end

------------------------------------------------------------------------
-- Comandos
------------------------------------------------------------------------
SLASH_DEALSCOUT1 = "/dealscout"
SLASH_DEALSCOUT2 = "/ds"
SlashCmdList.DEALSCOUT = function(msg)
  msg = (msg or ""):trim()
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  -- Comandos en inglés; los nombres españoles de versiones anteriores siguen valiendo como alias
  local ALIAS = { escanear = "scan", datos = "stats", estadisticas = "stats", ["estadísticas"] = "stats",
    informe = "report", log = "report", logs = "report", vigilar = "watch", valor = "value", piel = "skin",
    estilo = "skin", trampas = "traps", trampa = "traps", compartir = "share", sync = "share",
    recetas = "recipes", patrimonio = "wealth", centrar = "center", mercado = "market", buscar = "market", search = "market", minimapa = "minimap", ayuda = "help" }
  cmd = ALIAS[cmd] or cmd
  if cmd == "" then
    ns.UI:Toggle()
  elseif cmd == "scan" then
    local r = rest:lower()
    if r == "stop" or r == "reset" or r == "parar" then
      ns.Scanner:Abort(L["parado por ti"])
    else
      ns.Scanner:StartFullScan(r == "force")
    end
  elseif cmd == "diag" then
    ns.Scanner:Diagnose()
  elseif cmd == "stats" then
    ns.Telemetry:Command(rest)
  elseif cmd == "report" then
    local r = rest:lower()
    if r == "clear" or r == "borrar" then ns.Report:Clear() else ns.Report:Show() end
  elseif cmd == "watch" then
    -- /dealscout watch [enlace] 12g
    local link = rest:match("|H.-|h.-|h")
    local item, priceText = link, nil
    if link then priceText = rest:gsub("|c.-|H.-|h.-|h|r", "")
    else item, priceText = rest:match("^(%d+)%s*(.-)$") end -- por número: el ID no es el precio
    ns.Scanner:AddWatch(item or rest, ns.ParseMoney(priceText))
  elseif cmd == "neutral" then
    -- Forzar el tipo de casa de subastas si la detección automática falla
    if rest == "on" then ns.forceNeutral = true elseif rest == "off" then ns.forceNeutral = false else ns.forceNeutral = nil end
    if ns.ahOpen then ns.ahNeutral = ns.DetectNeutralAH() end
    ns.Print(L["Casa de subastas:"], ns.AHLabel(), ns.forceNeutral == nil and L["(automático)"] or L["(forzado)"])
  elseif cmd == "skin" then
    ns.settings.skinAH = not ns.settings.skinAH
    if ns.settings.skinAH then
      ns.Print(L["Estilo de DealScout en la casa de subastas: ACTIVADO."])
      if ns.ahOpen then ns.Skin:Apply() end
    else
      ns.Print(L["Estilo de DealScout en la casa de subastas: DESACTIVADO (escribe /reload para volver al de Blizzard)."])
    end
  elseif cmd == "traps" then
    ns.Trap:Command(rest)
  elseif cmd == "share" then
    ns.Sync:Command(rest)
  elseif cmd == "recipes" then
    ns.Crafting:Diagnose()
  elseif cmd == "wealth" then
    ns.UI:Build()
    ns.UI.frame:Show()
    ns.UI:ShowTab("wealth")
  elseif cmd == "market" then
    ns.UI:OpenMarket(ns.LinkName(rest) or rest)
  elseif cmd == "center" then
    -- la ventana vuelve al centro (y otra vez junto a la casa de subastas al abrirla)
    ns.db.framePos = nil
    if ns.UI.frame then ns.UI.frame:ClearAllPoints() ns.UI.frame:SetPoint("CENTER") end
    ns.Print(L["Ventana de DealScout en el centro. Al abrir la casa de subastas volverá a ponerse a su lado."])
  elseif cmd == "minimap" then
    ns.settings.showMinimap = not ns.settings.showMinimap
    ns.UI:UpdateMinimapButton()
    ns.Print(L["Botón del minimapa:"], ns.settings.showMinimap and L["visible"] or L["oculto"])
  elseif cmd == "value" then
    local key = ns.KeyFromLink(rest)
    local mv, days = ns.PriceDB:GetMarketValue(key or "")
    ns.Print(rest, L["mercado:"], ns.Money(mv), L["días:"], days or 0)
  else
    ns.Print(L["Comandos:"])
    ns.Print(L["/dealscout - abrir/cerrar ventana"])
    ns.Print(L["/dealscout scan [force] - escaneo completo de TODO el mercado"])
    ns.Print(L["/dealscout scan stop - desatascar un escaneo que se ha quedado pillado"])
    ns.Print(L["/dealscout diag - estado del escaneo y último error"])
    ns.Print(L["/dealscout report [clear] - informe completo para copiar (y enviar si algo falla)"])
    ns.Print(L["/dealscout watch [enlace] [precio] - añadir a la lista de vigilancia"])
    ns.Print(L["/dealscout value [enlace] - valor de mercado de un objeto"])
    ns.Print(L["/dealscout neutral on|off|auto - forzar casa neutral (15%) o de facción (5%)"])
    ns.Print(L["/dealscout market [nombre] - buscar en el mercado sin ir a la casa de subastas"])
    ns.Print(L["/dealscout wealth - tu riqueza total y su evolución"])
    ns.Print(L["/dealscout recipes - diagnóstico de tus recetas (por qué falta alguna)"])
    ns.Print(L["/dealscout traps [on|off|buy on|off|forget] - bajadas de precio trampa activas y quién las hace"])
    ns.Print(L["/dealscout share [on|off|realm on|off|guild on|off|request|block Nombre|unblock Nombre] - escaneos compartidos con otros jugadores"])
    ns.Print(L["/dealscout stats [on|off|show|clear] - estadísticas anónimas (desactivadas por defecto)"])
    ns.Print(L["/dealscout skin - activar/desactivar el estilo de DealScout en la casa de subastas"])
    ns.Print(L["/dealscout minimap - mostrar/ocultar el botón del minimapa"])
    ns.Print(L["/dealscout center - devolver la ventana de DealScout al centro"])
  end
end

-- Nombres que el juego termina de cargar
ns.On("GET_ITEM_INFO_RECEIVED", function(itemID, ok) if ok ~= false then ns.OnItemLoaded(itemID) end end)
ns.On("ITEM_DATA_LOAD_RESULT", function(itemID, ok) if ok then ns.OnItemLoaded(itemID) end end)

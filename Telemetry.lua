-- DealScout: estadísticas anónimas (OPCIONALES, desactivadas por defecto)
--
-- El addon NO envía nada: WoW no deja a los addons conectarse a internet. Solo deja eventos
-- estructurados en DealScoutDB.telemetry, que el juego escribe en SavedVariables/DealScout.lua al salir
-- o al hacer /reload. Una app aparte (DealScout Companion), si el jugador la instala, lee esa parte
-- y la sube. Formato documentado en docs/TELEMETRIA.md.
--
-- Nunca se guardan aquí nombres de personaje, de cuenta ni de objetos: solo IDs numéricos,
-- precios, códigos de resultado y la versión del juego/addon. El reino y la facción sí
-- (hacen falta para comparar mercados).
local ADDON, ns = ...
local L = ns.L
local T = ns.Module("Telemetry")

T.SCHEMA = 1           -- formato de los eventos (súbelo si cambias campos)
T.CONSENT_VERSION = 1  -- versión de lo que el jugador aceptó (súbelo si cambia lo que se recoge)
local MAX_EVENTS = 2000
local KEEP_REPORTED = 90 * 86400

------------------------------------------------------------------------
-- Base de datos
------------------------------------------------------------------------
local function DB() return DealScoutDB and DealScoutDB.telemetry end

local function NewId()
  local p = {}
  for i = 1, 8 do p[i] = string.format("%04x", math.random(0, 65535)) end
  return table.concat(p)
end

function T:OnInit()
  local db = DealScoutDB
  db.telemetry = db.telemetry or {}
  local d = db.telemetry
  d.schema = T.SCHEMA
  d.installId = d.installId or NewId()
  d.seq = d.seq or 0
  d.dropped = d.dropped or 0
  d.events = d.events or {}
  d.reported = d.reported or {}
  -- si cambió lo que se recoge, hay que volver a pedir permiso
  if ns.settings.shareStats and d.consent ~= T.CONSENT_VERSION then
    ns.settings.shareStats = false
    d.needsReconsent = true
  end
  self.session = { errors = {} }
end

function T:Enabled()
  local d = DB()
  return d ~= nil and ns.settings ~= nil and ns.settings.shareStats == true and d.consent == T.CONSENT_VERSION
end

------------------------------------------------------------------------
-- Limpieza de datos (solo números, booleanos y textos cortos sin colores)
------------------------------------------------------------------------
local function Str(v, max)
  if v == nil then return nil end
  local s = ns.LogClean and ns.LogClean(v) or tostring(v)
  s = s:gsub("[%c]", " ")
  max = max or 120
  if #s > max then s = s:sub(1, max) end
  return s
end

local function Num(v)
  v = tonumber(v)
  if not v or v ~= v or v == math.huge or v == -math.huge then return nil end
  if v == math.floor(v) then return v end
  return math.floor(v * 1000 + 0.5) / 1000
end

-- Rutas de los errores: solo desde la carpeta del addon ("DealScout/Scanner.lua:12")
local function Path(s)
  if not s then return nil end
  s = s:gsub("[^%s%[\"']*[/\\]AddOns[/\\]", "")
  return s
end

------------------------------------------------------------------------
-- Registro de eventos
------------------------------------------------------------------------
function T:Emit(kind, data)
  if not self:Enabled() then return end
  local d = DB()
  d.seq = d.seq + 1
  local e = { s = d.seq, t = time(), k = kind, d = data or {} }
  local list = d.events
  list[#list + 1] = e
  if #list > MAX_EVENTS then
    local drop = #list - MAX_EVENTS
    for i = 1, #list - drop do list[i] = list[i + drop] end
    for i = #list, #list - drop + 1, -1 do list[i] = nil end
    d.dropped = d.dropped + drop
  end
  return e
end

local function Flavor()
  if ns.isForever then return "forever" end
  if WOW_PROJECT_ID and WOW_PROJECT_MAINLINE and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then return "retail" end
  return (ns.tocVersion or 0) >= 100000 and "retail" or "other"
end
T.Flavor = Flavor

local AH_ADDONS = { "Auctionator", "TradeSkillMaster", "Auctioneer", "aux-addon", "Journalator", "OribosExchange" }
local function Loaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  return IsAddOnLoaded and IsAddOnLoaded(name)
end

function T:Session()
  local version, build, _, toc = GetBuildInfo()
  local others = {}
  for _, a in ipairs(AH_ADDONS) do if Loaded(a) then others[#others + 1] = a end end
  local changed = {}
  for k, def in pairs(ns.defaults) do
    local v = ns.settings[k]
    if v ~= def and (type(v) == "number" or type(v) == "boolean") then changed[k] = v end
  end
  local region
  if GetCurrentRegion then local ok, r = pcall(GetCurrentRegion) if ok then region = Num(r) end end
  self:Emit("session", {
    av = Str(ns.version, 20), cv = Str(version, 20), b = Str(build, 20), toc = Num(toc), fl = Flavor(),
    loc = Str(GetLocale and GetLocale(), 8), reg = region, realm = Str(GetRealmName and GetRealmName(), 60),
    fac = Str(ns.faction, 12), addons = others, set = changed,
    prof = ({ prudente = 1, normal = 2, arriesgado = 3 })[ns.settings.profile] or 0,
    durh = { ns.DurationHours(1), ns.DurationHours(2), ns.DurationHours(3) },
    durl = (function() local n = 0 for i = 1, 3 do if ns.db and ns.db.durHours and ns.db.durHours[i] then n = n + 1 end end return n end)(),
    cu = ns.CopperOK(),
    ipm = ({ unit = 1, total = 2 })[ns.db and ns.db.itemPostMode or ""] or 0,
  })
  -- qué le falta al cliente (una vez por versión del juego)
  local d = DB()
  if ns.Report and d.apiBuild ~= build then
    local missing, badEvents = ns.Report:CheckAPI()
    self:Emit("api", { b = Str(build, 20), fl = Flavor(), miss = missing, ev = badEvents })
    d.apiBuild = build
  end
end

-- Errores de Lua (uno por error distinto y sesión; el contador se actualiza en el mismo evento)
function T:Error(where, msg, stack)
  if not self:Enabled() then return end
  msg = Path(Str(msg, 300))
  local seen = self.session and self.session.errors
  if seen and seen[msg] then
    seen[msg].d.n = seen[msg].d.n + 1
    return
  end
  local e = self:Emit("error", { w = Str(where, 40), m = msg, st = Path(Str(stack, 600)), av = Str(ns.version, 20), n = 1 })
  if seen and e then seen[msg] = e end
end

-- Escaneos: kind "full"/"quick"; ok false con why = código del motivo
local ABORT_CODES = {
  { "parado por ti", "user" }, { "cerraste", "ah_closed" }, { "otro addon", "other_addon" },
  { "sin avanzar", "stalled" }, { "no respond", "no_response" }, { "error inesperado", "lua_error" },
  -- los mismos motivos en inglés (clientes que no están en español)
  { "stopped by you", "user" }, { "you closed", "ah_closed" }, { "another addon", "other_addon" },
  { "no progress", "stalled" }, { "did not send", "no_response" }, { "unexpected error", "lua_error" },
}
function T:ScanAbort(kind, reason)
  local why = "other"
  local r = tostring(reason or ""):lower()
  for _, p in ipairs(ABORT_CODES) do if r:find(p[1], 1, true) then why = p[2] break end end
  self:Emit("scan", { kind = kind, ok = false, why = why })
end

function T:ScanDone(kind, secs, auctions, items, deals, extra)
  self:Emit("scan", { kind = kind, ok = true, dur = Num(secs), a = Num(auctions), i = Num(items), dl = Num(deals),
    chk = extra and Num(extra.checked), err = extra and Num(extra.errors),
    tl = extra and extra.tl, vk = extra and Num(extra.velKnown) })
end

-- Compras: r = "ok", "failed", "price_up", "unavailable", "timeout_price", "timeout_item",
-- "timeout_confirm", "api_fail", "throttled", "ah:<código>"
function T:Buy(result, deal, plan, qty, total)
  if not self:Enabled() or not deal then return end
  qty = qty or (plan and plan.qty)
  total = total or (plan and plan.total)
  self:Emit("buy", {
    r = Str(result, 40), id = Num(deal.itemID), sp = Num(deal.species), src = Str(deal.source, 20),
    q = Num(qty), u = (qty and total and qty > 0) and Num(math.floor(total / qty)) or nil,
    lim = Num(deal.limit), mv = Num(deal.mv), v = Num(deal.value), cf = Num(deal.conf) or Str(deal.conf, 12),
    cm = plan and plan.isCommodity and true or false, neu = ns.IsNeutral and ns.IsNeutral() or false,
  })
end

-- Resultado real de lo comprado (lo más valioso para afinar la lógica): se emite al cambiar de estado
function T:CheckResults()
  if not self:Enabled() or not ns.Ledger or not ns.realm then return end
  local ok, res = pcall(ns.Ledger.Results, ns.Ledger)
  if not ok or type(res) ~= "table" then return end
  local d, now = DB(), time()
  for key, r in pairs(res) do
    if r.status and r.status ~= "pendiente" and r.first then
      local id = tostring(ns.scope) .. "|" .. tostring(key) .. "|" .. r.first
      local prev = d.reported[id]
      if not prev or prev.st ~= r.status or prev.sq ~= r.sq then
        self:Emit("result", {
          st = r.status, id = Num(r.itemID), src = Str(r.src, 20), cf = Num(r.cf) or Str(r.cf, 12), mv = Num(r.mv), v = Num(r.ev),
          bq = Num(r.bq), sq = Num(r.sq), cost = Num(math.floor(r.spent / math.max(1, r.bq))),
          sold = r.sq > 0 and Num(math.floor(r.earned / r.sq)) or nil,
          age = Num(math.floor((now - r.first) / 3600)), realm = Str(GetRealmName and GetRealmName(), 60),
          fac = Str(ns.faction, 12),
        })
        d.reported[id] = { st = r.status, sq = r.sq, t = now }
      end
    end
  end
  for id, p in pairs(d.reported) do
    if now - (p.t or 0) > KEEP_REPORTED then d.reported[id] = nil end
  end
end

------------------------------------------------------------------------
-- Permiso del jugador
------------------------------------------------------------------------
function T:SetEnabled(on)
  local d = DB()
  if not d then return end
  ns.settings.shareStats = on and true or false
  d.asked = true
  d.needsReconsent = nil
  if on then
    d.consent, d.consentAt = T.CONSENT_VERSION, time()
    ns.Print(L["Estadísticas anónimas: ACTIVADAS. Se guardan en tu PC (SavedVariables); el addon no envía nada."] ..
      L[" Ver qué se guarda: /dealscout stats show"])
    self:Session()
  else
    d.consent, d.consentAt = nil, nil
    wipe(d.events)
    wipe(d.reported)
    ns.Print(L["Estadísticas anónimas: DESACTIVADAS. Se ha borrado todo lo pendiente."])
  end
  if ns.UI and ns.UI.RefreshSettings then ns.UI:RefreshSettings() end
end

-- Olvidar todo y empezar con otro identificador
function T:Forget()
  local d = DB()
  if not d then return end
  local old = d.installId
  wipe(d.events)
  wipe(d.reported)
  d.installId, d.seq, d.dropped, d.apiBuild = NewId(), 0, 0, nil
  ns.Print(L["Datos de estadísticas borrados. Tu identificador anterior era "] .. tostring(old) ..
    L[" (dáselo al autor si quieres que también se borre lo ya subido). El nuevo es "] .. d.installId .. ".")
end

------------------------------------------------------------------------
-- Ver lo que se guarda (JSON legible, el mismo contenido que leería la app)
------------------------------------------------------------------------
local function JSON(v, out)
  local t = type(v)
  if t == "table" then
    if #v > 0 or next(v) == nil then
      out[#out + 1] = "["
      for i, x in ipairs(v) do if i > 1 then out[#out + 1] = "," end JSON(x, out) end
      out[#out + 1] = "]"
    else
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      out[#out + 1] = "{"
      for i, k in ipairs(keys) do
        if i > 1 then out[#out + 1] = "," end
        out[#out + 1] = string.format("%q:", k)
        JSON(v[k], out)
      end
      out[#out + 1] = "}"
    end
  elseif t == "string" then
    out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
  elseif t == "number" or t == "boolean" then
    out[#out + 1] = tostring(v)
  else
    out[#out + 1] = "null"
  end
end
function T.ToJSON(v)
  local out = {}
  JSON(v, out)
  return table.concat(out)
end

function T:Show()
  local d = DB()
  local lines = {
    L["Estadísticas anónimas: "] .. (self:Enabled() and L["ACTIVADAS"] or L["desactivadas"]),
    L["Identificador de instalación (aleatorio): "] .. tostring(d and d.installId),
    string.format(L["Eventos guardados: %d  -  último número: %d  -  perdidos por tope: %d"],
      d and #d.events or 0, d and d.seq or 0, d and d.dropped or 0),
    L["No contiene nombres de personaje, de cuenta ni de objetos. El addon no envía nada por sí solo."],
    "",
  }
  for _, e in ipairs(d and d.events or {}) do lines[#lines + 1] = T.ToJSON(e) end
  ns.UI:ShowExport(table.concat(lines, "\n"), L["Estadísticas anónimas: lo que se guarda"],
    string.format(L["%d eventos guardados."], d and #d.events or 0))
end

------------------------------------------------------------------------
-- Eventos del juego
------------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
  local d = DB()
  if not d then return end
  if T:Enabled() then
    T:Session()
    C_Timer.After(5, function() T:CheckResults() end)
  elseif d.needsReconsent then
    ns.Print(L["Ha cambiado lo que recogen las estadísticas anónimas: se han desactivado hasta que las vuelvas a"] ..
      L[" activar (Ajustes o /dealscout stats on)."])
    d.needsReconsent = nil
  elseif not d.asked then
    d.asked = true
    ns.Print(L["Nuevo: puedes compartir estadísticas anónimas (errores y resultados de compras, sin nombres) para"] ..
      L[" mejorar DealScout. Están DESACTIVADAS. Más info: /dealscout stats"])
  end
end)

local pendingCheck = false
ns.On("MAIL_INBOX_UPDATE", function()
  if pendingCheck or not T:Enabled() then return end
  pendingCheck = true
  C_Timer.After(3, function() pendingCheck = false T:CheckResults() end)
end)
ns.On("PLAYER_LOGOUT", function() pcall(T.CheckResults, T) end)

function T:Command(rest)
  rest = (rest or ""):lower()
  if rest == "on" or rest == "si" or rest == "sí" then
    self:SetEnabled(true)
  elseif rest == "off" or rest == "no" then
    self:SetEnabled(false)
  elseif rest == "show" or rest == "ver" then
    self:Show()
  elseif rest == "clear" or rest == "borrar" then
    self:Forget()
  else
    ns.Print(L["Estadísticas anónimas: "] .. (self:Enabled() and L["ACTIVADAS"] or L["desactivadas"]) .. ".")
    ns.Print(L["Si las activas, DealScout apunta errores, escaneos y el resultado real de lo que compras (ID del objeto,"] ..
      L[" precios, si ganaste o perdiste), con la versión del juego, el reino y la facción. Nada de nombres."])
    ns.Print(L["Se quedan en tu PC (SavedVariables): el addon no envía nada. Sirven para corregir fallos y afinar las"] ..
      L[" recomendaciones con datos de muchos jugadores."])
    ns.Print(L["/dealscout stats on | off | show | clear"])
  end
end

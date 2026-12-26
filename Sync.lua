-- DealScout: compartir los escaneos completos con otros jugadores (v1.18; protocolo 2 desde v2.1.0)
--
-- Cuando haces un escaneo completo, DealScout manda a los demás jugadores con DealScout lo que ha sacado de cada
-- objeto, por dos vías, cada una con su ajuste:
--   * reino: un canal de chat propio ("DealScoutSync") al que el addon se une sin que lo veas en el chat;
--   * hermandad: el canal interno de addons de la hermandad (solo si hay alguien de la hermandad que no esté en
--     el canal del reino: si no, sería mandar lo mismo dos veces).
-- Por objeto: precio normal, precio más barato, unidades a la venta, número de anuncios, ventas medidas por día y
-- precio real de venta (si los ha medido) y si hay una bajada trampa. Todo con la hora del escaneo.
--
-- Cómo cabe todo (los mensajes de addon son de 255 bytes y el juego frena al que manda muchos seguidos):
--   * números en un formato compacto que se corta solo (VLQ en base 32: 1 carácter hasta 31, 2 hasta 1023...);
--   * objetos ordenados por número dentro de cada mensaje y cada uno escrito como la diferencia con el anterior;
--   * el mínimo y el precio real de venta, en milésimas del precio normal;
--   * primero lo que más oro mueve (si el envío se corta, lo importante ya ha llegado);
--   * no se manda lo que ya han mandado otros 2 jugadores con un precio parecido, ni lo que tú mandaste hace menos de
--     6 h sin cambios.
-- Quien entra al juego con datos viejos los pide. Contestan como mucho 2 jugadores, y por SUSURRO de addon (no pasa
-- por el canal de todos y el juego no lo frena igual): el último escaneo y, si hace falta, el historial de 14 días.
--
-- Lo recibido NUNCA sustituye lo tuyo. Se guarda aparte (d.x... en el historial del objeto, rec.xv las ventas) y
-- solo cuenta donde tú no tienes datos. Filtros contra datos falsos:
--   * solo escaneos de las últimas 24 h, de tu reino (o reinos conectados) y de tu casa de subastas;
--   * regla de los 2,5x: si tienes precio propio, lo que pase de 2,5 veces lo normal (o baje de lo normal / 2,5) se
--     descarta; entre varios jugadores, lo que se aleje así de la mediana, también;
--   * un solo jugador pesa poco y su día no cuenta como "día de datos"; las ventas medidas solo cuentan si coinciden
--     al menos 2 (y se toma la más baja);
--   * quien manda muchos precios absurdos queda ignorado 7 días; también puedes bloquear a alguien a mano;
--   * por susurro solo se acepta lo que mandan los (como mucho 2) jugadores que contestaron a TU petición.
--
-- WoW Forever (1.60.1): los mensajes de addon por canales propios estuvieron bloqueados (hasta la actualización del
-- 07/11/2026) y algunos addons siguen viendo que el servidor los acepta y no los reparte. Por eso el canal solo se usa
-- después de comprobar que llega el eco de tu propio mensaje; si deja de llegar, se vuelve a probar más tarde.
-- Retail (Midnight): durante jefes, Míticas+ y JcJ los addons no pueden mandar mensajes; se espera a que acabe.
local _, ns = ...
local L = ns.L
local Sync = ns.Module("Sync")

local PREFIX      = "DealScoutSync"
local PROTO       = "2"
local CHANNELS    = { "DealScoutSync", "DealScoutSync2", "DealScoutSync3" } -- si uno da error (lleno, contraseña...), el siguiente
local MAX_AGE     = 24 * 3600   -- solo escaneos de las últimas 24 h
local KEEP_REP    = 26 * 3600   -- informes recibidos que se guardan (para ver si coinciden varios jugadores)
local VEL_AGE     = 3 * 86400   -- ventas medidas por otros: valen 3 días
local HIST_DAYS   = 14          -- historial que se pide al entrar (los días que cuentan para el valor de mercado)
local MAX_SENDERS = 5           -- informes por objeto (uno por jugador, los más recientes)
local MAX_ENTRIES = 60          -- objetos por mensaje que se aceptan
local MAX_MSG_MIN = 600         -- mensajes por jugador en 10 minutos que se procesan (más es abuso)
local MAX_WHISPER = 4000        -- mensajes por susurro que se aceptan de un mismo jugador en una petición
local MAX_RECS    = 25000       -- objetos nuevos que se pueden crear con datos recibidos
local MAX_HIST    = 4000        -- objetos del historial que se mandan al contestar
local BAIT_X      = 2.5         -- regla del proyecto: más de 2,5 veces lo normal no cuenta
local LOW_X       = 1 / BAIT_X
local AGREE       = 0.20        -- "coinciden" si están a menos de un 20% de la mediana
local SAME        = 0.10        -- no reenviar lo que ya han mandado 2 jugadores con menos de un 10% de diferencia
local RESEND      = 6 * 3600    -- lo que mandaste hace menos de 6 h sin cambios no se vuelve a mandar
local MSG_MAX     = 250         -- bytes por mensaje (el juego admite 255)
local MIN_GAP     = 1.1         -- segundos entre dos envíos por hermandad o canal (límite del prefijo: 1 por segundo)
local GAP         = { guild = 1.5, realm = 4, whisper = 0.35 }
local MAX_GAP     = 60
local BYTES_S     = 800         -- bytes por segundo en total (lo que usa ChatThrottleLib: más puede desconectarte)
local BYTES_BURST = 2000
local ECHO_WAIT   = 30          -- segundos para esperar el eco de un mensaje del canal
local RESPOND_GAP = 1800        -- como mucho una respuesta a peticiones cada 30 min
local REQ_LIFE    = 40 * 60     -- una petición vale 40 min
local TIER        = 400         -- objetos por tramo de importancia (dentro de cada tramo, por número de objeto)
local PEER_AGE    = 3 * 3600
local TICK        = 0.25
Sync.PREFIX, Sync.CHANNELS, Sync.MAX_AGE, Sync.TICK = PREFIX, CHANNELS, MAX_AGE, TICK

------------------------------------------------------------------------
-- Utilidades y formato compacto
------------------------------------------------------------------------
local floor = math.floor

-- Base 36 (protocolo 1, solo para leer lo que manda la v2.0.0 y la huella del reino)
local DIG = "0123456789abcdefghijklmnopqrstuvwxyz"
local function E(n)
  n = floor(n)
  if n < 0 then return "-" .. E(-n) end
  if n < 36 then return DIG:sub(n + 1, n + 1) end
  local s = ""
  while n > 0 do
    local r = n % 36
    s = DIG:sub(r + 1, r + 1) .. s
    n = (n - r) / 36
  end
  return s
end
local function D(s)
  if type(s) ~= "string" or s == "" or #s > 12 then return nil end
  local neg = s:sub(1, 1) == "-"
  if neg then s = s:sub(2) end
  if not s:match("^[0-9a-z]+$") then return nil end
  local n = tonumber(s, 36)
  return n and (neg and -n or n)
end
Sync.E, Sync.D = E, D

-- Clave en base 36 del protocolo 1 ("id", "id:sufijo", "id@nivel", "p:especie")
function Sync.DecKey(s)
  if type(s) ~= "string" or #s > 24 then return nil end
  local sp = s:match("^p([0-9a-z]+)$")
  if sp then local n = D(sp) return n and n > 0 and ("p:" .. n) or nil end
  local id, suf, lvl = s:match("^([0-9a-z]+)(:?%-?[0-9a-z]*)(@?[0-9a-z]*)$")
  if not id then return nil end
  local n = D(id)
  if not n or n <= 0 or n > 10000000 then return nil end
  local key = tostring(n)
  if suf ~= "" then
    local x = D(suf:sub(2))
    if not x or x == 0 then return nil end
    key = key .. ":" .. x
  end
  if lvl ~= "" then
    local x = D(lvl:sub(2))
    if not x or x <= 0 or x > 10000 then return nil end
    key = key .. "@" .. x
  end
  return key
end
function Sync.EncKey(key)
  local sp = key:match("^p:(%d+)$")
  if sp then return "p" .. E(tonumber(sp)) end
  local id, suf, lvl = key:match("^(%d+)(:?%-?%d*)(@?%d*)$")
  if not id then return nil end
  local s = E(tonumber(id))
  if suf ~= "" then s = s .. ":" .. E(tonumber(suf:sub(2))) end
  if lvl ~= "" then s = s .. "@" .. E(tonumber(lvl:sub(2))) end
  return s
end

-- Números que se cortan solos: los dígitos de en medio con un alfabeto y el último con otro (32 + 32 caracteres
-- que pasan por cualquier canal: ni "~" ni "|")
local FIN  = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local CONT = "WXYZabcdefghijklmnopqrstuvwxyz-_"
local FINV, CONTV = {}, {}
for i = 1, 32 do FINV[FIN:byte(i)] = i - 1; CONTV[CONT:byte(i)] = i - 1 end
local function V(n)
  n = floor(n)
  if n < 0 then n = 0 end
  local r = n % 32
  local s = FIN:sub(r + 1, r + 1)
  n = floor(n / 32)
  while n > 0 do
    r = n % 32
    s = CONT:sub(r + 1, r + 1) .. s
    n = floor(n / 32)
  end
  return s
end
-- Lee un número desde pos: devuelve número y la siguiente posición (o nil si está mal)
local function RV(s, pos)
  local n = 0
  for c = 1, 9 do
    local b = s:byte(pos)
    if not b then return nil end
    pos = pos + 1
    local d = CONTV[b]
    if d then
      n = n * 32 + d
    else
      d = FINV[b]
      if not d then return nil end
      return n * 32 + d, pos
    end
  end
  return nil
end
local function Z(n) return n >= 0 and n * 2 or -n * 2 - 1 end -- con signo (zigzag)
local function UZ(n) return n % 2 == 0 and n / 2 or -(n + 1) / 2 end
local function Has(f, bit) return floor(f / bit) % 2 == 1 end
Sync.V, Sync.RV, Sync.Z, Sync.UZ = V, RV, Z, UZ

-- Banderas de cada objeto
local F_PET, F_SUF, F_LVL, F_VEL, F_TRAP1, F_TRAP2, F_SP = 1, 2, 4, 8, 16, 32, 64

-- Clave de precio ("id", "id:sufijo", "id@nivel", "id:sufijo@nivel", "p:especie") <-> partes
local function ParseKey(key)
  local sp = key:match("^p:(%d+)$")
  if sp then return { pet = true, id = tonumber(sp) } end
  local id, suf, lvl = key:match("^(%d+)(:?%-?%d*)(@?%d*)$")
  if not id then return nil end
  local pk = { id = tonumber(id) }
  if suf ~= "" then
    pk.suf = tonumber(suf:sub(2))
    if not pk.suf or pk.suf == 0 then return nil end
  end
  if lvl ~= "" then
    pk.lvl = tonumber(lvl:sub(2))
    if not pk.lvl then return nil end
  end
  return pk
end
local function KeyOf(pk)
  if pk.pet then return "p:" .. pk.id end
  local k = tostring(pk.id)
  if pk.suf then k = k .. ":" .. pk.suf end
  if pk.lvl then k = k .. "@" .. pk.lvl end
  return k
end
local function KeyLess(a, b)
  if a.pet ~= b.pet then return not a.pet end
  if a.id ~= b.id then return a.id < b.id end
  if (a.suf or 0) ~= (b.suf or 0) then return (a.suf or 0) < (b.suf or 0) end
  return (a.lvl or 0) < (b.lvl or 0)
end
Sync.ParseKey, Sync.KeyOf = ParseKey, KeyOf

-- Objeto: banderas, diferencia con el anterior del mismo tipo (objeto o mascota), sufijo, nivel
local function EncKeyPart(pk, prev, flags)
  local f = flags + (pk.pet and F_PET or 0) + (pk.suf and F_SUF or 0) + (pk.lvl and F_LVL or 0)
  local dom = pk.pet and "pet" or "item"
  local s = V(f) .. V(Z(pk.id - prev[dom]))
  prev[dom] = pk.id
  if pk.suf then s = s .. V(Z(pk.suf)) end
  if pk.lvl then s = s .. V(pk.lvl) end
  return s
end
local function DecKeyPart(s, pos, prev)
  local f, d
  f, pos = RV(s, pos)
  if not f or f > 1023 then return nil end
  d, pos = RV(s, pos or 1e9)
  if not d then return nil end
  local pk = { pet = Has(f, F_PET) }
  local dom = pk.pet and "pet" or "item"
  pk.id = prev[dom] + UZ(d)
  prev[dom] = pk.id
  if pk.id <= 0 or pk.id > 10000000 then return nil end
  if Has(f, F_SUF) then
    local x
    x, pos = RV(s, pos)
    if not x or x == 0 then return nil end
    pk.suf = UZ(x)
  end
  if Has(f, F_LVL) then
    pk.lvl, pos = RV(s, pos)
    if not pk.lvl or pk.lvl <= 0 or pk.lvl > 10000 then return nil end
  end
  if pk.pet and (pk.suf or pk.lvl) then return nil end
  return pk, f, pos
end

local function NormRealm(s) return ((s or ""):lower():gsub("[%s%-'%.]", "")) end
local function RealmHash(s)
  local h = 5381
  s = NormRealm(s)
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 1679616 end -- 36^4
  local e = E(h)
  return string.rep("0", 4 - #e) .. e
end
Sync.RealmHash = RealmHash

local function WhoHash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 16777216 end
  return h
end

local function Secret(...)
  if not issecretvalue then return false end
  for i = 1, select("#", ...) do
    local ok, sec = pcall(issecretvalue, (select(i, ...)))
    if not ok or sec then return true end
  end
  return false
end

local function ServerNow()
  local f = GetServerTime
  local t = f and f()
  return type(t) == "number" and t or time()
end
Sync.ServerNow = ServerNow

-- Día (según tu reloj, como ns.Today) de un momento del reloj del servidor
local function DayOf(t) return floor((t + (time() - ServerNow())) / 86400) end

local function Median(t)
  table.sort(t)
  local m = #t
  if m == 0 then return nil end
  return (m % 2 == 1) and t[(m + 1) / 2] or (t[m / 2] + t[m / 2 + 1]) / 2
end

local function Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

local function Clock() return GetTime and GetTime() or time() end

local function FactionChar()
  local f = ns.faction
  return f == "Alliance" and "A" or f == "Horde" and "H" or "N"
end

-- Partir "a~b~c..." en n trozos como mucho (el último se queda con el resto)
local function Split(text, n)
  local out, start = {}, 1
  for _ = 1, n - 1 do
    local p = text:find("~", start, true)
    if not p then break end
    out[#out + 1] = text:sub(start, p - 1)
    start = p + 1
  end
  out[#out + 1] = text:sub(start)
  return unpack(out)
end

local function SplitName(sender)
  local name, realm = sender:match("^([^%-]+)%-(.+)$")
  return name or sender, realm
end

------------------------------------------------------------------------
-- Estado
------------------------------------------------------------------------
-- Guardado (por reino y facción): rep[ah][clave][jugador] = {precio, hora, ventas/día, precio de venta, trampa};
-- who[jugador] = {ok, mal, hora}; block[jugador] = hasta cuándo; last[ah] = {t = hora del servidor, st = hora local}
-- de tu último escaneo completo; days[ah][día] = true si escaneaste ese día; histAt = último historial recibido
function Sync:Store()
  local r = ns.realm
  if not r then return nil end
  local S = r.sync
  if not S then S = {}; r.sync = S end
  S.rep = S.rep or {}
  S.rep.f, S.rep.n = S.rep.f or {}, S.rep.n or {}
  S.who, S.block, S.last = S.who or {}, S.block or {}, S.last or {}
  S.days = S.days or {}
  S.days.f, S.days.n = S.days.f or {}, S.days.n or {}
  return S
end

local function NewRoute(name)
  return { name = name, batches = {}, ctl = {}, gap = GAP[name], nextAt = 0, sent = 0, okRun = 0, fails = 0, memo = {} }
end
Sync.routes = { guild = NewRoute("guild"), realm = NewRoute("realm"), whisper = NewRoute("whisper") }
local realmR = Sync.routes.realm
realmR.chanIdx, realmR.probeDelay, realmR.probeAt = 1, 300, 0
Sync.stats = { got = 0, rejected = 0, msgs = 0, peers = {}, rate = {}, hist = 0, answered = 0, vel = 0 }
Sync.peers = {}   -- jugador -> {guild = hora, realm = hora, chanOK = hora}
Sync.claims = {}  -- petición -> jugadores que han dicho que contestan
Sync.bucket = { n = BYTES_BURST, at = 0 }

function Sync:Enabled(route)
  local s = ns.settings
  if not s then return false end
  if route == "guild" then return s.syncGuild ~= false end
  if route == "whisper" then return s.syncGuild ~= false or s.syncRealm ~= false end
  return s.syncRealm ~= false
end

function Sync:OnInit()
  local S = self:Store()
  -- días con escaneo completo propio (para saber si puedes dar historial): los del registro de escaneos
  local hist = ns.realm.history and ns.realm.history.scans
  for _, sc in ipairs(hist or {}) do
    if sc.t then S.days[sc.ah == "neutral" and "n" or "f"][floor(sc.t / 86400)] = true end
  end
  self:Prune()
  local n = 0
  for _, t in ipairs({ ns.realm.prices, ns.realm.pricesNeutral }) do for _ in pairs(t) do n = n + 1 end end
  self.nRec = n
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
  self:InstallFilters()
end

-- Reinos cuyos datos valen: el tuyo y sus reinos conectados (misma casa de subastas)
function Sync:Realms()
  if self.realmSet then return self.realmSet end
  local set = { [RealmHash(GetRealmName and GetRealmName() or "?")] = true }
  local f = GetAutoCompleteRealms
  if f then
    local ok, list = pcall(f)
    if ok and type(list) == "table" then for _, name in ipairs(list) do set[RealmHash(name)] = true end end
  end
  self.realmSet = set
  self.myRH = RealmHash(GetRealmName and GetRealmName() or "?")
  return set
end

local function Head(typ, ahChar)
  Sync:Realms()
  return typ .. "~" .. PROTO .. "~" .. Sync.myRH .. "~" .. FactionChar() .. (ahChar or "")
end

-- Olvida informes de más de 26 h, bloqueos caducados y días de escaneo de hace más de 15 días
function Sync:Prune()
  local S = self:Store()
  if not S then return end
  local cut = ServerNow() - KEEP_REP
  for _, reps in pairs(S.rep) do
    for key, r in pairs(reps) do
      for who, x in pairs(r) do if type(x) ~= "table" or (x[2] or 0) < cut then r[who] = nil end end
      if not next(r) then reps[key] = nil end
    end
  end
  local now = time()
  for who, untilT in pairs(S.block) do
    if type(untilT) == "number" and untilT < now then S.block[who] = nil end
  end
  for who, w in pairs(S.who) do
    if (w.t or 0) < now - 14 * 86400 then S.who[who] = nil end
  end
  local today = ns.Today()
  for _, days in pairs(S.days) do
    for d in pairs(days) do if d < today - 15 then days[d] = nil end end
  end
  for nonce, c in pairs(self.claims) do if Clock() - (c.at or 0) > REQ_LIFE then self.claims[nonce] = nil end end
end

-- Días de los últimos 14 con escaneo completo tuyo
function Sync:OwnScanDays(ah)
  local S = self:Store()
  local today, n = ns.Today(), 0
  for d in pairs(S and S.days[ah] or {}) do if d > today - HIST_DAYS and d <= today then n = n + 1 end end
  return n
end

------------------------------------------------------------------------
-- Canal del reino (oculto)
------------------------------------------------------------------------
function Sync:ChannelName() return CHANNELS[realmR.chanIdx] or CHANNELS[1] end

local function ChannelNumber(name)
  if not GetChannelName then return nil end
  local ok, id = pcall(GetChannelName, name)
  if ok and type(id) == "number" and id > 0 then return id end
end

-- Que el canal no salga en ninguna ventana de chat
function Sync:HideChannel(name)
  for i = 1, (tonumber(NUM_CHAT_WINDOWS) or 10) do
    local f = _G["ChatFrame" .. i]
    if f then
      if ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, f, name)
      elseif ChatFrameUtil and ChatFrameUtil.RemoveChannel then pcall(ChatFrameUtil.RemoveChannel, f, name) end
    end
  end
end

function Sync:JoinChannel()
  if not self:Enabled("realm") or Lockdown() then return end
  local name = self:ChannelName()
  if ChannelNumber(name) then return self:OnJoined(name) end
  if realmR.joining then return end
  realmR.joining = true
  if JoinTemporaryChannel then pcall(JoinTemporaryChannel, name) end
  C_Timer.After(4, function()
    realmR.joining = false
    if ChannelNumber(name) then
      Sync:OnJoined(name)
    else
      realmR.joinFails = (realmR.joinFails or 0) + 1
      if realmR.joinFails <= 3 then C_Timer.After(60 * realmR.joinFails, function() Sync:JoinChannel() end) end
      if ns.Log then ns.Log("compartir", L["No se pudo entrar en el canal "] .. name) end
    end
  end)
end

function Sync:OnJoined(name)
  realmR.joined, realmR.joinFails = name, 0
  self:HideChannel(name)
  -- comprobar que el servidor reparte los mensajes del canal (eco del propio mensaje)
  if realmR.confirmed ~= true then realmR.probeAt = math.min(realmR.probeAt or 0, Clock() + 2) end
  self:StartTicker()
end

function Sync:LeaveChannel()
  local name = realmR.joined
  realmR.joined, realmR.confirmed, realmR.waitEcho = nil, nil, nil
  if name and LeaveChannelByName then pcall(LeaveChannelByName, name) end
end

-- El servidor no deja usar ese canal (contraseña, expulsado, lleno...): probar con el siguiente nombre
function Sync:NextChannel(why)
  if realmR.chanIdx >= #CHANNELS then
    realmR.dead = why or L["sin canal"]
    self:LeaveChannel()
    return
  end
  self:LeaveChannel()
  realmR.chanIdx = realmR.chanIdx + 1
  if ns.Log then ns.Log("compartir", L["Canal cambiado a "] .. self:ChannelName() .. " (" .. tostring(why) .. ")") end
  C_Timer.After(5, function() Sync:JoinChannel() end)
end

-- Que nada del canal ni de sus avisos ensucie el chat
local function IsOurChannel(...)
  local a4, a9 = select(4, ...), select(9, ...)
  if Secret(a4, a9) then return false end
  for _, v in ipairs({ a4, a9 }) do
    if type(v) == "string" and v:lower():find("dealscoutsync", 1, true) then return true end
  end
  return false
end
Sync.IsOurChannel = IsOurChannel

function Sync:IsOurError(msg)
  if type(msg) ~= "string" or Secret(msg) then return false end
  if Clock() - (realmR.lastSendAt or -100) > 3 then return false end -- solo justo después de un envío nuestro
  if ERR_CHAT_THROTTLED and msg == ERR_CHAT_THROTTLED then
    self:Throttled(realmR)
    return true
  end
  local l = msg:lower()
  if (l:find("not permitted", 1, true) or l:find("no está permitid", 1, true) or l:find("no esta permitid", 1, true))
    and (l:find("channel", 1, true) or l:find("canal", 1, true)) then
    self:ChannelRefused()
    return true
  end
  if (l:find("channel", 1, true) or l:find("canal", 1, true)) and (l:find("limit", 1, true)) then
    self:Throttled(realmR)
    return true
  end
  return false
end

function Sync:InstallFilters()
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if type(add) ~= "function" or self.filters then return end
  self.filters = true
  local function chan(_, _, ...)
    local ok, ours = pcall(IsOurChannel, ...)
    return ok and ours or false
  end
  for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
    "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
    pcall(add, ev, chan)
  end
  pcall(add, "CHAT_MSG_SYSTEM", function(_, _, msg)
    local ok, ours = pcall(Sync.IsOurError, Sync, msg)
    return ok and ours or false
  end)
end

-- Avisos del canal: entrar, salir, contraseña, expulsado, no permitido...
function Sync:OnChannelNotice(kind, ...)
  if Secret(kind) or not IsOurChannel(kind, ...) then return end
  kind = type(kind) == "string" and kind:upper() or ""
  if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
    C_Timer.After(0.5, function() Sync:HideChannel(Sync:ChannelName()) end)
  elseif kind:find("PASSWORD", 1, true) or kind:find("BANNED", 1, true) or kind:find("FULL", 1, true) then
    self:NextChannel(kind)
  elseif kind:find("NOT_ALLOWED", 1, true) or kind:find("PERMIT", 1, true) then
    self:ChannelRefused()
  elseif kind == "YOU_LEFT" and self:Enabled("realm") and realmR.joined then
    -- te han sacado del canal: volver a entrar más tarde
    realmR.joined = nil
    C_Timer.After(120, function() Sync:JoinChannel() end)
  end
end

-- El servidor acepta el mensaje pero no lo reparte, o lo rechaza: probar más tarde (5 min, 10, 20... hasta 1 h)
function Sync:ChannelRefused()
  local was = realmR.confirmed
  realmR.confirmed, realmR.waitEcho = false, nil
  realmR.probeAt = Clock() + realmR.probeDelay
  realmR.probeDelay = math.min(3600, realmR.probeDelay * 2)
  if was ~= false and ns.Log then
    ns.Log("compartir", L["El canal del reino no reparte los mensajes; se vuelve a probar más tarde"])
  end
end

------------------------------------------------------------------------
-- Enviar
------------------------------------------------------------------------
function Sync:StartTicker()
  if self.ticker then return end
  self.ticker = C_Timer.NewTicker(TICK, function()
    local ok, err = pcall(Sync.Tick, Sync)
    if not ok and ns.LogError then ns.LogError("compartir", err) end
  end)
end

function Sync:Throttled(route)
  route.gap = math.min(MAX_GAP, route.gap * 2)
  route.okRun = 0
  route.nextAt = Clock() + route.gap
end

-- Presupuesto de bytes de todos los envíos (como ChatThrottleLib)
function Sync:Budget(bytes)
  local b, now = self.bucket, Clock()
  b.n = math.min(BYTES_BURST, b.n + (now - b.at) * BYTES_S)
  b.at = now
  return b.n >= bytes
end

-- Devuelve "ok", "throttle", "retry", "gone" (el del susurro ya no está) o "fail"
function Sync:RawSend(route, msg)
  if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return "fail" end
  local chatType, target = "GUILD", nil
  if route.name == "realm" then
    chatType = "CHANNEL"
    target = realmR.joined and ChannelNumber(realmR.joined)
    if not target then
      realmR.joined = nil
      C_Timer.After(10, function() Sync:JoinChannel() end)
      return "retry"
    end
  elseif route.name == "whisper" then
    chatType, target = "WHISPER", route.job and route.job.target
    if not target then return "gone" end
  elseif not (IsInGuild and IsInGuild()) then
    return "retry"
  end
  local r = { pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, chatType, target) }
  if not r[1] then return "fail" end
  local res = r[#r]
  if #r == 1 or res == true or res == 0 or res == nil then return "ok" end
  if res == 3 or res == 8 then return "throttle" end           -- límite del prefijo / del canal
  if res == 12 then return "gone" end                          -- ya no está conectado
  if res == 11 or res == 5 or res == 10 then return "retry" end -- bloqueo de chat / sin hermandad
  if res == 7 then realmR.joined = nil; C_Timer.After(10, function() Sync:JoinChannel() end) return "retry" end
  return "fail"
end

function Sync:Send(route, msg)
  local now = Clock()
  local res = self:RawSend(route, msg)
  if route.name ~= "whisper" then self.lastSend = now end
  self.bucket.n = self.bucket.n - (#msg + 40)
  if res == "ok" then
    route.sent, route.fails = route.sent + 1, 0
    route.okRun = route.okRun + 1
    if route.okRun >= 20 then route.gap, route.okRun = math.max(GAP[route.name], route.gap * 0.8), 0 end
    route.nextAt = now + route.gap
    if route.name == "realm" then
      realmR.lastSendAt = now
      realmR.waitEcho = realmR.waitEcho or now
    end
    return true
  elseif res == "throttle" then
    self:Throttled(route)
  elseif res == "retry" then
    route.nextAt = now + 15
  elseif res == "gone" then
    route.job = nil
    wipe(route.batches); wipe(route.ctl)
  else
    route.fails = route.fails + 1
    route.nextAt = now + 10 * route.fails
    if route.fails >= 5 and not self.cantSend then
      self.cantSend = true
      ns.Print(L["No se pueden enviar mensajes de addon (las cuentas de prueba y veteranas no pueden): recibirás"] ..
        L[" precios de otros jugadores, pero no se mandarán los tuyos."])
    end
  end
  return false
end

-- ¿Merece la pena mandarlo? No, si ya lo han mandado 2 jugadores con un precio parecido y tan reciente
function Sync:Worth(ah, key, v, t)
  local S = self:Store()
  local r = S and S.rep[ah] and S.rep[ah][key]
  if not r then return true end
  local n = 0
  for _, x in pairs(r) do
    if x[2] >= t - 3 * 3600 and math.abs(x[1] - v) <= v * SAME then n = n + 1 end
  end
  return n < 2
end

-- ¿Lo mandaste tú por esta vía hace menos de 6 h y no ha cambiado?
local function Unchanged(route, b, it)
  if route.name == "whisper" then return false end
  local m = route.memo[b.ah] and route.memo[b.ah][it.key]
  if not m or b.t - m[3] > RESEND or b.t < m[3] then return false end
  return math.abs(it.v - m[1]) <= m[1] * 0.03 and math.abs((it.q or 0) - (m[2] or 0)) <= math.max(2, (m[2] or 0) * 0.25)
end

-- Siguiente mensaje de una vía: {m = texto, items = ..., b = lote} o nil
function Sync:Build(route)
  local now = ServerNow()
  while route.batches[1] do
    local b = route.batches[1]
    if (b.kind == "F" and now - b.t > MAX_AGE - 600) or b.i > #b.items then
      table.remove(route.batches, 1)
    else
      local head = Head(b.kind, b.ah) .. "~" .. V(b.kind == "F" and b.t or b.d0) .. "~"
      local parts, len, prev, used = {}, #head, { item = 0, pet = 0 }, {}
      while b.i <= #b.items do
        self:PrepTier(b)
        local it = b.items[b.i]
        if it.pk and not it.body and b.kind == "F" then
          local prices = b.ah == "n" and ns.realm.pricesNeutral or ns.realm.prices
          local rec = prices[it.key]
          if not (rec and self:Fill(it, rec, rec.h[b.day], time())) then it.pk = false end
        end
        local skip = not it.pk or (b.kind == "F" and route.name ~= "whisper" and (not self:Worth(b.ah, it.key, it.v, b.t) or Unchanged(route, b, it)))
        if not skip then
          local save = { item = prev.item, pet = prev.pet }
          local s = EncKeyPart(it.pk, prev, it.flags) .. it.body
          if len + #s > MSG_MAX then prev.item, prev.pet = save.item, save.pet break end
          parts[#parts + 1] = s
          used[#used + 1] = it
          len = len + #s
        end
        b.i = b.i + 1
      end
      if #parts > 0 then return { m = head .. table.concat(parts), items = used, b = b } end
    end
  end
  return nil
end

function Sync:Pending(route)
  local n = 0
  for _, b in ipairs(route.batches) do n = n + math.max(0, #b.items - b.i + 1) end
  return n
end

function Sync:Tick()
  local now = Clock()
  if now - (self.lastPrune or now) > 600 then self:Prune() self.lastPrune = now end
  self.lastPrune = self.lastPrune or now
  if self.dirty and now - (self.lastRev or 0) > 15 then
    self.dirty, self.lastRev = false, now
    if ns.PriceDB then ns.PriceDB.rev = (ns.PriceDB.rev or 0) + 1 end -- precios nuevos: rehacer lo calculado
  end
  -- eco del canal: si no llega, el servidor no reparte los mensajes
  if realmR.waitEcho and now - realmR.waitEcho > ECHO_WAIT then self:ChannelRefused() end
  if Lockdown() or self.cantSend then return end
  -- susurros (respuesta a una petición): no cuentan para el límite del prefijo, solo para el de bytes
  local w = self.routes.whisper
  -- respuesta terminada (o que no llegó a empezar): queda libre para la siguiente
  if w.job and ((w.job.startAt and not w.batches[1] and not w.ctl[1]) or now - w.job.at > REQ_LIFE) then
    w.job = nil
    wipe(w.batches); wipe(w.ctl)
  end
  if w.job and now >= w.nextAt and now >= (w.job.startAt or math.huge) and self:Budget(MSG_MAX + 40) then
    self:TrySend(w, now)
  end
  if now - (self.lastSend or -100) < MIN_GAP or not self:Budget(MSG_MAX + 40) then return end
  -- hermandad y canal: primero la vía que lleva más tiempo esperando
  local order = (self.turn == "guild") and { "realm", "guild" } or { "guild", "realm" }
  for _, name in ipairs(order) do
    local route = self.routes[name]
    if self:Enabled(name) and now >= route.nextAt and self:TrySend(route, now) then
      self.turn = name
      return
    end
  end
end

-- ¿Hace falta mandar los datos también por la hermandad? Solo si hay alguien de la hermandad con DealScout al que
-- no le llega el canal del reino (o si el canal no funciona para ti)
function Sync:GuildNeeded()
  if not (self:Enabled("realm") and realmR.confirmed == true) then return self:HasGuildPeer() end
  local now = Clock()
  for _, p in pairs(self.peers) do
    if p.guild and now - p.guild < PEER_AGE and not ((p.chanOK and now - p.chanOK < PEER_AGE) or
      (p.realm and now - p.realm < PEER_AGE)) then return true end
  end
  return false
end

function Sync:HasGuildPeer()
  local now = Clock()
  for _, p in pairs(self.peers) do if p.guild and now - p.guild < PEER_AGE then return true end end
  return false
end

function Sync:TrySend(route, now)
  if route.name == "realm" then
    if not realmR.joined then return false end
    if realmR.confirmed ~= true then
      -- prueba: un mensaje pequeño y esperar su eco
      if not realmR.waitEcho and now >= (realmR.probeAt or 0) then
        realmR.probeAt = now + realmR.probeDelay
        return self:Send(route, Head("H"))
      end
      return false
    end
  elseif route.name == "guild" and not (IsInGuild and IsInGuild()) then
    return false
  end
  local c = route.ctl[1]
  if c then
    if self:Send(route, c.m) then
      table.remove(route.ctl, 1)
      self:Sent(route, c)
    end
    return true
  end
  if route.name == "guild" and not self:GuildNeeded() then return false end
  local msg = self:Build(route)
  if not msg then return false end
  if self:Send(route, msg.m) then
    self:Sent(route, msg)
  else
    table.insert(route.ctl, 1, msg) -- no salió: se vuelve a intentar el mismo mensaje
  end
  return true
end

-- Mensaje enviado: apuntar lo mandado (para no repetirlo) y avisar a quien lo esperaba
function Sync:Sent(route, msg)
  if msg.items and msg.b and msg.b.kind == "F" and route.name ~= "whisper" then
    local memo = route.memo[msg.b.ah] or {}
    route.memo[msg.b.ah] = memo
    for _, it in ipairs(msg.items) do memo[it.key] = { it.v, it.q, msg.b.t } end
  end
  if msg.onSent then msg.onSent() end
end

------------------------------------------------------------------------
-- Preparar lo que se manda
------------------------------------------------------------------------
-- Ordena por importancia (oro que mueve). Cada tramo de 400 se ordena por número de objeto (diferencias cortas)
-- al llegar a él (PrepTier): así, al acabar el escaneo solo se hace lo mínimo.
local function Arrange(items)
  table.sort(items, function(a, b) return a.imp > b.imp end)
  return items
end
Sync.Arrange = Arrange

function Sync:PrepTier(b)
  local s = floor((b.i - 1) / TIER) * TIER + 1
  if b.tier == s then return end
  b.tier = s
  local e = math.min(#b.items, s + TIER - 1)
  local part = {}
  for i = s, e do
    local it = b.items[i]
    it.pk = it.pk or ParseKey(it.key) or false
    part[#part + 1] = it
  end
  table.sort(part, function(x, y)
    if not x.pk or not y.pk then return y.pk == false and x.pk ~= false end
    return KeyLess(x.pk, y.pk)
  end)
  for i = 1, #part do b.items[s + i - 1] = part[i] end
end

-- Lo que sabes de un objeto tras tu escaneo: banderas y cuerpo ya codificados
function Sync:Record(key, rec, d, now)
  local pk = ParseKey(key)
  if not (pk and d and d.v and d.v > 0) then return nil end
  local it = self:Fill({ key = key, pk = pk }, rec, d, now)
  return it
end

function Sync:Fill(it, rec, d, now)
  if not (d and d.v and d.v > 0) then return nil end
  local v = floor(d.v + 0.5)
  local m = d.m and math.min(32767, floor(d.m * 1000 / v + 0.5)) or 1000
  local q, n = d.q or 0, d.n or 0
  local flags, extra = 0, ""
  local vel, _, sp = ns.PriceDB.MeasuredSales(rec, now)
  if vel then flags, extra = flags + F_VEL, V(math.min(1e7, floor(vel * 100 + 0.5))) end
  if sp and sp <= v * BAIT_X and sp >= v * LOW_X then flags, extra = flags + F_SP, extra .. V(floor(sp * 1000 / v + 0.5)) end
  if d.tr == 1 then flags = flags + F_TRAP1 elseif d.tr == 2 then flags = flags + F_TRAP2 end
  it.v, it.q, it.flags, it.body = v, q, flags, V(v) .. V(m) .. V(q) .. V(n) .. extra
  it.imp = it.imp or v * (vel or math.min(q, 20) * 0.2 + 0.1)
  return it
end

-- Importancia (oro que mueve) sin preparar nada más
local function Importance(rec, d, now)
  local vel = ns.PriceDB.MeasuredSales(rec, now)
  return d.v * (vel or math.min(d.q or 0, 20) * 0.2 + 0.1)
end

-- Tras tu escaneo completo: poner en cola lo sacado de cada objeto escaneado
function Sync:OnFullScan(data)
  local S = self:Store()
  if not S then return end
  local ah = ns.IsNeutral() and "n" or "f"
  local prices = ns.Prices()
  local today, now = ns.Today(), time()
  local items, st = {}, nil
  for key in pairs(data) do
    local rec = prices[key]
    local d = rec and rec.h[today]
    if d and d.v and d.v > 0 then
      items[#items + 1] = { key = key, imp = Importance(rec, d, now) }
      st = st or (rec.s and rec.s.t)
    end
  end
  if #items == 0 then return end
  local t = ServerNow()
  S.last[ah] = { t = t, st = st or time() }
  S.days[ah][today] = true
  Arrange(items)
  for _, name in ipairs({ "guild", "realm" }) do
    if self:Enabled(name) then
      -- cada vía con su propia lista (cada una va por su sitio y prepara los objetos al llegar a ellos)
      local own = {}
      for i = 1, #items do own[i] = { key = items[i].key, imp = items[i].imp } end
      self:Queue(self.routes[name], { kind = "F", ah = ah, t = t, day = today, items = own, i = 1 })
    end
  end
  self:StartTicker()
end

function Sync:Queue(route, batch)
  -- un escaneo nuevo deja viejo lo que quedaba por mandar del anterior de la misma casa
  for i = #route.batches, 1, -1 do
    local b = route.batches[i]
    if b.kind == batch.kind and b.ah == batch.ah then table.remove(route.batches, i) end
  end
  route.batches[#route.batches + 1] = batch
  while #route.batches > 2 do table.remove(route.batches, 1) end -- lo viejo sobra
end

-- Tu último escaneo completo de esa casa (para contestar a una petición)
function Sync:LastScanBatch(ah)
  local S = self:Store()
  local last = S and S.last[ah]
  if not (last and last.st) then return nil end
  local prices = ah == "n" and ns.realm.pricesNeutral or ns.realm.prices
  local day, now = floor(last.st / 86400), time()
  local items = {}
  for key, rec in pairs(prices) do
    local d = rec.s and rec.s.t == last.st and rec.h[day]
    if d and d.v and d.v > 0 then items[#items + 1] = { key = key, imp = Importance(rec, d, now) } end
  end
  if #items == 0 then return nil end
  return { kind = "F", ah = ah, t = last.t, day = day, items = Arrange(items), i = 1 }
end

-- Tu historial de los últimos 14 días (solo días con escaneo completo TUYO: lo recibido de otros no se reenvía)
function Sync:HistoryBatch(ah)
  local prices = ah == "n" and ns.realm.pricesNeutral or ns.realm.prices
  local today, now = ns.Today(), time()
  local items = {}
  for key, rec in pairs(prices) do
    if rec.h then
      local refDay, ref, cnt = nil, nil, 0
      for i = 0, HIST_DAYS do
        local d = rec.h[today - i]
        if d and d.v and d.v > 0 then
          cnt = cnt + 1
          if not refDay then refDay, ref = i, d.v end
        end
      end
      if cnt >= 2 then
        ref = floor(ref + 0.5)
        local mask, devs = 0, {}
        for i = 0, HIST_DAYS do
          local d = rec.h[today - i]
          if d and d.v and d.v > 0 then
            local dev = floor(d.v * 1000 / ref + 0.5) - 1000
            if dev <= 30000 then
              mask = mask + 2 ^ i
              devs[#devs + 1] = V(Z(dev))
            end
          end
        end
        local vel = ns.PriceDB.MeasuredSales(rec, now)
        local q = rec.h[today - refDay].q or 0
        items[#items + 1] = { key = key, v = ref, flags = 0, body = V(ref) .. V(mask) .. table.concat(devs),
          imp = ref * (vel or math.min(q, 20) * 0.2 + 0.1) }
      end
    end
  end
  if #items == 0 then return nil end
  Arrange(items)
  for i = #items, MAX_HIST + 1, -1 do items[i] = nil end -- lo que menos oro mueve se queda fuera
  return { kind = "Y", ah = ah, d0 = today, items = items, i = 1 }
end

------------------------------------------------------------------------
-- Peticiones: quien entra con datos viejos los pide; contestan como mucho 2, por susurro
------------------------------------------------------------------------
local function Nonce()
  local s = ""
  for _ = 1, 5 do local r = math.random(32) s = s .. FIN:sub(r, r) end
  return s
end

-- Hora del último escaneo de otros jugadores que tienes. Si solo llegaron unos pocos objetos (saliste del juego a mitad
-- de la descarga, o acaba de empezar a mandarlo alguien), no cuenta: hay que volver a pedirlo.
function Sync:NewestShared()
  local S = self:Store()
  local r = S and S.recv
  if not r then return 0 end
  return r.n >= math.min(1500, (self.nRec or 0) * 0.3) and r.t or 0
end

-- Para la página Mercado: hora de tu último escaneo completo, hora del último compartido y cómo va la descarga
-- ("asking" = pedido y nadie ha contestado aún, "getting" = llegando)
function Sync:MarketInfo()
  local S = self:Store()
  if not S then return nil, nil, nil end
  local ah = ns.IsNeutral() and "n" or "f"
  local own = S.last[ah] and S.last[ah].st
  local shared = ah == "f" and S.recv and S.recv.t or nil
  local now, state = Clock(), nil
  if self.lastGot and now - self.lastGot < 20 then state = "getting"
  elseif self.req and self.req.nresp == 0 and now - self.req.at < 60 then state = "asking" end
  return own, shared, state
end

-- ¿Te faltan datos? (escaneo de hace más de 2 h, o menos de 7 días de historial tuyo)
function Sync:Request(force)
  local S = self:Store()
  if not S then return false end
  if self.req and Clock() - self.req.at < REQ_LIFE and not force then return false end
  local routeName
  if self:Enabled("realm") and realmR.confirmed == true then routeName = "realm"
  elseif self:Enabled("guild") and IsInGuild and IsInGuild() then routeName = "guild" end
  if not routeName then return false end
  local since = S.last.f and S.last.f.t or 0
  local shared = self:NewestShared()
  if shared > since then since = shared end
  local wantHist = self:OwnScanDays("f") < 7 and ServerNow() - (S.histAt or 0) > 3 * 86400
  if not force and ServerNow() - since < 2 * 3600 and not wantHist then return false end
  local nonce = Nonce()
  self.req = { nonce = nonce, at = Clock(), route = routeName, hist = wantHist or force, resp = {}, nresp = 0, msgs = {} }
  local route = self.routes[routeName]
  table.insert(route.ctl, 1, { m = Head("R", "f") .. "~" .. V(since) .. "~" .. ((wantHist or force) and "h" or "") .. "~" .. nonce })
  self:StartTicker()
  return true
end

-- Alguien pide datos: contestar si tienes algo mejor (y si no lo han hecho ya 2)
function Sync:OnRequest(route, fac, ah, since, flags, nonce, requester)
  if not since or ah ~= "f" or type(nonce) ~= "string" or not nonce:match("^[0-9A-V]+$") then return end
  if not self:SameAH(fac, ah) then return end
  local S = self:Store()
  local c = self.claims[nonce] or { n = 0, at = Clock() }
  self.claims[nonce] = c
  if self.routes.whisper.job or Clock() - (self.answeredAt or -RESPOND_GAP) < RESPOND_GAP then return end
  local last = S.last.f
  local now = ServerNow()
  -- hasta 23 h: es el último mercado que se conoce si nadie ha escaneado después (quien lo recibe admite 24 h)
  local fresh = last and now - last.t <= 23 * 3600 and last.t >= since + 1800
  local late = not (last and now - last.t <= 6 * 3600) and 8 or 0 -- que contesten antes los que lo tienen más nuevo
  local hist = (flags or ""):find("h", 1, true) and self:OwnScanDays("f") >= 5
  if not (fresh or hist) then return end
  if c.pending then return end
  c.pending = true
  C_Timer.After(1 + late + math.random() * 7, function()
    c.pending = false
    if c.n >= 2 or Sync.routes.whisper.job then return end -- ya contestan otros 2
    Sync.answeredAt = Clock()
    local w = Sync.routes.whisper
    w.job = { target = requester, nonce = nonce, at = Clock() }
    wipe(w.batches); wipe(w.ctl)
    if fresh then local b = Sync:LastScanBatch("f") if b then Sync:Queue(w, b) end end
    if hist then local b = Sync:HistoryBatch("f") if b then w.batches[#w.batches + 1] = b end end
    if not w.batches[1] then w.job = nil return end
    Sync.stats.answered = Sync.stats.answered + 1
    -- primero se dice "contesto yo" por la vía de la petición; los susurros empiezan cuando ha salido
    table.insert(route.ctl, 1, { m = Head("A", "f") .. "~" .. nonce, onSent = function()
      if w.job then w.job.startAt = Clock() + 1.5 end
    end })
    Sync:StartTicker()
  end)
end

function Sync:OnAnnounce(nonce, who)
  if type(nonce) ~= "string" then return end
  local c = self.claims[nonce] or { n = 0, at = Clock() }
  self.claims[nonce] = c
  c.n = c.n + 1
  local req = self.req
  if req and req.nonce == nonce and Clock() - req.at < REQ_LIFE and req.nresp < 2 and not req.resp[who] then
    req.resp[who], req.nresp = true, req.nresp + 1
  end
end

-- Por susurro solo se acepta lo de quien contestó a TU petición (y hasta un tope)
function Sync:WhisperOK(who)
  local req = self.req
  if not (req and req.resp[who] and Clock() - req.at < REQ_LIFE) then return false end
  req.msgs[who] = (req.msgs[who] or 0) + 1
  return req.msgs[who] <= MAX_WHISPER
end

------------------------------------------------------------------------
-- Recibir
------------------------------------------------------------------------
function Sync:IsMe(sender)
  local name, realm = SplitName(sender)
  if name ~= UnitName("player") then return false end
  return not realm or NormRealm(realm) == NormRealm(GetRealmName())
end

function Sync:Blocked(who)
  local S = self:Store()
  local b = S and S.block[who:lower()]
  return b ~= nil and (b == true or (type(b) == "number" and b > time()))
end

function Sync:Who(who)
  local S = self:Store()
  local w = S.who[who]
  local now = time()
  if not w then w = { ok = 0, bad = 0, t = now }; S.who[who] = w end
  if now - (w.t or now) > 86400 then w.ok, w.bad, w.t = w.ok / 2, w.bad / 2, now end -- olvido: la mitad cada día
  return w
end

-- Muchos precios absurdos (a más de 2,5x de lo normal): se le ignora 7 días
function Sync:CheckRep(who, w)
  if w.bad >= 15 and w.bad > (w.ok + w.bad) * 0.3 then
    local S = self:Store()
    S.block[who:lower()] = time() + 7 * 86400
    if self.req and self.req.resp[who] then self.req.resp[who] = nil end
    ns.Print(string.format(L["Compartir precios: ignoro los precios de %s durante 7 días (manda muchos precios absurdos)."], who))
  end
end

-- ¿Sus datos son de tu casa de subastas? Neutral: la misma para todos. De facción: en Forever cada facción tiene la
-- suya; en retail es la misma para las dos.
function Sync:SameAH(fac, ah)
  if ah == "n" then return true end
  if ah ~= "f" then return false end
  return not ns.isForever or fac == FactionChar()
end

function Sync:OnAddonMessage(prefix, text, chatType, sender)
  -- (con un valor secreto ni siquiera se puede comparar)
  if Secret(prefix) or prefix ~= PREFIX then return end
  if Secret(text, chatType, sender) then return end
  if type(text) ~= "string" or type(sender) ~= "string" or #text > 255 then return end
  local routeName = chatType == "GUILD" and "guild" or chatType == "CHANNEL" and "realm"
    or chatType == "WHISPER" and "whisper" or nil
  if not routeName or not self:Enabled(routeName) then return end
  local route = self.routes[routeName]
  if self:IsMe(sender) then
    if routeName == "realm" then
      -- eco: el servidor reparte los mensajes del canal
      local first = realmR.confirmed ~= true
      if first and ns.Log then ns.Log("compartir", L["Canal del reino comprobado: los mensajes llegan"]) end
      realmR.confirmed, realmR.waitEcho, realmR.probeDelay = true, nil, 300
      -- que la hermandad sepa que te llega el canal (así no te manda lo mismo dos veces)
      if first and self.helloAt then self:Hello(true) end
      -- el canal acaba de empezar a funcionar (normalmente, nada más entrar al juego): pedir ya los datos que falten
      -- (si ya se pidieron por la hermandad y nadie ha contestado, se piden otra vez por aquí)
      if first and self.started then
        C_Timer.After(2, function()
          if Sync.req and Sync.req.route == "guild" and Sync.req.nresp == 0 then Sync.req = nil end
          Sync:Request()
        end)
      end
    end
    return
  end
  local raw = sender -- tal cual, para contestarle por susurro
  do -- "Nombre-reino" siempre igual, venga de tu reino (sin reino) o de otro
    local n, rl = SplitName(sender)
    sender = n .. "-" .. NormRealm(rl or GetRealmName())
  end
  if self:Blocked(sender) then return end
  -- límite por jugador
  local now = Clock()
  local rt = self.stats.rate[sender]
  if not rt or now - rt.t > 600 then rt = { t = now, n = 0 }; self.stats.rate[sender] = rt end
  rt.n = rt.n + 1
  if routeName ~= "whisper" and rt.n > MAX_MSG_MIN then return end
  local typ, ver, rh, fa, a5, a6, a7 = Split(text, 7)
  if not (rh and fa) then return end
  if not self:Realms()[rh] then return end -- otro reino (los canales pueden cruzar reinos)
  local _, sRealm = SplitName(raw)
  if sRealm and not self.realmSet[RealmHash(sRealm)] then return end
  local p = self.peers[sender] or {}
  self.peers[sender] = p
  p[routeName] = now
  self.stats.peers[sender] = now
  local fac, ah = fa:sub(1, 1), fa:sub(2, 2)
  if ver == "1" then
    -- DealScout 2.0.0: solo el precio normal
    if typ == "D" and routeName ~= "whisper" then self:OnLegacyData(route, fac, ah, D(a5), a6 and (a6 .. (a7 and ("~" .. a7) or "")), sender) end
    return
  end
  if ver ~= PROTO then return end
  if routeName == "whisper" then
    if (typ == "F" or typ == "Y") and self:WhisperOK(sender) then
      local n = RV(a5 or "", 1)
      if typ == "F" then self:OnFull(route, fac, ah, n, a6, sender, true) else self:OnHistory(fac, ah, n, a6, sender) end
    end
    return
  end
  if typ == "F" then
    self:OnFull(route, fac, ah, RV(a5 or "", 1), a6, sender)
  elseif typ == "H" then
    if (fa or ""):find("c", 2, true) or (a5 or ""):find("c", 1, true) then p.chanOK = now end
    if routeName == "guild" and not (a5 or ""):find("r", 1, true) then self:HelloBack() end
  elseif typ == "R" then
    self:OnRequest(route, fac, ah, RV(a5 or "", 1), a6, a7, raw)
  elseif typ == "A" then
    self:OnAnnounce(a5, sender)
  end
end

-- Saludo por la hermandad (para saber quién tiene DealScout y si le llega el canal del reino)
function Sync:Hello(reply)
  if not (self:Enabled("guild") and IsInGuild and IsInGuild()) then return end
  local flags = (reply and "r" or "") .. ((self:Enabled("realm") and realmR.confirmed == true) and "c" or "")
  local g = self.routes.guild
  table.insert(g.ctl, 1, { m = Head("H") .. "~" .. flags })
  self.helloAt = Clock()
  self:StartTicker()
end
function Sync:HelloBack()
  if self.helloPending or Clock() - (self.helloAt or -1e9) < 600 then return end
  self.helloPending = true
  C_Timer.After(1 + math.random() * 7, function() Sync.helloPending = false Sync:Hello(true) end)
end

-- Datos de un escaneo completo (protocolo 2)
function Sync:OnFull(route, fac, ah, t, body, sender, viaWhisper)
  if not (t and type(body) == "string" and self:SameAH(fac, ah)) then return end
  local now = ServerNow()
  if t > now + 300 or t < now - MAX_AGE then return end -- solo escaneos de las últimas 24 h
  -- alguien está mandando datos tan recientes como los tuyos: no hace falta que contestes a la petición
  route.foreignT = math.max(route.foreignT or 0, t)
  local pos, prev, n, got = 1, { item = 0, pet = 0 }, 0, 0
  while pos <= #body and n < MAX_ENTRIES do
    n = n + 1
    local pk, f
    pk, f, pos = DecKeyPart(body, pos, prev)
    if not pk then break end
    local v, mper, q, nl, vel, spper
    v, pos = RV(body, pos); if not v then break end
    mper, pos = RV(body, pos); if not mper then break end
    q, pos = RV(body, pos); if not q then break end
    nl, pos = RV(body, pos); if not nl then break end
    if Has(f, F_VEL) then vel, pos = RV(body, pos); if not vel then break end end
    if Has(f, F_SP) then spper, pos = RV(body, pos); if not spper then break end end
    if v > 0 and v < 1e11 and q <= 1e7 and nl <= 1e6 and mper <= 32767 then
      local rep = {
        v = v, m = floor(v * mper / 1000 + 0.5), q = q, n = nl,
        vel = vel and vel <= 1e7 and vel / 100 or nil,
        sp = spper and spper >= 400 and spper <= 2500 and floor(v * spper / 1000 + 0.5) or nil,
        tr = Has(f, F_TRAP2) and 2 or Has(f, F_TRAP1) and 1 or nil,
      }
      if self:Apply(ah, KeyOf(pk), rep, t, sender) then got = got + 1
      elseif self:Blocked(sender) then break end -- se le acaba de ignorar: el resto del mensaje tampoco vale
    end
  end
  self:Received(ah, t, got)
end

function Sync:Received(ah, t, got)
  if got > 0 then
    self.stats.msgs = self.stats.msgs + 1
    self.dirty = true
    local S = self:Store()
    self.lastGot = Clock()
    if ah == "f" and t then
      -- cuántos objetos han llegado del escaneo más nuevo (los de varios jugadores a la vez cuentan juntos)
      local r = S.recv
      if not r or t > r.t + 1800 then S.recv = { t = t, n = got }
      elseif t >= r.t - 1800 then r.t, r.n = math.max(r.t, t), r.n + got end
    end
  end
end

-- Protocolo 1 (DealScout 2.0.0): "clave=precio" en base 36
function Sync:OnLegacyData(route, fac, ah, t, body, sender)
  if not (t and body and self:SameAH(fac, ah)) then return end
  local now = ServerNow()
  if t > now + 300 or t < now - MAX_AGE then return end
  route.foreignT = math.max(route.foreignT or 0, t)
  local n, got = 0, 0
  for entry in body:gmatch("[^,]+") do
    n = n + 1
    if n > 40 then break end
    local k, v = entry:match("^([^=]+)=([0-9a-z]+)$")
    local key, val = Sync.DecKey(k), D(v)
    if key and val and val > 0 and val < 1e11 then
      if self:Apply(ah, key, { v = val }, t, sender) then got = got + 1
      elseif self:Blocked(sender) then break end
    end
  end
  self:Received(ah, t, got)
end

-- Lo de un jugador sobre un objeto. Devuelve true si se acepta.
function Sync:Apply(ah, key, x, t, who)
  local S = self:Store()
  local prices = ah == "n" and ns.realm.pricesNeutral or ns.realm.prices
  local rec = prices[key]
  local own = rec and ns.PriceDB.OwnRef(rec)
  local w = self:Who(who)
  local v = x.v
  if own then
    -- regla de los 2,5x frente a TU precio normal
    if v > own * BAIT_X or v < own * LOW_X then
      w.bad = w.bad + 1
      self.stats.rejected = self.stats.rejected + 1
      self:CheckRep(who, w)
      return false
    end
    w.ok = w.ok + 1
  end
  local reps = S.rep[ah]
  local r = reps[key]
  if not r then r = {}; reps[key] = r end
  r[who] = { v, t, x.vel, x.sp, x.tr }
  -- como mucho MAX_SENDERS jugadores por objeto: fuera el más antiguo
  local count, oldW, oldT = 0, nil, math.huge
  for ww, y in pairs(r) do
    count = count + 1
    if y[2] < oldT then oldW, oldT = ww, y[2] end
  end
  if count > MAX_SENDERS and oldW then r[oldW] = nil end
  self.stats.got = self.stats.got + 1
  local day = DayOf(t)
  rec = self:Recompute(prices, key, r, day)
  if rec then
    -- lo último que se sabe del mercado de ese objeto (mínimo, unidades, anuncios): del escaneo más reciente
    local d = rec.h[day]
    if x.q and t >= (d.xt or 0) then d.xm, d.xq, d.xl, d.xt = x.m, x.q, x.n, t end
    self:RecomputeSales(rec, r, own)
    ns.PriceDB.Touch(rec)
  end
  return true
end

-- Precio de consenso de un día con lo que han mandado varios jugadores
function Sync:Recompute(prices, key, r, day)
  local list, traps = {}, 0
  for who, x in pairs(r) do
    if DayOf(x[2]) == day and not self:Blocked(who) then
      list[#list + 1] = x[1]
      if x[5] == 2 then traps = traps + 1 end
    end
  end
  local m = Median(list)
  if not m then return nil end
  -- regla de los 2,5x entre ellos: lo que se aleja así de la mediana no cuenta
  local f = {}
  for _, v in ipairs(list) do if v <= m * BAIT_X and v >= m * LOW_X then f[#f + 1] = v end end
  local c = Median(f) or m
  local n = 0
  for _, v in ipairs(f) do if math.abs(v - c) <= c * AGREE then n = n + 1 end end
  local rec = prices[key]
  if not rec then
    if (self.nRec or 0) >= MAX_RECS then return nil end
    rec = { h = {} }
    prices[key] = rec
    self.nRec = (self.nRec or 0) + 1
  end
  local d = rec.h[day]
  if not d then d = {}; rec.h[day] = d end
  d.x, d.xn, d.xa, d.xb = floor(c + 0.5), math.max(1, n), nil, nil
  d.xtr = traps > 0 and traps or nil
  return rec
end

-- Ventas medidas por otros jugadores: solo si coinciden al menos 2 (sin alejarse 2,5x entre ellos), y la más baja
local function Agreeing(list)
  if #list < 2 then return nil end
  local m = Median(list)
  local f = {}
  for _, v in ipairs(list) do if v <= m * BAIT_X and v >= m * LOW_X then f[#f + 1] = v end end
  if #f < 2 then return nil end
  table.sort(f)
  return f[1], #f
end

function Sync:RecomputeSales(rec, r, own)
  local vels, sps, newest = {}, {}, 0
  for who, x in pairs(r) do
    if not self:Blocked(who) then
      if x[3] then vels[#vels + 1] = x[3]; newest = math.max(newest, x[2]) end
      if x[4] and (not own or (x[4] <= own * BAIT_X and x[4] >= own * LOW_X)) then sps[#sps + 1] = x[4] end
    end
  end
  local vel, n = Agreeing(vels)
  if vel then
    local sp = Agreeing(sps)
    if not (rec.xv and rec.xv.vel) then self.stats.vel = self.stats.vel + 1 end
    rec.xv = { vel = floor(vel * 100 + 0.5) / 100, sp = sp and floor(sp + 0.5) or nil, n = n, t = time() }
  end
end

-- Historial recibido por susurro (días pasados). Cada día: primer jugador = peso de uno; si un segundo coincide
-- (menos de un 20% de diferencia), cuenta como confirmado por 2.
function Sync:OnHistory(fac, ah, d0, body, sender)
  if not (d0 and type(body) == "string" and self:SameAH(fac, ah)) then return end
  local today = ns.Today()
  if d0 > today + 1 or d0 < today - 1 then return end
  local prices = ah == "n" and ns.realm.pricesNeutral or ns.realm.prices
  local w = self:Who(sender)
  local h = WhoHash(sender)
  local pos, prev, n, got = 1, { item = 0, pet = 0 }, 0, 0
  while pos <= #body and n < MAX_ENTRIES do
    n = n + 1
    local pk, mask, ref
    pk, _, pos = DecKeyPart(body, pos, prev)
    if not pk then break end
    ref, pos = RV(body, pos); if not ref or ref <= 0 or ref >= 1e11 then break end
    mask, pos = RV(body, pos); if not mask or mask >= 2 ^ (HIST_DAYS + 1) then break end
    local key = KeyOf(pk)
    local rec = prices[key]
    local own = rec and ns.PriceDB.OwnRef(rec)
    local ok = true
    for i = 0, HIST_DAYS do
      if Has(mask, 2 ^ i) then
        local dz
        dz, pos = RV(body, pos)
        if not dz then ok = false break end
        local v = floor(ref * (1000 + UZ(dz)) / 1000 + 0.5)
        local day = d0 - i
        if v > 0 and day < today and day > today - HIST_DAYS - 1 then
          if own and (v > own * BAIT_X or v < own * LOW_X) then
            w.bad = w.bad + 1
            self.stats.rejected = self.stats.rejected + 1
          else
            if own then w.ok = w.ok + 1 end
            rec = self:MergeDay(prices, key, rec, day, v, h)
            if rec then got = got + 1 end
          end
        end
      end
    end
    if not ok then break end
  end
  self:CheckRep(sender, w)
  if got > 0 then
    self.stats.hist = self.stats.hist + got
    self.dirty = true
    local S = self:Store()
    if self.stats.hist >= 100 then S.histAt = ServerNow() end
  end
end

function Sync:MergeDay(prices, key, rec, day, v, h)
  if not rec then
    if (self.nRec or 0) >= MAX_RECS then return nil end
    rec = { h = {} }
    prices[key] = rec
    self.nRec = (self.nRec or 0) + 1
  end
  local d = rec.h[day]
  if not d then d = {}; rec.h[day] = d end
  if d.v then return rec end -- tu escaneo de ese día manda
  if d.x and not d.xa then return rec end -- ese día ya lo dan los escaneos en directo
  if not d.x then
    d.x, d.xn, d.xa = v, 1, h
  elseif d.xa ~= h and not d.xb then
    d.xb = h
    if math.abs(v - d.x) <= math.max(v, d.x) * AGREE then
      d.x, d.xn = floor((d.x + v) / 2 + 0.5), 2
    end
  end
  ns.PriceDB.Touch(rec)
  return rec
end

ns.On("CHAT_MSG_ADDON", function(...) Sync:OnAddonMessage(...) end)
ns.On("CHAT_MSG_CHANNEL_NOTICE", function(...) Sync:OnChannelNotice(...) end)
ns.On("PLAYER_ENTERING_WORLD", function()
  if Sync.started then return end
  Sync.started = true
  -- unos segundos después de entrar: que los canales del juego (General, Comercio) cojan antes sus números
  C_Timer.After(12, function()
    Sync.realmSet = nil -- los reinos conectados ya se conocen
    Sync:Realms()
    Sync:ApplySettings()
  end)
  C_Timer.After(20, function() Sync:Hello() end)
  -- pedir el último escaneo: por el canal del reino en cuanto se comprueba que funciona (OnAddonMessage); si a los
  -- 40 s no lo ha hecho, por la hermandad. Si no contesta nadie, se repite más tarde: puede entrar alguien que lo tenga
  C_Timer.After(40, function() Sync:Request() end)
  local wait = 600
  local function Again()
    local r = Sync.req
    if r and r.nresp == 0 and Clock() - r.at > 500 then Sync.req = nil end
    Sync:Request() -- (no pide nada si lo que tienes es reciente)
    wait = math.min(3600, wait * 2)
    C_Timer.After(wait, Again)
  end
  C_Timer.After(wait, Again)
end)
ns.On("ADDON_RESTRICTION_STATE_CHANGED", function()
  -- al acabar un bloqueo de chat (Midnight), volver a entrar en el canal si hacía falta
  if not Lockdown() and Sync.started and Sync:Enabled("realm") and not realmR.joined then Sync:JoinChannel() end
end)

-- Aplicar los ajustes (entrar o salir del canal)
function Sync:ApplySettings()
  if self:Enabled("realm") then
    realmR.dead = nil
    self:JoinChannel()
  elseif realmR.joined then
    self:LeaveChannel()
  end
  for name, route in pairs(self.routes) do
    if not self:Enabled(name) then wipe(route.batches); wipe(route.ctl); route.job = nil end
  end
  if self:Enabled("guild") or self:Enabled("realm") then self:StartTicker() end
end

------------------------------------------------------------------------
-- Estado y comando /dealscout share
------------------------------------------------------------------------
function Sync:StatusLines()
  local LS = {}
  local S = self:Store() or { rep = {}, block = {} }
  local chan
  if not self:Enabled("realm") then chan = L["desactivado"]
  elseif realmR.dead then chan = L["sin canal ("] .. tostring(realmR.dead) .. ")"
  elseif not realmR.joined then chan = L["entrando en el canal..."]
  elseif realmR.confirmed == true then chan = L["funciona (canal "] .. realmR.joined .. ")"
  elseif realmR.confirmed == false then chan = L["el servidor no reparte los mensajes del canal ahora; se vuelve a probar solo"]
  else chan = L["comprobando el canal..."] end
  LS[#LS + 1] = L["Reino: "] .. chan .. string.format(L[" - %d mensajes enviados, %d objetos en cola"], self.routes.realm.sent,
    self:Pending(self.routes.realm))
  local g = self:Enabled("guild") and (IsInGuild and IsInGuild() and L["activado"] or L["activado (no estás en una hermandad)"])
    or L["desactivado"]
  if self:Enabled("guild") and IsInGuild and IsInGuild() and not self:GuildNeeded() then
    g = g .. L[" (no hace falta: los de tu hermandad con DealScout reciben el canal del reino)"]
  end
  LS[#LS + 1] = L["Hermandad: "] .. g .. string.format(L[" - %d mensajes enviados, %d objetos en cola"], self.routes.guild.sent,
    self:Pending(self.routes.guild))
  local peers = 0
  for _, t in pairs(self.stats.peers) do if Clock() - t < PEER_AGE then peers = peers + 1 end end
  LS[#LS + 1] = string.format(L["Recibido en esta sesión: %d precios aceptados, %d descartados (más de 2,5x lo normal)"] ..
    L[" de %d jugadores"], self.stats.got, self.stats.rejected, peers)
  LS[#LS + 1] = string.format(L["Historial recibido: %d días-objeto. Ventas medidas por otros (2 o más coinciden): %d objetos."],
    self.stats.hist, self.stats.vel)
  local w = self.routes.whisper
  LS[#LS + 1] = string.format(L["Peticiones contestadas: %d%s"], self.stats.answered,
    w.job and string.format(L[" (mandando ahora: %d objetos en cola)"], self:Pending(w)) or "")
  if self.req and Clock() - self.req.at < REQ_LIFE then
    LS[#LS + 1] = string.format(L["Tu petición de datos: contestan %d jugadores"], self.req.nresp)
  end
  local nk = 0
  for _, reps in pairs(S.rep) do for _ in pairs(reps) do nk = nk + 1 end end
  LS[#LS + 1] = string.format(L["Objetos con precios de otros jugadores (últimas 26 h): %d"], nk)
  local bl = {}
  for who, b in pairs(S.block) do
    if self:Blocked(who) then bl[#bl + 1] = who .. (b == true and "" or (L[" hasta "] .. date("%d/%m", b))) end
  end
  if #bl > 0 then LS[#LS + 1] = L["Ignorados: "] .. table.concat(bl, ", ") end
  if self.cantSend then LS[#LS + 1] = L["Tu cuenta no puede enviar mensajes de addon: solo recibes."] end
  return LS
end

local function FindName(S, name)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil end
  local n, rl = SplitName(name)
  return n .. "-" .. NormRealm(rl or GetRealmName())
end

function Sync:Command(rest)
  rest = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local s = ns.settings
  local a, b = rest:match("^(%S*)%s*(.-)$")
  local ALIAS = { reino = "realm", hermandad = "guild", bloquear = "block", desbloquear = "unblock", pedir = "request" }
  a = ALIAS[a] or a
  if a == "realm" and (b == "on" or b == "off") then
    s.syncRealm = b == "on"
    self:ApplySettings()
    ns.Print(L["Compartir precios con todo el reino:"], s.syncRealm and L["ACTIVADO"] or L["desactivado"])
  elseif a == "guild" and (b == "on" or b == "off") then
    s.syncGuild = b == "on"
    self:ApplySettings()
    ns.Print(L["Compartir precios con la hermandad:"], s.syncGuild and L["ACTIVADO"] or L["desactivado"])
  elseif rest == "on" or rest == "off" then
    s.syncRealm, s.syncGuild = rest == "on", rest == "on"
    self:ApplySettings()
    ns.Print(L["Compartir precios (reino y hermandad):"], rest == "on" and L["ACTIVADO"] or L["desactivado"])
  elseif a == "request" then
    if self:Request(true) then
      ns.Print(L["Pidiendo el último escaneo y el historial a otros jugadores (contestan como mucho 2)."])
    else
      ns.Print(L["No se puede pedir ahora: hace falta el canal del reino funcionando o estar en una hermandad."])
    end
  elseif a == "block" or a == "unblock" then
    local S = self:Store()
    local who = FindName(S, b)
    if not who then ns.Print(L["Escribe el nombre: /dealscout share "] .. a .. L[" Nombre"]) return end
    -- se guarda en minúsculas (Nombre-reino): se busca sin distinguir mayúsculas
    who = who:lower()
    if a == "block" then
      S.block[who] = true
      ns.Print(L["Compartir precios: ignoro a "] .. who .. ".")
    else
      S.block[who] = nil
      ns.Print(L["Compartir precios: vuelvo a aceptar los precios de "] .. who .. ".")
    end
  else
    ns.Print(L["Compartir precios con otros jugadores:"])
    for _, l in ipairs(self:StatusLines()) do ns.Print("  " .. l) end
    ns.Print(L["  /dealscout share on|off  -  realm on|off  -  guild on|off  -  request  -  block|unblock Nombre"])
  end
end

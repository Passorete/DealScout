-- DealScout: registro interno e informe de diagnóstico
-- Guarda lo que va pasando (mensajes, fases del escaneo, compras, errores de Lua del addon) en
-- DealScoutDB.log para poder revisarlo luego. /dealscout informe abre un texto listo para copiar y pegar.
-- No guarda nada de otros addons ni datos de la cuenta: solo lo que hace DealScout.
local ADDON, ns = ...
local L = ns.L
local Log = ns.Module("Report")

local MAX_ENTRIES = 600
local MAX_ERRORS = 40
local REPORT_LINES = 180
local pending = {} -- lo registrado antes de cargar la base de datos

------------------------------------------------------------------------
-- Texto limpio (sin colores, enlaces ni texturas; monedas como g/s/c)
------------------------------------------------------------------------
local function Clean(v)
  local s = tostring(v)
  s = s:gsub("|[TA][^|]-[Gg]old[^|]-|[ta]", "g")
  s = s:gsub("|[TA][^|]-[Ss]ilver[^|]-|[ta]", "s")
  s = s:gsub("|[TA][^|]-[Cc]opper[^|]-|[ta]", "c")
  s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("|H.-|h(.-)|h", "%1")
  s = s:gsub("|n", " ")
  return s
end
Log.Clean = Clean
ns.LogClean = Clean

local function Store()
  return DealScoutDB and DealScoutDB.log
end

local function Add(e)
  local LS = Store()
  if not LS then
    if #pending < 100 then pending[#pending + 1] = e end
    return
  end
  local list = LS.entries
  local last = list[#list]
  -- mensajes repetidos seguidos: se cuentan en vez de repetirse
  if last and last.m == e.m and last.c == e.c then
    last.n, last.t = (last.n or 1) + 1, e.t
    return
  end
  list[#list + 1] = e
  if #list > MAX_ENTRIES then
    local drop = #list - MAX_ENTRIES
    for i = 1, #list - drop do list[i] = list[i + drop] end
    for i = #list, #list - drop + 1, -1 do list[i] = nil end
  end
end

-- ns.Log("escaneo", "texto", ...) - categoría corta + mensaje
function ns.Log(cat, ...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = Clean((select(i, ...))) end
  local m = table.concat(parts, " ")
  if #m > 500 then m = m:sub(1, 500) .. "..." end
  Add({ t = time(), c = cat or "-", m = m })
end

-- Errores de Lua del addon (con su traza), sin repetir el mismo mil veces
function ns.LogError(where, err, stack)
  local msg = Clean(err)
  ns.Log("ERROR", (where or "?") .. ": " .. msg)
  if ns.Telemetry and ns.Telemetry.Error then pcall(ns.Telemetry.Error, ns.Telemetry, where, msg, stack) end
  local LS = Store()
  if not LS then return end
  for _, e in ipairs(LS.errors) do
    if e.m == msg then
      e.n, e.t = (e.n or 1) + 1, time()
      return
    end
  end
  local st = stack and Clean(stack) or nil
  if st and #st > 1200 then st = st:sub(1, 1200) .. "..." end
  table.insert(LS.errors, { t = time(), w = where, m = msg, s = st, v = ns.version })
  while #LS.errors > MAX_ERRORS do table.remove(LS.errors, 1) end
end

------------------------------------------------------------------------
-- Errores de Lua: se apuntan los que vienen de DealScout y se pasan al gestor normal
-- (BugSack, el aviso de Blizzard...) para no cambiar nada de cómo los ves.
------------------------------------------------------------------------
local function HookErrors()
  if Log.hooked or not geterrorhandler or not seterrorhandler then return end
  Log.hooked = true
  local prev = geterrorhandler()
  local inside = false
  pcall(seterrorhandler, function(msg, ...)
    if not inside and type(msg) == "string" and msg:find(ADDON, 1, true) then
      inside = true
      pcall(ns.LogError, "lua", msg, debugstack and debugstack(3, 12, 0))
      inside = false
    end
    if prev then return prev(msg, ...) end
  end)
end

function Log:OnInit()
  local db = DealScoutDB
  db.log = db.log or {}
  db.log.entries = db.log.entries or {}
  db.log.errors = db.log.errors or {}
  for _, e in ipairs(pending) do Add(e) end
  wipe(pending)
  HookErrors()
end

ns.On("PLAYER_LOGIN", function()
  local version, build, _, toc = GetBuildInfo()
  ns.Log("sesion", string.format(L["Inicio - DealScout %s - cliente %s (%s, interfaz %s)%s - %s - %s"],
    tostring(ns.version), tostring(version), tostring(build), tostring(toc), ns.isForever and L[" Forever"] or "",
    tostring(GetLocale and GetLocale() or "?"), tostring(ns.scope)))
end)
ns.On("AUCTION_HOUSE_SHOW", function() ns.Log("subasta", L["Casa de subastas abierta:"], ns.AHLabel and ns.AHLabel() or "") end)
ns.On("AUCTION_HOUSE_CLOSED", function() ns.Log("subasta", L["Casa de subastas cerrada"]) end)

function Log:Clear()
  local LS = Store()
  if LS then wipe(LS.entries) wipe(LS.errors) end
  ns.Print(L["Registro borrado."])
end

------------------------------------------------------------------------
-- Comprobación de lo que el cliente ofrece (clave en WoW Forever, donde la API no está documentada)
------------------------------------------------------------------------
local AH_API = {
  "ReplicateItems", "GetNumReplicateItems", "GetReplicateItemInfo", "GetReplicateItemLink",
  "SendBrowseQuery", "RequestMoreBrowseResults", "HasFullBrowseResults", "GetBrowseResults",
  "SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo",
  "GetNumItemSearchResults", "GetItemSearchResultInfo", "GetItemCommodityStatus",
  "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase", "PlaceBid",
  "PostItem", "PostCommodity", "CalculateItemDeposit", "CalculateCommodityDeposit", "IsSellItemValid",
  "QueryOwnedAuctions", "GetNumOwnedAuctions", "GetOwnedAuctionInfo", "CancelAuction",
  "IsThrottledMessageSystemReady", "SupportsCopperValues", "GetAvailablePostCount", "ConfirmPostItem",
  "ConfirmPostCommodity", "GetCancelCost", "CanCancelAuction", "GetItemKeyFromItem", "GetItemKeyInfo", "MakeItemKey",
  "GetReplicateItemTimeLeft",
}
local EVENTS = {
  "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
  "BID_ADDED", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_POST_WARNING", "AUCTION_MULTISELL_START",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "OWNED_AUCTIONS_UPDATED",
}
local OTHER_ADDONS = { "Auctionator", "TradeSkillMaster", "Auctioneer", "aux-addon", "OribosExchange",
  "TheUndermineJournal", "Journalator", "BugSack", "ElvUI" }

local function AddonLoaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  return IsAddOnLoaded and IsAddOnLoaded(name)
end

-- Al abrir la casa de subastas por primera vez en la sesión: avisa si falta algo importante
local CRITICAL = {
  ReplicateItems = L["el escaneo completo"], SendBrowseQuery = L["el escaneo rápido"],
  StartCommoditiesPurchase = L["comprar materiales"], PlaceBid = L["comprar objetos"],
  PostCommodity = L["publicar materiales"], PostItem = L["publicar objetos"],
}
ns.On("AUCTION_HOUSE_SHOW", function()
  if Log.apiChecked then return end
  Log.apiChecked = true
  local missing, badEvents = Log:CheckAPI()
  if #missing == 0 and #badEvents == 0 then return end
  ns.Log("api", L["Faltan funciones: "] .. table.concat(missing, ", ") .. L[" | eventos: "] .. table.concat(badEvents, ", "))
  local lost = {}
  for _, f in ipairs(missing) do if CRITICAL[f] then lost[#lost + 1] = CRITICAL[f] end end
  if #lost > 0 then
    ns.Print(L["|cffffb35cAviso:|r este cliente no ofrece lo necesario para "] .. table.concat(lost, ", ") ..
      L[". Escribe /dealscout report y envíalo para adaptarlo."])
  end
end)

function Log:CheckAPI()
  local missing, badEvents = {}, {}
  local AH = C_AuctionHouse or {}
  for _, f in ipairs(AH_API) do
    if type(AH[f]) ~= "function" then missing[#missing + 1] = f end
  end
  if C_EventUtils and C_EventUtils.IsEventValid then
    for _, ev in ipairs(EVENTS) do
      if not C_EventUtils.IsEventValid(ev) then badEvents[#badEvents + 1] = ev end
    end
  end
  return missing, badEvents
end

------------------------------------------------------------------------
-- Informe completo (texto plano, para copiar y pegar)
------------------------------------------------------------------------
local function Date(t) return t and t > 0 and date("%d/%m %H:%M:%S", t) or "-" end
local function G(c) c = tonumber(c) return c and string.format("%.2fg", c / 10000) or "-" end

local function Capture(out, fn)
  local lines = {}
  ns.printSink = lines
  local ok, err = pcall(fn)
  ns.printSink = nil
  for _, l in ipairs(lines) do out[#out + 1] = "  " .. l end
  if not ok then out[#out + 1] = L["  (fallo al obtener esto: "] .. Clean(err) .. ")" end
end

local function Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

function Log:Report()
  local o = {}
  local function add(fmt, ...) o[#o + 1] = select("#", ...) > 0 and string.format(fmt, ...) or fmt end
  local version, build, bdate, toc = GetBuildInfo()

  add(L["=== INFORME DEALSCOUT ==="])
  add(L["Fecha: %s"], date("%d/%m/%Y %H:%M"))
  add(L["DealScout %s - cliente %s build %s (%s) interfaz %s%s - idioma %s"],
    tostring(ns.version), tostring(version), tostring(build), tostring(bdate), tostring(toc),
    ns.isForever and L[" [WoW Forever]"] or "", tostring(GetLocale and GetLocale() or "?"))
  add(L["Ámbito: %s - casa: %s - abierta: %s"], tostring(ns.scope), ns.AHLabel and ns.AHLabel() or "?", tostring(ns.ahOpen))
  local others = {}
  for _, a in ipairs(OTHER_ADDONS) do if AddonLoaded(a) then others[#others + 1] = a end end
  add(L["Otros addons relevantes cargados: %s"], #others > 0 and table.concat(others, ", ") or L["ninguno"])

  add("")
  add(L["--- API del cliente ---"])
  local missing, badEvents = self:CheckAPI()
  add(L["Funciones de subasta que faltan: %s"], #missing > 0 and table.concat(missing, ", ") or L["ninguna"])
  add(L["Eventos que el cliente no reconoce: %s"], #badEvents > 0 and table.concat(badEvents, ", ") or L["ninguno"])

  add("")
  add(L["--- Ajustes cambiados (valor de fábrica entre paréntesis) ---"])
  local changed = {}
  for k, def in pairs(ns.defaults) do
    local v = ns.settings and ns.settings[k]
    if v ~= def then changed[#changed + 1] = string.format("%s=%s (%s)", k, tostring(v), tostring(def)) end
  end
  table.sort(changed)
  add(#changed > 0 and table.concat(changed, "; ") or L["ninguno"])

  add("")
  add(L["--- Cómo compra ahora ---"])
  local ok = pcall(function()
    local prof = ns.Profile and ns.Profile()
    add(L["Perfil: %s - oro: %s - máximo por objeto: %s - beneficio mínimo: %s - mínimo vendedor: %s"],
      prof and prof.name or L["personalizado"], G(ns.Liquid()), G(ns.DealBudget()), G(ns.MinProfit()),
      G(ns.MinVendorProfit()))
    local S = ns.Scanner
    add(L["Tiempo restante de las subastas legible: %s"], S and S.timeLeftKnown == nil and L["aún no escaneado"]
      or tostring(S and S.timeLeftKnown))
    local learned, durs = {}, {}
    for i = 1, 3 do
      durs[#durs + 1] = ns.DurationLabel(i)
      if ns.db and ns.db.durHours and ns.db.durHours[i] then learned[#learned + 1] = ns.DurationLabel(i) end
    end
    local bands = ns.TimeLeftBands()
    local E = Enum and Enum.AuctionHouseTimeLeftBand or {}
    local lb, vb = bands[E.Long or 2], bands[E.VeryLong or 3]
    add(L["Duraciones: %s (comprobadas al publicar: %s) - venta: %s - tramos largo %g-%gh, muy largo %g-%gh%s"],
      table.concat(durs, "/"), #learned > 0 and table.concat(learned, ", ") or L["ninguna"],
      ns.DurationLabel(ns.settings.postDuration or 0), lb[1], lb[2], vb[1], vb[2],
      (C_AuctionHouse and C_AuctionHouse.GetTimeLeftBandInfo) and L[" (del cliente)"] or L[" (textos del juego)"])
    add(L["Comisión: %d%% (neutral %d%%) - depósito: %s"], math.floor((ns.settings.ahCut or 0.05) * 100 + 0.5),
      math.floor((ns.settings.neutralCut or 0.15) * 100 + 0.5),
      (C_AuctionHouse and C_AuctionHouse.CalculateItemDeposit) and L["lo calcula el juego"] or L["estimado"])
    local dd = ns.db and ns.db.deliveryDelay
    add(L["Precios: %s - publicar objetos: %s%s"], ns.CopperOK() and L["al cobre"] or L["solo platas enteras (el juego no admite cobres)"],
      (ns.db and ns.db.itemPostMode == "total") and L["precio del montón (aprendido)"] or L["precio por unidad (como Blizzard)"],
      dd and string.format(L[" - entrega por correo: compras %ds, canceladas %ds (del juego)"], dd.buy or 0, dd.cancel or 0) or "")
    local wr, ui = ns.SecondsUntilWeeklyReset(), ns.AHUpdateInfo()
    add(L["Mantenimiento semanal: %s - actualización de la casa avisada por el juego: %s"],
      wr and string.format(L["dentro de %.1f h (reinicio semanal del juego)"], wr / 3600) or L["el juego no lo da"],
      ui and ("sí, " .. ns.AHUpdateText(ui) .. (ui.sure and "" or L[" (no cuadra con el reinicio semanal)"])) or L["no"])
    local n, withVel, zero, known = 0, 0, 0, 0
    for _, rec in pairs(ns.Prices and ns.Prices() or {}) do
      n = n + 1
      local k = rec.vk or rec.bk
      if k then
        withVel = withVel + 1
        local hrs = (k[2] or 0) * 24
        if (k[1] or 0) >= 1 or hrs >= ns.PriceDB.MIN_OBS_H then
          known = known + 1
          if (k[1] or 0) < 0.05 then zero = zero + 1 end
        end
      end
    end
    add(L["Ventas medidas: %d de %d objetos con algún dato - fiables: %d (de ellos sin ventas: %d)%s"],
      withVel, n, known, zero, ns.velReset and string.format(L[" - reiniciadas al actualizar (%d)"], ns.velReset) or "")
    local bt = ns.realm and ns.realm.bait
    add(L["Ventas cebo ignoradas (más de %.1f veces lo normal: bots que compran oro): %s"], ns.PriceDB.BAIT_X,
      bt and bt.n > 0 and string.format(L["%d uds en %d %s"], math.max(1, math.floor(bt.n + 0.5)), bt.items,
        bt.items == 1 and L["ocasión"] or L["ocasiones"]) or L["ninguna"])
    if ns.Trap then pcall(ns.Trap.Report, ns.Trap, add) end
    if ns.Gear then pcall(ns.Gear.Report, ns.Gear, add) end
    local cal = ns.Ledger and ns.Ledger.Calibration and ns.Ledger:Calibration()
    if cal and cal.n > 0 then
      local parts, lims = {}, ns.Ledger.CAL_BANDS
      for i, b in ipairs(cal.bands) do
        if b.n > 0 then
          local lo, hi = lims[i - 1] or 0, lims[i] or 1
          parts[#parts + 1] = string.format(L["%d-%d%%: previsto %d%%, vendido %d%% (%d)"], math.floor(lo * 100 + 0.5),
            math.floor(hi * 100 + 0.5), math.floor(b.pred / b.q * 100 + 0.5), math.floor(b.sold / b.q * 100 + 0.5), b.n)
        end
      end
      add(L["Acierto al vender (%d publicaciones terminadas, %d uds): previsto %d%%, vendido %d%% - %s"], cal.n, cal.q,
        math.floor(cal.pred / cal.q * 100 + 0.5), math.floor(cal.sold / cal.q * 100 + 0.5), table.concat(parts, "; "))
    else
      add(L["Acierto al vender: aún no hay publicaciones terminadas con previsión (abre el buzón para contar las ventas)"])
    end
  end)
  if not ok then add(L["(no se pudo calcular)"]) end

  add("")
  add(L["--- Datos guardados ---"])
  local r = ns.realm or {}
  local hist = r.history or {}
  local scans = hist.scans or {}
  add(L["Objetos con precio: %d (facción) / %d (neutral) - escaneos en historial: %d"],
    Count(r.prices), Count(r.pricesNeutral), #scans)
  add(L["Último escaneo completo de la cuenta: %s"], Date(ns.db and ns.db.lastFullScan))
  local S = ns.Scanner
  if S then
    local ls = S.LastScan and S:LastScan()
    if ls then
      add(L["Últimos chollos guardados: %d (%s)"], ls.list and #ls.list or 0, Date(ls.t))
    end
    local op = r[ns.IsNeutral() and "oppsNeutral" or "opps"]
    add(L["Chollos en lista ahora: %d - oportunidades de inversión: %d (%s)"], #(S.deals or {}),
      op and op.list and #op.list or 0, Date(op and op.t))
  end

  if ns.Sync then
    add("")
    add(L["--- Compartir precios ---"])
    local okS, lines = pcall(ns.Sync.StatusLines, ns.Sync)
    if okS then for _, l in ipairs(lines) do add("%s", l) end else add(L["(no se pudo leer)"]) end
  end

  add("")
  add(L["--- Estado del escaneo y de la compra ---"])
  if S and S.Diagnose then Capture(o, function() S:Diagnose() end) end

  add("")
  add(L["--- Mejores chollos del último escaneo (para revisar la lógica) ---"])
  local last = scans[#scans]
  if last then
    add(L["Escaneo %s: %s subastas, %s objetos, %s chollos, casa %s"], Date(last.t), tostring(last.a), tostring(last.i),
      tostring(last.d), tostring(last.ah))
    for i, d in ipairs(last.top or {}) do
      if i > 15 then break end
      add(L["  %s | %s x%s | compra %s | mercado %s | venta realista %s | beneficio real %s | fiab %s | %s"],
        tostring(d.n or d.id), tostring(d.k), tostring(d.rq or d.q), G(d.b), G(d.mv), G(d.v), G(d.rp or d.p),
        type(d.cf) == "number" and string.format("%.2f", d.cf) or tostring(d.cf or "-"), tostring(d.s))
    end
  else
    add(L["Sin escaneos completos guardados todavía."])
  end

  local cut = S and S.LastScan and S:LastScan()
  cut = cut and cut.cut or {}
  add("")
  add(L["--- Quitados por el filtro de chollos: %d ---"], #cut)
  for i = 1, math.min(15, #cut) do
    local c = cut[i]
    add("  %s | %s | %s | %s", tostring(c.name or c.itemID), tostring(c.key), G(c.best), Clean(c.why))
  end

  add("")
  add(L["--- Resultados reales de tus compras con DealScout ---"])
  if ns.Ledger then
    local ok, rows, spent, earned = pcall(ns.Ledger.Summary, ns.Ledger)
    if ok and rows then
      local res = ns.Ledger:Results()
      local st = { gana = 0, pierde = 0, atascado = 0, pendiente = 0 }
      for _, x in pairs(res) do if x.status then st[x.status] = (st[x.status] or 0) + 1 end end
      add(L["Gastado %s - cobrado %s - objetos: %d ganan, %d pierden, %d atascados, %d pendientes"],
        G(spent), G(earned), st.gana, st.pierde, st.atascado, st.pendiente)
      local bad = 0
      for i = #rows, 1, -1 do
        local x = rows[i]
        if x.profit < 0 and (x.status == "pierde" or x.status == "atascado") then
          bad = bad + 1
          if bad > 10 then break end
          add(L["  %s: %s (%s, compradas %d, vendidas %d)"], tostring(x.name), G(x.profit), tostring(x.status), x.bq, x.sq)
        end
      end
    end
  end
  if ns.History and ns.History.Calibration then
    local ok, calib = pcall(ns.History.Calibration, ns.History)
    if ok and type(calib) == "table" then
      local parts = {}
      local tot = calib._total
      if tot and tot.n > 0 then parts[#parts + 1] = string.format(L["TOTAL %d/%d"], tot.hits, tot.n) end
      for src, c in pairs(calib) do
        if src == "_total" then c = nil end
        if type(c) == "table" and c.n and c.n > 0 then
          parts[#parts + 1] = string.format("%s %d/%d", tostring(src), c.hits or 0, c.n)
        end
      end
      table.sort(parts)
      add(L["Aciertos de chollos pasados (precio a los 1-4 días): %s"], #parts > 0 and table.concat(parts, ", ") or L["aún sin datos"])
    end
  end

  add("")
  add(L["--- Profesiones ---"])
  if ns.Crafting and ns.Crafting.Diagnose then Capture(o, function() ns.Crafting:Diagnose() end) end

  local LS = Store() or { entries = {}, errors = {} }
  add("")
  add(L["--- Errores de Lua de DealScout (%d) ---"], #LS.errors)
  for _, e in ipairs(LS.errors) do
    add("[%s] x%d v%s %s: %s", Date(e.t), e.n or 1, tostring(e.v), tostring(e.w), e.m)
    if e.s then add(L["    traza: %s"], (e.s:gsub("\n", " / "))) end
  end

  add("")
  add(L["--- Registro (últimas %d líneas) ---"], REPORT_LINES)
  local from = math.max(1, #LS.entries - REPORT_LINES + 1)
  for i = from, #LS.entries do
    local e = LS.entries[i]
    add("%s [%s] %s%s", Date(e.t), e.c, e.m, (e.n and e.n > 1) and (" (x" .. e.n .. ")") or "")
  end
  add(L["=== FIN ==="])
  return table.concat(o, "\n")
end

function Log:Show()
  local text = self:Report()
  ns.UI:ShowExport(text, L["Informe de DealScout  -  Ctrl+C para copiar y pégalo en el chat"],
    string.format(L["Informe listo (%d líneas). Ctrl+C para copiar."], select(2, text:gsub("\n", "")) + 1))
end

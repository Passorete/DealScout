-- DealScout: bajadas de precio TRAMPA (v1.16)
--
-- La jugada: alguien pone unas pocas unidades muy por debajo de lo normal. Quien vende con Auctionator (o
-- cualquier addon que "iguala al más barato") publica al mismo precio o 1 cobre menos. Entonces el tramposo
-- compra TODO ese tramo barato (el suyo y el de los que le han seguido) y lo vuelve a poner al precio normal.
-- Las víctimas han regalado su mercancía y él se queda la diferencia.
--
-- Cómo se ve en la casa de subastas (y lo que mira DealScout):
--  * un TRAMO BARATO (por debajo del 85% del precio normal de los días anteriores) con poca cantidad;
--  * encima, un HUECO claro y luego el MURO de siempre al precio normal: el resto del mercado no se ha movido
--    (si de verdad bajara el precio, bajaría todo el mundo y el tramo barato sería la mayor parte);
--  * SEGUIDORES: varios vendedores distintos pegados al mismo precio (Auctionator iguala o rebaja 1 cobre);
--  * es NUEVO (en el escaneo anterior no estaba) y DURA POCO: a las pocas horas el tramo barato desaparece de
--    golpe (BARRIDO) mientras el muro sigue ahí; si sigue ahí más de un día y medio, era un precio de verdad;
--  * el que la pone suele repetir: DealScout apunta quién era (con barridos confirmados) y le reconoce a la
--    siguiente.
--
-- Qué hace DealScout con una bajada trampa:
--  * el precio normal y las ventas medidas NO se mueven por ella (ni el tramo barato ni su barrido);
--  * al vender: no la sigue (ni como referencia ni para rebajar) y no te dice que canceles tus subastas;
--  * al comprar: si es una trampa clara y el margen da, te propone comprar el cebo antes que él (cuando él
--    vuelva a subir el precio, tú vendes al normal y él se queda sin lo que quería);
--  * avisa en el chat si afecta a algo que tienes o vendes, y en el tooltip del objeto (también con Auctionator).
local _, ns = ...
local L = ns.L
local Trap = ns.Module("Trap")

local DEPTH        = 0.85        -- tramo trampa: anuncios por debajo del 85% del precio normal
local GAP          = 1.12        -- el muro empieza al menos un 12% por encima del tramo barato
local MAX_TIER     = 1.5         -- más unidades baratas que 1,5 veces el muro = el precio ha bajado de verdad
local TIGHT        = 0.01        -- seguidores: igualan o rebajan un poco (como mucho 1% o 1 plata) al de arriba del tramo
local TIGHT_ABS    = 100
local LIVE_H       = 12          -- un barrido solo se confirma entre escaneos separados como mucho 12 h
local FRESH_H      = 12          -- "nueva": el escaneo anterior (de hace menos de 12 h) no la tenía
local OLD_H        = 24          -- a partir de un día seguida, cada vez es menos probable que sea trampa
local MAX_AGE_H    = 36          -- y a partir de día y medio es un precio de verdad
local PERSIST_H    = 72          -- ese objeto no vuelve a marcarse por lo mismo en 3 días
local SWEEP_LEFT   = 0.2         -- barrido: queda como mucho el 20% del tramo
local REP_HALF     = 30 * 86400  -- reputación: lo de hace 30 días pesa la mitad
local SCORE_TRAP, SCORE_SUSPECT = 3, 1.5
local MAX_WHO      = 400         -- vendedores recordados como mucho
Trap.DEPTH, Trap.SCORE_TRAP, Trap.SCORE_SUSPECT = DEPTH, SCORE_TRAP, SCORE_SUSPECT

-- Comprar el cebo: como mucho a este % de la reventa prudente (el margen mínimo de Ajustes decide después)
Trap.BUY_PCT = 0.85

local function Store()
  local r = ns.realm
  if not r then return nil end
  r.trap = r.trap or {}
  local t = r.trap
  t.who = t.who or {}
  t.n, t.sw, t.swq, t.ign, t.buy = t.n or 0, t.sw or 0, t.swq or 0, t.ign or 0, t.buy or 0
  return t
end
Trap.Store = Store

function Trap:OnInit()
  local t = Store()
  if not t then return end
  -- olvidar a quien hace mucho que no se ve (y no dejar crecer la lista sin fin)
  local now, list = time(), {}
  for name, w in pairs(t.who) do
    if now - (w.t or 0) > 120 * 86400 then t.who[name] = nil else list[#list + 1] = name end
  end
  if #list > MAX_WHO then
    table.sort(list, function(a, b) return (t.who[a].t or 0) > (t.who[b].t or 0) end)
    for i = MAX_WHO + 1, #list do t.who[list[i]] = nil end
  end
end

------------------------------------------------------------------------
-- Reputación de un vendedor: barridos confirmados (con olvido) + la mitad de las veces que revendió lo barrido
------------------------------------------------------------------------
local function Decayed(w, now)
  if not w then return 0 end
  local f = 0.5 ^ (math.max(0, now - (w.t or now)) / REP_HALF)
  return ((w.c or 0) + 0.5 * (w.r or 0)) * f
end

function Trap:Rep(name)
  local t = name and Store()
  return t and Decayed(t.who[name], time()) or 0
end

local function Credit(name, field, amount, now, item)
  if not name or name == "" or amount <= 0 then return end
  local t = Store()
  if not t then return end
  local w = t.who[name]
  if not w then w = {}; t.who[name] = w end
  -- se lleva lo anterior al presente (olvido) y se suma lo nuevo
  local f = 0.5 ^ (math.max(0, now - (w.t or now)) / REP_HALF)
  w.c, w.r = (w.c or 0) * f, (w.r or 0) * f
  w[field] = (w[field] or 0) + amount
  w.c, w.r = math.floor(w.c * 100 + 0.5) / 100, math.floor(w.r * 100 + 0.5) / 100
  if field == "c" then w.n = math.floor(((w.n or 0) + amount) * 100 + 0.5) / 100 end
  w.t, w.k = now, item or w.k
end

------------------------------------------------------------------------
-- Precio normal del objeto: mediana de los días ANTERIORES (no se deja engañar por lo que pase hoy);
-- con menos de 2 días, el valor de mercado.
------------------------------------------------------------------------
function Trap.Normal(rec, st)
  local n = rec and ns.PriceDB.HistRef(rec, ns.Today())
  return n or (st and st.mv) or nil
end

------------------------------------------------------------------------
-- ANÁLISIS de los anuncios de un objeto (de OTROS vendedores), ordenados de más barato a más caro.
-- list = { {p = precio unidad, q = cantidad, o = vendedor (si el juego lo da), e = tramo de tiempo}, ... }
-- ctx (opcional) = {
--   prevMin  precio más barato del escaneo anterior,  prevAge  horas desde ese escaneo,
--   vel      ventas medidas por día,                  swept    barridos confirmados en este objeto,
--   prev     trampa vista en el escaneo anterior (rec.tp),  persist  el tramo barato ya resultó precio real }
-- Devuelve nil o una tabla con: level ("trampa" o "sospecha"), score, top (precio más caro del tramo),
-- low, q, cost, owners (vendedor -> uds), nOwners, followers, leader, sure (seguro de quién empezó),
-- normal, wall (primer precio del muro), wallQ, why (motivos).
------------------------------------------------------------------------
function Trap.Analyze(list, normal, ctx)
  if not normal or normal <= 0 or not list or #list == 0 then return nil end
  ctx = ctx or {}
  if ctx.persist then return nil end
  local cut = normal * DEPTH
  local tierQ, tierCost, top, low, nEntries, tierExp = 0, 0, nil, nil, 0, 0
  local owners, nOwners = {}, 0
  local i = 1
  while list[i] and list[i].p < cut do
    local x = list[i]
    tierQ, tierCost = tierQ + x.q, tierCost + x.p * x.q
    low = low or x.p
    top = x.p
    nEntries = nEntries + 1
    if x.e == 1 then tierExp = tierExp + x.q end
    if x.o and x.o ~= "" then
      if not owners[x.o] then nOwners = nOwners + 1 end
      owners[x.o] = (owners[x.o] or 0) + x.q
    end
    i = i + 1
  end
  if tierQ == 0 then return nil end
  -- MURO: lo que sigue a la venta a precio normal (sin contar los anuncios cebo para bots de oro)
  local hiLim = normal * (ns.PriceDB.BAIT_X or 2.5)
  local wallQ, wall = 0, nil
  for j = i, #list do
    local x = list[j]
    if x.p > hiLim then break end
    wallQ = wallQ + x.q
    wall = wall or x.p
  end
  if not wall then return nil end                    -- nada al precio normal: no se puede saber
  if wall < top * GAP then return nil end            -- sin hueco: el precio baja poco a poco (de verdad)
  if tierQ > wallQ * MAX_TIER then return nil end    -- el tramo barato es la mayor parte: ha bajado de verdad

  local score, why = 1, {}
  why[#why + 1] = string.format(L["%d uds a %s (%d%% de lo normal) con el muro intacto en %s"],
    tierQ, ns.Money and ns.Money(top) or tostring(top), math.floor(top / normal * 100 + 0.5),
    ns.Money and ns.Money(wall) or tostring(wall))
  -- Seguidores: vendedores distintos pegados al precio de arriba del tramo (Auctionator iguala o rebaja un poco).
  -- Solo cuentan si sus precios son NUEVOS (no estaban en el escaneo anterior): en un mercado con muchos
  -- vendedores siempre hay alguno cerca de otro por casualidad, y eso no es seguir a nadie.
  local followers, near, newNear = 0, {}, false
  local nearP = top - math.max(TIGHT_ABS, top * TIGHT)
  local snap = ctx.prevSnap
  local stride = snap and (snap.f == 4 and 4 or 2)
  local function WasThere(p) -- ¿estaba ese precio en el escaneo anterior? (como mucho 20 niveles)
    if not snap then return false end
    local l = snap.l
    for k = 1, #l - 1, stride do if l[k] == p then return true end end
    return false
  end
  for k = 1, i - 1 do
    local x = list[k]
    if x.p >= nearP and x.o and x.o ~= "" then
      if not near[x.o] then near[x.o] = true; followers = followers + 1 end
      if not newNear and not WasThere(x.p) then newNear = true end
    end
  end
  followers = math.max(0, followers - 1)
  if followers >= 1 and newNear then
    score = score + 1.5
    why[#why + 1] = string.format(L["%d %s al mismo precio (igualan con Auctionator)"], followers,
      followers == 1 and L["vendedor le ha seguido"] or L["vendedores le han seguido"])
  else
    followers = 0
  end
  -- Quién la ha puesto: un tramposo conocido del tramo > el de la vez anterior > el de arriba del tramo
  local leader, sure, bestRep = nil, false, 0
  for name in pairs(owners) do
    local r = Trap:Rep(name)
    if r > bestRep then leader, bestRep = name, r end
  end
  if leader and bestRep >= 0.3 then
    sure = true
  elseif ctx.prev and ctx.prev.o and owners[ctx.prev.o] then
    leader, sure = ctx.prev.o, ctx.prev.oc == 1
  elseif nOwners >= 1 then
    local topQ
    for k = i - 1, 1, -1 do
      local x = list[k]
      if x.p < top then break end
      if x.o and x.o ~= "" and (not topQ or x.q < topQ) then leader, topQ = x.o, x.q end
    end
    sure = nOwners == 1
  end
  if bestRep >= 1 then
    score = score + 2
    why[#why + 1] = string.format(L["%s ya ha hecho %s"], tostring(leader), L["barridos antes (tramposo conocido)"])
  elseif bestRep >= 0.3 then
    score = score + 1
    why[#why + 1] = tostring(leader) .. L[" ya estuvo en otra bajada barrida"]
  end
  if (ctx.swept or 0) >= 1 then
    score = score + 1
    why[#why + 1] = L["a este objeto ya le han hecho barridos"]
  end
  -- Nueva: el escaneo anterior, de hace poco, no tenía nada tan barato
  if ctx.prevMin and ctx.prevAge and ctx.prevAge <= FRESH_H and ctx.prevMin >= cut then
    score = score + 1
    why[#why + 1] = L["ha aparecido de repente (en el escaneo anterior no estaba)"]
  end
  -- Barato de barrer: poca cantidad para lo que se vende (o frente al muro)
  local vel = ctx.vel
  if (vel and vel > 0 and tierQ <= math.max(2, vel * 2)) or (not (vel and vel > 0) and tierQ <= wallQ * 0.5) then
    score = score + 0.5
  end
  -- Un solo vendedor con MUCHA mercancía y nadie siguiéndole: parece alguien liquidando de verdad
  if nOwners == 1 and followers == 0 and tierQ >= math.max(10, (vel or 0) * 3) then
    score = score - 1
  end
  -- Lleva mucho tiempo: una trampa dura poco
  local ageH = ctx.prev and ctx.prev.t0 and ctx.now and (ctx.now - ctx.prev.t0) / 3600 or 0
  if ageH > OLD_H then
    score = score - 1.5
  elseif ctx.prev then
    score = score + 0.5 -- sigue ahí, todavía joven (una trampa necesita unas horas para que piquen)
  end

  if score < SCORE_SUSPECT then return nil end
  return {
    level = score >= SCORE_TRAP and "trampa" or "sospecha", score = score,
    top = top, low = low, q = tierQ, qe = tierExp, cost = tierCost, n = nEntries, owners = owners, nOwners = nOwners,
    followers = followers, leader = leader, sure = sure, normal = normal, wall = wall, wallQ = wallQ, why = why,
  }
end

-- Los anuncios SIN el tramo trampa (para precios de referencia): tabla nueva, la original no se toca
function Trap.Clean(list, trap)
  if not trap then return list end
  local out = {}
  for i = 1, #list do
    local x = list[i]
    if x.p > trap.top then out[#out + 1] = x end
  end
  return out
end

-- Contexto de un objeto a partir de su registro de precios
local function Ctx(rec, st, now)
  local ctx = { now = now, vel = st and st.vel }
  if rec then
    local s = rec.s
    if s and s.t and s.l and s.l[1] then
      ctx.prevMin, ctx.prevAge = s.l[1], (now - s.t) / 3600
      -- precios del escaneo anterior (para saber qué anuncios son nuevos), si es de hace poco
      if ctx.prevAge <= FRESH_H then ctx.prevSnap = s end
    end
    ctx.prev = rec.tp
    ctx.swept = rec.tpc
    ctx.persist = rec.tpx and now - rec.tpx < PERSIST_H * 3600 or nil
  end
  return ctx
end

-- Para el escaneo (completo, rápido o de vigilancia): se calcula una vez por objeto y se guarda en agg
function Trap:ForScan(key, agg, st)
  if agg.trapDone then return agg.trap end
  agg.trapDone = true
  if not (ns.settings and ns.settings.antiTrap ~= false) then return nil end
  local rec = ns.Prices()[key]
  if not rec then return nil end
  st = st or ns.PriceDB:GetStats(key)
  if not agg.sorted then
    table.sort(agg.list, function(x, y) return x.p < y.p end)
    agg.sorted = true
  end
  -- atajo (casi todos los objetos): si lo más barato ya está cerca del valor de mercado, no hay tramo trampa
  local first = agg.list[1]
  if not first or (st and st.mv and first.p >= st.mv * 0.9) then return nil end
  local now = time()
  agg.trap = Trap.Analyze(agg.list, Trap.Normal(rec, st), Ctx(rec, st, now))
  if agg.trap and agg.trap.level == "trampa" then
    self.found = self.found or {}
    self.found[key] = { trap = agg.trap, name = agg.name, itemID = agg.itemID }
  end
  return agg.trap
end

-- Para vender y revisar tus subastas: list = {p, q, o} de la competencia, ordenada
function Trap:ForSell(key, list, st)
  if not (ns.settings and ns.settings.antiTrap ~= false) or not key then return nil end
  local rec = ns.Prices()[key]
  if not rec then return nil end
  st = st or ns.PriceDB:GetStats(key)
  table.sort(list, function(x, y) return x.p < y.p end)
  local trap = Trap.Analyze(list, Trap.Normal(rec, st), Ctx(rec, st, time()))
  if trap then
    local t = Store()
    if t then t.ign = t.ign + 1 end
  end
  return trap
end

------------------------------------------------------------------------
-- SEGUIMIENTO entre escaneos completos: confirmar barridos y recordar quién los hace.
-- Se llama al guardar el escaneo, DESPUÉS de medir las ventas (que usan la trampa anterior).
------------------------------------------------------------------------
local function TopOwners(map, limit)
  local arr = {}
  for name, q in pairs(map) do arr[#arr + 1] = { name, q } end
  table.sort(arr, function(a, b) return a[2] > b[2] end)
  local out = {}
  for i = 1, math.min(limit, #arr) do out[arr[i][1]] = arr[i][2] end
  return out
end

function Trap:Observe(key, rec, agg, now)
  local t = Store()
  if not t or not rec then return nil end
  local list, trap, prev = agg.list, agg.trap, rec.tp
  local result, still = nil, 0
  if prev and prev.top then
    local hrs = (now - (prev.t or now)) / 3600
    local wallNow = false
    local hiLim = (prev.n or prev.top) * (ns.PriceDB.BAIT_X or 2.5)
    for i = 1, #list do
      local x = list[i]
      if x.p <= prev.top then still = still + x.q
      elseif x.p <= hiLim then wallNow = true break end
    end
    -- lo que pudo caducar (le quedaban menos de 2 h) no cuenta como barrido
    local gone = (prev.q or 0) - still - (prev.qe or 0)
    -- solo cuenta si era una trampa clara o si se llevó también lo de otros vendedores (un anuncio barato suelto
    -- que se vende es un chollo que alguien ha cazado, no un barrido)
    local nOw = 0
    for _ in pairs(prev.ow or {}) do nOw = nOw + 1 end
    if hrs <= LIVE_H and wallNow and still <= (prev.q or 0) * SWEEP_LEFT and gone >= (prev.q or 0) * 0.5
      and (prev.lv == 2 or nOw >= 2) then
      -- BARRIDO: desaparece el tramo barato de golpe y el muro sigue
      result = "barrido"
      t.sw, t.swq = t.sw + 1, t.swq + math.max(0, (prev.q or 0) - still)
      rec.tpc = (rec.tpc or 0) + 1
      local item = agg.name or key
      if prev.o and prev.oc == 1 then
        Credit(prev.o, "c", 1, now, item)
      elseif prev.ow then
        -- no se sabe quién empezó: se reparte entre los del tramo (el tramposo repite y acumula; sus víctimas no)
        local n = 0
        for _ in pairs(prev.ow) do n = n + 1 end
        for name in pairs(prev.ow) do Credit(name, "c", 1 / math.max(1, n), now, item) end
      end
      -- ¿Quién lo ha vuelto a poner al precio normal? Alguien que ahora tiene en el muro bastante más que antes
      local swept = math.max(1, (prev.q or 0) - still)
      local wallNowOwners = {}
      for i = 1, #list do
        local x = list[i]
        if x.p > prev.top and x.p <= hiLim and x.o and x.o ~= "" then
          wallNowOwners[x.o] = (wallNowOwners[x.o] or 0) + x.q
        end
      end
      for name, q in pairs(wallNowOwners) do
        local before = prev.wo and prev.wo[name] or 0
        if q - before >= math.max(2, swept * 0.5) then Credit(name, "r", 1, now, item) end
      end
      prev = nil
      rec.tp = nil
    end
  end
  if trap then
    local t0 = prev and prev.t0 or now
    if (now - t0) / 3600 > MAX_AGE_H then
      -- lleva día y medio: no era una trampa, es el precio
      rec.tp, rec.tpx = nil, now
      return "persiste"
    end
    local wo = {}
    for i = 1, #list do
      local x = list[i]
      if x.p > trap.top and x.p <= trap.normal * (ns.PriceDB.BAIT_X or 2.5) and x.o and x.o ~= "" then
        wo[x.o] = (wo[x.o] or 0) + x.q
      end
    end
    rec.tp = {
      t = now, t0 = t0, top = trap.top, q = trap.q, qe = trap.qe, n = math.floor(trap.normal + 0.5),
      lv = trap.level == "trampa" and 2 or 1, sc = trap.score,
      o = trap.leader, oc = trap.sure and 1 or nil, ow = TopOwners(trap.owners, 8), wo = TopOwners(wo, 8),
    }
    if not prev then t.n = t.n + 1 end
    return result or (prev and "sigue" or "nueva")
  end
  if not result and prev then
    rec.tp = nil
    -- el tramo barato sigue ahí después de un día: es el precio de ese vendedor, no una trampa
    if still > 0 and prev.t0 and (now - prev.t0) / 3600 > OLD_H then
      rec.tpx = now
      return "persiste"
    end
  end
  return result
end

------------------------------------------------------------------------
-- Textos
------------------------------------------------------------------------
function Trap.Note(trap)
  if not trap then return nil end
  local who = trap.leader and ("|cffff7d6e" .. trap.leader .. "|r") or L["alguien"]
  return string.format(L["%s de %s: %d uds a %s (lo normal es %s)%s"],
    trap.level == "trampa" and L["bajada TRAMPA"] or L["bajada sospechosa"], who, trap.q, ns.Money(trap.top),
    ns.Money(trap.normal), trap.followers > 0 and string.format(L[", %d le siguen"], trap.followers) or "")
end

-- Trampa activa de un objeto (del último escaneo completo, si es de hace menos de 6 h)
function Trap:Active(key)
  local rec = key and ns.realm and ns.Prices()[key]
  local tp = rec and rec.tp
  if tp and time() - (tp.t or 0) < 6 * 3600 then return tp end
end

-- Tramposos conocidos, de más a menos
function Trap:Known(limit)
  local t = Store()
  if not t then return {} end
  local now, out = time(), {}
  for name, w in pairs(t.who) do
    local r = Decayed(w, now)
    if r >= 0.3 then out[#out + 1] = { name = name, rep = r, n = w.n or 0, r = w.r or 0, k = w.k, t = w.t } end
  end
  table.sort(out, function(a, b) return a.rep > b.rep end)
  for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
  return out
end

-- Al terminar un escaneo completo: aviso de las trampas en lo que tienes o vendes
function Trap:AfterScan()
  local found = self.found
  self.found = nil
  if not found or not next(found) then return end
  local mine = {}
  for _, rec in ipairs((ns.Seller and ns.Seller.owned) or {}) do mine[rec.key] = true end
  for _, it in ipairs((ns.Seller and ns.Seller.items) or {}) do if it.key then mine[it.key] = true end end
  local lines = 0
  for key, f in pairs(found) do
    local held = mine[key] or (ns.Ledger and ns.Ledger.CostBasis and ns.Ledger:CostBasis(key))
    if held then
      lines = lines + 1
      if lines <= 5 then
        ns.Print(L["|cffc48cffOjo, bajada trampa|r en "] .. tostring(f.name or ns.ItemName(f.itemID) or key) .. ": " ..
          Trap.Note(f.trap) .. L[". No la sigas: DealScout mantiene tu precio y no te pide cancelar."])
      end
    end
  end
  if lines > 5 then ns.Print(string.format(L["... y %d bajadas trampa más en cosas tuyas (/dealscout traps)."], lines - 5)) end
end

-- Líneas para /dealscout informe
function Trap:Report(add)
  local t = Store()
  if not t then return end
  add(L["Bajadas trampa: %d detectadas, %d barridos confirmados (%d uds), %d veces sin seguirlas al vender, %d cebos propuestos"],
    t.n, t.sw, math.floor(t.swq + 0.5), t.ign, t.buy)
  local known = self:Known(10)
  if #known > 0 then
    local parts = {}
    for _, k in ipairs(known) do parts[#parts + 1] = string.format("%s (%.1f)", k.name, k.rep) end
    add(L["Tramposos conocidos: %s"], table.concat(parts, ", "))
  end
end

-- /dealscout trampas [on|off|comprar on|off|olvidar]
function Trap:Command(rest)
  rest = (rest or ""):lower():gsub("^comprar", "buy"):gsub("^olvidar$", "forget")
  local s = ns.settings
  if rest == "on" or rest == "off" then
    s.antiTrap = rest == "on"
    ns.Print(L["Detección de bajadas trampa:"], s.antiTrap and L["ACTIVADA"] or L["desactivada"])
    return
  elseif rest == "buy on" or rest == "buy off" then
    s.trapBuy = rest == "buy on"
    ns.Print(L["Proponer comprar el cebo de las bajadas trampa:"], s.trapBuy and L["SÍ"] or L["no"])
    return
  elseif rest == "forget" then
    local t = Store()
    if t then t.who = {} end
    ns.Print(L["Lista de tramposos borrada."])
    return
  end
  ns.Print(string.format(L["Bajadas trampa: detección %s, comprar el cebo %s. (/dealscout traps on|off, buy on|off, forget)"],
    s.antiTrap ~= false and L["activada"] or L["desactivada"], s.trapBuy ~= false and L["sí"] or L["no"]))
  local active = {}
  for key, rec in pairs(ns.Prices()) do
    local tp = rec.tp
    if tp and time() - (tp.t or 0) < 6 * 3600 then active[#active + 1] = { key = key, tp = tp } end
  end
  table.sort(active, function(a, b) return (a.tp.sc or 0) > (b.tp.sc or 0) end)
  if #active == 0 then
    ns.Print(L["Ahora mismo no hay bajadas trampa activas (según el último escaneo completo)."])
  else
    ns.Print(string.format(L["Activas ahora (%d):"], #active))
    for i = 1, math.min(10, #active) do
      local a = active[i]
      local id = tonumber(a.key:match("^(%d+)"))
      ns.Print(string.format(L["  %s: %s%s a %s (normal %s)%s"], tostring(id and ns.ItemName(id) or a.key),
        a.tp.lv == 2 and L["|cffc48cfftrampa|r"] or L["sospecha"], a.tp.o and (L[" de "] .. a.tp.o) or "",
        ns.Money(a.tp.top), ns.Money(a.tp.n), a.tp.q and string.format(L[" (%d uds)"], a.tp.q) or ""))
    end
  end
  local known = self:Known(10)
  if #known == 0 then
    ns.Print(L["Aún no hay tramposos conocidos: hace falta ver un barrido (haz escaneos completos cada 15-30 min)."])
  else
    ns.Print(L["Tramposos conocidos:"])
    for _, k in ipairs(known) do
      local n = k.n >= 1 and tostring(math.floor(k.n + 0.5)) or string.format("%.1f", k.n)
      ns.Print(string.format(L["  |cffff7d6e%s|r: %s %s%s%s"], k.name, n, n == "1" and L["barrido"] or L["barridos"],
        k.r > 0 and string.format(L[", revendió %d"], math.floor(k.r + 0.5)) or "",
        k.k and (L[" (último: "] .. tostring(k.k) .. ")") or ""))
    end
  end
end

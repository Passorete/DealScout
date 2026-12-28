-- DealScout: base de datos de precios y análisis (valor de mercado, ventas/día, tendencia, volatilidad)
local _, ns = ...
local L = ns.L
local PriceDB = ns.Module("PriceDB")

local HISTORY_DAYS = 30   -- días que se guardan
local VALUE_DAYS   = 14   -- días que cuentan para el valor de mercado
local SNAP_LEVELS  = 20   -- niveles de precio guardados para estimar ventas entre escaneos

-- Ventas medidas (v1.13). Una subasta que desaparece entre dos escaneos puede haberse VENDIDO,
-- haberse CANCELADO o haber CADUCADO. Antes se contaba todo como venta y salían cifras imposibles
-- (113 dagas al día). Ahora:
--  * solo se mide entre escaneos separados como mucho 12 h (con más tiempo casi todo caduca);
--  * si el juego dice cuánto le queda a cada subasta, las que podían caducar no cuentan;
--    si no lo dice, se descuenta la parte que caduca de media (1/24 por hora);
--  * se acumulan unidades vendidas y horas observadas (con olvido gradual) en vez de la mediana
--    de unas pocas medidas: un rato sin ventas también es información.
PriceDB.VEL_VERSION = 2
local MAX_GAP_H    = 12
local MIN_GAP_H    = 1 / 6       -- 10 minutos
local AVG_LIFE_H   = 24          -- duración típica de una subasta (Forever: como mucho 24 h)
local VEL_HALFLIFE = 4 * 86400   -- lo medido hace 4 días pesa la mitad
local PRIOR_DAYS   = 0.25        -- prudencia: como si se hubieran mirado 6 h más sin ver ventas
local MIN_OBS_H    = 18          -- sin ninguna venta vista, hacen falta 18 h mirando para decir "no se vende"
PriceDB.MIN_OBS_H = MIN_OBS_H
-- Ventas "cebo": en Forever hay vendedores que anuncian cosas carísimas (25 oro algo que vale 2) porque
-- bots que compran oro se las compran: es oro pasado de una cuenta a otra, no un precio de mercado.
-- Un día o una venta a más de BAIT_X veces lo normal del objeto no cuenta ni para el valor ni para las
-- ventas medidas (es el mismo límite que ya quitaba los días raros del valor de mercado).
local BAIT_X = 2.5
local floor = math.floor
PriceDB.BAIT_X = BAIT_X

-- Caché en memoria (no se guarda en disco); se invalida al llegar un escaneo nuevo
local cache = setmetatable({}, { __mode = "k" })

function PriceDB:OnInit()
  -- limpiar campos de caché de versiones antiguas
  for _, prices in ipairs({ ns.realm.prices, ns.realm.pricesNeutral }) do
    for _, rec in pairs(prices) do
      rec.mv, rec.mvDay, rec.days, rec.min, rec.qty = nil, nil, nil, nil, nil
    end
  end
  -- Las ventas medidas antes de la v1.13 contaban lo caducado como vendido: se descartan
  if (ns.realm.velVersion or 1) < PriceDB.VEL_VERSION then
    local n = 0
    for _, prices in ipairs({ ns.realm.prices, ns.realm.pricesNeutral }) do
      for _, rec in pairs(prices) do
        if rec.vel or rec.vr or rec.sp or rec.bvr then n = n + 1 end
        rec.vr, rec.vel, rec.vn, rec.sp, rec.spn, rec.bvr = nil, nil, nil, nil, nil, nil
      end
    end
    ns.realm.velVersion = PriceDB.VEL_VERSION
    if n > 0 then
      ns.velReset = n
      if ns.Log then ns.Log("precios", string.format(L["Ventas/día antiguas descartadas en %d objetos (contaban lo caducado)"], n)) end
    end
  end
end

-- Acumulado de ventas {unidades, días observados, momento, nº de medidas, valor vendido} con olvido
local function Decay(k, now)
  if not k or not k[3] then return 0, 0, 0, 0 end
  local f = 0.5 ^ (math.max(0, now - k[3]) / VEL_HALFLIFE)
  return k[1] * f, k[2] * f, (k[5] or 0) * f, k[4] or 0
end

local function AddSales(rec, field, sold, value, days, now)
  local S, T, V, n = Decay(rec[field], now)
  S, T, V = S + sold, T + days, V + value
  rec[field] = { math.floor(S * 100 + 0.5) / 100, math.floor(T * 10000 + 0.5) / 10000, now, n + 1, math.floor(V + 0.5) }
end
PriceDB.Decay = Decay

------------------------------------------------------------------------
-- Valor de un escaneo
------------------------------------------------------------------------
-- Media ponderada del 15-30% más barato del volumen, quitando valores atípicos.
-- list = {p = precio unidad, q = cantidad}; se ordena en el sitio.
-- sorted = true si la lista ya viene ordenada (el escaneo completo ordena cada objeto una sola vez)
function PriceDB.ComputeScanValue(list, sorted)
  if #list == 0 then return nil end
  if not sorted then table.sort(list, function(a, b) return a.p < b.p end) end
  local total = 0
  for i = 1, #list do total = total + list[i].q end
  if total <= 0 then return nil end

  local lower, upper = total * 0.15, total * 0.30
  local used, cum, prev = {}, 0, nil
  for i = 1, #list do
    local l = list[i]
    if cum >= lower and (cum >= upper or (prev and l.p > prev * 1.2)) then break end
    used[#used + 1] = l
    cum = cum + l.q
    prev = l.p
  end

  local sum, w = 0, 0
  for i = 1, #used do sum = sum + used[i].p * used[i].q; w = w + used[i].q end
  local mean = sum / w
  local var = 0
  for i = 1, #used do var = var + used[i].q * (used[i].p - mean) ^ 2 end
  local sd = math.sqrt(var / w)
  if sd > 0 then
    local s2, w2 = 0, 0
    for i = 1, #used do
      if math.abs(used[i].p - mean) <= 1.5 * sd then
        s2 = s2 + used[i].p * used[i].q
        w2 = w2 + used[i].q
      end
    end
    if w2 > 0 then mean = s2 / w2 end
  end
  return math.floor(mean + 0.5), list[1].p, total
end

-- Referencia robusta sin historial: media del tramo 25%-55% de la cantidad
-- (ignora los "regalos" más baratos y los precios inflados de arriba)
function PriceDB.RobustReference(list)
  table.sort(list, function(a, b) return a.p < b.p end)
  local total = 0
  for i = 1, #list do total = total + list[i].q end
  if total <= 0 then return nil end
  local lo, hi = total * 0.25, total * 0.55
  local cum, sum, w = 0, 0, 0
  for i = 1, #list do
    local l = list[i]
    local a, b = cum, cum + l.q
    local take = math.min(b, hi) - math.max(a, lo)
    if take > 0 then sum = sum + l.p * take; w = w + take end
    cum = b
    if cum >= hi then break end
  end
  if w == 0 then return list[math.ceil(#list / 2)].p end
  return math.floor(sum / w + 0.5)
end

-- Precio "típico de hoy" por NIVELES de precio distintos (cada precio cuenta una vez, sin
-- importar la cantidad): detecta si muchos vendedores han bajado precios (mercado hundido)
-- sin que una sola oferta grande y barata lo confunda. nil si hay menos de 4 niveles.
function PriceDB.LevelReference(list)
  local levels, last = {}, nil
  for i = 1, #list do
    local p = list[i].p
    if p ~= last then levels[#levels + 1] = p; last = p end
  end
  local n = #levels
  if n < 4 then return nil end -- con muy pocos vendedores no se puede hablar de "mercado hundido"
  table.sort(levels)
  -- el nivel más barato nunca cuenta (suele ser el propio chollo o un regalo suelto)
  local a = math.max(2, math.floor(n * 0.25) + 1)
  local b = math.max(a, math.ceil(n * 0.55))
  local sum = 0
  for i = a, b do sum = sum + levels[i] end
  return math.floor(sum / (b - a + 1) + 0.5)
end

------------------------------------------------------------------------
-- Ventas entre dos escaneos: unidades que desaparecen de cada nivel de precio,
-- quitando las que pudieron caducar y las re-publicaciones (cancelar y rebajar)
------------------------------------------------------------------------
-- list: anuncios de HOY ordenados por precio {p, q, e}; e = 1 si le quedan menos de 2 h,
-- 2 si le quedan 2-12 h (solo si el juego da el tiempo restante: tl = true)
-- Precio normal del objeto según los días ANTERIORES (mediana; hace falta un mínimo de 2 días)
-- Se guarda en memoria para el día: los días anteriores ya no cambian (se pedía 2 veces por objeto y escaneo)
local hrefMemo = setmetatable({}, { __mode = "k" })
local NONE = {}
local function HistRef(rec, today)
  local m0 = hrefMemo[rec]
  if m0 and m0[1] == today then return m0[2] ~= NONE and m0[2] or nil end
  local xs = {}
  for day, d in pairs(rec.h or {}) do
    -- precio compartido por otros jugadores (Sync.lua): solo si lo confirman al menos 2
    local v = d.v or ((d.xn or 0) >= 2 and d.x) or d.bm
    if v and day < today and today - day < VALUE_DAYS then xs[#xs + 1] = v end
  end
  local m = #xs
  local r
  if m >= 2 then
    table.sort(xs)
    r = (m % 2 == 1) and xs[(m + 1) / 2] or (xs[m / 2] + xs[m / 2 + 1]) / 2
  end
  hrefMemo[rec] = { today, r or NONE }
  return r
end
PriceDB.HistRef = HistRef

-- Precio normal según TUS escaneos (sin nada de lo recibido de otros jugadores): mediana de los últimos 14 días
-- (hoy incluido) de los escaneos completos; si no hay ninguno, de los rápidos. Sirve para filtrar precios
-- recibidos: uno a más de 2,5 veces lo normal (o por debajo de lo normal / 2,5) no se acepta.
function PriceDB.OwnRef(rec, today)
  if not (rec and rec.h) then return nil end
  today = today or ns.Today()
  local full, quick = {}, {}
  for day, d in pairs(rec.h) do
    if today - day < VALUE_DAYS and day <= today then
      if d.v then full[#full + 1] = d.v elseif d.bm then quick[#quick + 1] = d.bm end
    end
  end
  local xs = #full > 0 and full or quick
  local m = #xs
  if m == 0 then return nil end
  table.sort(xs)
  return (m % 2 == 1) and xs[(m + 1) / 2] or (xs[m / 2] + xs[m / 2 + 1]) / 2
end

-- Ventas medidas con TUS escaneos completos (lo que se comparte con otros jugadores): ventas/día, horas observadas
-- y precio real de venta. nil si aún no se sabe.
function PriceDB.MeasuredSales(rec, now)
  local vk = rec and rec.vk
  if not (vk and vk[2] and vk[2] > 0) then return nil end
  local S, T, V = Decay(vk, now or time())
  local velH = T * 24
  if not (S >= 1 or velH >= MIN_OBS_H) then return nil end
  return S / (T + PRIOR_DAYS), velH, (S >= 2 and V > 0) and V / S or nil
end

-- Algo ha cambiado en el historial de un objeto (precios recibidos): rehacer sus cuentas
function PriceDB.Touch(rec)
  if rec then cache[rec], hrefMemo[rec] = nil, nil end
end

-- Peso de un día con precio compartido según cuántos jugadores coinciden (lo tuyo siempre pesa 1)
local function SharedWeight(n)
  if n >= 3 then return 0.8 elseif n == 2 then return 0.6 end
  return 0.35
end
PriceDB.SharedWeight = SharedWeight

-- prevTrap = bajada trampa del escaneo ANTERIOR (rec.tp): lo que desaparece de su tramo barato es el tramposo
-- comprándolo todo (barrido), no compradores de verdad: ni son ventas ni marcan el precio real de venta.
local function UpdateVelocity(rec, list, now, scanValue, tl, prevTrap)
  local cur = {}
  for i = 1, #list do cur[list[i].p] = (cur[list[i].p] or 0) + list[i].q end
  local snap = rec.s
  if snap and snap.t and snap.l then
    local hrs = (now - snap.t) / 3600
    if hrs >= MIN_GAP_H and hrs <= MAX_GAP_H then
      local stride = snap.f == 4 and 4 or 2
      local expFrac = math.min(1, hrs / AVG_LIFE_H)
      local sold, soldValue, maxP, seen, snapQty, bait, swept = 0, 0, 0, {}, 0, 0, 0
      local trapTop = prevTrap and prevTrap.top
      -- por encima de esto, lo que desaparece no es una venta de mercado (bots que compran oro)
      local href = HistRef(rec, math.floor(now / 86400))
      local baitP = href and href * BAIT_X
      for i = 1, #snap.l - 1, stride do
        local p, q = snap.l[i], snap.l[i + 1]
        seen[p] = true
        snapQty = snapQty + q
        if p > maxP then maxP = p end
        local gone = q - (cur[p] or 0)
        if gone > 0 then
          local canExpire
          if stride == 4 then
            local a, b = snap.l[i + 2] or 0, snap.l[i + 3] or 0
            -- menos de 2 h: todo pudo caducar; 2-12 h: solo la parte que llega a 0 en el hueco
            local mt = PriceDB.midTail
            if mt then
              canExpire = a + b * math.max(0, math.min(1, (hrs - mt[1]) / math.max(0.5, mt[2] - mt[1])))
            else
              canExpire = a + (hrs > 2 and b or 0)
            end
            -- tramo largo (más de 12 h): con huecos más largos que su borde también puede caducar parte
            local lt = PriceDB.longTail
            if lt and hrs > lt[1] then
              canExpire = canExpire + math.max(0, q - a - b) * math.min(1, (hrs - lt[1]) / math.max(1, lt[2] - lt[1]))
            end
          else
            canExpire = q * expFrac
          end
          local s1 = gone - canExpire
          if s1 > 0 then
            if trapTop and p <= trapTop then swept = swept + s1
            elseif baitP and p > baitP then bait = bait + s1
            else sold, soldValue = sold + s1, soldValue + s1 * p end
          end
        end
      end
      -- Anuncios nuevos más baratos suelen ser re-publicaciones (cancelar y rebajar): descontarlos
      local fresh = 0
      for p, q in pairs(cur) do
        if p <= maxP and not seen[p] then fresh = fresh + q end
      end
      local adj = math.max(0, sold - fresh * 0.5)
      -- Si desaparece casi todo de golpe suele ser alguien cancelando, no ventas
      if snapQty > 0 and sold >= snapQty * 0.9 and hrs < 6 then adj = adj * 0.5 end
      AddSales(rec, "vk", adj, sold > 0 and soldValue * adj / sold or 0, hrs / 24, now)
      rec.lsw = swept > 0 and math.floor(swept * 100 + 0.5) / 100 or nil -- barrido medido (para pruebas e informe)
      if bait > 0 and ns.realm then
        local b = ns.realm.bait or { n = 0, items = 0 }
        b.n, b.items, b.t = b.n + bait, b.items + 1, now
        ns.realm.bait = b
      end
    end
  end
  -- Nueva foto: niveles más baratos (hasta 130% del valor del escaneo)
  local l, levels, lastP = {}, 0, nil
  local stride = tl and 4 or 2
  for i = 1, #list do
    local x = list[i]
    if x.p > scanValue * 1.3 then break end
    if x.p ~= lastP then
      levels = levels + 1
      if levels > SNAP_LEVELS then break end
      l[#l + 1] = x.p
      l[#l + 1] = x.q
      if tl then
        l[#l + 1] = x.e == 1 and x.q or 0
        l[#l + 1] = x.e == 2 and x.q or 0
      end
      lastP = x.p
    else
      local base = #l - stride + 1
      l[base + 1] = l[base + 1] + x.q
      if tl and x.e == 1 then l[base + 2] = l[base + 2] + x.q
      elseif tl and x.e == 2 then l[base + 3] = l[base + 3] + x.q end
    end
  end
  rec.s = { t = now, l = l, f = tl and 4 or nil }
end
PriceDB.UpdateVelocity = UpdateVelocity

-- Guarda los resultados de un escaneo completo. data[key] = {list = {...}}
-- Se ejecuta dentro de una coroutine (cede el control cada cierto número de objetos).
function PriceDB:StoreScan(data, onProgress)
  local prices = ns.Prices()
  local today, now = ns.Today(), time()
  local n = 0
  local Trap = ns.Trap
  local function StoreOne(key, agg)
    local value, minPrice, qty = PriceDB.ComputeScanValue(agg.list, agg.sorted)
    agg.sorted = true
    if value then
      local rec = prices[key]
      if not rec then rec = { h = {} }; prices[key] = rec end
      -- Bajada trampa: el valor del día sale SIN su tramo barato (el precio normal no se mueve por ella)
      -- (solo una trampa CLARA: una simple sospecha puede ser el mercado de verdad, que es muy disperso)
      local trap = Trap and Trap:ForScan(key, agg)
      if trap and trap.level == "trampa" then value = PriceDB.ComputeScanValue(Trap.Clean(agg.list, trap), true) or value end
      local prevTrap = rec.tp and rec.tp.lv == 2 and rec.tp or nil
      UpdateVelocity(rec, agg.list, now, value, agg.tl, prevTrap)
      if Trap then Trap:Observe(key, rec, agg, now) end
      local d = rec.h[today]
      if d and not d.v then
        d.v, d.c = value, 1 -- ese día solo tenía datos del escaneo rápido
        d.m, d.q, d.n = minPrice, qty, #agg.list
      elseif d then
        d.v = math.floor((d.v * d.c + value) / (d.c + 1) + 0.5)
        d.c = d.c + 1
        d.m = minPrice
        d.q = qty
        d.n = #agg.list
      else
        rec.h[today] = { v = value, c = 1, m = minPrice, q = qty, n = #agg.list }
      end
      if trap then rec.h[today].tr = trap.level == "trampa" and 2 or 1 end
      rec.last = today
      -- nombre exacto de la variante ("del oso") o de la mascota: el número de objeto no lo da (lo usa el Mercado)
      if agg.suffix or agg.species then rec.nm = ns.CleanName(agg.name) or rec.nm end
      cache[rec] = nil
      if not agg.suffix and not agg.species then ns.RememberName(agg.itemID, agg.name) end
    end
  end
  for key, agg in pairs(data) do
    pcall(StoreOne, key, agg)
    n = n + 1
    if n % 400 == 0 or ns.ShouldYield() then
      if onProgress then onProgress(n) end
      coroutine.yield()
    end
  end
  self:Prune()
  PriceDB.rev = (PriceDB.rev or 0) + 1 -- precios nuevos: lo calculado con los anteriores se rehace
end

-- Subastas del último escaneo completo que no sirven para calcular precios: solo con puja (bn = subastas, bq = unidades,
-- bp = puja más baja por unidad) y tuyas (mn, mq, mp). Van aparte de los precios y cada escaneo las sustituye.
function PriceDB:StoreExtra(items)
  ns.realm.extra = ns.realm.extra or {}
  ns.realm.extra[ns.IsNeutral() and "n" or "f"] = { t = time(), items = items }
end

function PriceDB.Extra()
  return ns.realm.extra and ns.realm.extra[ns.IsNeutral() and "n" or "f"]
end

-- Guarda lo que da el escaneo rápido: precio más barato y cantidad de cada objeto.
-- Sirve para tener precios aunque el escaneo completo no esté disponible.
-- results[key] = {min, qty, itemID}
function PriceDB:StoreBrowse(results, onProgress)
  local prices = ns.Prices()
  local today, now = ns.Today(), time()
  local n = 0
  local function One(key, r)
    local rec = prices[key]
    if not rec then rec = { h = {} }; prices[key] = rec end
    local d = rec.h[today]
    if not d then d = {}; rec.h[today] = d end
    d.bm, d.bq = r.min, r.qty
    -- ventas estimadas (peor que el escaneo completo): lo que baja la cantidad a la venta entre dos
    -- escaneos rápidos, quitando lo que caduca de media; las subastas nuevas lo tapan, así que se queda corto
    local bs = rec.bs
    if bs and bs.t then
      local hrs = (now - bs.t) / 3600
      if hrs >= MIN_GAP_H and hrs <= MAX_GAP_H then
        local drop = (bs.q or 0) - (r.qty or 0) - (bs.q or 0) * math.min(1, hrs / AVG_LIFE_H)
        AddSales(rec, "bk", math.max(0, drop), 0, hrs / 24, now)
      end
    end
    rec.bs = { t = now, q = r.qty }
    rec.last = today
    cache[rec] = nil
  end
  for key, r in pairs(results) do
    pcall(One, key, r)
    n = n + 1
    if n % 400 == 0 or ns.ShouldYield() then
      if onProgress then onProgress(n) end
      coroutine.yield()
    end
  end
  PriceDB.rev = (PriceDB.rev or 0) + 1
end

function PriceDB:Prune()
  local cutoff = ns.Today() - HISTORY_DAYS
  for _, prices in ipairs({ ns.realm.prices, ns.realm.pricesNeutral }) do
    for key, rec in pairs(prices) do
      for day in pairs(rec.h) do
        if day < cutoff then rec.h[day] = nil end
      end
      if not next(rec.h) then prices[key] = nil end
    end
  end
end

------------------------------------------------------------------------
-- Estadísticas de un objeto
------------------------------------------------------------------------
-- Devuelve una tabla:
--  mv      valor de mercado (14 días, días anómalos descartados, recientes pesan más)
--  days    días con datos     min/qty  mínimo y cantidad del último escaneo
--  last    valor del último día        vel  ventas medidas por día (nil = aún no se sabe)
--  velH    horas observadas            sp   precio real de venta medido (nil = sin medir)
--  recent  nivel de los 2 últimos días trend variación del nivel reciente frente a días anteriores
--  disp    lo caótico que es el precio (0,1 = estable; >1 = cada día un precio distinto)
--  cv      volatilidad (desviación / media de los valores diarios)
--  hist    valores de los últimos 30 días (hist[1] = hoy)
-- src (opcional): "own" = solo tus escaneos, "shared" = solo lo de otros jugadores; sin él, todo junto
local Compute
function PriceDB:GetStats(key, src)
  local rec = key and ns.realm and ns.Prices()[key]
  if not rec then return nil end
  local today = ns.Today()
  local c = cache[rec]
  if not (c and c.today == today) then
    c = Compute(rec, today)
    cache[rec] = c
  end
  if not src then return c end
  -- las vistas parciales cuelgan de la completa: se borran con ella cuando llegan precios nuevos
  c.bySrc = c.bySrc or {}
  c.bySrc[src] = c.bySrc[src] or Compute(rec, today, src)
  return c.bySrc[src]
end

-- Lo último que se sabe de la venta de un objeto: { t = hora, min = más barato, qty = unidades, n = anuncios,
-- shared = lo vio otro jugador }. src como en GetStats. nil si no hay ningún mínimo guardado.
function PriceDB.Latest(rec, src)
  local own, ownT, sh
  for day, d in pairs(rec.h) do
    if src ~= "shared" and (d.m or d.bm) and (not own or day > own.day) then
      own = { day = day, d = d }
    end
    if src ~= "own" and d.xm and (not sh or (d.xt or 0) > sh.t) then
      sh = { t = d.xt or day * 86400, min = d.xm, qty = d.xq, n = d.xl, shared = true }
    end
  end
  if own then
    local d = own.d
    local full = d.m and (rec.s and floor(rec.s.t / 86400) == own.day and rec.s.t or own.day * 86400)
    local quick = d.bm and (rec.bs and floor(rec.bs.t / 86400) == own.day and rec.bs.t or own.day * 86400)
    ownT = math.max(full or 0, quick or 0)
    if full and full == ownT then own = { t = full, min = d.m, qty = d.q, n = d.n }
    else own = { t = quick, min = d.bm, qty = d.bq } end
  end
  if own and sh then return sh.t > own.t and sh or own end
  return own or sh
end

function Compute(rec, today, src)
  local vals, hist = {}, {}
  local lastDay, last, lastMin, lastQty, ownDay
  local shDay, shMin, shQty -- mínimo y cantidad del último escaneo de otros jugadores (Sync.lua)
  -- Si hay datos de escaneos completos, el valor sale solo de ellos (el precio más barato del rápido
  -- suele ser justo el del chollo y lo rebajaría); si no, de los escaneos rápidos.
  -- (una sola pasada por el historial: antes eran tres)
  local hasFull, ln, lc = false, 0, 0
  for day, d in pairs(rec.h) do
    local age = today - day
    local dv, dx, dbm = d.v, d.x, d.bm
    if src == "own" then dx = nil elseif src == "shared" then dv, dbm = nil, nil end
    -- valor del día: el de TU escaneo completo; si no lo hay, el compartido por otros jugadores (Sync.lua; si lo
    -- confirman al menos 2, o si tampoco tienes escaneo rápido ese día); si no, el más barato de tu escaneo rápido
    -- (cuenta la mitad: es menos preciso)
    local xn = dx and math.max(1, d.xn or 1) or 0
    local v, half, sh
    if dv then v = dv
    elseif dx and (xn >= 2 or not dbm) then v, sh = dx, xn
    elseif dbm then v, half = dbm, true end
    if age < VALUE_DAYS then
      if dv or (sh and sh >= 2) then hasFull = true end
      local nl = (src ~= "shared" and d.n) or (sh and d.xl) -- anuncios por día (de otros jugadores si ese día no escaneaste)
      if nl then ln, lc = ln + nl, lc + 1 end
    end
    if v then
      if age >= 0 and age < 30 then hist[age + 1] = v end
      if age >= 0 and age < VALUE_DAYS then
        vals[#vals + 1] = { age = age, v = v, half = half, sh = sh }
      end
      if not lastDay or day > lastDay then lastDay, last = day, v end
    end
    -- mínimo y cantidad: solo de tus escaneos (lo compartido no los trae)
    if src ~= "shared" and (d.m or d.bm) and (not ownDay or day > ownDay) then
      ownDay = day
      -- con los dos escaneos el mismo día manda el último: el más barato de antes puede estar ya vendido
      local quick = d.bm and (not d.m or (rec.bs and rec.bs.t or 0) > (rec.s and rec.s.t or 0))
      if quick then lastMin, lastQty = d.bm, d.bq else lastMin, lastQty = d.m, d.q end
    end
    if src ~= "own" and (d.xm or d.xq) and not dv and (not shDay or day > shDay) then shDay, shMin, shQty = day, d.xm, d.xq end
  end
  -- si otros jugadores han escaneado después que tú, su mínimo y su cantidad son lo último que se sabe
  local minShared
  if shDay and (not ownDay or shDay > ownDay) then
    lastMin, lastQty, minShared = shMin or lastMin, shQty or lastQty, true
  end

  if hasFull then
    -- con escaneos completos, los días que solo tienen el rápido no cuentan para el valor
    local j = 0
    for i = 1, #vals do
      if not vals[i].half then j = j + 1; vals[j] = vals[i] end
    end
    for i = #vals, j + 1, -1 do vals[i] = nil end
  end

  -- Ventas/día medidas: las del escaneo completo; si no hay, las estimadas con el rápido.
  -- vel = nil significa "aún no se sabe" (poco tiempo mirando y ninguna venta vista).
  local vel, velN, velH, sp, spN = nil, 0, 0, nil, 0
  local vk = rec.vk
  local k = (vk and vk[2] and vk[2] > 0) and vk or ((rec.bk and rec.bk[2] and rec.bk[2] > 0) and rec.bk or nil)
  if src == "shared" then k = nil end
  if k then
    local S, T, V, n = Decay(k, time())
    velH, velN = T * 24, n
    if S >= 1 or velH >= MIN_OBS_H then vel = S / (T + PRIOR_DAYS) end
    if k == vk and S >= 2 and V > 0 then sp, spN = V / S, S end
  end
  -- Sin ventas medidas tuyas: las que han medido otros jugadores (solo si coinciden al menos 2; se toma la más baja).
  -- No dan "horas observadas": no suben la fiabilidad.
  local velShared, spShared
  local xv = src ~= "own" and rec.xv
  if xv and (xv.n or 0) >= 2 and time() - (xv.t or 0) < 3 * 86400 then
    if vel == nil and xv.vel then vel, velShared = xv.vel, true end
    if sp == nil and xv.sp then sp, spN, spShared = xv.sp, 0, true end
  end
  local st = { today = today, days = 0, hist = hist, last = last, min = lastMin, qty = lastQty,
    vel = vel, velN = velN, velH = velH, lastDay = lastDay, sp = sp, spN = spN, velFast = k ~= nil and k ~= vk,
    minShared = minShared, velShared = velShared, spShared = spShared }
  -- Anuncios medios por día (mercados con 1-2 anuncios no son fiables)
  st.listings = lc > 0 and ln / lc or nil
  if #vals > 0 then
    table.sort(vals, function(a, b) return a.v < b.v end)
    local m = #vals
    local median = (m % 2 == 1) and vals[(m + 1) / 2].v or (vals[m / 2].v + vals[m / 2 + 1].v) / 2
    local filter = m >= 3 -- con 1 día no se puede saber si es anómalo
    -- Con 2 días, si uno es más de BAIT_X veces el otro, el caro no cuenta (prudente: suele ser un día en
    -- que solo quedaban anuncios cebo para bots). Con 3 o más, fuera lo que se aleja de la mediana.
    local hiLim = filter and median * BAIT_X or (m == 2 and vals[1].v * BAIT_X) or math.huge
    local loLim = filter and median * 0.4 or 0
    local odd = {}
    for _, x in ipairs(vals) do if x.v > hiLim then odd[x.age + 1] = true end end
    if next(odd) then st.odd = odd end
    local sum, w, n, s1, s2, nd, shared, own = 0, 0, 0, 0, 0, 0, 0, 0
    for _, x in ipairs(vals) do
      if x.v >= loLim and x.v <= hiLim then
        local weight = (VALUE_DAYS - x.age) * (x.half and 0.5 or 1) * (x.sh and SharedWeight(x.sh) or 1)
        sum, w = sum + x.v * weight, w + weight
        n, s1, s2 = n + 1, s1 + x.v, s2 + x.v * x.v
        -- un día que solo da UN jugador ajeno no cuenta como día de datos (para fiarse hacen falta 2)
        if not (x.sh and x.sh < 2) then nd = nd + 1 end
        if x.sh then shared = shared + 1 else own = own + 1 end
      end
    end
    if w > 0 then
      st.mv = math.floor(sum / w + 0.5)
      st.days = nd
      st.shared, st.ownDays = shared, own
      if n >= 3 then
        local mean = s1 / n
        st.cv = math.sqrt(math.max(0, s2 / n - mean * mean)) / mean
      end
    end
    -- Dispersión SIN filtrar (rango intercuartílico / mediana de los valores diarios): mide lo
    -- caótico que es el precio. Muchos objetos de Forever se anuncian a precios sin sentido
    -- (18 plata un día, 8 oro otro): ahí no hay "valor de mercado" que valga.
    if m >= 4 then
      local q1, q3 = vals[math.floor((m - 1) / 4) + 1].v, vals[math.floor((3 * (m - 1) + 3) / 4) + 1].v
      st.disp = (q3 - q1) / math.max(1, median)
    end
    -- Nivel reciente y tendencia SIN filtrar: si el precio se ha hundido, los últimos días no son
    -- "días raros" que haya que quitar, son el precio nuevo (pasa mucho en un servidor que empieza).
    -- reciente = mediana de los 2 últimos días con datos (si el último es de hace 3 días o menos);
    -- tendencia = reciente frente a la mediana de los días anteriores de las 2 últimas semanas.
    -- (los días cebo, muy por ENCIMA de lo normal, tampoco cuentan aquí; los de abajo sí)
    local tv = {}
    for _, x in ipairs(vals) do if x.v <= hiLim then tv[#tv + 1] = x end end
    vals = tv
    table.sort(vals, function(a, b) return a.age < b.age end)
    if vals[1] and vals[1].age <= 3 then
      local rv, bv = {}, {}
      for i, x in ipairs(vals) do
        if i <= 2 and x.age <= 4 then rv[#rv + 1] = x.v else bv[#bv + 1] = x.v end
      end
      local function Median(t)
        table.sort(t)
        local m = #t
        return (m % 2 == 1) and t[(m + 1) / 2] or (t[m / 2] + t[m / 2 + 1]) / 2
      end
      st.recent = math.floor(Median(rv) + 0.5)
      if #bv >= 2 then st.trend = st.recent / Median(bv) - 1 end
    end
  end
  return st
end

-- Compatibilidad: valor de mercado, nº de días, mínimo del último escaneo, cantidad listada
function PriceDB:GetMarketValue(key)
  local st = self:GetStats(key)
  if not st then return nil, 0 end
  return st.mv, st.days, st.min, st.qty
end

-- Precio PRUDENTE al que podrás revender: el menor entre el valor de mercado, el precio real de
-- venta medido, el último día si está bajando y el nivel de hoy si el mercado ha caído.
-- Devuelve precio y la lista de motivos por los que se ha rebajado.
function PriceDB.Resale(st, todayRef)
  if not st or not st.mv then return todayRef, {} end
  local r, why = st.mv, {}
  if st.sp and st.sp * 1.05 < r then
    r = st.sp * 1.05
    why[#why + 1] = L["se vende de verdad a ~"] .. ns.Money(st.sp)
  end
  if st.trend and st.trend < -0.08 and st.recent and st.recent < r then
    r = st.recent
    why[#why + 1] = L["el precio está bajando"]
  end
  if todayRef and todayRef < r * 0.8 then
    r = todayRef
    why[#why + 1] = L["hoy todo el mercado está más barato"]
  end
  return r, why
end

-- Confianza del precio: "alta", "media" o "baja"
function PriceDB.Confidence(st)
  if not st or not st.mv then return "baja" end
  local score = 0
  if st.days >= 5 then score = score + 2 elseif st.days >= 2 then score = score + 1 end
  if st.cv and st.cv < 0.25 then score = score + 1 elseif st.cv and st.cv > 0.6 then score = score - 1 end
  if st.disp and st.disp > 0.6 then score = score - 1 end -- precio caótico
  if st.vel and (st.velH or 0) >= 6 then score = score + 1 end
  if st.sp and st.spN >= 3 then score = score + 1 end
  if st.listings and st.listings < 3 then score = score - 2 end -- mercado casi vacío
  if (st.shared or 0) > 0 and (st.ownDays or 0) == 0 then score = score - 1 end -- solo datos de otros jugadores
  if score >= 3 then return "alta" elseif score >= 1 then return "media" end
  return "baja"
end

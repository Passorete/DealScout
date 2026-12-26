-- DealScout: venta (publicar con rebaja inteligente) y gestión de tus subastas
local _, ns = ...
local L = ns.L
local Seller = ns.Module("Seller")

Seller.items = {}     -- objetos vendibles de las bolsas
Seller.owned = {}     -- tus subastas
-- Nombre de cada duración según el juego (Forever: 2h/8h/24h; retail: 12h/24h/48h). Ver ns.DurationHours
Seller.DURATIONS = setmetatable({}, { __index = function(_, i) return ns.DurationLabel(i) end })

------------------------------------------------------------------------
-- Bolsas
------------------------------------------------------------------------
function Seller:ScanBags()
  local byKey, order = {}, {}
  local lastBag = ns.LastBag()
  for bag = 0, lastBag do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID and not info.isBound then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        local ok = (not C_AuctionHouse.IsSellItemValid) or C_AuctionHouse.IsSellItemValid(loc, false)
        if ok then
          local key, species, suffix, ilvl = ns.KeyFor(info.itemID, info.hyperlink)
          if not ns.db.ignoreSell[key] then
            -- cada variante de una pieza ("del oso", "del águila"...) se vende por separado, aunque su precio se guarde junto
            local variant = ns.Gear.On() and ns.IsGear(info.itemID) and ns.Gear.Variant(info.itemID, info.hyperlink)
            local id = variant and key .. "/" .. variant or key
            local it = byKey[id]
            if not it then
              local old = self.byKey and self.byKey[id]
              local cs = C_AuctionHouse.GetItemCommodityStatus(loc)
              it = {
                id = id, key = key, itemID = info.itemID, species = species, suffix = suffix, ilvl = ilvl, link = info.hyperlink,
                name = ns.LinkName(info.hyperlink),
                qty = 0, locs = {},
                commodity = cs == Enum.ItemCommodityStatus.Commodity,
                -- objeto seguro (no material): se vende de uno en uno, comisión exacta por unidad
                single = cs == Enum.ItemCommodityStatus.Item,
                lowest = old and old.lowest, price = old and old.price, status = old and old.status,
                manual = old and old.manual, comp = old and old.comp, analyzed = old and old.analyzed,
                myLowest = old and old.myLowest, info = old and old.info, priceWarn = old and old.priceWarn,
                trapSeen = old and old.trapSeen,
                -- lo ya calculado se reaprovecha si nada ha cambiado (ver PriceSig)
                sig = old and old.sig, cost = old and old.cost, lastCost = old and old.lastCost,
                lastCostT = old and old.lastCostT, hold = old and old.hold, margin = old and old.margin,
                vendorPrice = old and old.vendorPrice, vendorBetter = old and old.vendorBetter,
              }
              byKey[id] = it
              order[#order + 1] = it
            end
            it.qty = it.qty + (info.stackCount or 1)
            it.locs[#it.locs + 1] = loc
          end
        end
      end
    end
  end
  table.sort(order, function(a, b) return (a.name or "") < (b.name or "") end)
  self.byKey, self.items = byKey, order
  ns.Ledger:Learn(order) -- compras apuntadas solo por el nombre: aquí se sabe qué objeto exacto son
  -- BAG_UPDATE_DELAYED salta muchas veces seguidas al publicar (una por subasta de la multiventa): el precio
  -- óptimo solo se recalcula en lo que ha cambiado (cantidad, compras, duración, aviso de actualización...)
  for _, it in ipairs(order) do
    if not it.manual and it.sig ~= self:PriceSig(it) then self:ComputePrice(it) end
  end
  ns.UI:RefreshSell()
end

-- Todo lo que cambia el precio óptimo de un objeto de las bolsas (salvo la competencia, que pone it.sig = nil)
function Seller:PriceSig(it)
  local l = ns.realm and ns.realm.ledger
  local u = ns.db and ns.db.ahUpdate
  return table.concat({ it.qty or 0, it.analyzed and 1 or 0, l and l.rev or 0, ns.settings.postDuration or 0,
    u and u.hi or 0, ns.Today(), ns.PriceDB.rev or 0 }, ":")
end

------------------------------------------------------------------------
-- PRECIO ÓPTIMO
-- No es "el más barato menos 1": para cada precio posible se estima cuántas unidades
-- venderías (demanda diaria x días de margen, menos las unidades de la competencia que
-- están por delante en la cola) y la probabilidad de que un comprador acepte ese precio.
-- Se elige el precio que maximiza el beneficio esperado.
------------------------------------------------------------------------
-- Probabilidad de que el comprador acepte p frente al precio de referencia (curva logística)
local function Acceptance(p, ref)
  if not ref or ref <= 0 then return 1 end
  return 1 / (1 + math.exp(6 * (p / ref - 1.3)))
end
Seller.Acceptance = Acceptance

-- Depósito de publicar qty unidades con la duración idx: el que calcula el juego o, si no puede, estimado.
-- Se devuelve al vender y se pierde si caduca o la cancelas.
function Seller:Deposit(it, qty, idx)
  idx = idx or self:FixedDuration() or ns.DefaultDuration()
  local ok, dep
  if it.commodity and C_AuctionHouse.CalculateCommodityDeposit then
    ok, dep = pcall(C_AuctionHouse.CalculateCommodityDeposit, it.itemID, idx, qty)
  elseif it.locs and it.locs[1] and C_AuctionHouse.CalculateItemDeposit then
    ok, dep = pcall(C_AuctionHouse.CalculateItemDeposit, it.locs[1], idx, qty)
  end
  if ok and type(dep) == "number" and dep >= 0 then return dep, "juego" end
  return ns.EstimateDeposit(it.itemID, idx, qty), "estimado"
end

-- Duración fijada en Ajustes/Vender (nil = la mejor para cada objeto)
function Seller:FixedDuration()
  local d = ns.settings.postDuration or 0
  return d >= 1 and d <= 3 and d or nil
end

-- Cuánto de la demanda ve una subasta de h horas en un plazo de H días, y cuántas veces se publica.
-- Hasta 24 h se supone que la vuelves a publicar una vez al día (cuando juegas): una de 2 h solo está a la
-- venta 2 h de cada día. Se publica cuando estás conectado, que es cuando hay más compradores, así que
-- ve algo más que su parte proporcional del día ((h/24)^0.7: 2 h ~ 18%, 8 h ~ 46%).
local function Exposure(h, H)
  if h >= 24 then return math.max(1, math.ceil(H * 24 / h)), 1 end
  return math.max(1, H), (h / 24) ^ 0.7
end
Seller.Exposure = Exposure

-- Ventas y depósito perdido publicación a publicación: la demanda D del plazo llega repartida entre las
-- n publicaciones; primero se la llevan las A unidades más baratas de la competencia y luego las tuyas.
-- Cada vez que caduca, pierdes el depósito de lo que siga sin venderse (y lo vuelves a publicar).
-- cut[k] (opcional): parte de su demanda normal que ve la publicación k, si la corta la actualización de la
-- casa de subastas (vuelve antes y pierde el depósito de lo no vendido).
-- Devuelve también lo que se vende en la PRIMERA publicación (lo que se puede comprobar después).
local function SimSales(D, A, Q, accept, n, depUnit, cut)
  local sold, lost, seen, first = 0, 0, 0, nil
  for k = 1, n do
    seen = seen + D / n * (cut and cut[k] or 1)
    sold = accept * math.max(0, math.min(Q, seen - A))
    lost = lost + depUnit * (Q - sold)
    if k == 1 then first = sold end
  end
  return sold, lost, first or 0
end

-- Publicaciones de h horas que corta una actualización dentro de T horas: cada una empieza al publicar
-- (una al día, o seguidas si duran 24 h) y la que está a la venta a la hora T solo vende hasta entonces.
local function UpdateCut(h, n, T)
  if not T then return nil end
  local cut, any = {}, false
  local step = math.max(24, h)
  for k = 1, n do
    local s0 = (k - 1) * step
    local w = (T > s0 and T < s0 + h) and (T - s0) or h
    cut[k] = (w / h) ^ 0.7
    if w < h then any = true end
  end
  return any and cut or nil
end
Seller.UpdateCut = UpdateCut
Seller.SimSales = SimSales

-- Equipo con sufijo ("del oso"): su precio guardado mezcla todas las variantes. Vale lo que se pide hoy por piezas de su
-- nivel y sus estadísticas (Gear.lua). nil si no es el caso o no hay con qué compararla
local function VariantRef(it)
  return ns.Gear.Variant(it.itemID, it.link) and ns.Gear:Reference(it.itemID, it.link) or nil
end

-- competitors: lista ordenada {unit, qty} SIN tus subastas
function Seller:OptimalPrice(it, competitors, st)
  local s = ns.settings
  local variantRef = VariantRef(it)
  if variantRef then st = nil end -- nada de lo guardado (precio, ventas, trampas) es de esta variante
  local mv = st and st.mv
  local compList = {}
  for _, c in ipairs(competitors) do compList[#compList + 1] = { p = c.unit, q = c.qty, o = c.owner } end
  -- Bajada TRAMPA (Trap.lua): alguien ha puesto unas pocas unidades muy baratas para que los que igualan con
  -- Auctionator le sigan y luego comprarlo todo. Su tramo barato no cuenta para nada: ni para la referencia, ni
  -- para rebajarle, ni (si es trampa clara) como unidades por delante de las tuyas, porque se las va a llevar él.
  local trap = not variantRef and ns.Trap and ns.Trap:ForSell(it.key, compList, st) or nil
  local trapTop = trap and trap.top or -1
  local trapAhead = trap and trap.level ~= "trampa" -- sospecha: por si acaso sí compiten
  if trap and not it.trapSeen then
    it.trapSeen = true
    local t = ns.Trap.Store()
    if t then t.ign = t.ign + 1 end
  end
  local refList = trap and ns.Trap.Clean(compList, trap) or compList
  -- Referencia PRUDENTE: precio real de venta medido, tendencia y nivel de hoy (no solo lo que se pide)
  local ref = mv and ns.PriceDB.Resale(st, ns.PriceDB.LevelReference(refList)) or nil
  local byStats = variantRef or not ref and ns.Gear:Reference(it.itemID, it.link) or nil
  ref = byStats or ref
  if not ref and #refList > 0 then ref = ns.PriceDB.RobustReference(refList) end
  if not ref then return nil, { status = L["|cffff7d6esin datos: fija precio|r"] } end
  -- Si HOY todo el mercado está muy por encima de lo normal (con oferta real, no un anuncio suelto), no
  -- se sigue a esos anuncios (puede que nunca se vendan), pero tampoco se vende por debajo de lo que
  -- de verdad se paga (precio de venta medido): el comprador no tiene nada más barato.
  local cheapestComp, supply = nil, 0
  for _, c in ipairs(refList) do
    supply = supply + c.q
    if not cheapestComp or c.p < cheapestComp then cheapestComp = c.p end
  end
  local highMarket
  if cheapestComp and supply >= 10 and cheapestComp > ref * 1.25 then
    highMarket = cheapestComp / ref
    if st and st.sp and st.sp * 1.05 > ref then ref = math.min(st.sp * 1.05, cheapestComp) end
  end
  -- El comprador compara con lo que hay HOY a la venta, pero sin dejar que anuncios
  -- carísimos que nunca se venden inflen el precio (máximo +25% sobre la referencia)
  local accRef = ref
  if #refList > 0 then
    accRef = math.max(ref, math.min(ns.PriceDB.RobustReference(refList) or ref, ref * 1.25))
  end

  -- Suelo de mercado (blando): no malvender por debajo de este % de lo que se paga de verdad
  local softFloor = mv and ref * s.sellFloorPct or ref * 0.6
  -- Suelos duros (ni un cobre por debajo):
  --  * lo que te costó (registro de compras) +2%, salvo que lo permitas en Ajustes
  --  * lo que paga un vendedor NPC, tras la comisión de la subasta
  -- (comisión exacta: en los objetos, una factura por unidad y floor(5%) de cada una)
  local hardFloor = 0
  local single = it.single == true
  local cost = ns.Ledger:CostBasis(it.key)
  if cost and not s.sellBelowCost then hardFloor = ns.PriceForNet(cost + math.max(1, math.floor(cost * 0.02)), single) end
  local vp = ns.VendorPrice(it.itemID)
  if vp and vp > 0 then hardFloor = math.max(hardFloor, ns.PriceForNet(vp, single)) end
  local floor = math.max(softFloor, hardFloor)
  local cap = ref * s.sellMaxPct
  local Q = math.max(1, it.qty)
  local horizon = math.max(1, s.sellHorizon or 3)

  local totalComp = 0
  for _, c in ipairs(competitors) do totalComp = totalComp + c.qty end
  local demand, demandSrc
  -- sin ventas medidas: se supone que cada día se vende ~1 de cada 10 unidades a la venta
  local guess = math.max(Q, totalComp * 0.10 * horizon)
  local obsH = st and st.velH or 0
  if st and st.vel and obsH >= 24 then
    demand, demandSrc = st.vel * horizon, "medida"
  elseif st and st.vel then
    -- poco tiempo observado: se mezcla lo medido con la estimación
    local wM = obsH / 24
    demand, demandSrc = st.vel * horizon * wM + guess * (1 - wM), "medida+estimada"
  else
    demand, demandSrc = guess, "estimada"
  end
  -- Duraciones a comparar: la fijada o las tres. Si el juego avisó de una actualización de la casa de
  -- subastas, lo que siga a la venta entonces vuelve antes y pierde el depósito.
  local durs = {}
  local fixed = self:FixedDuration()
  local T = ns.AHUpdateHours()
  for d = 1, 3 do
    if not fixed or d == fixed then
      local dep, depSrc = self:Deposit(it, Q, d)
      local h = ns.DurationHours(d)
      local n, f = Exposure(h, horizon)
      durs[#durs + 1] = { idx = d, h = h, dep = dep, depSrc = depSrc, depUnit = dep / Q, n = n, f = f,
        cut = UpdateCut(h, n, T) }
    end
  end

  local Round = ns.RoundPrice
  local cands = { [ns.RoundPriceUp(floor)] = true, [Round(ref)] = true, [Round(ref * s.sellNoCompPct)] = true, [Round(cap)] = true,
    [Round(ref * 1.05)] = true, [Round(ref * 1.1)] = true, [Round(ref * 1.2)] = true }
  for _, c in ipairs(competitors) do
    if c.unit > trapTop then -- al tramo trampa no se le rebaja ni se le iguala
      cands[Round(c.unit - ns.Undercut(c.unit))] = true
      cands[Round(c.unit)] = true
    end
  end
  if it.myLowest then cands[Round(it.myLowest)] = true end
  -- Para rebajar a quien está justo en el suelo de mercado se permite bajar un 1% más (como mucho 1 plata);
  -- los suelos duros (coste y NPC) no se cruzan nunca
  local slack = math.min(100, math.max(1, math.floor(softFloor * 0.01)))
  local minP = math.max(softFloor - slack, hardFloor)

  -- Mejor precio para cada duración (y la mejor duración): beneficio esperado en el plazo, contando
  -- el depósito que se pierde cada vez que caduca lo que no se vende
  local best
  for p in pairs(cands) do
    if p >= minP and p <= cap then
      local ahead = 0
      for _, c in ipairs(competitors) do
        if c.unit <= trapTop and not trapAhead then
          -- tramo de una trampa clara: lo barre el tramposo, no le quita compradores a tu subasta
        elseif c.unit < p then ahead = ahead + c.qty
        elseif c.unit == p then ahead = ahead + c.qty * 0.5 end
      end
      local accept = Acceptance(p, accRef)
      for _, d in ipairs(durs) do
        local expQ, lost, first = SimSales(demand * d.f, ahead, Q, accept, d.n, d.depUnit, d.cut)
        local exp = expQ * ns.NetSale(p, single) - lost
        local r = d.best
        local tol = math.max(1, math.abs(exp) * 0.001)
        if not r or exp > r.exp + tol or (math.abs(exp - r.exp) <= tol and p > r.p) then
          d.best = { p = p, exp = exp, expQ = expQ, ahead = ahead, accept = accept, lost = lost, first = first }
        end
      end
    end
  end
  local pick
  for _, d in ipairs(durs) do
    local r = d.best
    -- a igualdad (1%), la más larga: menos veces que volver a publicar
    if r and (not pick or r.exp > pick.best.exp + math.max(1, math.abs(pick.best.exp) * 0.01)
      or (math.abs(r.exp - pick.best.exp) <= math.max(1, math.abs(pick.best.exp) * 0.01) and d.h > pick.h)) then
      pick = d
    end
  end

  local info = { demand = demand, demandSrc = demandSrc, horizon = horizon, floor = floor, ref = ref,
    totalComp = totalComp, highMarket = highMarket, cap = cap, durs = durs, auto = not fixed, updateH = T,
    trap = trap, byStats = byStats ~= nil or nil }
  -- primer competidor de verdad (por encima del tramo trampa)
  local firstReal
  for _, c in ipairs(competitors) do if c.unit > trapTop then firstReal = c break end end
  local trapTag = trap and (L[" |cffc48cff(ignorada bajada "] .. (trap.level == "trampa" and L["trampa"] or L["sospechosa"]) ..
    (trap.leader and (L[" de "] .. trap.leader) or "") .. L[": no la sigas)|r"]) or ""
  if not pick or pick.best.expQ < 0.05 then
    -- Mercado saturado: nada se vende en el plazo ni en el suelo. La duración más barata.
    local cheap = durs[1]
    for _, d in ipairs(durs) do if d.dep < cheap.dep then cheap = d end end
    local base = firstReal and firstReal.unit or ref
    local p = math.max(Round(base - ns.Undercut(base)), ns.RoundPriceUp(floor))
    info.status = L["|cffffb35csaturado: espera o baja el suelo|r"] .. trapTag
    info.expQ, info.exp, info.ahead = 0, 0, totalComp
    info.duration, info.hours, info.deposit, info.depositSrc = cheap.idx, cheap.h, cheap.dep, cheap.depSrc
    return p, info
  end
  local best = pick.best
  info.expQ, info.exp, info.ahead, info.accept = best.expQ, best.exp, best.ahead, best.accept
  -- parte de las unidades que se espera vender en esta publicación (se compara luego con lo vendido)
  info.firstPct = math.min(1, best.first / Q)
  info.price = best.p
  info.duration, info.hours, info.deposit, info.depositSrc, info.lostDeposit = pick.idx, pick.h, pick.dep,
    pick.depSrc, best.lost
  info.posts = pick.n
  -- Días hasta venderlo todo: primero se vende lo que tienes delante y luego lo tuyo (que solo acepta una
  -- parte de los compradores); una subasta corta solo ve su parte de la demanda de cada día
  local perDay = demand / horizon * pick.f
  info.eta = perDay > 0 and (best.ahead / perDay + Q / (perDay * math.max(0.05, best.accept))) or nil
  local cheapest = firstReal and firstReal.unit
  local slow = (best.expQ < Q * 0.5 and L[" |cffffb35c- venta lenta|r"] or "") .. trapTag
  if not cheapest then
    info.status = L["|cff62d58csin competencia|r"] .. slow
  elseif best.p > cheapest then
    info.status = string.format(L["|cff62d58cóptimo|r (%d uds delante)"], math.floor(best.ahead + 0.5)) .. slow
  elseif best.p == cheapest then
    info.status = L["igualar al más barato"] .. slow
  elseif best.p < cheapest * 0.8 then
    -- muy por debajo de todos: suele ser porque hoy el mercado está muy por encima de lo normal
    info.status = highMarket and string.format(L["|cffffb35cmercado hoy x%.1f de lo normal: tope %d%%|r"],
      highMarket, math.floor(s.sellMaxPct * 100 + 0.5)) or (L["|cffffb35cmuy por debajo del más barato|r"] .. slow)
  else
    info.status = L["rebajar al más barato"] .. slow
  end
  return best.p, info
end

-- Precio a mostrar/publicar
function Seller:ComputePrice(it)
  it.sig = self:PriceSig(it)
  local st = ns.PriceDB:GetStats(it.key)
  if it.analyzed then
    it.price, it.info = self:OptimalPrice(it, it.comp or {}, st)
    it.status = it.info.status
  else
    local ref = VariantRef(it) or st and st.mv
    it.price = ref and ns.RoundPrice(ref) or nil
    it.info = nil
    it.status = L["sin analizar"]
  end
  -- Lo que te costó y lo que ganarías a este precio
  local cost, hold = ns.Ledger:CostBasis(it.key)
  it.cost, it.hold, it.margin = cost, hold, nil
  it.lastCost, it.lastCostT = nil, nil
  if not cost then it.lastCost, it.lastCostT = ns.Ledger:LastCost(it.key) end
  if cost and it.price then
    local q = math.max(1, it.qty)
    -- el depósito se devuelve al vender: solo cuenta lo que se espera perder (lo que caduca)
    local lost = it.info and (it.info.lostDeposit or it.info.deposit) or 0
    it.margin = ns.NetSale(it.price, it.single) - lost / q - cost -- ganancia neta por unidad
  end
  -- ¿Te paga más un vendedor NPC que lo que esperas sacar en la subasta?
  local vp = ns.VendorPrice(it.itemID)
  it.vendorPrice, it.vendorBetter = vp, nil
  if vp and it.analyzed and it.price then
    local q = math.max(1, it.qty)
    local inf = it.info or {}
    -- lo que te queda por unidad en la subasta tras comisión y depósito
    local netAH = ns.NetSale(it.price, it.single) - (inf.lostDeposit or inf.deposit or 0) / q
    -- mercado saturado (no se vende nada en los días de margen): el NPC gana si paga al menos la mitad
    local stuck = inf.expQ ~= nil and inf.expQ < 0.05
    if vp >= netAH or (stuck and vp >= netAH * 0.5) then
      it.vendorBetter = true
      it.status = L["|cff62d58cvéndelo al NPC|r ("] .. ns.Money(vp) .. "/u)"
    end
  end
end

-- Precio puesto a mano (exacto, al cobre). nil o 0 = volver al automático
function Seller:SetManualPrice(it, price)
  if not it then return end
  if not price or price <= 0 then
    it.manual, it.priceWarn = nil, nil
    self:ComputePrice(it)
  else
    local clean = ns.SanitizePrice(price)
    if clean ~= math.floor(price + 0.5) then
      ns.Print(L["Este juego no admite cobres en los precios de subasta: queda en "] .. ns.Money(clean) .. ".")
    end
    it.price = clean
    it.manual = true
    it.status = L["precio manual"]
    -- lo que ganarías a ese precio (con la duración que se usará)
    local cost = ns.Ledger:CostBasis(it.key)
    local q = math.max(1, it.qty)
    local idx = self:PostDuration(it)
    local dep = self:Deposit(it, q, idx)
    -- a mano no se sabe cuánto se venderá: se cuenta el depósito entero (lo peor)
    it.margin = cost and (ns.NetSale(it.price, it.single) - dep / q - cost) or nil
    -- Aviso de cero de más o de menos (en tus datos: un objeto a 20 veces su precio de mercado que nunca
    -- se vendió y perdió el depósito). Solo avisa: el precio es el que pones.
    local st = ns.PriceDB:GetStats(it.key)
    local mv = VariantRef(it) or st and st.mv
    local vp = ns.VendorPrice(it.itemID)
    local warn
    if vp and vp > 0 and ns.NetSale(clean, it.single) < vp then
      warn = L["te pagaría más un vendedor NPC ("] .. ns.Money(vp) .. ")"
    elseif cost and ns.NetSale(clean, it.single) < cost then
      warn = L["pierdes dinero: te costó "] .. ns.Money(cost) .. "/u"
    elseif mv and mv > 0 and clean > mv * math.min(ns.settings.sellMaxPct, ns.PriceDB.BAIT_X) then
      warn = string.format(L["es %.1f veces su precio de mercado (%s): casi nunca se vende y el depósito (%s) se pierde si caduca"],
        clean / mv, ns.Money(mv), ns.Money(dep))
    elseif mv and mv > 0 and clean < mv * 0.5 then
      warn = string.format(L["es menos de la mitad de su precio de mercado (%s)"], ns.Money(mv))
    end
    it.priceWarn = warn
    if warn then
      it.status = L["|cffffb35cprecio manual: ¿seguro?|r"]
      ns.Print(L["|cffffb35c¿Seguro?|r "] .. (it.link or it.name or "?") .. L[" a "] .. ns.Money(clean) .. "/u: " .. warn .. ".")
    end
  end
  ns.UI:RefreshSell()
end

-- Duración con la que se publicará este objeto
function Seller:PostDuration(it)
  return self:FixedDuration() or (it and it.info and it.info.duration) or ns.DefaultDuration()
end

-- Lee la competencia real de cada objeto (con su variante EXACTA: nivel, sufijo...)
function Seller:Analyze(only)
  if not ns.ahOpen then ns.Print(L["Abre la casa de subastas primero."]) return end
  local list = only and { only } or self.items
  local done = 0
  for _, it in ipairs(list) do
    local itemKey
    if it.locs[1] and C_AuctionHouse.GetItemKeyFromItem then
      local ok, k = pcall(C_AuctionHouse.GetItemKeyFromItem, it.locs[1])
      if ok then itemKey = k end
    end
    ns.Scanner:FindAuctions({ itemID = it.itemID, species = it.species, suffix = it.suffix, ilvl = it.ilvl,
      name = it.name, itemKey = itemKey }, function(results, _, _, err)
      done = done + 1
      -- si las bolsas se han releído mientras tanto, el objeto es una tabla nueva
      it = Seller.byKey and Seller.byKey[it.id or it.key] or it
      if err then
        -- sin respuesta no es "sin competencia": no se toca el precio ni se publica con "siguiente"
        it.analyzed = false
        if not it.manual then it.status = L["|cffffb35csin respuesta: analiza otra vez|r"] end
        ns.UI:SetStatus(string.format(L["Analizando precios: %d / %d"], done, #list))
        return ns.UI:RefreshSell()
      end
      it.analyzed = true
      it.comp, it.myLowest = {}, nil
      for _, r in ipairs(results or {}) do
        local q = r.qty - (r.ownQty or 0)
        if q > 0 then it.comp[#it.comp + 1] = { unit = r.unit, qty = q, owner = r.owner } end
        if (r.ownQty or 0) > 0 and not it.myLowest then it.myLowest = r.unit end
      end
      it.lowest = it.comp[1] and it.comp[1].unit
      if not it.manual then Seller:ComputePrice(it) end
      ns.UI:SetStatus(string.format(L["Analizando precios: %d / %d"], done, #list))
      ns.UI:RefreshSell()
    end)
  end
end

------------------------------------------------------------------------
-- PUBLICAR, igual que la ventana de Blizzard (Blizzard_AuctionHouseUI, cliente 1.60.1):
--  * Materiales: PostCommodity(lugar, duración, cantidad, precio por unidad).
--  * Objetos: PostItem(lugar, duración, cantidad, puja, compra) con el precio POR UNIDAD. Con cantidad > 1
--    el juego crea una subasta de 1 unidad por cada una ("multiventa", eventos AUCTION_MULTISELL_*), y la
--    cantidad máxima es GetAvailablePostCount (puede juntar varios montones de las bolsas).
--  * PostItem/PostCommodity devuelven needsConfirmation: si es true el juego pide confirmar (evento
--    AUCTION_HOUSE_POST_WARNING) y no publica nada hasta ConfirmPostItem/ConfirmPostCommodity con lo mismo.
--  * No se publica mientras el sistema de mensajes de la casa está ocupado (IsThrottledMessageSystemReady).
------------------------------------------------------------------------
local POST_ERRORS = {
  NotEnoughMoney = L["no tienes oro para el depósito"], ItemNotFound = L["ya no está en tus bolsas"],
  IsBusy = L["la casa de subastas está ocupada, pulsa otra vez"], Unavailable = L["la casa de subastas no está disponible"],
  DatabaseError = L["error del servidor, prueba otra vez"], RepairItem = L["está dañado: repáralo antes"],
  UsedCharges = L["tiene cargas gastadas"], QuestItem = L["es de misión"], BoundItem = L["está ligado"],
  ConjuredItem = L["es conjurado"], LimitedDurationItem = L["tiene tiempo limitado"], IsBag = L["es una bolsa con cosas"],
  EquippedBag = L["es una bolsa equipada"], WrappedItem = L["está envuelto"], LootItem = L["aún se puede saquear"],
  HasRestriction = L["tiene una restricción"], NotEnoughItems = L["no tienes tantas unidades"],
}
function Seller.ErrorText(code)
  local name = tostring(code)
  if Enum and Enum.AuctionHouseError then
    for k, v in pairs(Enum.AuctionHouseError) do if v == code then name = k break end end
  end
  return POST_ERRORS[name] or name, name
end

-- ¿Se puede mandar algo a la casa ahora? Devuelve el motivo si no.
function Seller:Busy()
  local m = self.multisell
  -- si el juego deja de dar noticias de la multiventa (15 s sin avances), no se bloquea para siempre
  if m and GetTime() - (m.t or 0) > 15 then
    self.multisell, m = nil, nil
  end
  if m then
    return string.format(L["El juego aún está publicando las unidades anteriores (%d/%d). Espera un momento."],
      m.done, m.total)
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    return L["La casa de subastas está ocupada. Vuelve a pulsar en un segundo."]
  end
end

-- Cuántas unidades se pueden publicar desde ese hueco (como la ventana de Blizzard)
local function Available(it, loc)
  if C_AuctionHouse.GetAvailablePostCount then
    local ok, n = pcall(C_AuctionHouse.GetAvailablePostCount, loc)
    if ok and type(n) == "number" and n > 0 then return n end
  end
  if it.commodity then return it.qty end
  return C_Item.GetStackCount(loc) or 1
end

-- Manda la publicación (o su confirmación) y dice si el juego la rechazó en el acto
local function Send(fn, args)
  Seller.postError, Seller.posting = nil, true
  local needs = fn(unpack(args, 1, args.n))
  Seller.posting = nil
  return needs, Seller.postError
end

-- Publica UN objeto (requiere clic). Devuelve true si publicó algo (o lo dejó pendiente de confirmar).
function Seller:Post(it)
  -- El juego pidió confirmar la publicación anterior: este clic la confirma (o la descarta si es otro objeto)
  if self.pending then
    local was = self.pending.it
    if not it or (was.id or was.key) == (it.id or it.key) then return self:ConfirmPending() end
    self:DropPending(L["has elegido otro objeto"])
  end
  if not it or not it.price then ns.Print(L["Ese objeto no tiene precio."]) return false end
  local busy = self:Busy()
  if busy then ns.Print(busy) return false end
  local loc
  for _, l in ipairs(it.locs) do
    if C_Item.DoesItemExist(l) then loc = l break end
  end
  if not loc then ns.Print(L["No encuentro el objeto en las bolsas."]) return false end
  local dur, p0 = self:PostDuration(it), it.price
  local qty = math.max(1, math.min(it.qty, Available(it, loc)))
  local fn, confirm, args
  if it.commodity then
    fn, confirm, args = C_AuctionHouse.PostCommodity, C_AuctionHouse.ConfirmPostCommodity,
      { loc, dur, qty, it.price, n = 4 }
  else
    -- precio por unidad, como la ventana de Blizzard (salvo que tu servidor haya demostrado lo contrario)
    local sent = (qty > 1 and ns.db.itemPostMode == "total") and it.price * qty or it.price
    fn, confirm, args = C_AuctionHouse.PostItem, C_AuctionHouse.ConfirmPostItem, { loc, dur, qty, nil, sent, n = 5 }
    -- se comprueba con tus subastas hasta confirmar el precio por unidad (también si se aprendió "total")
    if qty > 1 and ns.db.itemPostMode ~= "unit" then
      Seller.verifyPost = { itemID = it.itemID, qty = qty, price = it.price, sent = sent, t = time(), name = it.name }
    end
  end
  local needs, err = Send(fn, args)
  if err then
    Seller.verifyPost, Seller.multisell = nil, nil
    ns.Print(L["El juego no ha aceptado la publicación de "] .. (it.link or it.name or "?") .. ": " .. err .. ".")
    return false
  end
  if needs then
    -- Aviso del juego (CONFIRM_AUCTION_POSTING_TEXT en Forever 1.60.1): la casa de subastas se actualiza en el
    -- próximo mantenimiento semanal y lo que no se haya vendido para entonces vuelve antes de tiempo, perdiendo
    -- el depósito. No tiene que ver con el precio.
    self.pending = { it = it, confirm = confirm, args = args, qty = qty, dur = dur, t = GetTime() }
    self.maintenance = time()
    -- La ventana de Blizzard saca también su aviso, pero su botón solo confirma lo publicado desde ella
    local function HideBlizzard() if StaticPopup_Hide then pcall(StaticPopup_Hide, "AUCTION_HOUSE_POST_WARNING") end end
    HideBlizzard()
    C_Timer.After(0, HideBlizzard)
    local why = type(CONFIRM_AUCTION_POSTING_TEXT) == "string" and CONFIRM_AUCTION_POSTING_TEXT:gsub("|n", " ")
      or L["La casa de subastas se actualiza en el mantenimiento semanal: si no se vende antes, te devuelven el objeto y"] ..
        L[" pierdes el depósito."]
    -- Cuándo será: el reinicio semanal del juego, contrastado con lo que dice el propio aviso
    local known = ns.AHUpdateInfo() ~= nil
    ns.NoteAHUpdate(ns.DurationHours(dur), true)
    local info = ns.AHUpdateInfo()
    local left = ""
    if info then
      local before = {}
      for d = 1, 3 do
        local h = ns.DurationHours(d)
        if (info.sure and h < info.h) or (not info.sure and h <= info.minH) then before[#before + 1] = ns.DurationLabel(d) end
      end
      left = " " .. ns.AHUpdateText(info, true) .. "." .. (#before > 0 and
        (L[" Con "] .. table.concat(before, L[" o "]) .. L[" termina antes y no le afecta."]) or "")
      -- Primera vez que se sabe: se recalculan los precios y la duración automática con esa hora
      for _, x in ipairs(self.items or {}) do
        if not x.manual and x.analyzed then self:ComputePrice(x) end
      end
      if not known and not it.manual and it.analyzed and not self:FixedDuration()
        and (self:PostDuration(it) ~= dur or it.price ~= p0) then
        self.pending, Seller.verifyPost = nil, nil
        ns.Print(L["|cff6cc4ffAviso del juego al publicar|r "] .. (it.link or it.name or "?") .. ": " .. why .. left ..
          L[" DealScout lo ha recalculado: mejor "] .. ns.DurationLabel(self:PostDuration(it)) .. L[" a "] ..
          ns.Money(it.price) .. L[" /u. Pulsa otra vez para publicarlo así."])
        return false
      end
    end
    ns.Print(L["|cff6cc4ffAviso del juego al publicar|r "] .. qty .. " x " .. (it.link or it.name or "?") .. ": " .. why ..
      left .. L[" (Depósito en juego: "] .. ns.Money(self:Deposit(it, qty, dur)) .. ", " .. ns.DurationLabel(dur) .. ".)" ..
      L[" Pulsa |cff6cc4ffCONFIRMAR|r para publicar igual, cambia la Duración a una más corta (menos depósito)"] ..
      L[" o elige otro objeto."])
    return true
  end
  -- aceptada sin aviso: si hay una actualización pendiente, es que esta subasta termina antes
  if ns.db.ahUpdate then
    local was = ns.AHUpdateInfo()
    ns.NoteAHUpdate(ns.DurationHours(dur), false)
    local now = ns.AHUpdateInfo()
    if was and (not now or now.sure ~= was.sure or math.abs(now.h - was.h) > 0.1) then
      if was.sure and not (now and now.sure) then
        ns.Log("api", L["La actualización de la casa no es a la hora del reinicio semanal: una subasta que lo cruza se"] ..
          L[" aceptó sin aviso."])
      end
      for _, x in ipairs(self.items or {}) do
        if x ~= it and not x.manual and x.analyzed then self:ComputePrice(x) end
      end
    end
  end
  self:CommitPost(it, qty, dur)
  return true
end

-- Confirma la publicación que pidió confirmar el juego (requiere clic)
function Seller:ConfirmPending()
  local p = self.pending
  if not p then return false end
  if GetTime() - p.t > 120 then
    self.pending = nil
    ns.Print(L["La confirmación ha caducado: vuelve a publicarlo."])
    return false
  end
  local busy = self:Busy()
  if busy then ns.Print(busy) return false end
  self.pending = nil
  if Seller.verifyPost then Seller.verifyPost.t = time() end
  local _, err = Send(p.confirm, p.args)
  if err then
    Seller.verifyPost, Seller.multisell = nil, nil
    ns.Print(L["El juego no ha aceptado la publicación de "] .. (p.it.link or p.it.name or "?") .. ": " .. err .. ".")
    return false
  end
  self:CommitPost(p.it, p.qty, p.dur)
  return true
end

function Seller:DropPending(why)
  if not self.pending then return end
  local it = self.pending.it
  self.pending = nil
  -- no se publicó nada: no hay nada que comprobar
  if Seller.verifyPost and Seller.verifyPost.itemID == it.itemID then Seller.verifyPost = nil end
  ns.Print(L["Publicación sin confirmar descartada ("] .. why .. "): " .. (it.link or it.name or "?") .. ".")
end

-- Apunta la publicación ya aceptada por el juego
function Seller:CommitPost(it, qty, dur)
  local dep = self:Deposit(it, qty, dur)
  -- Previsión de DealScout para esta publicación (solo con su precio y su duración, no con uno manual)
  local inf, pv = it.info, nil
  if not it.manual and inf and inf.firstPct and inf.price == it.price and inf.duration == dur then
    pv = math.floor(inf.firstPct * 100 + 0.5) / 100
  end
  local rec = ns.Ledger:AddPost(it, qty, it.price, dep, dur, pv)
  self.recent = { it = it, rec = rec, t = GetTime(), dep = dep }
  if self.multisell then self.multisell.rec, self.multisell.it, self.multisell.dep = rec, it, dep end
  ns.Print(L["Publicado"], qty, "x", it.link or it.name, L["a"], ns.Money(it.price), "/u (" .. ns.DurationLabel(dur) ..
    L[", depósito "] .. ns.Money(dep) .. ")" .. ((not it.commodity and qty > 1) and
    (" - " .. qty .. L[" subastas de 1 unidad"]) or ""))
  -- La primera vez con cada duración: comprobar cuántas horas da de verdad el servidor
  local check = Seller.verifyPost ~= nil
  if not (ns.db.durHours and ns.db.durHours[dur]) then
    Seller.lastPost = { itemID = it.itemID, idx = dur, t = time() }
    check = true
  end
  if check then C_Timer.After(2, function() if ns.ahOpen then Seller:QueryOwned() end end) end
  it.posted = true
end

function Seller:PostNext()
  if self.pending then return self:ConfirmPending() end
  for _, it in ipairs(self.items) do
    if not it.posted and it.price and (it.analyzed or it.manual) and not it.vendorBetter then
      return self:Post(it)
    end
  end
  ns.Print(L["No queda nada analizado para publicar. Pulsa 'Analizar precios'."])
end

-- Rechazo en el acto (dentro de la llamada) o justo después (respuesta del servidor)
local function Rejected(err)
  if Seller.posting then Seller.postError = err return end
  local r = Seller.recent
  if not r or r.confirmed or GetTime() - r.t > 5 then return end
  -- (si hay una compra en marcha o acabas de cancelar, el error es de eso)
  local b = ns.Buyer and ns.Buyer.state
  if b == "pricing" or b == "buying" or b == "confirm" then return end
  if Seller.cancelT and Seller.cancelT >= r.t then return end
  Seller.recent = nil
  ns.Ledger:RemovePost(r.rec)
  r.it.posted = nil
  ns.Print(L["|cffff7d6eEl juego ha rechazado la publicación|r de "] .. (r.it.link or r.it.name or "?") .. ": " .. err ..
    L[". No se ha apuntado."])
  ns.UI:RefreshSell()
end
-- AUCTION_POSTING_ERROR_TEXT (Forever 1.60.1): "No se pueden registrar objetos ahora mismo. La casa de subastas
-- está a punto de recibir una actualización importante."
ns.On("AUCTION_HOUSE_POST_ERROR", function()
  Rejected(L["ahora no se puede publicar, la casa de subastas está a punto de actualizarse"])
end)
ns.On("AUCTION_HOUSE_SHOW_ERROR", function(code) Rejected((Seller.ErrorText(code))) end)
ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  if Seller.recent then Seller.recent.confirmed = true end
end)

-- Multiventa: el juego crea las subastas de 1 unidad una a una
ns.On("AUCTION_MULTISELL_START", function(total)
  Seller.multisell = { total = total or 0, done = 0, t = GetTime() }
end)
ns.On("AUCTION_MULTISELL_UPDATE", function(done, total)
  local m = Seller.multisell
  if not m then return end
  m.done, m.total, m.t = done or m.done, total or m.total, GetTime()
  if Seller.recent then Seller.recent.confirmed = true end
  if m.done >= m.total then Seller.multisell = nil end
end)
ns.On("AUCTION_MULTISELL_FAILURE", function()
  local m = Seller.multisell
  Seller.multisell = nil
  if not m then return end
  if m.rec then
    if m.done <= 0 then
      ns.Ledger:RemovePost(m.rec)
    else
      m.rec.dep = math.floor((m.rec.dep or 0) * m.done / math.max(1, m.rec.qty) + 0.5)
      m.rec.qty = m.done
    end
  end
  if m.it then m.it.posted = nil end
  ns.Print(string.format(L["|cffffb35cEl juego ha parado la publicación|r: %d de %d subastas creadas. Lo que falta "] ..
    L["sigue en tus bolsas."], m.done, m.total))
  ns.UI:RefreshSell()
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  Seller.pending, Seller.multisell, Seller.posting = nil, nil, nil
end)

-- Retraso real del correo que da el juego (segundos) para lo comprado y lo cancelado
ns.On("AUCTION_HOUSE_ITEM_DELIVERY_DELAY_UPDATE", function(buy, cancel)
  if not ns.db or type(buy) ~= "number" then return end
  local d = ns.db.deliveryDelay
  if not d or d.buy ~= buy or d.cancel ~= cancel then
    ns.db.deliveryDelay = { buy = buy, cancel = cancel, t = time() }
    ns.Log("api", string.format(L["Entrega por correo: compras %d s, canceladas %d s"], buy, cancel or 0))
  end
end)

ns.On("BAG_UPDATE_DELAYED", function()
  if ns.ahOpen and ns.UI.activeTab == "sell" then Seller:ScanBags() end
end)

------------------------------------------------------------------------
-- Mis subastas: detectar las que te han rebajado y cancelarlas
------------------------------------------------------------------------
-- auto = la pide DealScout al acabar el escaneo completo: sus búsquedas dejan pasar a las tuyas
function Seller:QueryOwned(auto, again)
  if not ns.ahOpen then return end
  self.wantOwned, self.ownedAuto = true, auto
  pcall(C_AuctionHouse.QueryOwnedAuctions, { { sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false } })
  if auto and not again then
    -- el juego descarta peticiones cuando se juntan varias: si no ha contestado, se repite una vez
    C_Timer.After(10, function()
      if Seller.wantOwned and Seller.ownedAuto then Seller:QueryOwned(true, true) end
    end)
  end
end

ns.On("OWNED_AUCTIONS_UPDATED", function()
  if not Seller.wantOwned then return end
  Seller.wantOwned = false
  local auto, token = Seller.ownedAuto, {}
  Seller.ownedToken = token
  ns.Scanner:DropJobs("owned") -- una revisión anterior a medias ya no vale
  local owned, byItem = {}, {}
  local lp, lpSecs = Seller.lastPost, nil
  if lp and time() - lp.t > 600 then lp, Seller.lastPost = nil, nil end
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
    local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
    -- tiempo que le queda a la subasta recién publicada = horas reales de esa duración
    if lp and a and a.itemKey and a.itemKey.itemID == lp.itemID and type(a.timeLeftSeconds) == "number" then
      lpSecs = math.max(lpSecs or 0, a.timeLeftSeconds)
    end
    local active = a and a.status == Enum.AuctionStatus.Active
    if active and (a.buyoutAmount or 0) <= 0 then
      -- solo con puja (puesta desde la ventana de Blizzard): se enseña, pero no hay precio de compra que comparar
      local bid = type(a.bidAmount) == "number" and a.bidAmount > 0 and a.bidAmount or nil
      owned[#owned + 1] = {
        auctionID = a.auctionID, itemKey = a.itemKey, link = a.itemLink, qty = a.quantity, itemID = a.itemKey.itemID,
        key = (a.itemLink and ns.KeyFromLink(a.itemLink)) or tostring(a.itemKey.itemID),
        status = L["solo con puja, sin precio de compra"] .. (bid and (": " .. ns.Money(bid)) or ""),
      }
    elseif active then
      local q = math.max(1, a.quantity or 1)
      local isCommodity
      if C_AuctionHouse.GetItemKeyInfo then
        local ok, ki = pcall(C_AuctionHouse.GetItemKeyInfo, a.itemKey)
        if ok and ki then isCommodity = ki.isCommodity end
      end
      -- En materias el precio de tu subasta es por unidad; en objetos depende de la versión (ver Scanner)
      local unit = a.buyoutAmount
      if isCommodity == false and q > 1 and ns.Scanner:ItemPriceMode() == "total" then
        unit = math.floor(a.buyoutAmount / q)
      end
      -- Comprobación de la primera publicación de varias unidades de un objeto: precio por unidad tal y como
      -- lo ves (unit) frente a lo que querías (v.price). Solo cuentan tus subastas de ese objeto a uno de los
      -- precios posibles (otras más antiguas del mismo objeto no dicen nada).
      local v = Seller.verifyPost
      if v and isCommodity == false and a.itemKey.itemID == v.itemID and time() - v.t < 120 then
        if unit == v.price then
          v.ok = true
        elseif v.sent ~= v.price and unit == v.sent then
          v.dear = true -- mandado el total y guardado como precio por unidad
        elseif v.sent == v.price and unit == math.floor(v.sent / v.qty) then
          v.cheap = true -- mandado por unidad y guardado como total del montón
        end
      end
      local rec = {
        auctionID = a.auctionID, itemKey = a.itemKey, link = a.itemLink, qty = a.quantity,
        unit = unit, itemID = a.itemKey.itemID, status = L["sin revisar"],
        key = (a.itemLink and ns.KeyFromLink(a.itemLink)) or tostring(a.itemKey.itemID),
        timeLeft = type(a.timeLeftSeconds) == "number" and a.timeLeftSeconds or nil,
      }
      -- depósito en juego (se pierde si la cancelas o caduca): el apuntado al publicar, o estimado
      local dep = ns.Ledger:PostDeposit(rec.key, unit, q)
      rec.deposit = dep or ns.EstimateDeposit(rec.itemID, ns.DefaultDuration(), q)
      rec.depositEstimated = dep == nil
      -- lo que dice el juego: si se puede cancelar y lo que cuesta ADEMÁS del depósito (la ventana de
      -- Blizzard lo enseña al cancelar; p. ej. si ya tiene una puja)
      if C_AuctionHouse.CanCancelAuction then
        local ok, can = pcall(C_AuctionHouse.CanCancelAuction, a.auctionID)
        rec.canCancel = not ok or can ~= false
      else
        rec.canCancel = true
      end
      if C_AuctionHouse.GetCancelCost then
        local ok, c = pcall(C_AuctionHouse.GetCancelCost, a.auctionID)
        rec.cancelCost = ok and type(c) == "number" and c or 0
      end
      -- una puja de otro jugador: al caducar se vende a esa puja (DealScout publica solo con precio de compra,
      -- pero puede ser una subasta tuya puesta desde la ventana de Blizzard)
      rec.bid = type(a.bidAmount) == "number" and a.bidAmount > 0 and a.bidAmount or nil
      owned[#owned + 1] = rec
      -- (con el sufijo: "del oso" y "del águila" son mercados distintos y se buscan por separado)
      local k = a.itemKey.itemID .. ":" .. (a.itemKey.itemLevel or 0) .. ":" .. (a.itemKey.itemSuffix or 0) .. ":" ..
        (a.itemKey.battlePetSpeciesID or 0)
      byItem[k] = byItem[k] or { itemKey = a.itemKey, recs = {} }
      table.insert(byItem[k].recs, rec)
    end
  end
  if lp and lpSecs then
    ns.LearnDuration(lp.idx, (lpSecs + (time() - lp.t)) / 3600)
    Seller.lastPost = nil
  end
  local v = Seller.verifyPost
  if v and (v.ok or v.dear or v.cheap or time() - v.t >= 120) then
    Seller.verifyPost = nil
    local perUnit = v.sent == v.price
    if v.ok then
      ns.db.itemPostMode = perUnit and "unit" or "total"
      ns.Log("api", L["Comprobado al publicar "] .. v.qty .. L[" uds de un objeto: cada una a su precio ("] ..
        (perUnit and L["se manda el precio por unidad, como la ventana de Blizzard"] or L["se manda el total"]) .. ").")
    elseif v.dear then
      ns.db.itemPostMode = "unit"
      ns.Log("api", L["Al publicar objetos se manda el precio por unidad (se mandó el total y quedó "] .. v.qty .. L["x caro)."])
      ns.Print(L["|cffff7d6eOjo:|r tu subasta de "] .. tostring(v.name) .. L[" ha quedado a "] .. ns.Money(v.sent) ..
        L[" por unidad ("] .. v.qty .. L[" veces más cara). Cancélala en 'Mis subastas' y vuelve a publicarla:"] ..
        L[" DealScout ya ha aprendido cómo lo quiere el servidor."])
    elseif v.cheap then
      ns.db.itemPostMode = "total"
      ns.Log("api", L["Al publicar objetos se manda el total (se mandó por unidad y quedó "] .. v.qty .. L["x barato)."])
      ns.Print(L["|cffff7d6eOjo:|r tu subasta de "] .. tostring(v.name) .. L[" ha quedado a "] ..
        ns.Money(math.floor(v.sent / v.qty)) .. L[" por unidad ("] .. v.qty .. L[" veces más barata). Cancélala YA en"] ..
        L[" 'Mis subastas' y vuelve a publicarla: DealScout ya ha aprendido cómo lo quiere el servidor."])
    else
      ns.Log("api", string.format(L["Publicación sin aclarar: %d uds, enviado %d, precio %d/u"], v.qty, v.sent, v.price))
    end
  end
  Seller.owned = owned
  ns.UI:RefreshOwned()

  -- Comprobar competencia de cada objeto
  local total, done = 0, 0
  for _ in pairs(byItem) do total = total + 1 end
  for _, g in pairs(byItem) do
    ns.Scanner:Search(g.itemKey, function(results, _, _, err)
      if Seller.ownedToken ~= token then return end
      done = done + 1
      if err then
        for _, rec in ipairs(g.recs) do rec.status = L["|cffffb35csin respuesta: revisa otra vez|r"] end
        return ns.UI:RefreshOwned()
      end
      -- Suelo: por debajo no merece la pena seguir a nadie (son "regalos" que se llevan los revendedores)
      local key = g.recs[1].key
      local variantRef = VariantRef(g.recs[1])
      local st = not variantRef and ns.PriceDB:GetStats(key) or nil
      local floor = (variantRef or st and st.mv and ns.PriceDB.Resale(st) or 0) * ns.settings.sellFloorPct
      local cost = ns.Ledger:CostBasis(key)
      if cost and not ns.settings.sellBelowCost then floor = math.max(floor, cost / (1 - ns.Cut())) end
      -- Bajada trampa: su tramo barato no "supera" a nadie (si cancelas para seguirla, le regalas tu mercancía)
      local tlist = {}
      for _, r in ipairs(results or {}) do
        local oq = r.qty - (r.ownQty or 0)
        if oq > 0 then tlist[#tlist + 1] = { p = r.unit, q = oq, o = r.owner } end
      end
      local trap = not variantRef and ns.Trap and ns.Trap:ForSell(key, tlist, st) or nil
      local trapTop = trap and trap.top or -1
      local lowest, dumped
      for _, r in ipairs(results or {}) do
        if r.qty - (r.ownQty or 0) > 0 and r.unit > trapTop then
          if r.unit >= floor then lowest = r.unit break end
          dumped = dumped or r.unit
        end
      end
      local vel = st and st.vel
      for _, rec in ipairs(g.recs) do
        rec.lowest = lowest or dumped
        -- unidades más baratas que la tuya (de otros)
        local ahead = 0
        for _, r in ipairs(results or {}) do
          local oq = r.qty - (r.ownQty or 0)
          if oq > 0 and r.unit < rec.unit and r.unit >= floor and r.unit > trapTop then ahead = ahead + oq end
        end
        -- ¿se venderá igual antes de caducar? (lo que se vende en el tiempo que le queda, a medias con
        -- otros vendedores, cubre lo que hay delante y la tuya): entonces cancelar solo te hace perder el depósito
        local remH = rec.timeLeft and rec.timeLeft / 3600
        local sellsAnyway = lowest and lowest < rec.unit and vel and remH
          and vel * remH / 24 * ns.Scanner.DEMAND_SHARE >= ahead + (rec.qty or 1)
        rec.ahead = ahead
        rec.undercut = false
        if rec.bid then
          rec.status = L["|cff62d58ccon puja|r de "] .. ns.Money(rec.bid) .. L[": se vende al caducar, no la canceles"]
        elseif sellsAnyway then
          rec.status = string.format(L["|cff6cc4ffOK|r: %d uds más baratas, pero se venden ~%.0f/día"], ahead, vel)
        elseif lowest and lowest < rec.unit then
          -- El depósito se pierde igual si caduca sin venderse: cancelar solo adelanta el volver a publicar.
          -- Si le queda poco, esperar no cuesta nada y aún puede venderse.
          if remH and remH <= 2 then
            rec.status = L["|cffffb35csuperada|r, pero caduca en menos de 2 h: espera (el depósito se pierde igual)"]
          elseif not rec.canCancel then
            rec.status = L["|cffff7d6eSUPERADA|r (el juego no deja cancelarla)"]
          else
            local lose = (rec.deposit or 0) + (rec.cancelCost or 0)
            rec.status = L["|cffff7d6eSUPERADA|r"] .. (lose > 0 and (L[" - cancelar: pierdes "] .. ns.Money(lose) ..
              ((rec.cancelCost or 0) > 0 and L[" (depósito + coste de cancelar)"] or L[" de depósito"])) or "")
            rec.undercut = true
          end
        elseif dumped and dumped < rec.unit then
          rec.status = L["|cffffb35cOK|r (ignorado un regalo bajo el suelo)"]
        else
          rec.status = "|cff62d58cOK|r"
        end
        if trap and not rec.undercut and rec.unit > trapTop then
          rec.trap = trap
          rec.status = rec.status .. L[" |cffc48cff- ignorada bajada "] .. (trap.level == "trampa" and L["trampa"] or L["sospechosa"]) ..
            (trap.leader and (L[" de "] .. trap.leader) or "") .. L[": no canceles|r"]
        end
      end
      if done < total then
        ns.UI:SetStatus(string.format(L["Revisando tus subastas: %d / %d"], done, total))
      else
        local under = 0
        for _, rec in ipairs(owned) do if rec.undercut and not rec.cancelled then under = under + 1 end end
        ns.UI:SetStatus(string.format(L["Tus subastas revisadas: %d activas, %d superadas."], #owned, under))
        -- sin la pestaña delante, un aviso en el chat (solo si hay algo que hacer)
        if auto and under > 0 then
          ns.Print(string.format(L["Te han rebajado en %d de tus subastas: míralas en 'Mis subastas'."], under))
        end
      end
      ns.UI:RefreshOwned()
    end, { tag = "owned", low = auto })
  end
end)

-- Cancela UNA subasta superada (requiere clic)
function Seller:CancelNextUndercut()
  local busy = self:Busy()
  if busy then ns.Print(busy) return end
  for i, rec in ipairs(self.owned) do
    if rec.undercut and not rec.cancelled then
      self.cancelT = GetTime()
      local ok, err = pcall(C_AuctionHouse.CancelAuction, rec.auctionID)
      if not ok then
        ns.Print(L["El juego no ha dejado cancelar "] .. tostring(rec.link or rec.itemID) .. ": " .. tostring(err))
        return
      end
      rec.cancelled = true
      rec.status = L["cancelada"]
      local lose = (rec.deposit or 0) + (rec.cancelCost or 0)
      ns.Print(L["Cancelada"], rec.link or rec.itemID, L["- te llega por correo; vuelve a publicarla desde 'Vender'."] ..
        (lose > 0 and (L[" Pierdes "] .. ns.Money(lose) .. ((rec.cancelCost or 0) > 0 and
          L[" (depósito + coste de cancelar)."] or L[" de depósito."])) or ""))
      ns.UI:RefreshOwned()
      return
    end
  end
  ns.Print(L["No hay subastas superadas pendientes de cancelar."])
end

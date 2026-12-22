-- DealScout: plan de inversión. Con el oro que tengas, ¿qué es lo mejor que puedes comprar?
-- Reparte el presupuesto entre las oportunidades del último escaneo según la estrategia elegida,
-- sin pasarse de lo que el mercado puede absorber ni concentrarlo todo en un objeto.
local _, ns = ...
local L = ns.L
local Portfolio = ns.Module("Portfolio")

local CONF_LEVEL = { baja = 1, media = 2, alta = 3 }
local CONF_WEIGHT = { baja = 0.55, media = 0.8, alta = 1 }

Portfolio.STRATEGIES = {
  { id = "safe", name = L["Seguras"],
    desc = L["Solo objetos estables (poca volatilidad), que se venden mucho cada día y no están bajando. Menos beneficio, casi sin riesgo."],
    maxPct = 0.88, minROI = 0.10, horizon = 3, cap = 0.20, minConf = 3, maxCV = 0.25, minVel = 5, needVel = true,
    needSale = true, minTrend = -0.05, noGear = true },
  { id = "balanced", name = L["Equilibrada"],
    desc = L["Buen descuento en objetos con precio fiable. Equilibrio entre beneficio y seguridad."],
    maxPct = 0.80, minROI = 0.20, horizon = 7, cap = 0.25, minConf = 2, maxCV = 0.5, minVel = 0.5,
    minTrend = -0.15, noGear = true },
  { id = "aggressive", name = L["Máximo beneficio"],
    desc = L["Los descuentos más grandes, aunque el precio sea menos fiable o se venda despacio. Más beneficio, más riesgo."],
    maxPct = 0.70, minROI = 0.35, horizon = 14, cap = 0.40, minConf = 1, maxCV = 2, minTrend = -1 },
  { id = "fast", name = L["Rápidas"],
    desc = L["Compras que se revenden en un día: objetos con muchísima salida. Oro que vuelve enseguida."],
    maxPct = 0.90, minROI = 0.08, horizon = 1, cap = 0.25, minConf = 2, maxCV = 0.35, minVel = 10, needVel = true,
    needSale = true, minTrend = -0.05, noGear = true },
  { id = "craft", name = L["Fabricar"],
    desc = L["Materiales baratos para tus recetas aprendidas: compras, fabricas y vendes el producto."],
    craft = true, minROI = 0.15, horizon = 7, cap = 0.35 },
}

function Portfolio:Strategy(id)
  for _, st in ipairs(self.STRATEGIES) do if st.id == id then return st end end
  return self.STRATEGIES[1]
end

Portfolio.excluded = {}
Portfolio.strategyId = "safe"

-- Oportunidades guardadas por el último escaneo completo de esta casa de subastas
function Portfolio:Opps()
  local o = ns.realm[ns.IsNeutral() and "oppsNeutral" or "opps"]
  return o and o.list or {}, o and o.t
end

function Portfolio:SetOpps(list)
  ns.realm[ns.IsNeutral() and "oppsNeutral" or "opps"] = { t = time(), list = list }
end

local function RiskLabel(f)
  if f >= 0.75 then return "bajo" elseif f >= 0.5 then return "medio" end
  return "alto"
end

-- Opciones de compra de un objeto: los j niveles de precio más baratos.
-- whole = true: solo niveles ENTEROS (si dejas parte de un nivel, ese resto es tu competencia al
-- mismo precio). Para cada opción se calcula la reventa frente al muro que queda.
local function BuySets(o, maxP, units, sellFn, whole, minROI)
  local sets, cumQ, cumC = {}, 0, 0
  local n = math.floor(#o.l / 2)
  for j = 1, n do
    local p, q = o.l[2 * j - 1], o.l[2 * j]
    if p > maxP then break end
    if cumQ + q > units then
      if whole then break end
      q = units - cumQ -- materiales para fabricar: se puede comprar parte del nivel
      if q <= 0 then break end
    end
    cumQ, cumC = cumQ + q, cumC + p * q
    local wall = (j < n) and o.l[2 * j + 1] or o.w
    local value = sellFn(wall)
    local profit = value * cumQ - cumC
    if cumC > 0 and profit / cumC >= minROI then
      sets[#sets + 1] = { qty = cumQ, cost = cumC, maxP = p, minP = o.l[1], value = value, profit = profit, wall = wall }
    end
    if cumQ >= units then break end
  end
  return sets
end

-- Objetos candidatos con sus opciones de compra según la estrategia
function Portfolio:Candidates(strat)
  local s, cut = ns.settings, ns.Cut()
  local cands = {}
  for _, o in ipairs(self:Opps()) do
    local status = s.avoidLosers and ns.Ledger:Status(o.key)
    if not self.excluded[o.key] and status ~= "pierde" and status ~= "atascado" then
      local st = ns.PriceDB:GetStats(o.key)
      local sets, risk, vel
      if strat.craft then
        local c = o.c
        local out = c and ns.PriceDB:GetStats(tostring(c.out))
        if c and c.be and not (out and ns.PriceDB.Confidence(out) == "baja") then
          local maxP = math.min(c.limit, c.be / (1 + strat.minROI))
          vel = out and out.vel and out.vel * (c.per or 1)
          -- ventas medidas del producto (la mitad: compites con otros); sin medir, para un par de piezas
          local units = vel and math.floor(vel * strat.horizon * 0.5) or math.floor(2 * (c.per or 1) + 0.5)
          risk = out and CONF_WEIGHT[ns.PriceDB.Confidence(out)] or 0.6
          sets = BuySets(o, maxP, units, function() return c.be end, false, strat.minROI)
        end
      elseif st and st.mv then
        local conf = ns.PriceDB.Confidence(st)
        local gear = not o.sp and ns.IsGear(o.id)
        local ok = CONF_LEVEL[conf] >= strat.minConf
          and not (gear and (strat.noGear or not s.includeGear))
          and not (st.cv and st.cv > strat.maxCV)
          and not (strat.maxCV < 0.3 and not st.cv) -- "seguras" necesita al menos 3 días de historial
          and not (st.trend and st.trend < strat.minTrend)
          and not (strat.needVel and (not st.vel or (st.velH or 0) < 4 or st.vel < (strat.minVel or 0)))
          and not (st.vel == 0) -- medido: no se vende
          and not (strat.minVel and st.vel and st.vel < strat.minVel)
          and not (strat.needSale and not st.sp) -- exige precio REAL de venta medido
          and not (st.listings and st.listings < 2)
        if ok then
          local resale = ns.PriceDB.Resale(st, o.tr)
          vel = st.vel
          -- lo que se vende de verdad en el plazo de la estrategia (la mitad: hay más vendedores);
          -- sin ventas medidas todavía, muy poco
          local units = vel and math.floor(vel * strat.horizon * ns.Scanner.DEMAND_SHARE)
            or (gear and 1 or math.max(1, math.floor((st.qty or 0) * ns.Scanner.UNKNOWN_TURNOVER * strat.horizon
              * ns.Scanner.DEMAND_SHARE)))
          risk = CONF_WEIGHT[conf] * (1 - math.min(0.5, st.cv or 0.3)) * (vel and 1 or 0.7)
          -- sin muro (te quedarías con todo lo que hay): solo vale lo vendido de verdad
          local noWall = st.sp or (st.recent and st.recent * 0.9)
          sets = BuySets(o, resale * strat.maxPct, units, function(wall)
            if wall then return math.min(resale, wall - ns.Undercut(wall)) * (1 - cut) end
            return (noWall and math.min(resale, noWall) or resale * 0.8) * (1 - cut)
          end, true, strat.minROI)
        end
      end
      if sets and #sets > 0 then
        local bestROI = 0
        for _, set in ipairs(sets) do bestROI = math.max(bestROI, set.profit / set.cost) end
        cands[#cands + 1] = { key = o.key, o = o, st = st, risk = risk, vel = vel, sets = sets, score = risk * bestROI }
      end
    end
  end
  table.sort(cands, function(x, y) return x.score > y.score end)
  return cands
end

-- Construye el plan para un presupuesto (cobre): los mejores objetos primero (rentabilidad
-- ajustada por riesgo) y, de cada uno, la opción de compra con más beneficio que quepa.
function Portfolio:Build(budget, strategyId)
  strategyId = strategyId or self.strategyId
  self.strategyId = strategyId
  local strat = self:Strategy(strategyId)
  local cap = budget * strat.cap
  local spent, rows = 0, {}
  for _, it in ipairs(self:Candidates(strat)) do
    local room = math.min(cap, budget - spent)
    local pick
    for _, set in ipairs(it.sets) do
      if set.cost <= room and (not pick or set.profit > pick.profit) then pick = set end
    end
    if pick then
      rows[#rows + 1] = { key = it.key, o = it.o, st = it.st, value = pick.value, risk = it.risk, vel = it.vel,
        qty = pick.qty, cost = pick.cost, maxP = pick.maxP, minP = pick.minP, wall = pick.wall }
      spent = spent + pick.cost
    end
  end
  local profit, weightedDays, risky = 0, 0, 0
  for _, r in ipairs(rows) do
    r.profit = r.value * r.qty - r.cost
    r.roi = r.cost > 0 and r.profit / r.cost or 0
    r.days = r.vel and r.vel > 0 and r.qty / r.vel or nil
    r.riskLabel = RiskLabel(r.risk)
    profit = profit + r.profit
    if r.days then weightedDays = weightedDays + r.days * r.cost end
    if r.riskLabel == "alto" then risky = risky + r.cost end
  end
  table.sort(rows, function(a, b) return a.profit > b.profit end)
  local _, oppsTime = self:Opps()
  self.plan = {
    rows = rows, budget = budget, spent = spent, profit = profit, strategy = strat,
    roi = spent > 0 and profit / spent or 0, days = spent > 0 and weightedDays / spent or nil,
    riskyShare = spent > 0 and risky / spent or 0, oppsTime = oppsTime,
  }
  return self.plan
end

function Portfolio:Toggle(key)
  self.excluded[key] = not self.excluded[key] or nil
end

function Portfolio:ResetExclusions()
  wipe(self.excluded)
end

-- Convierte el plan en una cola de compra (cada compra sigue necesitando tu clic)
function Portfolio:Execute()
  local plan = self.plan
  local function Say(msg) ns.Print(msg) ns.UI:SetStatus(msg) end
  if not ns.ahOpen then return Say(L["Abre la casa de subastas para comprar el plan."]) end
  if ns.Scanner.fullScanning or ns.Scanner.quickScanning then
    return Say(L["Espera a que termine el escaneo para comprar el plan."])
  end
  if not plan or not plan.oppsTime then
    return Say(L["No hay datos para el plan: haz un escaneo (completo o rápido) en Chollos."])
  end
  if #plan.rows == 0 then
    return Say(L["Con este presupuesto y esta estrategia no hay compras que merezcan la pena. Prueba otra estrategia."])
  end
  local queue = {}
  for _, r in ipairs(plan.rows) do
    local o = r.o
    queue[#queue + 1] = {
      key = r.key, itemID = o.id, name = o.n, species = o.sp, suffix = o.sf, ilvl = o.il,
      qty = r.qty, best = r.minP, cost = r.cost, mv = r.st and r.st.mv, value = r.value,
      limit = r.maxP, maxQty = r.qty, budget = math.floor(r.cost * 1.03), profit = r.profit,
      realProfit = r.profit, realQty = r.qty, vel = r.vel, conf = r.st and ns.PriceDB.Confidence(r.st),
      source = plan.strategy.name, recipe = o.c and o.c.recipe, crafter = o.c and o.c.crafter,
    }
  end
  ns.Buyer:StartQueue(queue)
end

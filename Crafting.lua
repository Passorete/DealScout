-- DealScout: profesiones, recetas y beneficio de fabricar
-- (ej.: comprar mineral sin fundir más barato de lo que vale la barra fundida)
local _, ns = ...
local L = ns.L
local Crafting = ns.Module("Crafting")

Crafting.DIFF = {
  [0] = L["|cffff8040naranja|r"], [1] = L["|cffffff00amarilla|r"],
  [2] = L["|cff40c040verde|r"], [3] = L["|cff808080gris|r"],
}

function Crafting:OnInit()
  ns.realm.chars = ns.realm.chars or {}
  ns.db.vendor = ns.db.vendor or {}
  self.me = UnitName("player")
  ns.realm.chars[self.me] = ns.realm.chars[self.me] or { profs = {}, recipes = {} }
  self.char = ns.realm.chars[self.me]
  self.readFor = {}
end

------------------------------------------------------------------------
-- Profesiones y niveles
------------------------------------------------------------------------
-- API moderna de recetas (retail) o clásica (GetTradeSkillInfo...)
local function Modern()
  return C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetAllRecipeIDs
    and C_TradeSkillUI.IsTradeSkillReady and true or false
end
Crafting.Modern = Modern

-- Profesiones al estilo clásico: cabeceras "Profesiones"/"Habilidades secundarias" del panel de habilidades
local function LegacyProfessions(old)
  local profs = {}
  if not GetNumSkillLines then return profs end
  local primary = TRADE_SKILLS
  local secondary = SECONDARY_SKILLS and SECONDARY_SKILLS:gsub(":%s*$", "")
  local inProf = false
  for i = 1, GetNumSkillLines() do
    local name, isHeader, _, rank, _, mod, maxRank = GetSkillLineInfo(i)
    if isHeader then
      inProf = name ~= nil and (name == primary or name == secondary)
    elseif inProf and name then
      profs[name] = { lvl = (rank or 0) + (mod or 0), max = maxRank, children = old[name] and old[name].children }
    end
  end
  return profs
end

function Crafting:ReadProfessions()
  if not self.char then return end
  local old = self.char.profs or {}
  local profs = {}
  if GetProfessions then
    local list = { GetProfessions() }
    for i = 1, 5 do
      local idx = list[i]
      if idx then
        local name, icon, lvl, max, _, _, skillLine = GetProfessionInfo(idx)
        if name then
          profs[name] = { icon = icon, lvl = lvl, max = max, line = skillLine,
            children = old[name] and old[name].children }
        end
      end
    end
  else
    profs = LegacyProfessions(old)
  end
  self.char.profs = profs
  self.char.class = select(2, UnitClass("player"))
  ns.UI:RefreshCraft()
end

ns.On("PLAYER_LOGIN", function() Crafting:ReadProfessions() end)
ns.On("SKILL_LINES_CHANGED", function() Crafting:ReadProfessions() end)

------------------------------------------------------------------------
-- Recetas (Blizzard solo las da con la ventana de profesión abierta)
------------------------------------------------------------------------
local function IsOwnTradeSkill()
  if not Modern() then
    if IsTradeSkillLinked and IsTradeSkillLinked() then return false end
    local name = GetTradeSkillLine and GetTradeSkillLine()
    return name ~= nil and name ~= "UNKNOWN"
  end
  local T = C_TradeSkillUI
  if not T.IsTradeSkillReady() then return false end
  if T.IsTradeSkillLinked and T.IsTradeSkillLinked() then return false end
  if T.IsTradeSkillGuild and T.IsTradeSkillGuild() then return false end
  if T.IsNPCCrafting and T.IsNPCCrafting() then return false end
  return true
end

function Crafting:ScheduleRead()
  if self.readPending then return end
  self.readPending = true
  C_Timer.After(1, function()
    self.readPending = false
    self:ReadRecipes()
  end)
end

ns.On("TRADE_SKILL_LIST_UPDATE", function() Crafting:ScheduleRead() end)
ns.On("TRADE_SKILL_UPDATE", function() Crafting:ScheduleRead() end)
ns.On("TRADE_SKILL_SHOW", function() Crafting:ScheduleRead() end)
ns.On("TRADE_SKILL_CLOSE", function() wipe(Crafting.readFor) Crafting.attempts = nil end)
ns.On("NEW_RECIPE_LEARNED", function() wipe(Crafting.readFor) Crafting:ScheduleRead() end)

-- Nombre de la profesión abierta (con alternativas: no todos los clientes dan los mismos datos)
local function OpenProfessionName()
  local T = C_TradeSkillUI
  local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
  local name = base and base.professionName
  if (not name or name == "") and T.GetChildProfessionInfo then
    local ci = T.GetChildProfessionInfo()
    name = ci and (ci.parentProfessionName or ci.professionName)
  end
  if (not name or name == "") and GetTradeSkillLine then name = GetTradeSkillLine() end
  if name == "" or name == "UNKNOWN" then return nil end
  return name
end

function Crafting:ReadRecipes()
  if not IsOwnTradeSkill() then return end
  if not Modern() then return self:ReadRecipesLegacy() end
  local profName = OpenProfessionName()
  if not profName or self.readFor[profName] or self.reading then return end
  local ids = C_TradeSkillUI.GetAllRecipeIDs() or {}
  if #ids == 0 then
    -- Las recetas aún no han llegado: se reintenta con el siguiente aviso del juego.
    -- Si el cliente usa la ventana clásica, se lee por ese otro camino.
    if GetNumTradeSkills and (GetNumTradeSkills() or 0) > 0 then return self:ReadRecipesLegacy() end
    return
  end
  self.reading = true
  -- seguro: si algo fallara a mitad, no bloquear la lectura para siempre
  C_Timer.After(30, function() Crafting.reading = false end)

  self:ReadProfessions()
  local p = self.char.profs[profName]
  if p and C_TradeSkillUI.GetChildProfessionInfos then
    p.children = {}
    for _, c in ipairs(C_TradeSkillUI.GetChildProfessionInfos() or {}) do
      p.children[#p.children + 1] = { name = c.professionName, lvl = c.skillLevel, max = c.maxSkillLevel }
    end
  end

  local recipes = self.char.recipes
  local found, learned, failed = {}, 0, 0
  ns.RunAsync(function()
    for i, id in ipairs(ids) do
      local ok, rec = pcall(Crafting.ReadRecipe, Crafting, id, profName)
      if ok and rec then
        found[id] = rec
        if rec.l then learned = learned + 1 end
      elseif not ok then
        failed = failed + 1
      end
      if i % 40 == 0 then coroutine.yield() end
    end
  end, function()
    Crafting.reading = false
    local n = 0
    for _ in pairs(found) do n = n + 1 end
    if n == 0 then
      -- nada útil por la vía moderna: probar la clásica si existe
      if GetNumTradeSkills and (GetNumTradeSkills() or 0) > 0 then Crafting:ReadRecipesLegacy() end
      return
    end
    for id, r in pairs(recipes) do
      if r.p == profName then recipes[id] = nil end
    end
    for id, r in pairs(found) do recipes[id] = r end
    Crafting.readFor[profName] = true
    ns.Print(string.format(L["%s: %d recetas leídas (%d aprendidas)%s."], profName, n, learned,
      failed > 0 and (", " .. failed .. L[" no se pudieron leer"]) or ""))
    ns.UI:RefreshCraft()
  end)
end

-- Recetas al estilo clásico (WoW Forever / clientes sin C_TradeSkillUI moderno)
local LEGACY_DIFF = { optimal = 0, medium = 1, easy = 2, trivial = 3 }
local function LinkID(link) return link and tonumber(link:match("item:(%d+)")) end

function Crafting:ReadRecipesLegacy()
  local profName, rank, maxRank = GetTradeSkillLine()
  if not profName or profName == "UNKNOWN" or self.readFor[profName] then return end
  local total = GetNumTradeSkills() or 0
  if total == 0 then return end -- aún sin datos: se reintenta con el siguiente aviso del juego
  -- Desplegar todas las categorías para ver todas las recetas
  if ExpandTradeSkillSubClass then pcall(ExpandTradeSkillSubClass, 0) end

  local found, n, incomplete = {}, 0, 0
  for i = 1, GetNumTradeSkills() do
    local name, kind = GetTradeSkillInfo(i)
    if name and kind ~= "header" and kind ~= "subheader" then
      local out = LinkID(GetTradeSkillItemLink(i))
      if out then
        local reagents, ok = {}, true
        for j = 1, GetTradeSkillNumReagents(i) do
          local _, _, count = GetTradeSkillReagentInfo(i, j)
          local rid = LinkID(GetTradeSkillReagentItemLink(i, j))
          if not rid then ok = false incomplete = incomplete + 1 break end -- material aún sin cargar
          reagents[#reagents + 1] = { ids = { rid }, q = count or 1 }
        end
        if ok and #reagents > 0 then
          local minMade, maxMade = GetTradeSkillNumMade(i)
          local rlink = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
          local id = (rlink and tonumber(rlink:match("enchant:(%d+)"))) or ("n:" .. name)
          minMade = minMade or 1
          found[id] = { n = name, o = out, oq = (minMade + (maxMade or minMade)) / 2, r = reagents,
            l = true, d = LEGACY_DIFF[kind], p = profName }
          n = n + 1
        end
      end
    end
  end

  local recipes = self.char.recipes
  -- Si el juego aún no tenía cargados algunos materiales, se guardan las recetas leídas y se vuelve
  -- a intentar en el siguiente aviso (hasta 5 veces) para completar las que faltan.
  self.attempts = self.attempts or {}
  self.attempts[profName] = (self.attempts[profName] or 0) + 1
  if incomplete == 0 or self.attempts[profName] >= 5 then
    for id, r in pairs(recipes) do
      if r.p == profName and not found[id] then recipes[id] = nil end
    end
    self.readFor[profName] = true
  end
  for id, r in pairs(found) do recipes[id] = r end
  -- "Fundición" y similares también cuentan como profesión con nivel
  local p = self.char.profs[profName] or {}
  p.lvl, p.max = rank or p.lvl, maxRank or p.max
  self.char.profs[profName] = p
  if self.readFor[profName] then
    ns.Print(string.format(L["%s (%d/%d): %d recetas leídas."], profName, rank or 0, maxRank or 0, n))
  end
  ns.UI:RefreshCraft()
end

function Crafting:ReadRecipe(id, profName)
  local T = C_TradeSkillUI
  local info = T.GetRecipeInfo(id)
  if not info or info.isRecraft or info.isSalvageRecipe or info.isGatheringRecipe or info.isDummyRecipe then
    return nil
  end
  local sch = T.GetRecipeSchematic(id, false)
  if not sch then return nil end
  local outID = sch.outputItemID
  if not outID and T.GetRecipeOutputItemData then
    local ok, od = pcall(T.GetRecipeOutputItemData, id)
    outID = ok and od and (od.itemID or (od.hyperlink and tonumber(od.hyperlink:match("item:(%d+)")))) or nil
  end
  if not outID then return nil end
  local reagents = {}
  for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
    local required = slot.required
    if required == nil then required = slot.reagentType == Enum.CraftingReagentType.Basic end
    if required then
      local variants = {}
      for _, rg in ipairs(slot.reagents or {}) do
        if rg.itemID then variants[#variants + 1] = rg.itemID end
      end
      if #variants == 0 then return nil end -- usa monedas u otra cosa sin precio
      reagents[#reagents + 1] = { ids = variants, q = slot.quantityRequired or 1 }
    end
  end
  if #reagents == 0 then return nil end
  local sub
  if T.GetProfessionInfoByRecipeID then
    local pi = T.GetProfessionInfoByRecipeID(id)
    sub = pi and pi.professionName
  end
  local qmin = sch.quantityMin or 1
  local qmax = sch.quantityMax or qmin
  return {
    n = info.name, o = outID, oq = (qmin + qmax) / 2, r = reagents,
    l = info.learned and true or false, d = info.relativeDifficulty, p = profName, s = sub,
  }
end

------------------------------------------------------------------------
-- Precios de tienda (al abrir un vendedor se apuntan sus precios)
------------------------------------------------------------------------
ns.On("MERCHANT_SHOW", function()
  for i = 1, GetMerchantNumItems() do
    local id = GetMerchantItemID(i)
    local price, stack, avail, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
      local info = C_MerchantFrame.GetItemInfo(i)
      if info then price, stack, avail, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
    elseif GetMerchantItemInfo then
      local _
      _, _, price, stack, avail, _, _, extended = GetMerchantItemInfo(i)
    end
    if id and price and price > 0 and not extended and avail == -1 then
      ns.db.vendor[id] = math.floor(price / math.max(1, stack or 1))
    end
  end
end)

------------------------------------------------------------------------
-- Cálculo de beneficio
------------------------------------------------------------------------
-- mode = "now" (mínimo del último escaneo) o "market" (valor de mercado)
function Crafting:UnitCost(itemID, mode)
  local mv, _, min = ns.PriceDB:GetMarketValue(tostring(itemID))
  local ah = mv
  if mode == "now" and min then ah = min end
  local vendor = ns.db.vendor[itemID]
  if vendor and (not ah or vendor <= ah) then return vendor, "tienda" end
  return ah, "subasta"
end

function Crafting:SlotCost(slot, mode)
  local best, bestID, src
  for _, id in ipairs(slot.ids) do
    local c, s = self:UnitCost(id, mode)
    if c and (not best or c < best) then best, bestID, src = c, id, s end
  end
  return best, bestID, src
end

-- sellCap (opcional): precio máximo al que podrías vender HOY el producto (muro de su mercado)
function Crafting:Evaluate(r, mode, sellCap, todayRef)
  local st = ns.PriceDB:GetStats(tostring(r.o))
  if not st or not st.mv then return nil end
  -- Precio prudente del producto: precio real de venta, tendencia, nivel de hoy...
  local mvOut = ns.PriceDB.Resale(st, todayRef) or st.mv
  if sellCap and sellCap < mvOut then mvOut = sellCap end
  local days = st.days
  local value = mvOut * r.oq * (1 - ns.Cut())
  local cost, costs = 0, {}
  for i, slot in ipairs(r.r) do
    local c, id, src = self:SlotCost(slot, mode)
    if not c then return nil end
    costs[i] = { unit = c, id = id, src = src, q = slot.q, total = c * slot.q }
    cost = cost + c * slot.q
  end
  return {
    value = value, cost = cost, profit = value - cost, days = days, mvOut = mvOut,
    margin = cost > 0 and (value - cost) / cost or 0, costs = costs,
    conf = ns.PriceDB.Confidence(st), outVel = st.vel,
  }
end

-- Precio máximo de cada material para que fabricar siga dando margen.
-- Lo usa el escaneo completo para detectar chollos de "fabricar".
-- data (opcional): resultados del escaneo completo, para mirar cómo está HOY el mercado del producto
function Crafting:GetCraftLimits(data)
  local limits, s = {}, ns.settings
  local outCache = {}
  local function OutToday(outKey)
    local c = outCache[outKey]
    if c == nil then
      c = false
      local agg = data and data[outKey]
      if agg and agg.list and #agg.list > 0 then
        table.sort(agg.list, function(x, y) return x.p < y.p end)
        -- Muro del producto: precio donde se acumula el 5% de lo que hay a la venta
        -- (un "regalo" suelto de 1 unidad no cuenta: se lo lleva el primer revendedor)
        local total, cum, wall = 0, 0, nil
        for _, x in ipairs(agg.list) do total = total + x.q end
        for _, x in ipairs(agg.list) do
          cum = cum + x.q
          if cum >= total * 0.05 then wall = x.p break end
        end
        c = { cap = (wall or agg.list[1].p) - ns.Undercut(wall or agg.list[1].p), ref = ns.PriceDB.LevelReference(agg.list) }
      end
      outCache[outKey] = c
    end
    return c or nil
  end
  -- El producto pasa el mismo filtro que los chollos: fabricar lo que nadie compra no da oro, por baratos que estén los
  -- materiales. Devuelve si pasa y, si es equipo, la pieza igual o mejor más barata (a la que habría que rebajar)
  local function Passes(outID)
    local key = tostring(outID)
    local st = ns.PriceDB:GetStats(key)
    if not st then return false end
    if ns.IsGear(outID) then return ns.Gear:ForPlan(data and data[key] or { itemID = outID }, st, s) end
    return not ns.Scanner:Junk(outID, st, s)
  end
  for charName, ch in pairs(ns.realm.chars or {}) do
    for id, r in pairs(ch.recipes or {}) do
      local ok, rival
      if r.l then ok, rival = Passes(r.o) end
      if ok then
        local today = OutToday(tostring(r.o))
        local cap = today and today.cap
        if rival then cap = math.min(cap or rival.p, rival.p - ns.Undercut(rival.p)) end
        local ev = self:Evaluate(r, "market", cap, today and today.ref)
        local outStatus = s.avoidLosers and ns.Ledger:Status(tostring(r.o))
        -- solo productos con precio fiable y con los que no has perdido oro
        if ev and ev.days >= s.minDays and ev.conf ~= "baja"
          and outStatus ~= "pierde" and outStatus ~= "atascado" then
          for i, slot in ipairs(r.r) do
            local be = (ev.value - (ev.cost - ev.costs[i].total)) / slot.q
            if be > 0 then
              for _, rid in ipairs(slot.ids) do
                if not ns.db.vendor[rid] then
                  local key = tostring(rid)
                  local cur = limits[key]
                  if not cur or be > cur.be then
                    limits[key] = { be = be, limit = be * (1 - s.craftMargin), recipe = r.n,
                      recipeID = id, crafter = charName, out = r.o, per = r.oq > 0 and slot.q / r.oq or 1 }
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  return limits
end

-- Igual que Evaluate pero nunca descarta la receta: usa lo que se sepa y dice qué precio falta.
-- El producto vale lo que saques en la subasta (prudente, tras comisión) o lo que pague un NPC.
function Crafting:Explain(r, mode)
  local st = ns.PriceDB:GetStats(tostring(r.o))
  local unitOut, outSrc
  if st and st.mv then
    unitOut, outSrc = (ns.PriceDB.Resale(st) or st.mv) * (1 - ns.Cut()), "subasta"
  end
  local vp = ns.VendorPrice(r.o)
  if vp and (not unitOut or vp > unitOut) then unitOut, outSrc = vp, "NPC" end
  local cost, costs, missing = 0, {}, {}
  for i, slot in ipairs(r.r) do
    local c, id, src = self:SlotCost(slot, mode)
    if c then
      costs[i] = { unit = c, id = id, src = src, q = slot.q, total = c * slot.q }
      cost = cost + c * slot.q
    else
      costs[i] = { id = slot.ids[1], q = slot.q, src = "?" }
      missing[#missing + 1] = slot.ids[1]
    end
  end
  local value = unitOut and unitOut * r.oq or nil
  local complete = value ~= nil and #missing == 0
  return {
    value = value, cost = cost, costs = costs, missing = missing, complete = complete, outSrc = outSrc,
    noProduct = value == nil, profit = complete and (value - cost) or nil,
    margin = (complete and cost > 0) and (value - cost) / cost or nil,
    mvOut = unitOut and (outSrc == "subasta" and unitOut / (1 - ns.Cut()) or unitOut) or nil,
    days = st and st.days or 0, conf = st and ns.PriceDB.Confidence(st) or "baja", outVel = st and st.vel,
  }
end

-- Filas para la pestaña Profesiones
-- includeIncomplete: también las recetas a las que les falta algún precio (para la pestaña)
function Crafting:BuildRows(mode, onlyLearned, includeIncomplete)
  local rows, seen = {}, {}
  local order = { self.me }
  for name in pairs(ns.realm.chars or {}) do if name ~= self.me then order[#order + 1] = name end end
  for _, charName in ipairs(order) do
    local ch = ns.realm.chars[charName]
    for id, r in pairs(ch and ch.recipes or {}) do
      if not seen[id] and (r.l or not onlyLearned) then
        local ev
        if includeIncomplete then ev = self:Explain(r, mode) else ev = self:Evaluate(r, mode) end
        if ev and (ev.complete ~= false or includeIncomplete) then
          seen[id] = true
          rows[#rows + 1] = { id = id, r = r, char = charName, ev = ev }
        end
      end
    end
  end
  -- primero las que tienen todos los precios (por beneficio), luego las que les falta algo
  table.sort(rows, function(a, b)
    local pa, pb = a.ev.profit, b.ev.profit
    if pa and pb then return pa > pb end
    if pa or pb then return pa ~= nil end
    return (a.r.n or "") < (b.r.n or "")
  end)
  return rows
end

local function Owned(itemID)
  return C_Item.GetItemCount(itemID, true, false, true, true) or 0
end

-- Crea "chollos" de compra con los materiales que faltan para fabricar n veces
function Crafting:BuyMaterials(row, n)
  local ev = self:Evaluate(row.r, "market")
  if not ev then ns.Print(L["Faltan precios para esta receta. Haz un escaneo completo."]) return end
  local added = 0
  for i, slot in ipairs(row.r.r) do
    local unit, id, src = self:SlotCost(slot, "now")
    local need = n * slot.q - Owned(id)
    if need > 0 then
      if src == "tienda" then
        ns.Print(L["Compra"], need, "x", ns.ItemName(id), L["en la tienda:"], ns.Money(unit), "/u")
      else
        local be = (ev.value - (ev.cost - ev.costs[i].total)) / slot.q
        local deal = {
          key = tostring(id), itemID = id, name = C_Item.GetItemNameByID(id),
          qty = need, maxQty = need, best = unit, cost = unit * need,
          mv = be, value = be, limit = math.floor(be), profit = (be - unit) * need,
          days = ev.days, source = "receta", recipe = row.r.n, crafter = row.char,
        }
        table.insert(ns.Scanner.deals, 1, deal)
        added = added + 1
      end
    end
  end
  if added > 0 then
    ns.Print(L["Materiales añadidos a Chollos (precio máximo = punto en el que dejas de ganar)."])
    ns.UI:ShowTab("deals")
  else
    ns.Print(L["Ya tienes todos los materiales que se compran en subasta."])
  end
end

function Crafting:MaxCraftable(r)
  local max = math.huge
  for _, slot in ipairs(r.r) do
    local have = 0
    for _, id in ipairs(slot.ids) do have = have + Owned(id) end
    max = math.min(max, math.floor(have / slot.q))
  end
  return max == math.huge and 0 or max
end

-- Fabrica (requiere clic y la ventana de la profesión abierta)
function Crafting:Craft(row, n)
  if row.char ~= self.me then ns.Print(L["Esta receta la tiene"], row.char, L["- entra con ese personaje."]) return end
  if not IsOwnTradeSkill() then ns.Print(L["Abre la ventana de"], row.r.p, L["para fabricar."]) return end
  local max = self:MaxCraftable(row.r)
  n = math.min(n, max)
  if n <= 0 then ns.Print(L["No tienes materiales suficientes."]) return end
  if Modern() then
    C_TradeSkillUI.CraftRecipe(row.id, n)
  else
    if GetTradeSkillLine() ~= row.r.p then ns.Print(L["Abre la ventana de"], row.r.p, L["para fabricar."]) return end
    local index
    for i = 1, GetNumTradeSkills() do
      if GetTradeSkillInfo(i) == row.r.n then index = i break end
    end
    if not index then ns.Print(L["No encuentro la receta en la ventana (¿filtros activos?)."]) return end
    DoTradeSkill(index, n)
  end
  ns.Print(L["Fabricando"], n, "x", row.r.n)
end

-- Diagnóstico: /dealscout recetas
function Crafting:Diagnose()
  ns.Print(L["Recetas - modo de lectura: "] .. (Modern() and L["moderno"] or L["clásico"]) ..
    (IsOwnTradeSkill() and L[" (ventana de profesión abierta)"] or L[" (ventana de profesión cerrada)"]))
  local any = false
  for name, ch in pairs(ns.realm.chars or {}) do
    local per = {}
    for _, r in pairs(ch.recipes or {}) do
      local k = r.p or "?"
      per[k] = per[k] or { n = 0, l = 0, ok = 0, noProd = 0, noMat = 0 }
      local t = per[k]
      t.n = t.n + 1
      if r.l then t.l = t.l + 1 end
      local ev = self:Explain(r, "now")
      if ev.complete then t.ok = t.ok + 1 elseif ev.noProduct then t.noProd = t.noProd + 1 else t.noMat = t.noMat + 1 end
    end
    for prof, t in pairs(per) do
      any = true
      ns.Print(string.format(L["  %s - %s: %d recetas (%d aprendidas), %d con todos los precios, %d sin precio del"] ..
        L[" producto, %d sin precio de algún material"], name, prof, t.n, t.l, t.ok, t.noProd, t.noMat))
    end
  end
  if not any then ns.Print(L["  No hay recetas guardadas: abre la ventana de cada profesión con cada personaje."]) end
end

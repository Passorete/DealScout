-- DealScout: compra de chollos (cada compra requiere un clic tuyo, como exige Blizzard)
local _, ns = ...
local L = ns.L
local Buyer = ns.Module("Buyer")

-- Estados: idle, searching, ready, none, pricing, confirm, buying, done
Buyer.state = "idle"
Buyer.pendingItems = {}
Buyer.lateItems = {}  -- compras nuestras sin confirmar a tiempo: si la confirmación llega tarde, se apuntan igual
Buyer.foreign = {}    -- compras hechas desde la ventana de Blizzard u otro addon, a la espera de confirmación

function Buyer:Select(deal)
  -- había un precio pedido o sin confirmar de otro material: se anula antes de buscar este
  if self.state == "pricing" or self.state == "confirm" then pcall(C_AuctionHouse.CancelCommoditiesPurchase) end
  self.deal = deal
  self.plan = nil
  self.noAnswer = nil
  self.state = "searching"
  ns.UI:RefreshBuyPanel()
  ns.Scanner:FindAuctions(deal, function(results, isCommodity, itemKey, err)
    if self.deal ~= deal then return end -- el usuario seleccionó otra cosa
    self.noAnswer = err ~= nil or nil -- sin respuesta no es "ya no quedan"
    self:BuildPlan(results, isCommodity, itemKey)
  end)
end

-- Cerraste la casa mientras buscaba: esa búsqueda se perdió, se repite al volver
ns.On("AUCTION_HOUSE_SHOW", function()
  if Buyer.state == "searching" and Buyer.deal then Buyer:Select(Buyer.deal) end
end)

function Buyer:Budget()
  local s = ns.settings
  local budget = (s.maxBuyPrice and s.maxBuyPrice > 0) and s.maxBuyPrice or math.huge
  if self.deal and self.deal.budget then budget = math.min(budget, self.deal.budget) end
  return math.min(budget, GetMoney())
end

------------------------------------------------------------------------
-- Cola de compra (plan de inversión): al terminar un objeto pasa al siguiente
------------------------------------------------------------------------
function Buyer:StartQueue(list)
  self.queue, self.queuePos, self.queueTotal = list, 0, #list
  for i = #list, 1, -1 do table.insert(ns.Scanner.deals, 1, list[i]) end
  ns.UI:ShowTab("deals")
  local msg = string.format(L["Plan en marcha: %d objetos. Pulsa COMPRAR (y CONFIRMAR en materiales) en cada uno;"] ..
    L[" Blizzard exige un clic por compra. Pasa solo al siguiente."], #list)
  ns.Print(msg)
  ns.UI:SetStatus(msg)
  ns.UI:FlashBuy(true)
  self:NextInQueue()
end

function Buyer:NextInQueue()
  if not self.queue then return end
  self.queuePos = self.queuePos + 1
  local deal = self.queue[self.queuePos]
  if not deal then
    ns.Print(L["|cff62d58cPlan de inversión completado.|r"])
    self.queue = nil
    ns.UI:RefreshBuyPanel()
    return
  end
  ns.UI:SelectDeal(deal)
  self:Select(deal)
end

function Buyer:QueueInfo()
  if self.queue then return self.queuePos, self.queueTotal end
end

function Buyer:AfterItemDone()
  if self.queue and (self.state == "done" or self.state == "none") then
    C_Timer.After(0.6, function()
      if Buyer.queue and (Buyer.state == "done" or Buyer.state == "none") then Buyer:NextInQueue() end
    end)
  end
end

function Buyer:CancelQueue()
  self.queue = nil
  ns.UI:RefreshBuyPanel()
end

function Buyer:BuildPlan(results, isCommodity, itemKey)
  local deal = self.deal
  if not results or #results == 0 then
    self.state = "none"
    ns.UI:RefreshBuyPanel()
    self:AfterItemDone()
    return
  end
  deal.itemKey = itemKey
  local budget = self:Budget()
  local plan = { isCommodity = isCommodity, itemID = itemKey.itemID, auctions = {}, qty = 0, total = 0 }
  for _, r in ipairs(results) do
    if r.unit > deal.limit then break end
    if deal.maxQty and plan.qty >= deal.maxQty then break end
    if isCommodity then
      local avail = r.qty - (r.ownQty or 0)
      local afford = math.floor((budget - plan.total) / r.unit)
      local take = math.min(avail, afford, (deal.maxQty or math.huge) - plan.qty)
      if take <= 0 then
        if afford <= 0 then break end
      else
        plan.qty = plan.qty + take
        plan.total = plan.total + take * r.unit
      end
    elseif not r.own and r.qty > 1 and ns.Scanner:ItemBuyMode() == "one" then
      -- Fila de subastas sueltas (WoW Forever): se compran de una en una, las que quepan
      local afford = math.floor((budget - plan.total) / r.unit)
      local take = math.min(r.qty, afford, (deal.maxQty or math.huge) - plan.qty)
      if take > 0 then
        local a = {}
        for k, v in pairs(r) do a[k] = v end
        a.qty, a.total, a.oneByOne = take, take * r.unit, true
        plan.auctions[#plan.auctions + 1] = a
        plan.qty = plan.qty + take
        plan.total = plan.total + a.total
      end
    elseif not r.own and plan.total + r.total <= budget then
      plan.auctions[#plan.auctions + 1] = r
      plan.qty = plan.qty + r.qty
      plan.total = plan.total + r.total
    end
  end
  plan.profit = deal.value and (deal.value * plan.qty - plan.total) or nil
  self.plan = plan
  self.state = plan.qty > 0 and "ready" or "none"
  ns.UI:RefreshBuyPanel()
  if self.state == "none" then self:AfterItemDone() end
end

-- Llamado desde el OnClick del botón (evento de hardware: Blizzard exige un clic por compra)
local function Say(msg)
  ns.Print(msg)
  ns.UI:SetStatus(msg)
end

-- Si el servidor no contesta en unos segundos, se vuelve a dejar listo para pulsar de nuevo
function Buyer:Timeout(state, secs, onTimeout)
  local token = {}
  self.waitToken = token
  C_Timer.After(secs, function()
    if Buyer.waitToken == token and Buyer.state == state then onTimeout() end
  end)
end

function Buyer:OnBuyClick()
  local plan, deal = self.plan, self.deal
  if not plan or not deal then return end
  ns.Log("compra", string.format(L["Clic COMPRAR (%s): %s x%s, total %s, límite/u %s, %s"], tostring(self.state),
    tostring(ns.ItemName(deal.itemID, deal.name)), tostring(plan.qty), ns.Money(plan.total), ns.Money(deal.limit),
    plan.isCommodity and "material" or (L["objeto, "] .. #(plan.auctions or {}) .. L[" subastas"])))
  if not ns.ahOpen then return Say(L["Abre la casa de subastas para comprar."]) end
  -- Justo después de una búsqueda el servidor puede ignorar la compra: mejor avisar que perderla
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    ns.Track("Buy", "throttled", deal, plan)
    return Say(L["El servidor aún está respondiendo a la búsqueda anterior: vuelve a pulsar en un segundo."])
  end

  if self.state == "ready" then
    if plan.isCommodity then
      local ok, err = pcall(C_AuctionHouse.StartCommoditiesPurchase, plan.itemID, plan.qty)
      if not ok then
        self.lastError = tostring(err)
        ns.Track("Buy", "api_fail", deal, plan)
        return Say(L["El juego no dejó iniciar la compra: "] .. tostring(err))
      end
      self.state = "pricing"
      self:Timeout("pricing", 6, function()
        Buyer.state = "ready"
        ns.Track("Buy", "timeout_price", deal, plan)
        Say(L["El servidor no respondió con el precio final: vuelve a pulsar COMPRAR."])
        ns.UI:RefreshBuyPanel()
      end)
    else
      local a = plan.auctions[1]
      if not a then self.state = "done" ns.UI:RefreshBuyPanel() return end
      -- de una en una: se paga el precio de UNA unidad
      local amount = a.oneByOne and a.unit or (a.bid or a.total)
      Buyer.ownBid = true
      local ok, err = pcall(C_AuctionHouse.PlaceBid, a.auctionID, amount)
      Buyer.ownBid = false
      if not ok then
        self.lastError = tostring(err)
        ns.Track("Buy", "api_fail", deal, plan, a.qty, a.total)
        return Say(L["El juego no dejó comprar: "] .. tostring(err))
      end
      -- No se da por comprado hasta que el servidor lo confirme
      self.lateItems[a.auctionID] = nil
      self.pendingItems[a.auctionID] = { deal = deal, qty = a.oneByOne and 1 or a.qty,
        total = a.oneByOne and a.unit or a.total, auction = a, single = a.oneByOne }
      self.state = "buying"
      self:Timeout("buying", 6, function()
        if Buyer.pendingItems[a.auctionID] then
          local late = Buyer.pendingItems[a.auctionID]
          late.lateT = GetTime()
          Buyer.lateItems[a.auctionID] = late
          Buyer.pendingItems[a.auctionID] = nil
          Buyer.state = "ready"
          ns.Track("Buy", "timeout_item", deal, plan, a.qty, a.total)
          Say(L["La compra no se confirmó (puede que ya se haya vendido): vuelve a pulsar o elige otro."])
          Buyer:Select(Buyer.deal)
        end
      end)
    end
  elseif self.state == "confirm" then
    Buyer.ownConfirm = true
    local ok, err = pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, plan.itemID, plan.qty)
    Buyer.ownConfirm = false
    if not ok then
      self.lastError = tostring(err)
      ns.Track("Buy", "api_fail", deal, plan)
      return Say(L["El juego no dejó confirmar la compra: "] .. tostring(err))
    end
    -- se apunta aparte: si eliges otro objeto antes de que conteste el servidor, la compra se registra igual
    self.pendingCommodity = { deal = deal, plan = plan, qty = plan.qty, total = plan.total, t = GetTime() }
    self.state = "buying"
    self:Timeout("buying", 10, function()
      ns.Track("Buy", "timeout_confirm", deal, plan)
      Say(L["No llegó la confirmación de la compra: compruebo otra vez el precio."])
      Buyer:Select(Buyer.deal)
    end)
  end
  ns.UI:RefreshBuyPanel()
end

------------------------------------------------------------------------
-- Compras desde la ventana de Blizzard u otro addon: se apuntan en el momento, sin esperar a la factura
-- del correo (que después confirma la cantidad y el precio)
------------------------------------------------------------------------
local FOREIGN_WAIT = 120

function Buyer:NoteForeignBid(auctionID, amount)
  if not auctionID or type(amount) ~= "number" then return end
  local a = ns.Scanner.itemAuctions[auctionID]
  local link, itemID, buyout, qty = a and a.link, nil, a and a.raw, a and a.qty or 1
  if not (link and buyout) and C_AuctionHouse.GetAuctionInfoByID then
    local ok, r = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
    if ok and type(r) == "table" then
      link, buyout, qty = link or r.itemLink, buyout or r.buyoutAmount, a and qty or r.quantity or 1
      itemID = r.itemKey and r.itemKey.itemID
    end
  end
  if not link or not buyout then return end -- lo apuntará la factura
  local key, id, species, suffix = ns.KeyFromLink(link)
  if not key then return end
  if ns.Scanner:ItemBuyMode() == "one" then qty = 1 end
  if amount < buyout then return end -- una puja, no una compra
  self.foreign[auctionID] = { t = GetTime(), qty = math.max(1, qty), total = amount, link = link,
    deal = { key = key, itemID = id or itemID, species = species, suffix = suffix, name = ns.LinkName(link), via = "manual" } }
end

if C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase and hooksecurefunc then
  pcall(hooksecurefunc, C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty)
    if Buyer.ownConfirm then return end
    local p = Buyer.lastPrice
    Buyer.foreignCommodity = nil
    if not p or GetTime() - p.t > FOREIGN_WAIT or not itemID or not qty or qty <= 0 then return end
    Buyer.foreignCommodity = { t = GetTime(), qty = qty, total = p.total,
      deal = { key = tostring(itemID), itemID = itemID, name = ns.KnownName(itemID), via = "manual" } }
  end)
end

local function BookForeign(p)
  if not p or GetTime() - p.t > FOREIGN_WAIT then return end
  ns.Ledger:AddBuy(p.deal, p.qty, p.total, p.link)
  ns.Log("compra", string.format(L["Compra desde Blizzard apuntada: %d x %s por %s"], p.qty,
    tostring(ns.ItemName(p.deal.itemID, p.deal.name)), ns.Money(p.total)))
end

ns.On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
  Buyer.lastPrice = { total = totalPrice, t = GetTime() }
  ns.Log("compra", L["Precio del servidor:"], ns.Money(unitPrice), L["/u, total"], ns.Money(totalPrice), L["- estado"], tostring(Buyer.state))
  if Buyer.state ~= "pricing" or not Buyer.plan then return end
  local plan = Buyer.plan
  -- El servidor cobra las unidades más baratas que QUEDAN: si alguien se llevó las baratas, el total
  -- sube aunque la media siga por debajo del límite. Solo se acepta hasta un 2% de desvío.
  local maxTotal = plan.total * 1.02 + 100
  if unitPrice <= Buyer.deal.limit and totalPrice <= maxTotal and totalPrice <= Buyer:Budget() then
    plan.total = totalPrice
    Buyer.state = "confirm"
    Buyer.waitToken = nil
    ns.UI:SetStatus(L["Precio final: "] .. ns.Money(totalPrice) .. L[". Pulsa CONFIRMAR para comprar."])
  else
    pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    ns.Track("Buy", "price_up", Buyer.deal, plan, plan.qty, totalPrice)
    local why = (totalPrice > Buyer:Budget()) and L["no te llega el oro o supera tu presupuesto"] or L["el precio ha subido"]
    Say(string.format(L["Compra cancelada: %s (%s en vez de %s). Vuelvo a buscar."], why,
      ns.Money(totalPrice), ns.Money(plan.total)))
    Buyer:Select(Buyer.deal)
    return
  end
  ns.UI:RefreshBuyPanel()
end)

ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
  if Buyer.state == "pricing" then
    ns.Track("Buy", "unavailable", Buyer.deal, Buyer.plan)
    Say(L["Ya no quedan unidades a ese precio."])
    Buyer.state = "none"
    ns.UI:RefreshBuyPanel()
    Buyer:AfterItemDone()
  end
end)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = Buyer.pendingCommodity
  local foreign = Buyer.foreignCommodity
  Buyer.pendingCommodity, Buyer.foreignCommodity = nil, nil
  if not p then return BookForeign(foreign) end
  if GetTime() - p.t > 180 then return end
  local deal, plan = p.deal, p.plan
  ns.Ledger:AddBuy(deal, p.qty, p.total)
  ns.Track("Buy", "ok", deal, plan, p.qty, p.total)
  ns.Print(L["|cff62d58cComprado|r"], p.qty, "x", ns.ItemName(deal.itemID, deal.name), L["por"], ns.Money(p.total))
  ns.Scanner:RemoveDeal(deal)
  -- sigue siendo el objeto elegido: pasa al siguiente del plan (si has elegido otro, no se toca)
  if Buyer.deal == deal then
    Buyer.state, Buyer.waitToken = "done", nil
    Buyer.plan = nil
  end
  ns.UI:RefreshDeals()
  ns.UI:RefreshBuyPanel()
  if Buyer.deal == deal then Buyer:AfterItemDone() end
end)

ns.On("COMMODITY_PURCHASE_FAILED", function()
  ns.Log("compra", L["Servidor: COMMODITY_PURCHASE_FAILED - estado"], tostring(Buyer.state))
  Buyer.pendingCommodity, Buyer.foreignCommodity = nil, nil
  if Buyer.state == "buying" or Buyer.state == "pricing" then
    Buyer.waitToken = nil
    ns.Track("Buy", "failed", Buyer.deal, Buyer.plan)
    Say(L["|cffff7d6eLa compra ha fallado|r (¿alguien se adelantó o falta oro?). Vuelvo a buscar."])
    Buyer:Select(Buyer.deal)
  end
end)

-- Compra de un objeto (no material) confirmada por el servidor
local function ItemBought(auctionID)
  ns.Log("compra", L["Servidor confirma subasta"], tostring(auctionID), Buyer.pendingItems[auctionID] and L["(nuestra)"] or L["(ajena)"])
  local p = Buyer.pendingItems[auctionID]
  if not p then
    local late, foreign = Buyer.lateItems[auctionID], Buyer.foreign[auctionID]
    Buyer.lateItems[auctionID], Buyer.foreign[auctionID] = nil, nil
    if late and GetTime() - late.lateT < 180 then
      ns.Ledger:AddBuy(late.deal, late.qty, late.total, late.auction.link)
      ns.Print(L["|cff62d58cComprado|r"], ns.ItemName(late.deal.itemID, late.deal.name), L["por"], ns.Money(late.total))
      if late.deal.maxQty then late.deal.maxQty = math.max(0, late.deal.maxQty - late.qty) end
      if Buyer.deal == late.deal and (Buyer.state == "ready" or Buyer.state == "none") then Buyer:Select(late.deal) end
    else
      BookForeign(foreign)
    end
    return
  end
  Buyer.pendingItems[auctionID] = nil
  Buyer.waitToken = nil
  ns.Ledger:AddBuy(p.deal, p.qty, p.total, p.auction.link)
  ns.Track("Buy", "ok", p.deal, Buyer.plan, p.qty, p.total)
  ns.Print(L["|cff62d58cComprado|r"], ns.ItemName(p.deal.itemID, p.deal.name), L["por"], ns.Money(p.total))
  local plan = Buyer.plan
  if p.single and p.deal.maxQty then p.deal.maxQty = math.max(0, p.deal.maxQty - 1) end
  if Buyer.deal == p.deal and plan and p.single then
    -- Se ha llevado 1 unidad; esa subasta ya no existe: se vuelve a buscar para seguir con la siguiente
    plan.qty, plan.total = plan.qty - 1, plan.total - p.total
    if plan.qty > 0 and (not p.deal.maxQty or p.deal.maxQty > 0) then
      Buyer:Select(p.deal)
    else
      Buyer.state = "done"
      ns.Scanner:RemoveDeal(p.deal)
      ns.UI:RefreshDeals()
      Buyer:AfterItemDone()
    end
  elseif Buyer.deal == p.deal and plan then
    for i, a in ipairs(plan.auctions) do
      if a.auctionID == auctionID then table.remove(plan.auctions, i) break end
    end
    plan.qty, plan.total = plan.qty - p.qty, plan.total - p.total
    if #plan.auctions > 0 then
      Buyer.state = "ready"
    else
      Buyer.state = "done"
      ns.Scanner:RemoveDeal(p.deal)
      ns.UI:RefreshDeals()
      Buyer:AfterItemDone()
    end
  end
  ns.UI:RefreshBuyPanel()
end
ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(id)
  ns.Log("compra", L["Evento PURCHASE_COMPLETED"], tostring(id))
  ItemBought(id)
end)
ns.On("BID_ADDED", function(id) -- pujar el precio de compra inmediata = comprarlo
  ns.Log("compra", L["Evento BID_ADDED"], tostring(id))
  ItemBought(id)
end)

-- Errores de la casa de subastas (oro insuficiente, ya vendido...): se muestran y se reintenta
ns.On("AUCTION_HOUSE_SHOW_ERROR", function(code)
  ns.Log("subasta", L["Error de la casa de subastas, código"], tostring(code), L["- compra en estado"], tostring(Buyer.state))
  if Buyer.state ~= "pricing" and Buyer.state ~= "buying" and Buyer.state ~= "confirm" then return end
  local name = tostring(code)
  if Enum.AuctionHouseError then
    for k, v in pairs(Enum.AuctionHouseError) do if v == code then name = k break end end
  end
  local friendly = {
    NotEnoughMoney = L["no tienes oro suficiente"], ItemNotFound = L["ya no está a la venta (alguien se adelantó)"],
    HigherBid = L["hay una puja mayor"], DatabaseError = L["error del servidor, prueba otra vez"],
  }
  Buyer.lastError = name
  ns.Track("Buy", "ah:" .. tostring(name), Buyer.deal, Buyer.plan)
  Buyer.waitToken = nil
  Buyer.pendingCommodity = nil
  wipe(Buyer.pendingItems)
  Say(L["La casa de subastas rechazó la compra: "] .. (friendly[name] or name) .. ".")
  Buyer:Select(Buyer.deal)
end)

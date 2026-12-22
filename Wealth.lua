-- DealScout: patrimonio (oro de todos tus personajes + objetos + subastas) e historial diario
local _, ns = ...
local Wealth = ns.Module("Wealth")

local KEEP_DAYS = 90

function Wealth:OnInit()
  ns.realm.worth = ns.realm.worth or {}
  ns.realm.chars = ns.realm.chars or {}
  self.me = UnitName("player")
  ns.realm.chars[self.me] = ns.realm.chars[self.me] or { profs = {}, recipes = {} }
end

local function Me()
  return ns.realm and ns.realm.chars and ns.realm.chars[Wealth.me]
end

-- Valor de un objeto: lo que sacarías vendiéndolo (subasta prudente tras comisión o vendedor NPC)
function Wealth:ItemValue(itemID, link, bound)
  local unit = ns.VendorPrice(itemID) or 0
  if not bound then
    local key = ns.KeyFor(itemID, link)
    local st = ns.PriceDB:GetStats(key)
    if st and st.mv then
      local resale = ns.PriceDB.Resale(st) or st.mv
      unit = math.max(unit, resale * (1 - ns.settings.ahCut))
    end
  end
  return unit
end

-- Valor de todo lo que llevas en las bolsas
function Wealth:BagValue()
  local total = 0
  if not C_Container then return 0 end
  local lastBag = ns.LastBag()
  for bag = 0, lastBag do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        total = total + self:ItemValue(info.itemID, info.hyperlink, info.isBound) * (info.stackCount or 1)
      end
    end
  end
  return math.floor(total)
end

function Wealth:Update()
  local ch = Me()
  if not ch then return end
  local money, bags = GetMoney(), self:BagValue()
  -- Al salir del juego el cliente puede dar 0 de oro y bolsas vacías: no pisar lo bueno con eso
  if self.loggingOut and (money or 0) == 0 and (bags or 0) == 0 and ((ch.money or 0) > 0 or (ch.bags or 0) > 0) then
    return
  end
  ch.money = money
  ch.bags = bags
  ch.updated = time()
  if not self.sessionStart then
    self.sessionStart, self.sessionT = ch.money + ch.bags + (ch.auctions or 0), time()
  end
end

-- Subastas activas (cuando el juego te las enseña al abrir "Subastas" o "Revisar mis subastas")
ns.On("OWNED_AUCTIONS_UPDATED", function()
  local ch = Me()
  if not ch or not C_AuctionHouse.GetNumOwnedAuctions then return end
  local total, cut = 0, ns.Cut()
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
    local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
    if a and a.buyoutAmount then
      -- activas y vendidas (el oro de las vendidas llega por correo): precio del lote tras comisión
      local q = math.max(1, a.quantity or 1)
      local isCommodity
      if C_AuctionHouse.GetItemKeyInfo then
        local ok, ki = pcall(C_AuctionHouse.GetItemKeyInfo, a.itemKey)
        if ok and ki then isCommodity = ki.isCommodity end
      end
      -- buyoutAmount es el precio por unidad (materiales y objetos, como lo lee el escáner)
      local perUnit = isCommodity ~= false or ns.Scanner:ItemPriceMode() == "unit"
      local lot = perUnit and a.buyoutAmount * q or a.buyoutAmount
      -- objeto: una subasta y una factura por unidad, comisión exacta (floor 5%); material: prudente
      local v = (isCommodity == false and perUnit) and q * ns.NetSale(a.buyoutAmount, true) or lot * (1 - cut)
      -- vendida: con el oro llega también el depósito que pagaste al publicarla
      if a.status == Enum.AuctionStatus.Sold and a.itemKey then
        local key = (a.itemLink and ns.KeyFromLink(a.itemLink)) or tostring(a.itemKey.itemID)
        v = v + (ns.Ledger:PostDeposit(key, math.floor(lot / q + 0.5), q) or 0)
      end
      total = total + v
    end
  end
  ch.auctions, ch.auctionsT = math.floor(total), time()
end)

-- Foto del patrimonio de todos tus personajes de este reino y facción
function Wealth:Snapshot()
  self:Update()
  local gold, items, auctions, rows = 0, 0, 0, {}
  for name, ch in pairs(ns.realm.chars or {}) do
    if ch.money or ch.bags or ch.auctions then
      local total = (ch.money or 0) + (ch.bags or 0) + (ch.auctions or 0)
      gold, items, auctions = gold + (ch.money or 0), items + (ch.bags or 0), auctions + (ch.auctions or 0)
      rows[#rows + 1] = { name = name, money = ch.money or 0, bags = ch.bags or 0, auctions = ch.auctions or 0,
        total = total, updated = ch.updated }
    end
  end
  table.sort(rows, function(a, b) return a.total > b.total end)
  local snap = { t = time(), gold = gold, items = items, auctions = auctions, total = gold + items + auctions }
  -- historial: una entrada por día (la última del día)
  local worth = ns.realm.worth
  worth[ns.Today()] = snap
  local cutoff = ns.Today() - KEEP_DAYS
  for day in pairs(worth) do if day < cutoff then worth[day] = nil end end
  snap.rows = rows
  return snap
end

-- Ganancia de esta sesión (personaje actual)
function Wealth:SessionGain()
  local ch = Me()
  if not ch or not self.sessionStart then return nil end
  return (ch.money or 0) + (ch.bags or 0) + (ch.auctions or 0) - self.sessionStart, self.sessionT
end

-- Variación frente a hace N días (todo el reino)
function Wealth:Change(days)
  local worth = ns.realm.worth
  local now = worth[ns.Today()]
  local old
  for d = days, days + 3 do
    old = worth[ns.Today() - d]
    if old then break end
  end
  if now and old then return now.total - old.total end
end

local pending = false
local function Later()
  if pending then return end
  pending = true
  C_Timer.After(3, function()
    pending = false
    Wealth:Update()
  end)
end
ns.On("PLAYER_ENTERING_WORLD", function() Later() end)
ns.On("PLAYER_MONEY", function() Later() end)
ns.On("BAG_UPDATE_DELAYED", function() Later() end)
ns.On("PLAYER_LOGOUT", function()
  Wealth.loggingOut = true
  pcall(Wealth.Snapshot, Wealth)
end)

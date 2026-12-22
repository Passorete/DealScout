-- DealScout: libro de cuentas y REGISTRO DE COMPRAS
-- Cada compra es un "lote" (cuándo, cuántas, a cuánto la unidad y de dónde salió la idea). Las ventas
-- (facturas del correo) gastan los lotes en orden de llegada (FIFO). Lo que queda es tu stock con su
-- coste real, y Vender lo usa para no vender por debajo de lo que pagaste y enseñarte lo que ganas.
--
-- Las facturas de COMPRA del correo (también de lo que compras desde la ventana de Blizzard u otro addon)
-- confirman la cantidad y el precio exactos, así que el registro se corrige solo con el dato de Blizzard.
local _, ns = ...
local L = ns.L
local Ledger = ns.Module("Ledger")

local LEDGER_VERSION = 2
local MATCH_WINDOW = 6 * 3600 -- margen para reconocer una factura ya apuntada
local GONE_WINDOW = 600 -- lo mismo si su carta ya se había recogido

-- (no llamarla L: taparía la tabla de textos)
local function Book() return ns.realm.ledger end
local function Bump() local l = Book() l.rev = (l.rev or 0) + 1 end

------------------------------------------------------------------------
-- Nombre -> objeto (las facturas solo traen el nombre)
------------------------------------------------------------------------
local byName
local function ItemIDByName(name)
  if not name then return nil end
  if not byName then
    byName = {}
    for id, n in pairs(ns.db.names or {}) do
      if type(n) == "string" and tonumber(id) then byName[n] = tonumber(id) end
    end
  end
  local id = byName[name]
  if not id and C_Item and C_Item.GetItemInfo then
    local ok, _, link = pcall(C_Item.GetItemInfo, name)
    id = ok and link and tonumber(link:match("item:(%d+)")) or nil
    if id then byName[name] = id end
  end
  return id
end
Ledger.ItemIDByName = ItemIDByName

------------------------------------------------------------------------
-- Apuntes
------------------------------------------------------------------------
function Ledger:AddBuy(deal, qty, total)
  table.insert(Book().buys, {
    t = time(), key = deal.key, itemID = deal.itemID,
    name = ns.ItemName(deal.itemID, deal.name), qty = qty, total = total,
    char = UnitName("player"), via = "choyos",
    -- lo que prometía el chollo (para medir si las recomendaciones aciertan)
    src = deal.source, cf = deal.conf, mv = deal.mv, v = deal.value,
  })
  Bump()
  ns.UI:RefreshLedger()
end

function Ledger:AddPost(it, qty, unit, deposit, duration, pv)
  local posts = Book().posts
  local rec = { t = time(), key = it.key, name = it.name, qty = qty, unit = unit, dep = deposit, dur = duration, pv = pv }
  table.insert(posts, rec)
  while #posts > 2000 do table.remove(posts, 1) end
  return rec
end

-- Quita una publicación que el juego acabó rechazando
function Ledger:RemovePost(rec)
  if not rec then return end
  local posts = Book().posts
  for i = #posts, math.max(1, #posts - 50), -1 do
    if posts[i] == rec then table.remove(posts, i) return true end
  end
end

-- Depósito que pagaste por una subasta tuya (la publicación más reciente de ese objeto y precio)
function Ledger:PostDeposit(key, unit, qty)
  local posts = Book().posts
  for i = #posts, math.max(1, #posts - 300), -1 do
    local p = posts[i]
    if p.key == key and p.unit == unit and p.dep and time() - (p.t or 0) < 3 * 86400 then
      return math.floor(p.dep * (qty or p.qty) / math.max(1, p.qty) + 0.5), p.dur
    end
  end
end

-- Compras válidas (las marcadas como dudosas o excluidas no cuentan para costes ni resultados)
local function Valid(b) return not b.bad end

------------------------------------------------------------------------
-- Facturas del correo (dato exacto de Blizzard): ventas y compras
------------------------------------------------------------------------
local function Sig(kind, name, amount, count)
  return kind .. ":" .. tostring(name) .. ":" .. tostring(amount) .. ":" .. tostring(count or 1)
end

-- ¿Ya está apuntada? Cada apunte solo puede "reconocer" una factura por lectura (así, 5 ventas
-- iguales son 5 ventas, pero leer el buzón dos veces no las duplica). Se elige el apunte más cercano en el tiempo.
-- Un apunte cuya carta ya no estaba en el buzón (e.gone, ya recogida) solo reconoce una carta de la misma hora:
-- si llegó bastante después, es otra venta igual (vender lo mismo al mismo precio varias veces al día es normal).
local function Claim(list, sig, when, claimed, sigOf)
  local best, bestD
  for _, e in ipairs(list) do
    if not claimed[e] and (e.sig or sigOf(e)) == sig then
      local d = math.abs((e.t or 0) - when)
      if d < (e.gone and GONE_WINDOW or MATCH_WINDOW) and (not best or d < bestD) then best, bestD = e, d end
    end
  end
  if best then
    claimed[best] = true
    best.gone = nil
  end
  return best
end

-- Apuntes recientes cuya carta ya no está en el buzón (solo si el buzón enseña todas las cartas)
local function MarkGone(list, claimed, now)
  for _, e in ipairs(list) do
    if e.sig and not claimed[e] and now - (e.t or 0) < 2 * MATCH_WINDOW then e.gone = true end
  end
end

local function SaleSig(e) return Sig("s", e.name, e.gross, e.qty) end
local function BuySig(e) return e.inv and Sig("b", e.name, e.total, e.qty) or "" end

local function ReadInvoices()
  local l = Book()
  local now = time()
  local claimedS, claimedB = {}, {}
  local changed = false
  local shown, total = GetInboxNumItems()
  for i = 1, shown do
    local daysLeft = select(7, GetInboxHeaderInfo(i))
    local invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(i)
    if itemName and bid and daysLeft and (invoiceType == "seller" or invoiceType == "buyer") then
      local received = math.floor(now - (30 - daysLeft) * 86400)
      local qty = tonumber(count) or 1
      if invoiceType == "seller" then
        local sig = Sig("s", itemName, bid, qty)
        if not Claim(l.sales, sig, received, claimedS, SaleSig) then
          local e = { t = received, name = itemName, qty = qty, gross = bid, net = bid - (consignment or 0), sig = sig }
          table.insert(l.sales, e)
          claimedS[e] = true
          changed = true
        end
      else
        local sig = Sig("b", itemName, bid, qty)
        if not Claim(l.buys, sig, received, claimedB, BuySig) then
          -- ¿Es una compra de DealScout aún sin confirmar? Se corrige con el dato real
          local match
          for _, b in ipairs(l.buys) do
            if not b.inv and not claimedB[b] and b.name == itemName and math.abs(b.t - received) < MATCH_WINDOW then
              match = b
              break
            end
          end
          if match then
            if match.qty ~= qty or match.total ~= bid then
              ns.Log("registro", string.format(L["Factura corrige compra de %s: %d uds por %s (DealScout había apuntado %d por %s)"],
                itemName, qty, ns.Money(bid), match.qty, ns.Money(match.total)))
            end
            match.qty, match.total, match.inv, match.sig, match.bad = qty, bid, true, sig, nil
            claimedB[match] = true
          else
            local id = ItemIDByName(itemName)
            local e = { t = received, name = itemName, itemID = id, key = id and tostring(id), qty = qty, total = bid,
              via = "manual", inv = true, sig = sig }
            table.insert(l.buys, e)
            claimedB[e] = true
            ns.Log("registro", string.format(L["Compra apuntada desde el correo: %d x %s por %s"], qty, itemName, ns.Money(bid)))
          end
          changed = true
        end
      end
    end
  end
  -- Hasta cuándo están apuntadas todas las ventas (solo si el buzón muestra todas las cartas)
  if not total or total <= shown then
    l.mailT = now
    MarkGone(l.sales, claimedS, now)
    MarkGone(l.buys, claimedB, now)
  end
  if changed then Bump() end
  ns.UI:RefreshLedger()
end

------------------------------------------------------------------------
-- ¿ACIERTA DEALSCOUT? Lo que previó vender en cada publicación frente a lo que se vendió de verdad
-- (facturas del correo con ese nombre y precio por unidad mientras estaba a la venta).
-- Solo cuentan publicaciones ya terminadas y anteriores a la última lectura del buzón.
------------------------------------------------------------------------
Ledger.CAL_BANDS = { 0.35, 0.70 }
function Ledger:Calibration(now)
  local l = Book()
  local mailT = l.mailT
  if not mailT then return nil end
  now = now or time()
  local since = now - 25 * 86400
  local byName = {}
  for _, s in ipairs(l.sales or {}) do
    if s.name and (s.qty or 0) > 0 and s.gross and (s.t or 0) > since - 86400 then
      local b = byName[s.name]
      if not b then b = {} byName[s.name] = b end
      b[#b + 1] = { t = s.t, unit = s.gross / s.qty, left = s.qty }
    end
  end
  for _, b in pairs(byName) do table.sort(b, function(x, y) return x.t < y.t end) end
  local res = { n = 0, q = 0, pred = 0, sold = 0, bands = {} }
  for i = 1, #Ledger.CAL_BANDS + 1 do res.bands[i] = { n = 0, q = 0, pred = 0, sold = 0 } end
  for _, p in ipairs(l.posts or {}) do
    if p.pv and (p.qty or 0) > 0 and (p.t or 0) > since and p.name then
      local tEnd = p.t + ns.DurationHours(p.dur or 3) * 3600
      if tEnd + 600 <= mailT then
        local got = 0
        for _, s in ipairs(byName[p.name] or {}) do
          if got >= p.qty or s.t > tEnd + 300 then break end
          if s.left > 0 and s.t >= p.t - 60 and math.abs(s.unit - p.unit) < 0.5 then
            local take = math.min(s.left, p.qty - got)
            s.left, got = s.left - take, got + take
          end
        end
        local bi = #Ledger.CAL_BANDS + 1
        for i, lim in ipairs(Ledger.CAL_BANDS) do if p.pv < lim then bi = i break end end
        for _, a in ipairs({ res, res.bands[bi] }) do
          a.n, a.q, a.pred, a.sold = a.n + 1, a.q + p.qty, a.pred + p.pv * p.qty, a.sold + got
        end
      end
    end
  end
  return res
end

ns.On("MAIL_INBOX_UPDATE", function()
  local ok, err = pcall(ReadInvoices)
  if not ok then ns.LogError("facturas", err) end
end)

-- Para leer las facturas justo antes de recoger el correo (si no, se perderían)
function Ledger:ReadInvoices()
  local ok, err = pcall(ReadInvoices)
  if not ok then ns.LogError("facturas", err) end
end

------------------------------------------------------------------------
-- STOCK: lotes que te quedan y su coste (FIFO)
------------------------------------------------------------------------
function Ledger:Holdings()
  local l = Book()
  local sig = #l.buys .. ":" .. #l.sales .. ":" .. (l.rev or 0)
  if self.hold and self.holdSig == sig then return self.hold end
  local lots, nameKey = {}, {}
  local buys = {}
  for _, b in ipairs(l.buys) do if Valid(b) and b.key and b.qty and b.qty > 0 then buys[#buys + 1] = b end end
  table.sort(buys, function(a, b) return a.t < b.t end)
  for _, b in ipairs(buys) do
    lots[b.key] = lots[b.key] or {}
    table.insert(lots[b.key], { t = b.t, qty = b.qty, left = b.qty, unit = b.total / b.qty, via = b.via, src = b.src })
    if b.name then nameKey[b.name] = b.key end
  end
  local sales = {}
  for _, s in ipairs(l.sales) do sales[#sales + 1] = s end
  table.sort(sales, function(a, b) return a.t < b.t end)
  for _, s in ipairs(sales) do
    local key = s.name and nameKey[s.name]
    local list = key and lots[key]
    if list then
      local need = s.qty or 1
      for _, lot in ipairs(list) do
        if need <= 0 then break end
        if lot.left > 0 and lot.t <= s.t + 3600 then
          local take = math.min(lot.left, need)
          lot.left, need = lot.left - take, need - take
        end
      end
    end
  end
  local out = {}
  for key, list in pairs(lots) do
    local q, c, oldest = 0, 0, nil
    local open = {}
    for _, lot in ipairs(list) do
      if lot.left > 0 then
        q, c = q + lot.left, c + lot.left * lot.unit
        oldest = oldest or lot.t
        open[#open + 1] = lot
      end
    end
    out[key] = { qty = q, cost = q > 0 and c / q or nil, oldest = oldest, lots = open, all = list }
  end
  self.hold, self.holdSig = out, sig
  return out
end

-- Coste por unidad de lo que te queda (lo que importa para no vender a pérdidas)
function Ledger:CostBasis(key)
  local h = key and self:Holdings()[key]
  if h and h.qty > 0 then return h.cost, h end
end

-- Coste medio de todo lo comprado (histórico)
function Ledger:AvgCost(key)
  local q, c = 0, 0
  for _, b in ipairs(Book().buys) do
    if Valid(b) and b.key == key then q = q + b.qty; c = c + b.total end
  end
  if q > 0 then return c / q end
end

------------------------------------------------------------------------
-- Resúmenes
------------------------------------------------------------------------
function Ledger:Summary()
  local rows, byName = {}, {}
  local spent, earned = 0, 0
  local function row(name)
    local r = byName[name]
    if not r then
      r = { name = name, bq = 0, spent = 0, sq = 0, earned = 0, bad = 0 }
      byName[name] = r
      rows[#rows + 1] = r
    end
    return r
  end
  for _, b in ipairs(Book().buys) do
    local r = row(b.name or "?")
    r.itemID = r.itemID or b.itemID
    r.key = r.key or b.key
    if Valid(b) then
      r.bq = r.bq + b.qty; r.spent = r.spent + b.total
      spent = spent + b.total
    else
      r.bad = r.bad + 1
    end
  end
  for _, s in ipairs(Book().sales) do
    local r = row(s.name or "?")
    r.sq = r.sq + (s.qty or 1); r.earned = r.earned + s.net
    earned = earned + s.net
  end
  local res = self:Results()
  local status = {}
  for _, r in pairs(res) do if r.name then status[r.name] = r.status end end
  local hold = self:Holdings()
  for _, r in ipairs(rows) do
    r.profit = r.earned - r.spent
    r.status = status[r.name]
    local h = r.key and hold[r.key]
    r.stock = h and h.qty or 0
    r.stockCost = h and h.cost
  end
  table.sort(rows, function(a, b) return a.profit > b.profit end)
  return rows, spent, earned
end

-- Resultado real de cada objeto comprado: "gana", "pierde", "atascado" o "pendiente"
function Ledger:Results()
  local l = Book()
  local sig = #l.buys .. ":" .. #l.sales .. ":" .. (l.rev or 0)
  if self.cache and self.cacheSig == sig then return self.cache end
  local byKey, nameKey = {}, {}
  for _, b in ipairs(l.buys) do
    if b.key and Valid(b) then
      local r = byKey[b.key]
      if not r then
        r = { bq = 0, spent = 0, sq = 0, earned = 0, first = b.t, name = b.name,
          itemID = b.itemID, src = b.src, cf = b.cf, mv = b.mv, ev = b.v }
        byKey[b.key] = r
      end
      r.bq, r.spent = r.bq + b.qty, r.spent + b.total
      r.first = math.min(r.first, b.t)
      if b.name then nameKey[b.name] = b.key end
    end
  end
  for _, sale in ipairs(l.sales) do
    local k = sale.name and nameKey[sale.name]
    local r = k and byKey[k]
    if r and sale.t >= r.first - 3600 then
      r.sq, r.earned = r.sq + (sale.qty or 1), r.earned + sale.net
    end
  end
  local now = time()
  for _, r in pairs(byKey) do
    local cost = r.spent / math.max(1, r.bq)
    if r.sq >= 1 and r.earned / r.sq < cost then r.status = "pierde"
    elseif r.sq == 0 and now - r.first > 10 * 86400 then r.status = "atascado"
    elseif r.sq >= 1 then r.status = "gana"
    else r.status = "pendiente" end
  end
  self.cache, self.cacheSig = byKey, sig
  return byKey
end

function Ledger:Status(key)
  local r = key and self:Results()[key]
  return r and r.status, r
end

-- Excluir / volver a incluir las compras de un objeto (si el registro está mal)
function Ledger:ToggleExclude(name)
  local any, exclude = false, nil
  for _, b in ipairs(Book().buys) do
    if b.name == name then
      if exclude == nil then exclude = not b.bad end
      b.bad = exclude and "tú" or nil
      any = true
    end
  end
  if any then
    Bump()
    ns.Print(name .. L[": compras "] .. (exclude and L["excluidas del registro (no cuentan para costes)."] or L["incluidas otra vez."]))
    ns.UI:RefreshLedger()
  end
end

function Ledger:Reset()
  local l = Book()
  wipe(l.buys); wipe(l.sales); wipe(l.posts)
  Bump()
  ns.UI:RefreshLedger()
end

------------------------------------------------------------------------
-- Arreglos de datos antiguos
------------------------------------------------------------------------
-- Valor de mercado de un objeto un día concreto (para revisar compras antiguas)
local function ValueOn(key, t)
  local rec = key and ns.realm.prices[key]
  if not rec or not rec.h then return nil end
  local day = math.floor(t / 86400)
  for d = day, day - 3, -1 do
    local h = rec.h[d] or rec.h[tostring(d)]
    if h and (h.v or h.bm) then return h.v or h.bm end
  end
end

function Ledger:OnInit() end

ns.On("PLAYER_LOGIN", function()
  local l = ns.realm and ns.realm.ledger
  if not l or (l.version or 1) >= LEDGER_VERSION then return end
  -- 1) Ventas apuntadas dos veces (la misma factura leída dos veces)
  local seen, keep, dups = {}, {}, 0
  for _, s in ipairs(l.sales) do
    local id = table.concat({ tostring(s.t), tostring(s.name), tostring(s.qty), tostring(s.net) }, "|")
    if seen[id] then dups = dups + 1 else seen[id] = true keep[#keep + 1] = s end
  end
  wipe(l.sales)
  for _, s in ipairs(keep) do l.sales[#l.sales + 1] = s end
  -- 2) Compras de WoW Forever con el precio mal leído (montones de objetos: hasta 1/cantidad del real)
  local bad = 0
  if ns.isForever then
    for _, b in ipairs(l.buys) do
      if not b.inv and b.qty and b.qty > 1 and b.total then
        local ref = b.mv or ValueOn(b.key, b.t)
        if ref and ref > 0 and (b.total / b.qty) < ref * 0.1 then
          b.bad = "precio"
          bad = bad + 1
        end
      end
    end
  end
  l.version = LEDGER_VERSION
  Bump()
  if dups > 0 or bad > 0 then
    ns.Log("registro", string.format(L["Arreglo del registro: %d ventas duplicadas quitadas, %d compras dudosas apartadas"], dups, bad))
    ns.Print(string.format(L["Registro revisado: %d ventas estaban apuntadas dos veces (quitadas) y %d compras tenían"] ..
      L[" el precio mal leído (apartadas; las facturas del correo las corregirán si siguen ahí)."], dups, bad))
  end
end)

-- Aviso al vender
-- En mazmorras, bandas, encuentros y JcJ el cliente (1.60.1) entrega los mensajes del chat como "valores
-- secretos" que un addon no puede leer (SecretInChatMessagingLockdown): se ignoran sin error. La venta se apunta
-- igual al recoger la factura del correo; solo se pierde el aviso inmediato.
-- (el patrón se prepara una vez: CHAT_MSG_SYSTEM llega muy a menudo)
local soldPattern
ns.On("CHAT_MSG_SYSTEM", function(msg)
  -- antes que nada: con un valor secreto ni siquiera se puede comparar
  if issecretvalue and issecretvalue(msg) then return end
  if not ERR_AUCTION_SOLD_S or type(msg) ~= "string" then return end
  if not soldPattern then
    soldPattern = "^" .. ERR_AUCTION_SOLD_S:gsub("([%.%-%+%(%)%[%]%^%$%?%*])", "%%%1"):gsub("%%s", "(.+)") .. "$"
  end
  local ok, item = pcall(string.match, msg, soldPattern)
  if not ok then item = nil end
  if item then
    ns.Print(L["|cff62d58c¡Vendido!|r"], item)
    ns.Alert()
  end
end)

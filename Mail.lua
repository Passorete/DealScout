-- DealScout: recoger de un clic el correo de la casa de subastas (oro de ventas, compras, caducadas...)
-- Solo toca correos de la casa de subastas y nunca los que tienen contra reembolso.
local _, ns = ...
local L = ns.L
local Mail = ns.Module("Mail")

local SUBJECTS = { "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
  "AUCTION_WON_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT" }
local MAX_STEPS = 300

local patterns
local function Patterns()
  if patterns then return patterns end
  patterns = {}
  for _, g in ipairs(SUBJECTS) do
    local str = _G[g]
    if type(str) == "string" and str ~= "" then
      -- 1) marcar los huecos (%s, %1$s, %d)  2) escapar el resto  3) convertir los huecos en comodines
      local pat = str:gsub("%%%d%$s", "\001"):gsub("%%s", "\001"):gsub("%%d", "\002")
      pat = pat:gsub("([%.%-%+%(%)%[%]%^%$%?%*%%])", "%%%1")
      pat = pat:gsub("\001", ".+"):gsub("\002", "%%d+")
      patterns[#patterns + 1] = "^" .. pat .. "$"
    end
  end
  return patterns
end

function Mail:IsAuctionMail(index, subject)
  local ok, invoiceType = pcall(GetInboxInvoiceInfo, index)
  if ok and invoiceType then return true end
  if type(subject) == "string" then
    for _, pat in ipairs(Patterns()) do
      if subject:match(pat) then return true end
    end
  end
  return false
end

local function FreeSlots()
  local free = 0
  local lastBag = ns.LastBag()
  for bag = 0, lastBag do
    -- solo bolsas normales (familia 0): en la de componentes o en las de profesión no cabe cualquier cosa
    local n, family = C_Container.GetContainerNumFreeSlots(bag)
    if not family or family == 0 then free = free + (tonumber(n) or 0) end
  end
  return free
end

function Mail:Start()
  if self.running then return end
  self.running, self.gold, self.items, self.steps, self.tries = true, 0, 0, 0, {}
  self.last = nil
  self.startMoney = GetMoney() -- el oro recogido se cuenta por lo que entra de verdad
  ns.Print(L["Recogiendo el correo de la casa de subastas..."])
  self:Step()
end

function Mail:Stop(finished)
  if not self.running then return end
  self.running = false
  self.gold = math.max(0, GetMoney() - (self.startMoney or GetMoney()))
  if finished then
    ns.Print(string.format(L["Correo recogido: %s y %d objetos."], ns.Money(self.gold), self.items))
  end
  if self.button then self.button:SetText(L["DealScout: recoger subastas"]) end
  if ns.Wealth then ns.Wealth:Update() end
end

-- Identifica una carta por su contenido (las ventas iguales comparten firma: se distinguen por cuántas hay)
local function Read(i)
  local _, _, sender, subject, money, cod, _, itemCount = GetInboxHeaderInfo(i)
  money, cod, itemCount = money or 0, cod or 0, itemCount or 0
  return tostring(sender) .. "|" .. tostring(subject) .. "|" .. money .. "|" .. itemCount, subject, money, cod, itemCount
end

local function CountSig(sig)
  local n = 0
  for i = 1, (GetInboxNumItems()) do if Read(i) == sig then n = n + 1 end end
  return n
end

-- ¿Salió bien la última recogida? Si quedan menos cartas como esa, sí; si no, cuenta como intento fallido
function Mail:CheckLast()
  local last = self.last
  if not last then return end
  self.last = nil
  if CountSig(last.sig) < last.n then
    self.tries[last.sig] = nil
    self.items = self.items + last.items
  else
    self.tries[last.sig] = (self.tries[last.sig] or 0) + 1
  end
end

function Mail:Step()
  if not self.running then return end
  if not (MailFrame and MailFrame:IsShown()) then return self:Stop(false) end
  self:CheckLast()
  self.steps = self.steps + 1
  if self.steps > MAX_STEPS then return self:Stop(true) end
  ns.Ledger:ReadInvoices() -- apuntar las ventas ANTES de recoger el oro
  self.gold = math.max(0, GetMoney() - (self.startMoney or GetMoney()))
  if self.button then self.button:SetText(string.format(L["Recogiendo... %s"], ns.Money(self.gold))) end
  local full = false
  for i = GetInboxNumItems(), 1, -1 do
    local sig, subject, money, cod, itemCount = Read(i)
    -- si un correo no se deja recoger (tope de oro, objeto único...), se salta a los 3 intentos
    if cod == 0 and (money > 0 or itemCount > 0) and (self.tries[sig] or 0) < 3 and self:IsAuctionMail(i, subject) then
      if money > 0 then
        self.last = { sig = sig, n = CountSig(sig), items = 0 }
        TakeInboxMoney(i)
        C_Timer.After(0.5, function() Mail:Step() end)
        return
      elseif FreeSlots() > 0 then
        self.last = { sig = sig, n = CountSig(sig), items = itemCount }
        AutoLootMailItem(i)
        C_Timer.After(0.7, function() Mail:Step() end)
        return
      end
      full = true -- sin hueco para objetos: se sigue con las cartas de oro
    end
  end
  if full then ns.Print(L["Bolsas llenas: haz hueco y vuelve a pulsar el botón."]) end
  self:Stop(true)
end

ns.On("MAIL_SHOW", function()
  if Mail.button or not InboxFrame then return end
  local b = CreateFrame("Button", "DealScoutMailButton", InboxFrame)
  b:SetSize(180, 22)
  ns.Style.ButtonLook(b, "primary")
  ns.Style.Hover(b, 0.1, true)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("CENTER")
  b:SetFontString(fs)
  if OpenAllMail then
    b:SetPoint("LEFT", OpenAllMail, "RIGHT", 6, 0)
  else
    b:SetPoint("TOPRIGHT", InboxFrame, "TOPRIGHT", -40, -40)
  end
  b:SetText(L["DealScout: recoger subastas"])
  b:SetScript("OnClick", function() if Mail.running then Mail:Stop(true) else Mail:Start() end end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Recoger el correo de la casa de subastas"])
    GameTooltip:AddLine(L["Oro de ventas, compras, caducadas y canceladas. No toca correos de jugadores ni con"] ..
      L[" contra reembolso. Las ventas se apuntan antes en Ganancias."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
  Mail.button = b
end)

ns.On("MAIL_CLOSED", function() Mail:Stop(true) end)

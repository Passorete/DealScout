-- DealScout: interfaz (menú lateral, tarjetas planas; colores y formas en Style.lua)
local _, ns = ...
local L = ns.L
local UI = ns.Module("UI")

UI.activeTab = "deals"
local ROW_H = 24
local PAGE_W = 864 -- ancho útil de cada página (las columnas de las listas se ajustan a él)
local NAV_W, NAV_MINI = 166, 48 -- menú lateral: normal y plegado
local M = function(c) return ns.Money(c) end

------------------------------------------------------------------------
-- Paleta
------------------------------------------------------------------------
local St = ns.Style
local C = St.C
local GREEN, RED, ORANGE, GREY, YELLOW = "|cff62d58c", "|cffff7d6e", "|cffffb35c", "|cff93a3b6", "|cfff3d774"

------------------------------------------------------------------------
-- Formatos
------------------------------------------------------------------------
local function Pct(v) return v and string.format("%d%%", math.floor(v * 100 + 0.5)) or "-" end
local function Vel(v)
  if not v then return GREY .. "?|r" end
  if v >= 10 then return tostring(math.floor(v + 0.5)) end
  return string.format("%.1f", v)
end
local function Trend(t)
  if not t then return GREY .. "-|r" end
  local txt = string.format("%+d%%", math.floor(t * 100 + 0.5))
  if t > 0.05 then return GREEN .. txt .. "|r" elseif t < -0.05 then return RED .. txt .. "|r" end
  return txt
end
-- "hace 25 min", "hace 3 h", "hace 2 días"
local function Ago(t)
  local d = time() - (t or time())
  if d < 3600 then return string.format(L["hace %d min"], math.floor(d / 60)) end
  if d < 86400 then return string.format(L["hace %d h"], math.floor(d / 3600)) end
  return string.format(L["hace %d días"], math.floor(d / 86400))
end
UI.Ago = Ago

local function Profit(c)
  if not c then return GREY .. "-|r" end
  return (c >= 0 and GREEN or RED) .. M(c) .. "|r"
end
local DOT_G, DOT_Y, DOT_O = St.Tag("dot", 8, C.good), St.Tag("dot", 8, { 0.953, 0.843, 0.455 }), St.Tag("dot", 8, { 1, 0.702, 0.361 })
local CONF = { alta = DOT_G .. " " .. GREEN .. L["alta|r"], media = DOT_Y .. " " .. YELLOW .. L["media|r"],
  baja = DOT_O .. " " .. ORANGE .. L["baja|r"] }
local RISK = { bajo = DOT_G .. " " .. GREEN .. L["bajo|r"], medio = DOT_Y .. " " .. YELLOW .. L["medio|r"],
  alto = DOT_O .. " " .. ORANGE .. L["alto|r"] }
local CHECK_ON = St.Tag("check", 14, C.good)
local CHECK_OFF = St.Tag("close", 14, C.faint)
UI.Fmt = { Vel = Vel, Trend = Trend, Pct = Pct, CONF = CONF }

------------------------------------------------------------------------
-- Piezas básicas
------------------------------------------------------------------------
-- Letra: siempre la del juego (así valen todos los idiomas); aquí solo se elige tamaño y color
local FONT = {
  title = { "GameFontHighlightLarge", C.text },   -- título de página o de objeto
  big   = { "GameFontHighlightLarge", C.text },   -- dato grande
  head  = { "GameFontHighlight", C.accent },      -- título de sección
  body  = { "GameFontHighlight", C.text },
  small = { "GameFontHighlightSmall", C.text },
  label = { "GameFontHighlightSmall", C.dim },    -- nombre de un campo o de una columna
  hint  = { "GameFontHighlightSmall", C.faint },  -- ayuda
  empty = { "GameFontHighlight", C.dim },
}

local function SetFont(fs, role, col)
  local f = FONT[role or "body"]
  local obj = _G[f[1]]
  if obj then fs:SetFontObject(obj) end
  col = col or f[2]
  fs:SetTextColor(col[1], col[2], col[3])
end

local function Label(parent, text, role, col)
  local fs = parent:CreateFontString(nil, "OVERLAY", FONT[role or "body"][1])
  SetFont(fs, role, col)
  fs:SetText(text or "")
  fs:SetJustifyH("LEFT")
  return fs
end

-- Tarjeta (o hueco oscuro, para gráficos y listas)
local function Panel(parent, well)
  local f = CreateFrame("Frame", nil, parent)
  f.bg, f.edge = St.Box(f, well and C.well or C.surface, C.line)
  return f
end

-- Ayuda al pasar el ratón: título y texto
local function Tip(b, anchor, title, text)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, anchor)
    GameTooltip:AddLine(title, C.accent[1], C.accent[2], C.accent[3])
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
end

-- Botón. Estilos: normal, primary, danger y ghost (solo el borde, para lo secundario)
local function Button(parent, text, w, h, onClick, style)
  local ghost = style == "ghost"
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h or 24)
  b.bg, b.edge = St.ButtonLook(b, style)
  St.Hover(b, ghost and 0.06 or 0.09, true)
  local col = ghost and C.dim or C.text
  local fs = Label(b, "", ghost and "small" or "body", col)
  fs:SetJustifyH("CENTER")
  fs:SetPoint("CENTER")
  b:SetFontString(fs)
  b:SetText(text or "")
  if b.SetPushedTextOffset then b:SetPushedTextOffset(0, -1) end
  b:SetScript("OnClick", onClick)
  b:SetScript("OnDisable", function(self)
    self:GetFontString():SetTextColor(C.faint[1], C.faint[2], C.faint[3])
    St.Paint(self.bg, C.surface)
    St.Paint(self.edge, C.line, 0.6)
  end)
  b:SetScript("OnEnable", function(self)
    self:GetFontString():SetTextColor(col[1], col[2], col[3])
    local st = St.BUTTON[style or "normal"]
    St.Paint(self.bg, st[1])
    St.Paint(self.edge, st[2])
  end)
  return b
end

-- Marca un botón como elegido (opciones en fila y perfiles)
local function SetOn(b, on)
  St.Paint(b.bg, on and C.active or C.raised)
  St.Paint(b.edge, on and C.accent or C.line)
  local fs = b.GetFontString and b:GetFontString()
  local c = on and C.text or C.dim
  if fs then fs:SetTextColor(c[1], c[2], c[3]) end
end

-- Botón redondo con un icono (cerrar, plegar el menú...)
local function IconButton(parent, icon, size, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  St.Hover(b, 0.10, true)
  b.icon = St.Icon(b, icon, size - 10, C.dim)
  b.icon:SetPoint("CENTER")
  b:SetScript("OnClick", onClick)
  return b
end

-- Interruptor de sí/no: SetChecked / GetChecked
local function Switch(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(36, 18)
  local track = b:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetTexture(St.MEDIA .. "pill")
  local knob = b:CreateTexture(nil, "ARTWORK")
  knob:SetSize(14, 14)
  knob:SetTexture(St.MEDIA .. "dot")
  function b:SetChecked(on)
    self.checked = on and true or false
    local c = on and C.primary or C.line
    track:SetVertexColor(c[1], c[2], c[3], 1)
    knob:SetVertexColor(1, 1, 1, on and 1 or 0.7)
    knob:ClearAllPoints()
    knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
  end
  function b:GetChecked() return self.checked end
  b:SetChecked(false)
  b:SetScript("OnClick", function(self)
    self:SetChecked(not self.checked)
    onClick(self)
  end)
  return b
end

local function EditBox(parent, w)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetSize(w, 24)
  local _, edge = St.Box(e, C.well, C.line, true)
  e:SetFontObject(ChatFontNormal)
  e:SetTextInsets(6, 6, 0, 0)
  e:SetAutoFocus(false)
  e:SetScript("OnEscapePressed", e.ClearFocus)
  -- el borde se ilumina mientras escribes (HookScript: los demás usos ponen sus propios OnEditFocusLost)
  e:HookScript("OnEditFocusGained", function() St.Paint(edge, C.accent) end)
  e:HookScript("OnEditFocusLost", function() St.Paint(edge, C.line) end)
  return e
end

-- Zona con scroll y barra fina (o la clásica si el cliente no tiene la nueva)
local function ScrollArea(parent)
  local modern = ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar
  local sf = CreateFrame("ScrollFrame", nil, parent, not modern and "UIPanelScrollFrameTemplate" or nil)
  if modern then
    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 8, -2)
    bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 8, 2)
    ScrollUtil.InitScrollFrameWithScrollBar(sf, bar)
  end
  return sf
end

-- Precio en oro, plata y cobre (como la ventana de Blizzard). :SetValue(cobre) / :GetValue() -> cobre o nil
local COIN = {
  "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
  "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
local function MoneyInput(parent, onEnter)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(190, 24)
  local boxes, x = {}, 0
  for i, w in ipairs({ 58, 34, 34 }) do
    local e = EditBox(f, w)
    e:SetPoint("LEFT", x, 0)
    e:SetNumeric(true)
    e:SetMaxLetters(i == 1 and 6 or 2)
    e:SetJustifyH("RIGHT")
    local coin = Label(f, COIN[i], "small")
    coin:SetPoint("LEFT", e, "RIGHT", 2, 0)
    x = x + w + 20
    boxes[i] = e
  end
  for i, e in ipairs(boxes) do
    e:SetScript("OnTabPressed", function()
      local nxt = boxes[IsShiftKeyDown() and (i == 1 and 3 or i - 1) or (i % 3 + 1)]
      nxt:SetFocus()
      nxt:HighlightText()
    end)
    e:SetScript("OnEnterPressed", function() e:ClearFocus() if onEnter then onEnter() end end)
    if i > 1 then
      -- plata y cobre: de 0 a 99
      e:SetScript("OnTextChanged", function(self, user)
        local n = tonumber(self:GetText() or "")
        if user and n and n > 99 then self:SetText("99") end
      end)
    end
  end
  f.boxes = boxes
  function f:SetValue(c)
    if not c then for _, e in ipairs(boxes) do e:SetText("") end return end
    c = math.floor(c + 0.5)
    boxes[1]:SetText(tostring(math.floor(c / 10000)))
    boxes[2]:SetText(tostring(math.floor(c / 100) % 100))
    boxes[3]:SetText(tostring(c % 100))
  end
  function f:GetValue()
    local g = tonumber(boxes[1]:GetText() or "") or 0
    local sv = math.min(99, tonumber(boxes[2]:GetText() or "") or 0)
    local cp = math.min(99, tonumber(boxes[3]:GetText() or "") or 0)
    local v = g * 10000 + sv * 100 + cp
    return v > 0 and v or nil
  end
  return f
end
UI.MoneyInput = MoneyInput

-- Tarjeta con un dato grande (resúmenes)
local TILE_H = 52
local function Tile(parent, title, w)
  local t = Panel(parent)
  t:SetSize(w, TILE_H)
  t.title = Label(t, title, "label")
  t.title:SetPoint("TOPLEFT", 10, -8)
  t.title:SetPoint("RIGHT", -6, 0)
  t.title:SetWordWrap(false)
  t.value = Label(t, "-", "big")
  t.value:SetPoint("BOTTOMLEFT", 10, 9)
  t.value:SetPoint("RIGHT", -6, 0)
  t.value:SetWordWrap(false)
  function t:Set(v) self.value:SetText(v or "-") end
  return t
end

-- Cifra para una tarjeta: a partir de 100 de oro, sin platas ni cobres (no caben y no dicen nada)
local function Big(c)
  if c and c >= 1000000 then c = math.floor(c / 10000 + 0.5) * 10000 end
  return M(c)
end

-- Fila de tarjetas que ocupa todo el ancho: items = {{id, título}, ...}
local function Tiles(page, items, y, width)
  local tiles, gap = {}, 8
  local w = math.floor(((width or PAGE_W) - gap * (#items - 1)) / #items)
  for i, t in ipairs(items) do
    local tile = Tile(page, t[2], w)
    tile:SetPoint("TOPLEFT", (i - 1) * (w + gap), y)
    tiles[t[1]] = tile
  end
  return tiles
end

-- Opciones en fila: solo una activa
local function Segmented(parent, items, onSelect, w)
  local seg = CreateFrame("Frame", nil, parent)
  seg.buttons = {}
  local prev
  for _, it in ipairs(items) do
    local b = Button(seg, it[2], w or 110, 24, function() onSelect(it[1]) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", 0, 0) end
    b.id = it[1]
    seg.buttons[#seg.buttons + 1] = b
    prev = b
  end
  seg:SetSize((w or 110) * #items + 4 * (#items - 1), 24)
  function seg:SetActive(id)
    for _, b in ipairs(self.buttons) do SetOn(b, b.id == id) end
  end
  return seg
end

------------------------------------------------------------------------
-- Lista con scroll
------------------------------------------------------------------------
-- Color de calidad de un objeto (nil si no se sabe o si es normal/gris: se usa el del texto)
local function QualityColor(itemID)
  local q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
  local c = type(q) == "number" and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  -- un poco más claro: el azul y el morado del juego se leen mal sobre un fondo azul oscuro
  if c and type(c.r) == "number" then return { c.r * 0.7 + 0.3, c.g * 0.7 + 0.3, c.b * 0.7 + 0.3 } end
end

local function InitRow(list, row, data)
  if not row.fs then
    row:SetHeight(ROW_H)
    row.stripe = St.Fill(row, { 1, 1, 1, 0.025 })
    row.sel = St.Fill(row, C.active, "BORDER", 0)
    row.selBar = row:CreateTexture(nil, "ARTWORK")
    row.selBar:SetPoint("TOPLEFT")
    row.selBar:SetPoint("BOTTOMLEFT")
    row.selBar:SetWidth(3)
    St.Paint(row.selBar, C.accent)
    St.Fill(row, { 1, 1, 1, 0.06 }, "HIGHLIGHT", 0)
    -- marco del icono con el color de calidad del objeto
    row.iconEdge = row:CreateTexture(nil, "ARTWORK", nil, 0)
    row.iconEdge:SetSize(ROW_H - 4, ROW_H - 4)
    row.iconEdge:SetPoint("LEFT", 8, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
    row.icon:SetSize(ROW_H - 6, ROW_H - 6)
    row.icon:SetPoint("CENTER", row.iconEdge)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.fs = {}
    for i, col in ipairs(list.columns) do
      local fs = Label(row, "", i == list.nameCol and "body" or "small")
      fs:SetPoint("LEFT", col.x, 0)
      fs:SetWidth(col.w)
      fs:SetJustifyH(col.j or "LEFT")
      fs:SetWordWrap(false)
      row.fs[i] = fs
    end
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
      local d = self.data
      if not d then return end
      if button == "RightButton" and not IsShiftKeyDown() and (d.itemID or d.link) then
        UI:ShowItemCard(d.card or { itemID = d.itemID, link = d.link }, true)
        return
      end
      if list.onClick then list.onClick(d.ref, button) end
    end)
    row:SetScript("OnEnter", function(self)
      local d = self.data
      if not d then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if d.link then GameTooltip:SetHyperlink(d.link)
      elseif d.itemID then GameTooltip:SetItemByID(d.itemID) end
      if d.lines then
        GameTooltip:AddLine(" ")
        for _, l in ipairs(d.lines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
      end
      if list.hint then GameTooltip:AddLine(list.hint, 0.55, 0.75, 1, true) end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end
  row.data = data
  row.stripe:SetShown((data.idx or 0) % 2 == 0)
  row.icon:SetTexture(data.icon or (data.itemID and C_Item.GetItemIconByID(data.itemID)) or 134400)
  local quality = data.itemID and QualityColor(data.itemID)
  local edge = quality or C.line
  row.iconEdge:SetColorTexture(edge[1], edge[2], edge[3], 1)
  for i, fs in ipairs(row.fs) do fs:SetText(data.cols[i] or "") end
  -- el nombre, con el color de calidad (los textos que ya traen color mandan)
  local nc = quality or C.text
  row.fs[list.nameCol]:SetTextColor(nc[1], nc[2], nc[3])
  local sel = list.selected ~= nil and data.ref == list.selected
  row.sel:SetShown(sel)
  row.selBar:SetShown(sel)
end

-- Texto sin colores ni iconos (para buscar y ordenar)
local function Plain(t)
  if type(t) ~= "string" then return t end
  return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end
UI.Plain = Plain

-- Valor para ordenar: el que dé la fila (sv) o, si no, el texto de la columna (número si se puede)
local function SortValue(row, i)
  local v = row.sv and row.sv[i]
  if v ~= nil then return v end
  local p = Plain(row.cols[i] or "")
  return tonumber(p) or (type(p) == "string" and p:lower() or "")
end

-- a < b, con los números siempre antes que los textos: comparar unas parejas como número y otras como texto
-- no es un orden coherente y table.sort puede dar error ("invalid order function")
local function Less(a, b)
  local na, nb = type(a) == "number", type(b) == "number"
  if na ~= nb then return na end
  if na then return a < b end
  return tostring(a) < tostring(b)
end
UI.SortLess = Less

-- Coloca las columnas (col.x) y reparte el ancho de la lista: lo que sobra va a la columna "flex" (o a la del nombre) y lo que falta sale de ella
local function FitColumns(columns, nameCol, width)
  -- 8 de separación; 20 entre una de números (a la derecha) y una de texto (a la izquierda), que si no se pegan
  local function Gap(i)
    local a, b = columns[i], columns[i + 1]
    return (b and a.j == "RIGHT" and b.j ~= "RIGHT") and 20 or 8
  end
  local used, flex = ROW_H + 12 + 20, nil -- icono y barra de scroll
  for i, col in ipairs(columns) do
    used = used + col.w + Gap(i)
    if col.flex then flex = i end
  end
  flex = flex or nameCol
  columns[flex].w = math.max(80, columns[flex].w + width - used)
  local x = ROW_H + 12
  for i, col in ipairs(columns) do
    col.x = x
    x = x + col.w + Gap(i)
  end
end

local HEAD_H = 26
-- width: ancho de la lista si no ocupa toda la página
local function CreateList(parent, columns, onClick, hint, nameCol, width)
  local list = Panel(parent, true)
  list.columns, list.onClick, list.hint, list.nameCol = columns, onClick, hint, nameCol or 1
  FitColumns(columns, list.nameCol, width or PAGE_W)

  local head = CreateFrame("Frame", nil, list)
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(HEAD_H)
  local under = St.Fill(head, C.line, "BORDER", 0)
  under:ClearAllPoints()
  under:SetPoint("BOTTOMLEFT")
  under:SetPoint("BOTTOMRIGHT")
  under:SetHeight(1)
  -- Cabeceras: clic para ordenar por esa columna (otro clic invierte el orden)
  list.headers = {}
  for i, col in ipairs(columns) do
    local h = CreateFrame("Button", nil, head)
    h:SetPoint("LEFT", col.x, 0)
    h:SetSize(col.w, HEAD_H)
    local fs = Label(h, col.t, "label")
    fs:SetAllPoints()
    fs:SetJustifyH(col.j or "LEFT")
    h.fs, h.title = fs, col.t
    St.Fill(h, { 1, 1, 1, 0.05 }, "HIGHLIGHT", 0)
    h:SetScript("OnClick", function()
      if col.t == "" then return end
      if list.sortCol == i then
        list.sortAsc = not list.sortAsc
      else
        list.sortCol, list.sortAsc = i, (col.j ~= "RIGHT") -- texto: A-Z; números: de mayor a menor
      end
      list:Refresh()
    end)
    list.headers[i] = h
  end

  -- Buscador dentro de la cabecera de la columna del nombre (no tapa otras columnas)
  local nx, nw = columns[list.nameCol].x, columns[list.nameCol].w
  local search = CreateFrame("EditBox", nil, head)
  search:SetSize(math.max(60, math.min(150, nw - 80)), 18)
  search:SetPoint("LEFT", nx + 72, 0)
  search:SetFrameLevel((tonumber(head:GetFrameLevel()) or 1) + 5)
  St.Box(search, C.window, C.line, true)
  local glass = St.Icon(search, "search", 11, C.faint)
  glass:SetPoint("LEFT", 5, 0)
  search:SetFontObject(GameFontHighlightSmall)
  search:SetTextInsets(20, 4, 0, 0)
  search:SetAutoFocus(false)
  search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
  search:SetScript("OnEnterPressed", search.ClearFocus)
  search.hint = Label(search, L["Buscar..."], "hint")
  search.hint:SetPoint("LEFT", 20, 0)
  search:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    self.hint:SetShown(t == "")
    list.filter = t:lower()
    list:Refresh()
  end)
  list.search = search

  list.empty = Label(list, "", "empty")
  list.empty:SetPoint("CENTER", 0, -10)
  list.empty:SetWidth(520)
  list.empty:SetJustifyH("CENTER")

  local box = CreateFrame("Frame", nil, list, "WowScrollBoxList")
  box:SetPoint("TOPLEFT", 1, -HEAD_H - 1)
  box:SetPoint("BOTTOMRIGHT", -16, 3)
  local bar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 3, -2)
  bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 3, 2)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_H)
  view:SetElementInitializer("Button", function(row, data) InitRow(list, row, data) end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  list.box = box

  function list:SetData(rows, emptyText)
    self.rows, self.emptyText = rows, emptyText
    self:Refresh()
  end
  -- Aplica búsqueda y orden y dibuja
  function list:Refresh()
    local out, f = {}, self.filter
    for _, r in ipairs(self.rows or {}) do
      local name = Plain(r.cols[self.nameCol] or "")
      if not f or f == "" or (type(name) == "string" and name:lower():find(f, 1, true)) then out[#out + 1] = r end
    end
    if self.sortCol then
      local i, asc = self.sortCol, self.sortAsc
      table.sort(out, function(a, b)
        local x, y = SortValue(a, i), SortValue(b, i)
        if x == y then return (a.idx0 or 0) < (b.idx0 or 0) end
        if asc then return Less(x, y) end
        return Less(y, x)
      end)
    end
    for _, h in ipairs(self.headers) do
      h.fs:SetText(h.title)
      h.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
    end
    if self.sortCol and self.headers[self.sortCol] then
      local h = self.headers[self.sortCol]
      h.fs:SetText(h.title .. " " .. St.Tag(self.sortAsc and "up" or "down", 8, C.accent))
      h.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
    end
    for i, r in ipairs(out) do r.idx = i end
    local empty = ""
    if #out == 0 then empty = (#(self.rows or {}) > 0) and L["Nada coincide con la búsqueda."] or (self.emptyText or "") end
    self.empty:SetText(empty)
    box:SetDataProvider(CreateDataProvider(out), ScrollBoxConstants.RetainScrollPosition)
  end
  -- orden original estable (para empates)
  local setData = list.SetData
  function list:SetData(rows, emptyText)
    for i, r in ipairs(rows) do r.idx0 = i end
    setData(self, rows, emptyText)
  end
  function list:Select(ref)
    self.selected = ref
    box:ForEachFrame(function(row)
      if row.sel then
        local on = ref ~= nil and row.data ~= nil and row.data.ref == ref
        row.sel:SetShown(on)
        row.selBar:SetShown(on)
      end
    end)
  end
  return list
end

------------------------------------------------------------------------
-- Ventana principal
------------------------------------------------------------------------
-- Menú lateral: grupos y páginas { id, nombre, explicación corta }
local NAV = {
  { label = L["Comprar"], pages = {
    { "market", L["Mercado"], L["Busca cualquier objeto en el último análisis, sin ir a la casa de subastas"] },
    { "deals", L["Chollos"], L["Lo que está más barato de lo que vale"] },
    { "watch", L["Vigilancia"], L["Objetos que buscas, con tu precio máximo"] },
    { "invest", L["Invertir"], L["El mejor reparto de tu oro"] } } },
  { label = L["Vender"], pages = {
    { "sell", L["Mis bolsas"], L["El mejor precio y duración para lo que llevas"] },
    { "owned", L["Mis subastas"], L["Cuáles te han rebajado"] },
    { "craft", L["Fabricar"], L["Qué recetas dan beneficio"] } } },
  { label = L["Resumen"], pages = {
    { "ledger", L["Ganancias"], L["Lo comprado y vendido"] },
    { "wealth", L["Patrimonio"], L["Oro, bolsas y subastas de tus personajes"] },
    { "history", L["Historial"], L["Escaneos guardados y exportación"] } } },
  { bottom = true, pages = {
    { "settings", L["Ajustes"], L["Cómo compra, vende y se ve DealScout"] } } },
}
local PAGE = {}
for _, g in ipairs(NAV) do for _, p in ipairs(g.pages) do PAGE[p[1]] = p end end

-- Progreso del escaneo completo: frac 0-1 (nil = ocultar)
function UI:SetScanProgress(frac, text)
  self.scanPct = frac
  local f = self.frame
  if not f or not f.progress then return end
  local p = f.progress
  if not frac then p:Hide() f.status:Show() return end
  p:Show()
  f.status:Hide()
  local w = tonumber(p:GetWidth()) or 0
  p.fill:SetWidth(math.max(1, w * math.max(0, math.min(1, frac))))
  local secs = ns.Scanner.scanStart and (time() - ns.Scanner.scanStart) or 0
  p.text:SetText(string.format(L["Escaneando %d%%  -  %s  (%ds)  -  Mayús+clic en el botón para parar"],
    math.floor(frac * 100 + 0.5), text or "", secs))
  local btn = ns.Scanner.quickScanning and self.quickBtn or self.scanBtn
  if btn then btn:SetText(string.format(L["Escaneando %d%%"], math.floor(frac * 100 + 0.5))) end
end

function UI:SetStatus(text)
  self.lastStatus = text
  if self.frame then self.frame.status:SetText(text or "") end
end

-- Tamaño de la ventana (ajuste uiScale): cambia sin que se mueva de sitio
function UI:ApplyScale()
  local new = tonumber(ns.settings.uiScale) or 1
  local f = self.frame
  if f then
    local old = tonumber(f:GetScale()) or 1
    if math.abs(old - new) > 0.001 then
      local p, rel, rp, x, y = f:GetPoint(1)
      f:SetScale(new)
      if p then
        x, y = (x or 0) * old / new, (y or 0) * old / new
        f:ClearAllPoints()
        f:SetPoint(p, rel or UIParent, rp or p, x, y)
        if ns.db and ns.db.framePos then ns.db.framePos = { p, rp or p, math.floor(x + 0.5), math.floor(y + 0.5) } end
      end
    end
  end
  if self.card then self.card:SetScale(new) end
  if self.exportFrame then self.exportFrame:SetScale(new) end
end

-- Menú plegado (solo iconos) o con nombres
function UI:ApplyNav()
  local f = self.frame
  if not f then return end
  local mini = ns.settings.compactNav and true or false
  local w = mini and NAV_MINI or NAV_W
  f.side:SetWidth(w)
  f:SetWidth(w + PAGE_W + 32)
  f.brand:SetShown(not mini)
  for _, h in ipairs(f.navHeads) do
    h.text:SetShown(not mini)
    h.line:SetShown(mini)
  end
  for _, b in pairs(self.nav) do
    b.label:SetShown(not mini)
    b.icon:ClearAllPoints()
    if mini then b.icon:SetPoint("CENTER") else b.icon:SetPoint("LEFT", 12, 0) end
    -- plegado, el número no cabe: queda un punto de color en la esquina
    b.badge:ClearAllPoints()
    b.badge.text:SetShown(not mini)
    if mini then b.badge:SetPoint("TOPRIGHT", -1, -2) else b.badge:SetPoint("RIGHT", -8, 0) end
    b.badge:SetSize(mini and 8 or (b.badge.wide or 22), mini and 8 or 16)
  end
end

-- Un botón del menú: icono, nombre y contador
local function NavButton(parent, id, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(28)
  b.bg = St.Box(b, C.active, nil, true)
  St.Hover(b, 0.06, true)
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetPoint("TOPLEFT", 0, -6)
  b.bar:SetPoint("BOTTOMLEFT", 0, 6)
  b.bar:SetWidth(3)
  St.Paint(b.bar, C.accent)
  b.icon = St.Icon(b, id, 16, C.dim)
  b.label = Label(b, label, "body", C.dim)
  b.label:SetPoint("LEFT", 36, 0)
  b.label:SetPoint("RIGHT", -8, 0)
  b.label:SetWordWrap(false)
  local badge = CreateFrame("Frame", nil, b)
  badge:SetSize(22, 16)
  badge.bg = St.Box(badge, C.primary, nil, true)
  badge.text = Label(badge, "", "small")
  badge.text:SetPoint("CENTER")
  badge:Hide()
  b.badge = badge
  function b:SetActive(on)
    self.bg:SetShown(on)
    self.bar:SetShown(on)
    local c = on and C.text or C.dim
    self.label:SetTextColor(c[1], c[2], c[3])
    c = on and C.accent or C.dim
    self.icon:SetVertexColor(c[1], c[2], c[3], 1)
  end
  function b:SetBadge(n, col)
    self.badge:SetShown((n or 0) > 0)
    if (n or 0) > 0 then
      self.badge.text:SetText(n > 99 and "99+" or tostring(n))
      self.badge.wide = n > 99 and 30 or 22
      if not ns.settings.compactNav then self.badge:SetWidth(self.badge.wide) end
      St.Paint(self.badge.bg, col or C.primary)
    end
  end
  b:SetScript("OnClick", function() UI.tabChosen = true UI:ShowTab(id) end)
  b:SetScript("OnEnter", function(self)
    if not ns.settings.compactNav then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(label, 1, 1, 1)
    GameTooltip:AddLine(PAGE[id][3], C.dim[1], C.dim[2], C.dim[3], true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
  return b
end

-- Contadores del menú: chollos en la lista y subastas en las que te han rebajado
function UI:UpdateBadges()
  if not self.nav then return end
  self.nav.deals:SetBadge(#(ns.Scanner.deals or {}))
  local under = 0
  for _, a in ipairs(ns.Seller.owned or {}) do if a.undercut and not a.cancelled then under = under + 1 end end
  self.nav.owned:SetBadge(under, C.danger)
end

function UI:Build()
  if self.frame then return end
  local f = CreateFrame("Frame", "DealScoutMainFrame", UIParent)
  self.frame = f
  f:SetSize(NAV_W + PAGE_W + 32, 600)
  f:SetScale(tonumber(ns.settings.uiScale) or 1)
  -- donde la dejaste la última vez (se guarda entre sesiones); si no, al centro
  local pos = ns.db and ns.db.framePos
  if not (pos and pcall(f.SetPoint, f, pos[1], UIParent, pos[2], pos[3], pos[4])) then f:SetPoint("CENTER") end
  f:SetFrameStrata("HIGH")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint(1)
    if p and ns.db then ns.db.framePos = { p, rp or p, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  f:Hide()
  St.Shadow(f)
  St.Box(f, C.window, C.line)
  tinsert(UISpecialFrames, "DealScoutMainFrame")

  -- Menú lateral
  local side = CreateFrame("Frame", nil, f)
  side:SetPoint("TOPLEFT", 1, -1)
  side:SetPoint("BOTTOMLEFT", 1, 1)
  side:SetWidth(NAV_W)
  St.Box(side, C.side)
  f.side = side
  local logo = side:CreateTexture(nil, "ARTWORK")
  logo:SetSize(24, 24)
  logo:SetPoint("TOPLEFT", 12, -15)
  logo:SetTexture(St.MEDIA .. "logo")
  logo:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
  f.brand = Label(side, "DealScout", "title")
  f.brand:SetPoint("LEFT", logo, "RIGHT", 8, 0)

  self.nav, f.navHeads = {}, {}
  local y = -52
  for _, g in ipairs(NAV) do
    if g.label then
      local h = { text = Label(side, g.label, "hint"), line = side:CreateTexture(nil, "ARTWORK") }
      h.text:SetPoint("TOPLEFT", 14, y - 6)
      h.line:SetPoint("TOPLEFT", 12, y - 12)
      h.line:SetPoint("TOPRIGHT", -12, y - 12)
      h.line:SetHeight(1)
      St.Paint(h.line, C.line)
      f.navHeads[#f.navHeads + 1] = h
      y = y - 24
    end
    for _, p in ipairs(g.pages) do
      local b = NavButton(side, p[1], p[2])
      if g.bottom then
        b:SetPoint("BOTTOMLEFT", 6, 40)
        b:SetPoint("BOTTOMRIGHT", -6, 40)
      else
        b:SetPoint("TOPLEFT", 6, y)
        b:SetPoint("TOPRIGHT", -6, y)
        y = y - 30
      end
      self.nav[p[1]] = b
    end
    y = y - 8
  end
  local fold = IconButton(side, "menu", 26, function()
    ns.settings.compactNav = not ns.settings.compactNav
    UI:ApplyNav()
    UI:RefreshSettings()
  end)
  fold:SetPoint("BOTTOMLEFT", 11, 8)
  Tip(fold, "ANCHOR_RIGHT", L["Plegar o desplegar el menú"])

  -- Cabecera: título de la página a la izquierda, tu oro a la derecha
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(52)
  f.pageTitle = Label(head, "", "title")
  f.pageTitle:SetPoint("TOPLEFT", 16, -11)
  f.pageSub = Label(head, "", "label")
  f.pageSub:SetPoint("TOPLEFT", f.pageTitle, "BOTTOMLEFT", 0, -4)
  local close = IconButton(head, "close", 26, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", -8, -10)
  f.money = Label(head, "", "body")
  f.money:SetPoint("TOPRIGHT", -48, -12)
  f.money:SetJustifyH("RIGHT")
  f.ahLabel = Label(head, "", "label")
  f.ahLabel:SetPoint("TOPRIGHT", f.money, "BOTTOMRIGHT", 0, -4)
  f.ahLabel:SetJustifyH("RIGHT")

  -- Barra de estado
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", -1, 1)
  bar:SetHeight(24)
  St.Box(bar, C.side)
  -- Progreso del escaneo (en el sitio de la barra de estado)
  local prog = CreateFrame("Frame", nil, bar)
  prog:SetPoint("TOPLEFT")
  prog:SetPoint("BOTTOMRIGHT")
  St.Box(prog, C.surface)
  prog.fill = prog:CreateTexture(nil, "ARTWORK")
  prog.fill:SetPoint("TOPLEFT")
  prog.fill:SetPoint("BOTTOMLEFT")
  prog.fill:SetWidth(1)
  St.Paint(prog.fill, C.primary)
  prog.text = Label(prog, "", "small")
  prog.text:SetPoint("CENTER")
  prog:Hide()
  f.progress = prog
  f.status = Label(bar, self.lastStatus or L["Listo. Pulsa 'Escanear mercado'."], "small", C.dim)
  f.status:SetPoint("LEFT", 16, 0)
  f.status:SetPoint("RIGHT", -10, 0)
  f.status:SetWordWrap(false)

  -- Páginas
  self.pages = {}
  local builders = {
    market = self.BuildMarket, deals = self.BuildDeals, watch = self.BuildWatch, invest = self.BuildInvest, sell = self.BuildSell,
    owned = self.BuildOwned, craft = self.BuildCraft, ledger = self.BuildLedger, history = self.BuildHistory,
    wealth = self.BuildWealth, settings = self.BuildSettings,
  }
  for id, fn in pairs(builders) do
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", side, "TOPRIGHT", 14, -56)
    page:SetPoint("BOTTOMRIGHT", -16, 36)
    page:Hide()
    self.pages[id] = page
    fn(self, page)
  end
  self:ApplyNav()

  -- también con la ventana cerrada mientras estás en la subasta: así avisa cuando el escaneo completo está listo
  C_Timer.NewTicker(1, function()
    if f:IsShown() or ns.ahOpen then UI:UpdateHeader() end
    if f:IsShown() and UI.activeTab == "market" then UI:MarketTick() end
  end)
  self:ShowTab(self.activeTab)
end

function UI:UpdateHeader()
  local f = self.frame
  if not f then return end
  f.money:SetText(GetMoneyString(GetMoney(), true))
  f.ahLabel:SetText((ns.ahOpen and (L["Casa "] .. ns.AHLabel()) or L["Casa de subastas cerrada"]) ..
    (ns.isForever and L["  -  WoW Forever"] or ""))
  local b = self.scanBtn
  if b then
    local cd = ns.Scanner:FullScanCooldown()
    if self.quickBtn and not ns.Scanner.quickScanning then self.quickBtn:SetText(L["Escaneo rápido"]) end
    if ns.Scanner.quickScanning then
      b:SetText(L["Escanear mercado"])
    elseif ns.Scanner.fullScanning then
      b:SetText(self.scanPct and string.format(L["Escaneando %d%%"], math.floor(self.scanPct * 100 + 0.5)) or L["Escaneando..."])
    elseif not ns.ahOpen then b:SetText(L["Escanear (abre la subasta)"])
    elseif cd > 0 then b:SetText(string.format(L["Escanear mercado (%d:%02d)"], math.floor(cd / 60), cd % 60))
    else b:SetText(L["Escanear mercado"]) end
    -- Aviso cuando vuelve a estar disponible el escaneo completo
    if not b.flash then
      local ag = b:CreateAnimationGroup()
      local a1 = ag:CreateAnimation("Alpha")
      a1:SetFromAlpha(1) a1:SetToAlpha(0.45) a1:SetDuration(0.6) a1:SetOrder(1)
      local a2 = ag:CreateAnimation("Alpha")
      a2:SetFromAlpha(0.45) a2:SetToAlpha(1) a2:SetDuration(0.6) a2:SetOrder(2)
      ag:SetLooping("REPEAT")
      b.flash = ag
    end
    local ready = ns.ahOpen and cd == 0 and not ns.Scanner.fullScanning and not ns.Scanner.quickScanning
    if ready and self.lastCooldown and self.lastCooldown > 0 then
      self:SetStatus(L["|cff62d58cEscaneo completo disponible otra vez.|r"])
      if ns.settings.scanReadySound then PlaySound(SOUNDKIT.READY_CHECK or 8960, "Master") end
    end
    if ready then b.flash:Play() else b.flash:Stop() b:SetAlpha(1) end
    self.lastCooldown = cd
  end
end

function UI:ShowTab(id)
  if not self.pages or not self.pages[id] then
    if not self.pages then self.activeTab = id return end
    id = "deals"
  end
  self.activeTab = id
  for pid, page in pairs(self.pages) do page:SetShown(pid == id) end
  for nid, b in pairs(self.nav) do b:SetActive(nid == id) end
  self.frame.pageTitle:SetText(PAGE[id][2])
  self.frame.pageSub:SetText(PAGE[id][3])
  self:UpdateBadges()
  self:UpdateHeader()
  if id == "deals" then self:RefreshDeals() self:RefreshBuyPanel()
  elseif id == "market" then self:RefreshMarket()
  elseif id == "watch" then self:RefreshWatch()
  elseif id == "invest" then self:RefreshInvest(true)
  elseif id == "sell" then if ns.ahOpen then ns.Seller:ScanBags() else self:RefreshSell() end
  elseif id == "owned" then self:RefreshOwned()
  elseif id == "craft" then self:RefreshCraft()
  elseif id == "ledger" then self:RefreshLedger()
  elseif id == "history" then self:RefreshHistory()
  elseif id == "wealth" then self:RefreshWealth()
  elseif id == "settings" then self:RefreshSettings() end
end

function UI:Toggle()
  self:Build()
  if not ns.ahOpen and not self.frame:IsShown() then
    local last = ns.Scanner:LastScan()
    local t = last and (last.t or (last.quick and last.quick.t))
    self:SetStatus(t and (L["Casa de subastas cerrada: estás viendo el escaneo del "] .. date("%d/%m %H:%M", t) ..
      " (" .. Ago(t) .. ").") or L["Casa de subastas cerrada. Ábrela para hacer tu primer escaneo."])
  end
  self.frame:SetShown(not self.frame:IsShown())
  if self.frame:IsShown() then self:ShowTab(self:StartTab()) end
end

-- Página al abrir: la última que elegiste; si aún no has elegido ninguna, Mercado fuera de la casa de subastas y
-- Chollos dentro
function UI:StartTab()
  if self.tabChosen then return self.activeTab end
  return ns.ahOpen and "deals" or "market"
end

function UI:OnAHShow()
  self:Build()
  self:HookAuctionHouse()
  if AuctionHouseFrame and not self.ahButton then
    self.ahButton = Button(AuctionHouseFrame, "|cff6cc4ffDealScout|r", 80, 22, function() UI:Toggle() end)
    self.ahButton:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -30, 0)
    self.ahButton:SetFrameStrata("HIGH")
  end
  if ns.settings.autoShow then
    if AuctionHouseFrame and not (ns.db and ns.db.framePos) then
      self.frame:ClearAllPoints()
      self.frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 2, 0)
    end
    self.frame:Show()
  end
  self:SetStatus(L["Casa "] .. ns.AHLabel() .. L[". Pulsa 'Escanear mercado' para leer todas las subastas."])
  self:ShowTab(self:StartTab())
end

function UI:OnAHHide()
  self.lastCooldown = nil -- al volver no se avisa de un escaneo que ya estaba listo hace rato
  if self.frame then self.frame:Hide() end
  if self.card then self.card:Hide() end
end

local function Toolbar(page)
  local t = CreateFrame("Frame", nil, page)
  t:SetPoint("TOPLEFT")
  t:SetPoint("TOPRIGHT")
  t:SetHeight(30)
  return t
end

------------------------------------------------------------------------
-- COMPRAR > Chollos
------------------------------------------------------------------------
function UI:BuildDeals(page)
  local tb = Toolbar(page)
  local function Busy() return ns.Scanner.fullScanning or ns.Scanner.quickScanning end
  self.scanBtn = Button(tb, L["Escanear mercado"], 200, 28, function()
    if Busy() then
      if IsShiftKeyDown() then ns.Scanner:Abort(L["parado por ti"]) else ns.Print(L["Escaneando... (Mayús+clic para pararlo)"]) end
      return
    end
    ns.Scanner:StartFullScan(IsShiftKeyDown())
  end, "primary")
  self.scanBtn:SetPoint("LEFT")
  Tip(self.scanBtn, "ANCHOR_BOTTOM", L["Escaneo completo"],
    L["Lee TODAS las subastas de golpe y actualiza precios, ventas/día y chollos. Blizzard lo"] ..
    L[" limita a 1 cada 15 min. Mayús+clic mientras escanea: pararlo."])
  self.quickBtn = Button(tb, L["Escaneo rápido"], 140, 28, function()
    if Busy() then
      if IsShiftKeyDown() then ns.Scanner:Abort(L["parado por ti"]) else ns.Print(L["Escaneando... (Mayús+clic para pararlo)"]) end
      return
    end
    ns.Scanner:StartQuickScan()
  end)
  self.quickBtn:SetPoint("LEFT", self.scanBtn, "RIGHT", 6, 0)
  Tip(self.quickBtn, "ANCHOR_BOTTOM", L["Escaneo rápido (sin límite)"],
    L["Recorre la lista de la casa de subastas como al buscar a mano: precio más barato de cada"] ..
    L[" objeto. Elige los mejores candidatos y los comprueba con su búsqueda real. Úsalo cuando quieras;"] ..
    L[" para actualizar el historial de precios hace falta el completo."])
  local wbtn = Button(tb, L["Revisar vigilancia"], 140, 28, function() ns.Scanner:ScanWatchlist() end)
  wbtn:SetPoint("LEFT", self.quickBtn, "RIGHT", 6, 0)
  self.dealSummary = Label(tb, "", "body")
  self.dealSummary:SetPoint("RIGHT", -4, 0)
  self.dealSummary:SetJustifyH("RIGHT")

  self.dealList = CreateList(page, {
    { t = L["Objeto"], w = 230 }, { t = L["Nivel"], w = 36, j = "RIGHT" }, { t = L["Cant."], w = 50, j = "RIGHT" },
    { t = L["Precio /u"], w = 95, j = "RIGHT" }, { t = L["Descuento"], w = 70, j = "RIGHT" },
    { t = L["Beneficio"], w = 110, j = "RIGHT" }, { t = L["Fiable"], w = 55 }, { t = L["Tipo"], w = 80 },
  }, function(deal, button)
    if button == "RightButton" then
      ns.Scanner:RemoveDeal(deal)
      UI:RefreshDeals()
    else
      UI.dealList:Select(deal)
      ns.Buyer:Select(deal)
    end
  end, L["Clic: preparar compra  -  Clic derecho: análisis y búsqueda  -  Mayús+clic derecho: descartar"])
  self.lastScanInfo = Label(page, "", "small", C.dim)
  self.lastScanInfo:SetPoint("TOPLEFT", 0, -36)
  self.lastScanInfo:SetPoint("RIGHT", page, "RIGHT", -220, 0)
  self.lastScanInfo:SetWordWrap(false)
  self.dealList:SetPoint("TOPLEFT", 0, -56)
  self.dealList:SetPoint("BOTTOMRIGHT", 0, 66)

  -- Lo que el filtro ha quitado de la lista, con su motivo (en el mismo sitio que los chollos)
  self.cutList = CreateList(page, {
    { t = L["Objeto"], w = 210 }, { t = L["Nivel"], w = 36, j = "RIGHT" }, { t = L["Precio /u"], w = 85, j = "RIGHT" },
    { t = L["Parecía ganar"], w = 95, j = "RIGHT" }, { t = L["Por qué no sale"], w = 330, flex = true },
  }, function(c)
    UI:ShowItemCard({ itemID = c.itemID, key = c.key, name = c.name, link = c.link })
  end, L["Clic: análisis del objeto  -  Clic derecho: análisis y búsqueda"])
  self.cutList:SetPoint("TOPLEFT", self.dealList)
  self.cutList:SetPoint("BOTTOMRIGHT", self.dealList)
  self.cutList:Hide()
  self.cutBtn = Button(page, "", 210, 20, function()
    UI.showCut = not UI.showCut
    UI:RefreshDeals()
  end, "ghost")
  self.cutBtn:SetPoint("TOPRIGHT", 0, -32)
  Tip(self.cutBtn, "ANCHOR_BOTTOM", L["Quitados por el filtro"],
    L["Parecían chollos por su precio guardado, pero son de nivel bajo, casi nadie quiere sus estadísticas o hay otra"] ..
    L[" pieza igual o mejor más barata. El filtro se cambia en Ajustes."])

  local panel = Panel(page)
  panel:SetPoint("BOTTOMLEFT")
  panel:SetPoint("BOTTOMRIGHT")
  panel:SetHeight(58)
  self.buyInfo = Label(panel, "", "body")
  self.buyInfo:SetPoint("LEFT", 12, 0)
  self.buyInfo:SetPoint("RIGHT", -330, 0)
  self.buyBtn = Button(panel, L["COMPRAR"], 220, 40, function() ns.Buyer:OnBuyClick() end, "primary")
  self.buyBtn:SetPoint("RIGHT", -10, 0)
  self.queueCancel = Button(panel, L["Parar plan"], 80, 22, function() ns.Buyer:CancelQueue() end, "ghost")
  self.queueCancel:SetPoint("RIGHT", self.buyBtn, "LEFT", -8, 0)
  self.queueCancel:Hide()
  -- Plan B: abrir el objeto en la ventana de Blizzard para comprarlo a mano
  self.openInAH = Button(panel, L["Ver en la subasta"], 120, 22, function()
    local d = ns.Buyer.deal
    if d then UI:SearchInAH(d.name or ns.KnownName(d.itemID), d.itemID) end
  end, "ghost")
  self.openInAH:SetPoint("BOTTOMRIGHT", self.buyBtn, "BOTTOMLEFT", -8, 0)
end

-- Hace parpadear el botón COMPRAR mientras hay un plan en marcha
function UI:FlashBuy(on)
  local b = self.buyBtn
  if not b then return end
  if not b.flash then
    local ag = b:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(1) a1:SetToAlpha(0.5) a1:SetDuration(0.5) a1:SetOrder(1)
    local a2 = ag:CreateAnimation("Alpha")
    a2:SetFromAlpha(0.5) a2:SetToAlpha(1) a2:SetDuration(0.5) a2:SetOrder(2)
    ag:SetLooping("REPEAT")
    b.flash = ag
  end
  if on then b.flash:Play() else b.flash:Stop() b:SetAlpha(1) end
end

function UI:SelectDeal(deal)
  if self.dealList then self.dealList:Select(deal) end
end

function UI:RefreshLastScanInfo()
  if not self.lastScanInfo then return end
  local last = ns.Scanner:LastScan()
  if not last then
    self.lastScanInfo:SetText(L["Aún no hay ningún escaneo de esta casa de subastas."])
    return
  end
  local full = last.t and string.format(L["Completo: %s (%s)  -  %s subastas  -  %s objetos%s"],
    date("%d/%m %H:%M", last.t), Ago(last.t), tostring(last.auctions or "?"), tostring(last.items or "?"),
    last.secs and string.format("  -  %ds", last.secs) or "") or L["Sin escaneo completo todavía"]
  local quick = last.quick and string.format(L["  |  Rápido: %s, %d chollos de %d comprobados"], Ago(last.quick.t),
    last.quick.found or 0, last.quick.checked or 0) or ""
  self.lastScanInfo:SetText(full .. quick)
end

-- Nivel de un objeto para las listas: el que pide (en el equipo que no pide ninguno, el estimado)
local function LevelText(itemID, species)
  local b = not species and ns.Gear.Info(itemID)
  if b and (b.kind or b.req > 1) then return tostring(b.lvl), b.lvl end
  return GREY .. "-|r", 0
end

-- Lista de quitados por el filtro: la del último escaneo guardado
function UI:RefreshCut()
  local last = ns.Scanner:LastScan()
  local cut = last and last.cut or {}
  local rows = {}
  for _, c in ipairs(cut) do
    local lvl, n = LevelText(c.itemID)
    rows[#rows + 1] = {
      ref = c, itemID = c.itemID, link = c.link, lines = { ORANGE .. c.why .. "|r" },
      card = { itemID = c.itemID, key = c.key, name = c.name, link = c.link },
      sv = { nil, n, c.best or 0, c.profit or 0 },
      cols = { ns.ItemName(c.itemID, c.name), lvl, M(c.best), GREY .. M(c.profit) .. "|r", c.why },
    }
  end
  self.cutList:SetData(rows, L["El filtro no ha quitado nada en el último escaneo."])
  -- con cada escaneo se vuelve a los chollos
  local stamp = last and (last.t or 0) + (last.quick and last.quick.t or 0)
  if stamp ~= self.cutStamp then self.cutStamp, self.showCut = stamp, false end
  local on = self.showCut and true or false
  self.dealList:SetShown(not on)
  self.cutList:SetShown(on)
  self.cutBtn:SetText(on and L["Volver a los chollos"] or string.format(L["Quitados por el filtro: %d"], #cut))
  self.cutBtn:SetShown(on or #cut > 0)
end

function UI:RefreshDeals()
  if not self.dealList then return end
  ns.Scanner:RestoreDeals()
  self:RefreshLastScanInfo()
  self:RefreshCut()
  self:UpdateBadges()
  local rows, total = {}, 0
  for _, d in ipairs(ns.Scanner.deals) do
    local prof = d.realProfit or d.profit or 0
    total = total + prof
    local lines = {
      string.format(L["Comprar hasta %s /u: %d uds por %s"], M(d.limit), d.qty or 0, M(d.cost)),
    }
    if d.quick then
      lines[#lines + 1] = GREY .. L["Encontrado con el escaneo rápido (comprobado con su búsqueda real).|r"]
    end
    if d.old then
      lines[#lines + 1] = GREY .. L["Del último escaneo guardado: el precio real se vuelve a comprobar al comprar.|r"]
    end
    if d.vendor then
      lines[#lines + 1] = GREEN .. L["Riesgo cero:|r véndelo a cualquier vendedor (NPC) por "] .. M(d.value) .. " /u"
    elseif d.vendorFloor then
      lines[#lines + 1] = GREY .. L["Red de seguridad: si no se vende, un vendedor (NPC) te paga "] .. M(d.vendorFloor) .. " /u|r"
    end
    if d.sellAt then
      lines[#lines + 1] = L["Reventa prudente: "] .. M(d.sellAt) .. " /u" ..
        (d.wall and (GREY .. L["  (muro de la competencia en "] .. M(d.wall) .. ")|r") or "")
    end
    local g = d.gear
    if g then
      lines[#lines + 1] = string.format(L["Por nivel y estadísticas: %d piezas parecidas para %s, a unos %s"], g.n, g.group, M(g.alike))
      if g.rival then lines[#lines + 1] = GREY .. L["Igual o mejor más barata: "] .. g.rival .. " (" .. M(d.wall) .. ")|r" end
    end
    lines[#lines + 1] = string.format(L["Beneficio esperado: %s%s"], M(prof), d.margin and (L["  -  margen "] .. Pct(d.margin)) or "")
    if d.lostDep then
      lines[#lines + 1] = GREY .. L["Ya descontado: "] .. M(d.lostDep) .. L[" de depósito que se pierde si alguna subasta"] ..
        L[" caduca antes de venderse|r"]
    end
    if g then
      lines[#lines + 1] = string.format(L["Probabilidad de venderla en %d días: %s (el beneficio ya cuenta con que puede no venderse)"],
        g.wait, Pct(g.sale))
    else
      lines[#lines + 1] = L["Ventas: "] .. (d.vel and (Vel(d.vel) .. L[" /día"]) or (GREY .. L["aún sin medir|r"])) ..
        L["   Tendencia: "] .. Trend(d.trend) .. L["   Volatilidad: "] .. (d.cv and Pct(d.cv) or "-")
    end
    if d.sp then lines[#lines + 1] = L["Precio real de venta medido: "] .. M(d.sp) end
    for _, w in ipairs(d.why or {}) do lines[#lines + 1] = GREY .. L["Precio rebajado: "] .. w .. "|r" end
    if d.trapNote then lines[#lines + 1] = "|cffc48cff" .. (d.trapBuy and L["Contraataque: "] or L["Ojo: "]) .. "|r" .. d.trapNote end
    for _, w in ipairs(d.warn or {}) do lines[#lines + 1] = ORANGE .. L["Cuidado: "] .. w .. "|r" end
    if d.recipe then
      lines[#lines + 1] = L["|cff6cc4ffPara fabricar:|r "] .. d.recipe .. " (" .. (d.crafter or "?") .. ")"
    end
    local qty = (d.avail and d.qty and d.avail > d.qty) and (d.qty .. GREY .. "/" .. d.avail .. "|r")
      or tostring(d.qty or "?")
    local lvl, lvlN = LevelText(d.itemID, d.species)
    rows[#rows + 1] = {
      ref = d, itemID = d.itemID, link = d.link, lines = lines,
      card = { itemID = d.itemID, key = d.key, name = d.name, species = d.species, suffix = d.suffix, ilvl = d.ilvl, link = d.link },
      sv = { nil, lvlN, d.qty or 0, d.best or 0, (d.mv and d.best and d.mv > 0) and (1 - d.best / d.mv) or 0, prof,
        ({ alta = 3, media = 2, baja = 1 })[d.conf or "baja"] or 0 },
      cols = {
        ns.ItemName(d.itemID, d.name) .. (d.ilvl and (GREY .. " (" .. d.ilvl .. ")|r") or ""), lvl, qty, M(d.best),
        (d.mv and d.best and d.mv > 0) and (GREEN .. "-" .. Pct(1 - d.best / d.mv) .. "|r") or "-",
        Profit(prof), CONF[d.conf or "baja"] or "", d.vendor and (GREEN .. L["tienda (NPC)|r"]) or (GREY .. L[d.source or ""] .. "|r"),
      },
    }
  end
  self.dealList:SetData(rows, L["No hay chollos. Pulsa 'Escanear mercado' (Blizzard permite 1 escaneo completo cada 15 min)."])
  self.dealSummary:SetText(#rows > 0 and string.format(L["%d chollos  -  beneficio total %s"], #rows, Profit(total)) or "")
end

function UI:RefreshBuyPanel()
  if not self.buyBtn then return end
  local B = ns.Buyer
  local st, deal, plan = B.state, B.deal, B.plan
  local name = deal and ns.ItemName(deal.itemID, deal.name) or ""
  local text, btn, enabled = GREY .. L["Elige un chollo de la lista y pulsa COMPRAR.|r"], L["COMPRAR"], false
  if not ns.ahOpen and (st == "idle" or st == "done" or st == "none") then
    text = GREY .. L["Estás viendo el último escaneo guardado. Abre la casa de subastas para escanear o comprar.|r"]
  end
  if st == "searching" then
    text = L["Buscando subastas de "] .. name .. "..."
  elseif st == "none" and B.noAnswer then
    text = ORANGE .. L["La casa de subastas no ha contestado a la búsqueda. Prueba otra vez."] .. "|r"
  elseif st == "none" then
    text = L["Ya no quedan subastas de "] .. name .. L[" por debajo de "] .. M(deal.limit) .. " /u."
  elseif st == "ready" and plan then
    text = string.format(L["%s\n%d uds por %s  -  hasta %s /u"], name, plan.qty, M(plan.total), M(deal.limit))
    if plan.profit then text = text .. L["  -  beneficio "] .. Profit(plan.profit) end
    if plan.isCommodity then
      btn = L["COMPRAR "] .. plan.qty
    else
      local a = plan.auctions[1]
      if a and a.oneByOne then
        btn = L["COMPRAR 1 ("] .. M(a.unit) .. ")"
        text = text .. "\n" .. GREY .. L["Aquí cada clic compra 1 unidad (son subastas sueltas). Pulsa una vez por unidad.|r"]
      else
        btn = L["COMPRAR "] .. (a and M(a.total) or "")
      end
    end
    enabled = true
  elseif st == "pricing" then
    text = L["Pidiendo el precio final al servidor..."]
  elseif st == "confirm" and plan then
    text = string.format(L["%s\nPrecio final: %d uds por %s"], name, plan.qty, M(plan.total))
    btn, enabled = L["CONFIRMAR"], true
  elseif st == "buying" then
    text = L["Comprando... esperando la confirmación del servidor"]
  elseif st == "done" then
    text = GREEN .. L["Comprado.|r "] .. (B.queue and L["Pasando al siguiente del plan..."] or L["Elige otro chollo."])
  end
  local pos, total = B:QueueInfo()
  if pos then text = string.format(L["|cff6cc4ffPlan %d/%d|r  "], math.min(pos, total), total) .. text end
  self:FlashBuy(pos ~= nil and enabled)
  self.queueCancel:SetShown(pos ~= nil)
  self.openInAH:SetShown(deal ~= nil and ns.ahOpen)
  self.buyInfo:SetText(text)
  self.buyBtn:SetText(btn)
  self.buyBtn:SetEnabled(enabled and ns.ahOpen)
end

------------------------------------------------------------------------
-- COMPRAR > Mercado: buscar en lo guardado, como en la casa de subastas pero desde cualquier sitio (Market.lua)
------------------------------------------------------------------------
-- Caja que admite objetos: arrastrados o con mayús+clic mientras escribes en ella. text(enlace) = lo que se escribe
-- (por defecto, el propio enlace)
local function AcceptLinks(box, text)
  local function put(link) box:SetText(text and text(link) or link) end
  local function grab()
    local kind, _, link = GetCursorInfo()
    if kind == "item" and link then put(link) ClearCursor() end
  end
  box:SetScript("OnReceiveDrag", grab)
  box:SetScript("OnMouseDown", grab)
  local function insertLink(link)
    if link and box:HasFocus() then put(link) end
  end
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", insertLink) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink) end
end

local CAT_W, CAT_H = 150, 22
-- Orden de las categorías (como la ventana de Blizzard); las que no estén aquí van detrás
local CLASS_ORDER = { [2] = 1, [4] = 2, [1] = 3, [3] = 4, [8] = 5, [0] = 6, [16] = 7, [7] = 8, [9] = 9, [19] = 10,
  [17] = 11, [12] = 12, [15] = 13 }

function UI:BuildMarket(page)
  self.market = { src = nil, gone = false, open = false }
  local tb = Toolbar(page)
  local box = EditBox(tb, 300)
  box:SetPoint("LEFT")
  box:SetTextInsets(24, 6, 0, 0)
  local glass = St.Icon(box, "search", 13, C.faint)
  glass:SetPoint("LEFT", 7, 0)
  local hint = Label(box, L["Nombre del objeto..."], "hint")
  hint:SetPoint("LEFT", 24, 0)
  AcceptLinks(box, ns.LinkName)
  box:SetScript("OnTextChanged", function(self)
    hint:SetShown((self:GetText() or "") == "")
    -- se busca al dejar de escribir un momento
    local token = {}
    UI.marketToken = token
    C_Timer.After(0.25, function() if UI.marketToken == token then UI:RefreshMarket() end end)
  end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() UI:RefreshMarket() end)
  self.marketBox = box
  local clear = Button(tb, L["Limpiar"], 74, 24, function()
    local m = UI.market
    m.class, m.sub, m.open = nil, nil, false
    box:SetText("")
    box:ClearFocus()
    UI:RefreshMarket()
  end, "ghost")
  clear:SetPoint("LEFT", box, "RIGHT", 6, 0)
  self.marketSeg = Segmented(tb, { { "all", L["Todo"] }, { "own", L["Mis escaneos"] }, { "shared", L["Compartido"] } }, function(id)
    UI.market.src = id ~= "all" and id or nil
    UI:RefreshMarket()
  end, 100)
  self.marketSeg:SetPoint("RIGHT")

  self.marketInfo = Label(page, "", "small", C.dim)
  self.marketInfo:SetPoint("TOPLEFT", 0, -38)
  self.marketInfo:SetPoint("RIGHT", page, "RIGHT", -240, 0)
  self.marketInfo:SetWordWrap(false)
  local gone = Switch(page, function(self)
    UI.market.gone = self:GetChecked()
    UI:RefreshMarket()
  end)
  gone:SetPoint("TOPRIGHT", 0, -35)
  self.marketGone = gone
  local gl = Label(page, L["Incluir lo que ya no está a la venta"], "small", C.dim)
  gl:SetPoint("RIGHT", gone, "LEFT", -8, 0)

  -- Categorías
  local cats = Panel(page, true)
  cats:SetPoint("TOPLEFT", 0, -60)
  cats:SetPoint("BOTTOMLEFT")
  cats:SetWidth(CAT_W)
  local cbox = CreateFrame("Frame", nil, cats, "WowScrollBoxList")
  cbox:SetPoint("TOPLEFT", 1, -3)
  cbox:SetPoint("BOTTOMRIGHT", -14, 3)
  local bar = CreateFrame("EventFrame", nil, cats, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", cbox, "TOPRIGHT", 2, -2)
  bar:SetPoint("BOTTOMLEFT", cbox, "BOTTOMRIGHT", 2, 2)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(CAT_H)
  view:SetElementInitializer("Button", function(row, d)
    if not row.label then
      row:SetHeight(CAT_H)
      row.sel = St.Fill(row, C.active, "BORDER", 0)
      St.Fill(row, { 1, 1, 1, 0.06 }, "HIGHLIGHT", 0)
      row.count = Label(row, "", "hint")
      row.count:SetPoint("RIGHT", -4, 0)
      row.count:SetJustifyH("RIGHT")
      row.label = Label(row, "", "small")
      row.label:SetWordWrap(false)
      row:SetScript("OnClick", function(self) UI:PickCategory(self.data) end)
    end
    row.data = d
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", d.sub and 20 or 8, 0)
    row.label:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    row.label:SetText(d.name)
    row.count:SetText(tostring(d.n))
    local c = d.on and C.text or C.dim
    row.label:SetTextColor(c[1], c[2], c[3])
    row.sel:SetShown(d.on)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(cbox, bar, view)
  self.marketCats = cbox

  self.marketList = CreateList(page, {
    { t = L["Objeto"], w = 190 }, { t = L["Más barato"], w = 106, j = "RIGHT" }, { t = L["Cant."], w = 48, j = "RIGHT" },
    { t = L["Mercado"], w = 88, j = "RIGHT" }, { t = L["Ventas/día"], w = 62, j = "RIGHT" },
    { t = L["Visto"], w = 72, j = "RIGHT" }, { t = L["De"], w = 36 },
  }, function(r)
    UI:ShowItemCard(UI:MarketCard(r), false)
  end, L["Clic: historial y análisis  -  Clic derecho: además, buscarlo en la subasta"], 1, PAGE_W - CAT_W - 8)
  self.marketList.search:Hide() -- ya está el buscador de arriba
  self.marketList:SetPoint("TOPLEFT", CAT_W + 8, -60)
  self.marketList:SetPoint("BOTTOMRIGHT")
end

function UI:PickCategory(d)
  local m = self.market
  if d.sub then
    m.sub = m.sub ~= d.sub and d.sub or nil
  elseif not d.class then
    m.class, m.sub, m.open = nil, nil, false
  elseif m.class == d.class and not m.sub then
    m.open = not m.open -- otro clic en la misma: plegar o desplegar sus subcategorías
  else
    m.class, m.sub, m.open = d.class, nil, true
  end
  self:RefreshMarket()
end

function UI:MarketCard(r)
  local e = r.e
  return { itemID = e.itemID, key = e.key, name = e.name, species = e.species, suffix = e.suffix, ilvl = e.ilvl,
    src = self.market.src }
end

-- Fila de la lista (Market.lua la pide para cada objeto encontrado, poco a poco)
function UI:MarketRow(r)
  local e, last, st, x = r.e, r.last, r.st or {}, r.x
  local min, qty = last.min, last.qty or 0
  local onlyBid = r.only and not x.mp
  -- las tuyas y las de puja son del último escaneo: se suman si lo que se ve es de ese escaneo, no de otro jugador
  if x and not last.shared then
    qty = qty + (x.bq or 0) + (x.mq or 0)
    if x.mp then min = math.min(min or x.mp, x.mp) end
  end
  local bait = not onlyBid and last.min and st.mv and last.min > st.mv * ns.PriceDB.BAIT_X
  local lines = {
    string.format(L["Visto por última vez: %s (%s)"], Ago(math.min(last.t, time())),
      last.shared and L["escaneo de otro jugador"] or L["tu escaneo"]),
  }
  if not r.only then lines[2] = string.format(L["%d uds a la venta desde %s /u"], last.qty or 0, M(last.min)) end
  if x and x.bn then
    lines[#lines + 1] = string.format(L["Solo con puja: %d uds en %d subastas, desde %s /u"], x.bq, x.bn, M(x.bp))
  end
  if x and x.mn then
    lines[#lines + 1] = string.format(L["Tuyas: %d uds en %d subastas, desde %s /u"], x.mq, x.mn, M(x.mp))
  end
  if st.mv then
    lines[#lines + 1] = string.format(L["Valor de mercado: %s  -  %d días de datos"], M(st.mv), st.days or 0) ..
      ((st.shared or 0) > 0 and (GREY .. string.format(L["  (%d de otros jugadores)"], st.shared) .. "|r") or "")
    lines[#lines + 1] = L["Tendencia: "] .. Trend(st.trend)
  end
  if bait then
    lines[#lines + 1] = "|cffc48cff" .. L["Solo queda a más de 2,5 veces lo normal (suele ser para bots): ese precio no cuenta."] .. "|r"
  end
  r.row = {
    ref = r, itemID = e.itemID, lines = lines, card = self:MarketCard(r),
    icon = e.species and C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID
      and select(2, C_PetJournal.GetPetInfoBySpeciesID(e.species)) or nil,
    sv = { r.sort, min or 0, qty, st.mv or 0, st.vel or -1, last.t, last.shared and 1 or 0 },
    cols = { (e.name or ns.ItemName(e.itemID)) .. (e.ilvl and (GREY .. " (" .. e.ilvl .. ")|r") or ""),
      onlyBid and (GREY .. L["puja"] .. "|r " .. M(min)) or bait and min == last.min and ("|cffc48cff" .. M(min) .. "|r") or M(min),
      tostring(qty), M(st.mv), Vel(st.vel),
      Ago(math.min(last.t, time())), last.shared and L["|cff6cc4ffotros|r"] or L["ti"] },
  }
end

function UI:RefreshMarket()
  if not self.marketList then return end
  local m = self.market
  self.marketToken, self.marketDirty = nil, false
  self.marketRev, self.marketAt = ns.PriceDB.rev, GetTime()
  self.marketSeg:SetActive(m.src or "all")
  self:MarketStatus()
  ns.Market:Query({ text = self.marketBox:GetText(), src = m.src, gone = m.gone, class = m.class, sub = m.sub,
    each = function(r) UI:MarketRow(r) end }, function(res)
    local rows = {}
    for i, r in ipairs(res.rows) do rows[i] = r.row end
    UI.marketRes = res
    UI:MarketCategories(res)
    local empty
    if res.total > 0 then empty = L["Nada coincide con la búsqueda."]
    elseif m.src == "own" then empty = L["Aún no tienes escaneos tuyos. Se hace uno solo al abrir la casa de subastas."]
    elseif m.src == "shared" then empty = L["Aún no ha llegado nada de otros jugadores. Se pide solo al entrar al juego: hace falta que haya alguien conectado con un escaneo de las últimas 24 h."]
    else empty = L["Aún no hay datos del mercado. Llegan solos si hay otros jugadores con DealScout conectados, o abre la casa de subastas una vez."] end
    UI.marketList:SetData(rows, empty)
    UI:MarketStatus()
  end)
end

function UI:MarketCategories(res)
  local m, list = self.market, {}
  local total, classes = 0, {}
  for class, c in pairs(res.classes) do
    total = total + c.n
    classes[#classes + 1] = class
  end
  -- la elegida sigue a la vista aunque la búsqueda no encuentre nada en ella
  if m.class and not res.classes[m.class] then classes[#classes + 1] = m.class end
  table.sort(classes, function(a, b)
    local x, y = CLASS_ORDER[a] or 100 + a, CLASS_ORDER[b] or 100 + b
    return x < y
  end)
  list[1] = { name = L["Todas"], n = total, on = m.class == nil }
  for _, class in ipairs(classes) do
    local c = res.classes[class] or { n = 0, subs = {} }
    list[#list + 1] = { class = class, name = ns.Market.ClassName(class) or tostring(class), n = c.n,
      on = m.class == class and not m.sub }
    if m.class == class and m.open then
      local subs = {}
      for sub, n in pairs(c.subs) do
        subs[#subs + 1] = { class = class, sub = sub, n = n, on = m.sub == sub,
          name = ns.Market.ClassName(class, sub) or tostring(sub) }
      end
      table.sort(subs, function(a, b) return a.sub < b.sub end)
      for _, s in ipairs(subs) do list[#list + 1] = s end
    end
  end
  self.marketCats:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
end

-- De cuándo son los datos y cómo va la descarga
function UI:MarketStatus()
  local own, shared, state = ns.Sync:MarketInfo()
  local parts = {}
  if self.marketRes then parts[1] = string.format(L["%d objetos"], #self.marketRes.rows) end
  parts[#parts + 1] = L["Tu escaneo: "] .. (own and Ago(math.min(own, time())) or L["ninguno"])
  parts[#parts + 1] = L["Compartido: "] .. (shared and Ago(math.min(shared, time())) or L["ninguno"])
  if state == "getting" then parts[#parts + 1] = "|cff6cc4ff" .. L["descargando de otros jugadores..."] .. "|r"
  elseif state == "asking" then parts[#parts + 1] = "|cff6cc4ff" .. L["pidiendo el último escaneo..."] .. "|r" end
  local names = ns.Market:NamesPending()
  if names > 0 then parts[#parts + 1] = string.format(L["cargando %d nombres"], names) end
  self.marketInfo:SetText(table.concat(parts, "  -  "))
end

-- Cada segundo con la página a la vista: rehace la lista si han llegado precios o nombres (como mucho cada 3 s)
function UI:MarketTick()
  self:MarketStatus()
  if ns.Market.task or GetTime() - (self.marketAt or 0) < 3 then return end
  if self.marketDirty or self.marketRev ~= ns.PriceDB.rev then self:RefreshMarket() end
end

function UI:OpenMarket(text)
  self:Build()
  self.frame:Show()
  self.tabChosen = true
  self.marketBox:SetText(text or "")
  self:ShowTab("market")
end

------------------------------------------------------------------------
-- COMPRAR > Vigilancia
------------------------------------------------------------------------
function UI:BuildWatch(page)
  local tb = Toolbar(page)
  local l1 = Label(tb, L["Objeto"], "label")
  l1:SetPoint("LEFT")
  local item = EditBox(tb, 260)
  item:SetPoint("LEFT", l1, "RIGHT", 8, 0)
  AcceptLinks(item)
  local l2 = Label(tb, L["Precio máx /u"], "label")
  l2:SetPoint("LEFT", item, "RIGHT", 14, 0)
  local price
  local function DoAdd()
    local txt = item:GetText()
    if txt == "" then return end
    ns.Scanner:AddWatch(txt, price:GetValue())
    item:SetText("") price:SetValue(nil)
    item:ClearFocus()
  end
  price = MoneyInput(tb, DoAdd)
  price:SetPoint("LEFT", l2, "RIGHT", 8, 0)
  self.watchPriceBox, self.watchItemBox = price, item
  local add = Button(tb, L["Añadir"], 90, 24, DoAdd, "primary")
  add:SetPoint("LEFT", price, "RIGHT", 4, 0)
  local hint = Label(page, L["Mayús+clic o arrastra un objeto. Precio en oro, plata y cobre; vacío = usa el % de chollo de Ajustes."],
    "hint")
  hint:SetPoint("TOPLEFT", 0, -34)

  self.watchList = CreateList(page, {
    { t = L["Objeto"], w = 260 }, { t = L["Precio máx"], w = 120, j = "RIGHT" },
    { t = L["Mercado"], w = 110, j = "RIGHT" }, { t = L["Más barato"], w = 110, j = "RIGHT" },
    { t = L["Ventas/día"], w = 80, j = "RIGHT" },
  }, function(key, button)
    if button == "RightButton" then ns.Scanner:RemoveWatch(key) end
  end, L["Clic derecho: análisis y búsqueda  -  Mayús+clic derecho: quitar"])
  self.watchList:SetPoint("TOPLEFT", 0, -52)
  self.watchList:SetPoint("BOTTOMRIGHT")
end

function UI:RefreshWatch()
  if not self.watchList then return end
  local rows = {}
  for key, e in pairs(ns.db.watchlist) do
    local st = ns.PriceDB:GetStats(key)
    rows[#rows + 1] = {
      ref = key, itemID = e.itemID,
      card = { itemID = e.itemID, key = key, name = e.name, species = e.species, suffix = e.suffix },
      sv = { nil, e.maxPrice or 0, st and st.mv or 0, st and st.min or 0, st and st.vel or 0 },
      cols = { ns.ItemName(e.itemID, e.name), e.maxPrice and M(e.maxPrice) or (GREY .. L["% mercado|r"]),
        M(st and st.mv), M(st and st.min), Vel(st and st.vel) },
    }
  end
  table.sort(rows, function(a, b) return tostring(a.cols[1]) < tostring(b.cols[1]) end)
  self.watchList:SetData(rows, L["Añade cualquier objeto con tu precio máximo y DealScout lo buscará por ti."])
end

------------------------------------------------------------------------
-- INVERTIR: el mejor reparto de tu oro
------------------------------------------------------------------------
function UI:BuildInvest(page)
  local P = ns.Portfolio
  local tb = Toolbar(page)
  local l = Label(tb, L["Presupuesto (oro)"], "label")
  l:SetPoint("LEFT")
  local budget = EditBox(tb, 100)
  budget:SetPoint("LEFT", l, "RIGHT", 8, 0)
  budget:SetScript("OnEnterPressed", function(self) self:ClearFocus() UI:RefreshInvest() end)
  -- si escribes tú la cantidad, se respeta al cambiar de página (borrarla o "Todo mi oro" vuelve a lo que llevas)
  budget:SetScript("OnTextChanged", function(self, user)
    if user then UI.investTyped = (self:GetText() or "") ~= "" end
  end)
  self.investBudget = budget
  local all = Button(tb, L["Todo mi oro"], 96, 24, function()
    UI.investTyped = nil
    budget:SetText(tostring(math.floor(GetMoney() / 10000)))
    UI:RefreshInvest()
  end)
  all:SetPoint("LEFT", budget, "RIGHT", 6, 0)
  local items = {}
  for _, st in ipairs(P.STRATEGIES) do items[#items + 1] = { st.id, st.name } end
  self.investSeg = Segmented(tb, items, function(id)
    P.strategyId = id
    UI:RefreshInvest()
  end, 100)
  self.investSeg:SetPoint("RIGHT")

  self.investDesc = Label(page, "", "small", C.dim)
  self.investDesc:SetPoint("TOPLEFT", 0, -36)
  self.investDesc:SetPoint("RIGHT", page, "RIGHT", 0, 0)

  self.investTiles = Tiles(page, { { "spent", L["Inversión"] }, { "profit", L["Beneficio esperado"] },
    { "roi", L["Rentabilidad"] }, { "days", L["Venta media"] }, { "risk", L["Riesgo"] } }, -54)

  self.investList = CreateList(page, {
    { t = "", w = 16 }, { t = L["Objeto"], w = 210 }, { t = L["Cant."], w = 55, j = "RIGHT" },
    { t = L["Hasta /u"], w = 90, j = "RIGHT" }, { t = L["Coste"], w = 95, j = "RIGHT" },
    { t = L["Beneficio"], w = 95, j = "RIGHT" }, { t = L["Rent."], w = 50, j = "RIGHT" },
    { t = L["Venta"], w = 55, j = "RIGHT" }, { t = L["Riesgo"], w = 50 },
  }, function(row)
    P:Toggle(row.key)
    UI:RefreshInvest()
  end, L["Clic: quitar/poner del plan (el oro se reparte de nuevo)  -  Clic derecho: análisis"], 2)
  self.investList:SetPoint("TOPLEFT", 0, -114)
  self.investList:SetPoint("BOTTOMRIGHT", 0, 48)

  local reset = Button(page, L["Volver a incluir todo"], 160, 26, function() P:ResetExclusions() UI:RefreshInvest() end, "ghost")
  reset:SetPoint("BOTTOMLEFT", 0, 6)
  self.investAge = Label(page, "", "hint")
  self.investAge:SetPoint("LEFT", reset, "RIGHT", 10, 0)
  local go = Button(page, L["COMPRAR PLAN"], 220, 38, function() ns.Portfolio:Execute() end, "primary")
  go:SetPoint("BOTTOMRIGHT")
  self.investGo = go
end

function UI:RefreshInvest(reset)
  if not self.investList then return end
  local P = ns.Portfolio
  if ((reset and not self.investTyped) or self.investBudget:GetText() == "") and not self.investBudget:HasFocus() then
    self.investBudget:SetText(tostring(math.floor(GetMoney() / 10000)))
  end
  local budget = (tonumber(((self.investBudget:GetText() or ""):gsub(",", "."))) or 0) * 10000
  local plan = P:Build(budget, P.strategyId)
  self.investSeg:SetActive(P.strategyId)
  self.investDesc:SetText(plan.strategy.desc)

  local rows, included = {}, {}
  for _, r in ipairs(plan.rows) do
    included[r.key] = true
    local lines = {
      string.format(L["Comprar %d uds entre %s y %s /u"], r.qty, M(r.minP), M(r.maxP)),
      L["Reventa neta (tras comisión): "] .. M(r.value) .. " /u",
      L["Ventas: "] .. Vel(r.vel) .. L[" /día"] .. (r.days and string.format(L["  -  lo venderías todo en ~%.1f días"], r.days) or ""),
    }
    if r.o.c then lines[#lines + 1] = L["Para fabricar: "] .. (r.o.c.recipe or "?") end
    rows[#rows + 1] = {
      ref = r, itemID = r.o.id, lines = lines,
      card = { itemID = r.o.id, key = r.key, name = r.o.n, species = r.o.sp, suffix = r.o.sf },
      sv = { 1, nil, r.qty, r.maxP, r.cost, r.profit, r.roi, r.days or 999, ({ bajo = 1, medio = 2, alto = 3 })[r.riskLabel] or 0 },
      cols = { CHECK_ON, ns.ItemName(r.o.id, r.o.n), tostring(r.qty), M(r.maxP), M(r.cost), Profit(r.profit),
        Pct(r.roi), r.days and string.format("%.1fd", r.days) or (GREY .. "?|r"), RISK[r.riskLabel] or "" },
    }
  end
  for key in pairs(P.excluded) do
    if not included[key] then
      local id = tonumber(key:match("^(%d+)"))
      rows[#rows + 1] = { ref = { key = key }, itemID = id, sv = { 0, nil, 0, 0, 0, -1e12, -1, 1e9, 9 },
        cols = { CHECK_OFF, GREY .. ns.ItemName(id) .. "|r", "", "", "", GREY .. L["quitado|r"], "", "", "" } }
    end
  end

  local t = self.investTiles
  t.spent:Set(Big(plan.spent))
  t.profit:Set(Profit(plan.profit))
  t.roi:Set(GREEN .. Pct(plan.roi) .. "|r")
  t.days:Set(plan.days and string.format(L["%.1f días"], plan.days) or "-")
  local risk = "-"
  if plan.spent > 0 then
    risk = plan.riskyShare > 0.3 and (ORANGE .. L["alto|r"]) or plan.riskyShare > 0.1 and (YELLOW .. L["medio|r"]) or (GREEN .. L["bajo|r"])
  end
  t.risk:Set(risk)

  local oppsTime = plan.oppsTime
  self.investAge:SetText(oppsTime and string.format(L["Escaneo de hace %d min  -  sobran %s sin invertir"],
    math.floor((time() - oppsTime) / 60), M(math.max(0, plan.budget - plan.spent))) or "")
  local empty
  if not oppsTime then empty = L["Haz un escaneo (completo o rápido) en Chollos para calcular el plan."]
  elseif budget <= 0 then empty = L["Escribe cuánto oro quieres invertir."]
  else empty = L["Con esta estrategia no hay compras que merezcan la pena ahora. Prueba otra."] end
  self.investList:SetData(rows, empty)
  -- siempre se puede pulsar: si no se puede comprar, el botón explica por qué
  self.investGo:SetText(#plan.rows > 0 and (ns.ahOpen and L["COMPRAR PLAN"] or L["COMPRAR PLAN (abre la subasta)"]) or L["COMPRAR PLAN"])
end

------------------------------------------------------------------------
-- VENDER > Mis bolsas
------------------------------------------------------------------------
function UI:BuildSell(page)
  local tb = Toolbar(page)
  local analyze = Button(tb, L["Analizar precios"], 160, 28, function() ns.Seller:Analyze() end, "primary")
  analyze:SetPoint("LEFT")
  local read = Button(tb, L["Leer bolsas"], 110, 28, function() ns.Seller:ScanBags() end)
  read:SetPoint("LEFT", analyze, "RIGHT", 6, 0)
  local dur
  dur = Button(tb, "", 130, 28, function()
    ns.settings.postDuration = ((ns.settings.postDuration or 0) + 1) % 4 -- auto -> 1 -> 2 -> 3 -> auto
    dur:SetText(L["Duración: "] .. ns.DurationLabel(ns.settings.postDuration))
    -- una publicación pendiente de confirmar se pidió con la duración anterior: se descarta
    -- y el siguiente clic la vuelve a pedir con la nueva (y con su depósito)
    if ns.Seller.pending then ns.Seller:DropPending(L["has cambiado la duración"]) end
    for _, it in ipairs(ns.Seller.items or {}) do if not it.manual then ns.Seller:ComputePrice(it) end end
    UI:RefreshSell()
  end)
  dur:SetPoint("LEFT", read, "RIGHT", 6, 0)
  dur:SetText(L["Duración: "] .. ns.DurationLabel(ns.settings.postDuration or 0))
  Tip(dur, "ANCHOR_BOTTOM", L["Duración de las subastas"],
    L["Auto: DealScout elige para cada objeto la que más gana contando el depósito, que se pierde"] ..
    L[" si no se vende. Más larga = más tiempo a la venta pero más depósito en juego."] .. "\n" ..
    string.format(L["Este juego: %s, %s y %s."], ns.DurationLabel(1), ns.DurationLabel(2), ns.DurationLabel(3)))
  self.sellDurBtn = dur
  local unignore = Button(tb, L["Mostrar ignorados"], 130, 24, function()
    wipe(ns.db.ignoreSell)
    ns.Seller:ScanBags()
  end, "ghost")
  unignore:SetPoint("RIGHT")

  self.sellList = CreateList(page, {
    { t = L["Objeto"], w = 178 }, { t = L["Cant."], w = 45, j = "RIGHT" },
    { t = L["Mercado"], w = 85, j = "RIGHT" }, { t = L["Más barato"], w = 85, j = "RIGHT" },
    { t = L["Te costó"], w = 80, j = "RIGHT" }, { t = L["Precio óptimo"], w = 95, j = "RIGHT" }, { t = L["Dur."], w = 44, j = "RIGHT" },
    { t = L["Estado"], w = 175, flex = true },
  }, function(it, button)
    if button == "RightButton" then
      ns.db.ignoreSell[it.key] = true
      ns.Seller:ScanBags()
    else
      UI.sellList:Select(it)
      UI.sellSelected = it
      UI.sellPriceBox:SetValue(it.price)
    end
  end, L["Clic: seleccionar  -  Clic derecho: análisis y búsqueda  -  Mayús+clic derecho: no vender nunca"])
  self.sellList:SetPoint("TOPLEFT", 0, -38)
  self.sellList:SetPoint("BOTTOMRIGHT", 0, 50)

  local l = Label(page, L["Precio por unidad"], "label")
  l:SetPoint("BOTTOMLEFT", 0, 16)
  local function Fix()
    if not UI.sellSelected then return ns.Print(L["Selecciona antes un objeto de la lista."]) end
    local v = UI.sellPriceBox:GetValue()
    if not v then return ns.Print(L["Pon el precio en oro, plata y cobre (o pulsa Auto)."]) end
    ns.Seller:SetManualPrice(UI.sellSelected, v)
  end
  local pb = MoneyInput(page, Fix)
  pb:SetPoint("LEFT", l, "RIGHT", 8, 0)
  self.sellPriceBox = pb
  local set = Button(page, L["Fijar"], 56, 24, Fix)
  set:SetPoint("LEFT", pb, "RIGHT", 4, 0)
  local auto = Button(page, L["Auto"], 52, 24, function()
    if not UI.sellSelected then return end
    ns.Seller:SetManualPrice(UI.sellSelected, nil)
    UI.sellPriceBox:SetValue(UI.sellSelected.price)
  end, "ghost")
  auto:SetPoint("LEFT", set, "RIGHT", 4, 0)
  self.sellAutoBtn = auto
  Tip(auto, "ANCHOR_TOP", L["Volver al precio óptimo de DealScout"])
  local postSel = Button(page, L["Publicar seleccionado"], 160, 28, function()
    if UI.sellSelected then ns.Seller:Post(UI.sellSelected) UI:RefreshSell() end
  end)
  postSel:SetPoint("LEFT", auto, "RIGHT", 12, 0)
  local postNext = Button(page, L["PUBLICAR SIGUIENTE"], 220, 38, function()
    ns.Seller:PostNext()
    UI:RefreshSell()
  end, "primary")
  postNext:SetPoint("BOTTOMRIGHT", 0, 3)
  self.sellPostNextBtn = postNext
end

function UI:RefreshSell()
  if not self.sellList then return end
  if self.sellDurBtn then self.sellDurBtn:SetText(L["Duración: "] .. ns.DurationLabel(ns.settings.postDuration or 0)) end
  if self.sellPostNextBtn then
    -- el juego pidió confirmar una publicación: el botón grande la confirma
    self.sellPostNextBtn:SetText(ns.Seller.pending and L["CONFIRMAR PUBLICACIÓN"] or L["PUBLICAR SIGUIENTE"])
  end
  -- al releer las bolsas los objetos son tablas nuevas: la selección sigue en el mismo objeto
  if self.sellSelected then
    self.sellSelected = (ns.Seller.byKey or {})[self.sellSelected.id or self.sellSelected.key]
    self.sellList.selected = self.sellSelected
  end
  local rows = {}
  for _, it in ipairs(ns.Seller.items) do
    local st = ns.PriceDB:GetStats(it.key)
    local lines, inf = {}, it.info
    if it.manual and it.priceWarn then
      lines[#lines + 1] = L["|cffffb35cPrecio a mano "] .. M(it.price) .. " /u: " .. it.priceWarn .. ".|r"
    end
    if inf then
      lines[#lines + 1] = L["|cff6cc4ffPrecio óptimo:|r "] .. M(it.price) .. " /u"
      if inf.byStats then
        lines[#lines + 1] = GREY .. string.format(L["Lo normal: %s, por las piezas parecidas (nivel y estadísticas) a la venta|r"], M(inf.ref))
      end
      lines[#lines + 1] = string.format(L["Venderías ~%.1f de %d uds en %d días (demanda %s)"],
        inf.expQ or 0, it.qty, inf.horizon or 0, L[inf.demandSrc or "?"])
      lines[#lines + 1] = string.format(L["Competencia por delante: %d de %d uds"],
        math.floor((inf.ahead or 0) + 0.5), inf.totalComp or 0)
      if inf.eta then lines[#lines + 1] = string.format(L["Tiempo estimado para venderlo todo: %.1f días"], inf.eta) end
      lines[#lines + 1] = L["Beneficio esperado: "] .. M(inf.exp) .. L["   Suelo: "] .. M(inf.floor)
      if inf.duration then
        lines[#lines + 1] = string.format(L["Duración: %s%s  -  depósito %s%s (se devuelve si se vende)"],
          ns.DurationLabel(inf.duration), inf.auto and L[" (la mejor)"] or "", M(inf.deposit),
          inf.depositSrc == "estimado" and L[" estimado"] or "")
        if (inf.lostDeposit or 0) > 0 then
          lines[#lines + 1] = GREY .. L["Depósito que puedes perder si no se vende todo: "] .. M(inf.lostDeposit) ..
            ((inf.posts or 1) > 1 and string.format(L[" (%d publicaciones en %d días)"], inf.posts, inf.horizon or 0) or "") .. "|r"
        end
        local mt, ui = ns.Seller.maintenance, ns.AHUpdateInfo()
        if ui then
          lines[#lines + 1] = L["|cffffb35cAviso del juego: actualización de la casa de subastas en el mantenimiento"] ..
            L[" semanal; "] .. ns.AHUpdateText(ui) .. L[". Lo que siga a la venta entonces vuelve antes y pierdes"] ..
            L[" el depósito.|r"]
          if inf.auto then lines[#lines + 1] = GREY .. L["La duración elegida ya lo tiene en cuenta.|r"] end
        elseif mt and time() - mt < 24 * 3600 then
          lines[#lines + 1] = L["|cffffb35cAviso del juego: actualización en el mantenimiento semanal. Lo que no se venda"] ..
            L[" para entonces vuelve antes y pierdes el depósito (una duración corta arriesga menos).|r"]
        end
        if inf.auto and inf.durs and #inf.durs > 1 then
          local parts = {}
          for _, d in ipairs(inf.durs) do
            parts[#parts + 1] = ns.DurationLabel(d.idx) .. " " .. (d.best and M(d.best.exp) or "-")
          end
          lines[#lines + 1] = GREY .. L["Comparado: "] .. table.concat(parts, "  -  ") .. "|r"
        end
      end
      if inf.highMarket then
        lines[#lines + 1] = string.format(L["|cffffb35cHoy lo más barato está a %.1f veces su precio normal (%s).|r"],
          inf.highMarket, M(inf.ref))
        lines[#lines + 1] = L["DealScout no pasa de "] .. M(inf.cap) .. L[" (tope de Ajustes) por si es una subida pasajera."] ..
          L[" Si crees que se mantiene, fija tú el precio."]
      end
    elseif not it.analyzed then
      lines[#lines + 1] = L["Pulsa 'Analizar precios' para calcular el precio óptimo con la competencia real."]
    end
    lines[#lines + 1] = L["Ventas: "] .. Vel(st and st.vel) .. L[" /día   Tendencia: "] .. Trend(st and st.trend)
    if it.cost and it.hold then
      lines[#lines + 1] = string.format(L["|cff6cc4ffLo compraste:|r %d uds en stock a %s /u (%s)"], it.hold.qty,
        M(it.cost), Ago(it.hold.oldest))
      if it.margin then
        lines[#lines + 1] = L["A este precio ganas "] .. Profit(it.margin) .. " /u (" ..
          string.format("%+d%%", math.floor(100 * it.margin / math.max(1, it.cost) + 0.5)) .. L[" tras comisión y depósito)"]
      end
      if not ns.settings.sellBelowCost then
        lines[#lines + 1] = GREY .. L["No se baja de lo que pagaste (puedes permitirlo en Ajustes).|r"]
      end
    elseif it.lastCost then
      lines[#lines + 1] = string.format(L["|cff6cc4ffTu última compra:|r %s /u (%s)"], M(it.lastCost), Ago(it.lastCostT))
      lines[#lines + 1] = GREY .. L["El registro cuenta esas unidades como ya vendidas: no limita el precio.|r"]
    end
    if it.vendorPrice then
      lines[#lines + 1] = L["Un vendedor (NPC) te paga "] .. M(it.vendorPrice) .. " /u" ..
        (it.vendorBetter and (GREEN .. L["  -> mejor véndelo al NPC|r"]) or "")
    end
    rows[#rows + 1] = {
      ref = it, itemID = it.itemID, link = it.link, lines = lines,
      sv = { nil, it.qty, st and st.mv or 0, it.lowest or 0, it.cost or it.lastCost or 0, it.price or 0,
        ns.DurationHours(ns.Seller:PostDuration(it)) },
      card = { itemID = it.itemID, key = it.key, link = it.link, species = it.species, suffix = it.suffix,
        loc = it.locs and it.locs[1] },
      cols = {
        ns.ItemName(it.itemID, it.name), tostring(it.qty), M(st and st.mv), M(it.lowest),
        it.cost and M(it.cost) or it.lastCost and (GREY .. "~|r" .. M(it.lastCost)) or (GREY .. "-|r"),
        it.price and ("|cffffffff" .. M(it.price) .. "|r") or "-",
        (it.info and it.info.duration or ns.Seller:FixedDuration()) and ns.DurationLabel(ns.Seller:PostDuration(it))
          or (GREY .. ns.DurationLabel(ns.Seller:PostDuration(it)) .. "|r"),
        (ns.Seller.pending and ns.Seller.pending.it.key == it.key) and L["|cff6cc4fffalta confirmar|r"] or
        it.posted and (GREEN .. L["publicado|r"]) or
          ((it.margin and it.margin < 0) and (RED .. L["a pérdida|r  "] .. (it.status or "")) or (it.status or "")),
      },
    }
  end
  self.sellList:SetData(rows, ns.ahOpen and L["No hay nada vendible en tus bolsas."] or L["Abre la casa de subastas para vender."])
end

------------------------------------------------------------------------
-- VENDER > Mis subastas
------------------------------------------------------------------------
function UI:BuildOwned(page)
  local tb = Toolbar(page)
  local q = Button(tb, L["Revisar mis subastas"], 180, 28, function() ns.Seller:QueryOwned() end, "primary")
  q:SetPoint("LEFT")
  local hint = Label(tb, L["Detecta en cuáles te han rebajado para cancelarlas y volver a publicarlas."], "hint")
  hint:SetPoint("LEFT", q, "RIGHT", 12, 0)

  self.ownedList = CreateList(page, {
    { t = L["Objeto"], w = 215 }, { t = L["Cant."], w = 50, j = "RIGHT" },
    { t = L["Tu precio /u"], w = 110, j = "RIGHT" }, { t = L["Competencia"], w = 110, j = "RIGHT" },
    { t = L["Estado"], w = 150, flex = true },
  })
  self.ownedList:SetPoint("TOPLEFT", 0, -38)
  self.ownedList:SetPoint("BOTTOMRIGHT", 0, 50)

  self.ownedInfo = Label(page, "", "body")
  self.ownedInfo:SetPoint("BOTTOMLEFT", 0, 16)
  local cancel = Button(page, L["CANCELAR SIGUIENTE SUPERADA"], 260, 38, function()
    ns.Seller:CancelNextUndercut()
  end, "danger")
  cancel:SetPoint("BOTTOMRIGHT", 0, 3)
end

function UI:RefreshOwned()
  self:UpdateBadges()
  if not self.ownedList then return end
  local rows, under = {}, 0
  for _, a in ipairs(ns.Seller.owned) do
    if a.undercut and not a.cancelled then under = under + 1 end
    rows[#rows + 1] = {
      ref = a, itemID = a.itemID, link = a.link, sv = { nil, a.qty or 1, a.unit or 0, a.lowest or 0 },
      cols = { ns.LinkName(a.link) or ns.ItemName(a.itemID), tostring(a.qty or 1),
        M(a.unit), M(a.lowest), a.status },
    }
  end
  self.ownedList:SetData(rows, L["Pulsa 'Revisar mis subastas'."])
  self.ownedInfo:SetText(string.format(L["%d subastas activas  -  %s%d superadas|r"], #rows, RED, under))
end

------------------------------------------------------------------------
-- FABRICAR
------------------------------------------------------------------------
UI.craftMode, UI.craftOnlyLearned = "now", true

function UI:BuildCraft(page)
  local profPanel = Panel(page)
  profPanel:SetPoint("TOPLEFT")
  profPanel:SetPoint("TOPRIGHT")
  profPanel:SetHeight(44)
  self.profText = Label(profPanel, "", "small")
  self.profText:SetPoint("TOPLEFT", 10, -6)
  self.profText:SetPoint("BOTTOMRIGHT", -10, 6)
  self.profText:SetJustifyV("TOP")

  local mode = Button(page, "", 200, 24, function()
    UI.craftMode = UI.craftMode == "now" and "market" or "now"
    UI:RefreshCraft()
  end)
  mode:SetPoint("TOPLEFT", 0, -52)
  self.craftModeBtn = mode
  local learned = Button(page, "", 190, 24, function()
    UI.craftOnlyLearned = not UI.craftOnlyLearned
    UI:RefreshCraft()
  end)
  learned:SetPoint("LEFT", mode, "RIGHT", 6, 0)
  self.craftLearnedBtn = learned
  local hint = Label(page, L["Abre cada profesión una vez (con cada personaje) para leer tus recetas."], "hint")
  self.craftHint = hint
  hint:SetPoint("LEFT", learned, "RIGHT", 12, 0)

  self.craftList = CreateList(page, {
    { t = L["Receta"], w = 210 }, { t = L["Personaje"], w = 80 }, { t = L["Coste"], w = 90, j = "RIGHT" },
    { t = L["Venta (neto)"], w = 90, j = "RIGHT" }, { t = L["Beneficio"], w = 100, j = "RIGHT" },
    { t = L["Margen"], w = 55, j = "RIGHT" }, { t = L["Dificultad"], w = 80 },
  }, function(row)
    UI.craftList:Select(row)
    UI.craftSelected = row
    UI:RefreshCraftInfo()
  end, L["Clic: seleccionar  -  Clic derecho: análisis del producto"])
  self.craftList:SetPoint("TOPLEFT", 0, -84)
  self.craftList:SetPoint("BOTTOMRIGHT", 0, 50)

  local l = Label(page, L["Veces"], "label")
  l:SetPoint("BOTTOMLEFT", 0, 16)
  local n = EditBox(page, 50)
  n:SetPoint("LEFT", l, "RIGHT", 8, 0)
  n:SetText("1")
  n:SetNumeric(true)
  local function count() return math.max(1, tonumber(n:GetText()) or 1) end
  local buy = Button(page, L["Comprar materiales"], 150, 28, function()
    if UI.craftSelected then ns.Crafting:BuyMaterials(UI.craftSelected, count()) end
  end, "primary")
  buy:SetPoint("LEFT", n, "RIGHT", 10, 0)
  local craft = Button(page, L["Fabricar"], 90, 28, function()
    if UI.craftSelected then ns.Crafting:Craft(UI.craftSelected, count()) end
  end)
  craft:SetPoint("LEFT", buy, "RIGHT", 6, 0)
  local craftMax = Button(page, L["Fabricar máx."], 110, 28, function()
    if UI.craftSelected then ns.Crafting:Craft(UI.craftSelected, math.huge) end
  end)
  craftMax:SetPoint("LEFT", craft, "RIGHT", 6, 0)
  self.craftInfo = Label(page, "", "small", C.dim)
  self.craftInfo:SetPoint("LEFT", craftMax, "RIGHT", 12, 0)
  self.craftInfo:SetPoint("RIGHT", page, "RIGHT", 0, 0)
end

function UI:RefreshCraftInfo()
  local row = self.craftSelected
  if not self.craftInfo then return end
  if not row then self.craftInfo:SetText("") return end
  self.craftInfo:SetText(string.format(L["%s: puedes fabricar %d con lo que tienes"], row.r.n, ns.Crafting:MaxCraftable(row.r)))
end

function UI:RefreshCraft()
  if not self.craftList then return end
  local Cr = ns.Crafting
  local lines = {}
  local names = { Cr.me }
  for name in pairs(ns.realm.chars or {}) do if name ~= Cr.me then names[#names + 1] = name end end
  for _, name in ipairs(names) do
    local ch = ns.realm.chars[name] or {}
    local parts = {}
    for pname, p in pairs(ch.profs or {}) do
      parts[#parts + 1] = string.format(L["%s |cffffffff%d/%d|r"], pname, p.lvl or 0, p.max or 0)
    end
    if #parts > 0 then
      lines[#lines + 1] = (name == Cr.me and ("|cff6cc4ff" .. name .. "|r") or name) .. ":  " .. table.concat(parts, "   ")
    end
  end
  self.profText:SetText(#lines > 0 and table.concat(lines, "\n") or (GREY .. L["Aún no hay profesiones leídas.|r"]))
  self.craftModeBtn:SetText(self.craftMode == "now" and L["Coste: precio de ahora"] or L["Coste: valor de mercado"])
  self.craftLearnedBtn:SetText(self.craftOnlyLearned and L["Solo recetas aprendidas"] or L["Todas (por aprender)"])

  local data, total, complete, noProd, noMat = {}, 0, 0, 0, 0
  local picked = self.craftSelected
  self.craftSelected = nil
  for _, row in ipairs(Cr:BuildRows(self.craftMode, self.craftOnlyLearned, true)) do
    local r, ev = row.r, row.ev
    total = total + 1
    -- cada refresco crea filas nuevas: se vuelve a marcar la receta que tenías elegida
    if picked and picked.id == row.id and picked.char == row.char then self.craftSelected = row end
    local tip = { L["|cff6cc4ffMateriales:|r"] }
    for _, c in ipairs(ev.costs) do
      if c.total then
        tip[#tip + 1] = string.format("%d x %s: %s (%s)", c.q, ns.ItemName(c.id), M(c.total), L[c.src or "?"])
      else
        tip[#tip + 1] = string.format("%d x %s: %s", c.q, ns.ItemName(c.id), ORANGE .. L["precio desconocido|r"])
      end
    end
    if ev.value then
      tip[#tip + 1] = string.format(L["Produce %.1f x %s: %s neto (%s)"], r.oq, ns.ItemName(r.o), M(ev.value),
        ev.outSrc == "NPC" and L["vendiéndolo a un NPC"] or L["en la subasta, tras comisión"])
    else
      tip[#tip + 1] = string.format(L["Produce %.1f x %s: %s"], r.oq, ns.ItemName(r.o), ORANGE .. L["sin precio en la subasta|r"])
    end
    if r.s or r.p then tip[#tip + 1] = L["Profesión: "] .. (r.s or r.p) end
    if not r.l then tip[#tip + 1] = ORANGE .. L["Receta NO aprendida|r"] end
    local profitTxt
    if ev.complete then
      complete = complete + 1
      profitTxt = Profit(ev.profit)
    elseif ev.noProduct then
      noProd = noProd + 1
      profitTxt = GREY .. L["sin precio producto|r"]
      tip[#tip + 1] = GREY .. L["Haz un escaneo completo: si nadie lo vende en la subasta, no hay precio con el que comparar.|r"]
    else
      noMat = noMat + 1
      profitTxt = GREY .. L["falta material|r"]
      tip[#tip + 1] = GREY .. L["Si ese material se compra en un vendedor, abre su tienda una vez y DealScout apuntará el precio."] ..
        L[" Si se vende en la subasta, haz un escaneo completo.|r"]
    end
    data[#data + 1] = {
      ref = row, itemID = r.o, lines = tip,
      sv = { nil, nil, ev.cost, ev.value or -1, ev.profit or -1e12, ev.margin or -1e9, r.d or 9 },
      cols = { (r.l and "" or GREY) .. (r.n or "?"), row.char,
        (#ev.missing > 0) and (M(ev.cost) .. ORANGE .. " +?|r") or M(ev.cost),
        ev.value and M(ev.value) or (GREY .. "?|r"), profitTxt, ev.margin and Pct(ev.margin) or "-", Cr.DIFF[r.d] or "" },
    }
  end
  -- Resumen de lo que hay y de lo que falta
  if total > 0 then
    local hint = string.format(L["%d recetas  -  %s%d con precio completo|r"], total, GREEN, complete)
    if noProd > 0 then hint = hint .. string.format(L["  -  %d sin precio del producto"], noProd) end
    if noMat > 0 then hint = hint .. string.format(L["  -  %d sin precio de algún material"], noMat) end
    self.craftHint:SetText(hint)
  else
    self.craftHint:SetText(L["Abre cada profesión una vez (con cada personaje) para leer tus recetas."])
  end
  local empty
  local anyRecipes = false
  for _, ch in pairs(ns.realm.chars or {}) do if next(ch.recipes or {}) then anyRecipes = true break end end
  if not anyRecipes then
    empty = L["Aún no hay recetas: abre la ventana de cada profesión (y Fundición en minería) con cada personaje."]
  elseif self.craftOnlyLearned then
    empty = L["No hay recetas aprendidas guardadas. Pulsa 'Solo recetas aprendidas' para ver todas."]
  else
    empty = L["No hay recetas que mostrar."]
  end
  self.craftList.selected = self.craftSelected
  self.craftList:SetData(data, empty)
  self:RefreshCraftInfo()
end

------------------------------------------------------------------------
-- RESUMEN > Ganancias
------------------------------------------------------------------------
StaticPopupDialogs["DEALSCOUT_RESET_LEDGER"] = {
  text = L["¿Borrar todo el historial de compras y ventas de DealScout en este reino?"],
  button1 = YES, button2 = NO,
  OnAccept = function() ns.Ledger:Reset() end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}

function UI:BuildLedger(page)
  local tiles = Tiles(page, { { "spent", L["Gastado"] }, { "earned", L["Ingresado (neto)"] },
    { "balance", L["Balance"] }, { "acc", L["Acierto de los chollos"] } }, 0, PAGE_W - 200)
  tiles.acc:EnableMouse(true)
  tiles.acc:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Acierto de los chollos"])
    GameTooltip:AddLine(L["Para cada chollo de hace 3-30 días se mira si revenderlo (tras comisión) dejaba al menos un 5%."]
      .. L[" Los tipos que fallan mucho pasan a exigir más descuento automáticamente."], 1, 1, 1, true)
    for src, c in pairs(ns.History:Calibration()) do
      if src ~= "_total" and c.n > 0 then
        GameTooltip:AddDoubleLine(L[src], string.format(L["%d%% de %d"], math.floor(100 * c.hits / c.n + 0.5), c.n), C.dim[1], C.dim[2], C.dim[3], 1, 1, 1)
      end
    end
    GameTooltip:Show()
  end)
  tiles.acc:SetScript("OnLeave", GameTooltip_Hide)
  self.ledgerTiles = tiles
  local reset = Button(page, L["Borrar historial"], 120, 24, function() StaticPopup_Show("DEALSCOUT_RESET_LEDGER") end, "ghost")
  reset:SetPoint("TOPRIGHT", 0, -2)
  local hint = Label(page, L["Compras y ventas se confirman con las facturas al abrir el buzón."], "hint")
  hint:SetPoint("TOPRIGHT", reset, "BOTTOMRIGHT", 0, -2)
  hint:SetWidth(190)
  hint:SetJustifyH("RIGHT")

  self.ledgerList = CreateList(page, {
    { t = L["Objeto"], w = 190 }, { t = L["Comprado"], w = 65, j = "RIGHT" },
    { t = L["Gastado"], w = 95, j = "RIGHT" }, { t = L["Vendido"], w = 65, j = "RIGHT" },
    { t = L["Ingresado"], w = 95, j = "RIGHT" }, { t = L["Beneficio"], w = 100, j = "RIGHT" },
    { t = L["En stock"], w = 60, j = "RIGHT" }, { t = L["Estado"], w = 80 },
  }, function(r)
    if IsShiftKeyDown() and r.name then ns.Ledger:ToggleExclude(r.name) end
  end, L["Mayús+clic: excluir/incluir las compras de ese objeto (si el registro está mal).  Los que 'pierden' o"] ..
    L[" están 'atascados' ya no se te recomiendan."])
  self.ledgerList:SetPoint("TOPLEFT", 0, -60)
  self.ledgerList:SetPoint("BOTTOMRIGHT")
end

function UI:RefreshLedger()
  if not self.ledgerList then return end
  local rows, spent, earned = ns.Ledger:Summary()
  self.ledgerTiles.spent:Set(Big(spent))
  self.ledgerTiles.earned:Set(Big(earned))
  self.ledgerTiles.balance:Set(Profit(earned - spent))
  local total = ns.History:Calibration()._total
  self.ledgerTiles.acc:Set(total and total.n > 0 and string.format("%d%% %s(%d)|r",
    math.floor(100 * total.hits / total.n + 0.5), GREY, total.n) or (GREY .. L["faltan 3 días|r"]))
  local STATUS = { gana = GREEN .. L["gana|r"], pierde = RED .. L["pierde|r"], atascado = ORANGE .. L["atascado|r"],
    pendiente = GREY .. L["pendiente|r"] }
  local data = {}
  for _, r in ipairs(rows) do
    data[#data + 1] = {
      ref = r, itemID = r.itemID, sv = { nil, r.bq, r.spent, r.sq, r.earned, r.profit, r.stock or 0 },
      cols = { r.name, tostring(r.bq), M(r.spent), tostring(r.sq), M(r.earned), Profit(r.profit),
        (r.stock or 0) > 0 and tostring(r.stock) or (GREY .. "-|r"),
        (r.bad or 0) > 0 and r.bq == 0 and (GREY .. L["excluido|r"]) or (STATUS[r.status or ""] or "") },
    }
  end
  self.ledgerList:SetData(data, L["Todavía no has comprado ni vendido nada con DealScout."])
end

------------------------------------------------------------------------
-- RESUMEN > Historial
------------------------------------------------------------------------
function UI:BuildHistory(page)
  self.histStats = Label(page, "", "small")
  self.histStats:SetPoint("TOPLEFT", 0, -2)
  self.histStats:SetPoint("RIGHT", page, "RIGHT", -330, 0)
  local exp2 = Button(page, L["JSON + precios"], 150, 26, function() UI:ShowExport(ns.History:Export(true)) end)
  exp2:SetPoint("TOPRIGHT")
  local exp1 = Button(page, L["Exportar JSON"], 150, 26, function() UI:ShowExport(ns.History:Export(false)) end)
  exp1:SetPoint("RIGHT", exp2, "LEFT", -6, 0)

  self.histList = CreateList(page, {
    { t = L["Fecha"], w = 160 }, { t = L["Personaje"], w = 90 }, { t = L["Subastas"], w = 70, j = "RIGHT" },
    { t = L["Objetos"], w = 60, j = "RIGHT" }, { t = L["Chollos"], w = 55, j = "RIGHT" },
    { t = L["Beneficio posible"], w = 120, j = "RIGHT" }, { t = L["Mejor chollo"], w = 220, flex = true },
  }, function(scan) ns.History:LoadScan(scan) end,
  L["Clic: recuperar los chollos de ese escaneo (el precio real se comprueba al comprar)"])
  self.histList:SetPoint("TOPLEFT", 0, -40)
  self.histList:SetPoint("BOTTOMRIGHT")
end

function UI:RefreshHistory()
  if not self.histList then return end
  local items, scans, recipes, chars = ns.History:Stats()
  self.histStats:SetText(string.format(
    L["Base de datos: %d objetos con precio  -  %d escaneos  -  %d recetas de %d personajes\n"] ..
    GREY .. L["Se guarda en WTF/Account/<CUENTA>/SavedVariables/DealScout.lua al salir o con /reload|r"],
    items, scans, recipes, chars))
  local data, list = {}, ns.realm.history.scans
  for i = #list, 1, -1 do
    local sc = list[i]
    local best = sc.top and sc.top[1]
    local tip = {}
    for j = 1, math.min(12, #(sc.top or {})) do
      local d = sc.top[j]
      tip[#tip + 1] = string.format("%s x%d: %s (%s)", d.n or "?", d.q or 0, M(d.rp or d.p), L[(d.s or ""):gsub("%*$", "")])
    end
    data[#data + 1] = {
      ref = sc, icon = best and best.id and C_Item.GetItemIconByID(best.id) or 133784, lines = tip,
      sv = { sc.t, nil, sc.a or 0, sc.i or 0, sc.d or 0, sc.pot or 0 },
      cols = {
        date("%d/%m %H:%M", sc.t), sc.char or "", tostring(sc.a or 0), tostring(sc.i or 0), tostring(sc.d or 0),
        Profit(sc.pot), best and string.format("%s (%s)", best.n or "?", M(best.rp or best.p)) or "-",
      },
    }
  end
  self.histList:SetData(data, L["Aún no hay escaneos guardados."])
end

-- Ventana para copiar el JSON (Ctrl+A, Ctrl+C)
function UI:ShowExport(text, title, msg)
  local f = self.exportFrame
  if not f then
    f = CreateFrame("Frame", "DealScoutExportFrame", UIParent)
    f:SetSize(620, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScale(tonumber(ns.settings.uiScale) or 1)
    St.Shadow(f)
    St.Box(f, C.window, C.line)
    local t = Label(f, "", "head")
    t:SetPoint("TOPLEFT", 14, -14)
    f.title = t
    local close = IconButton(f, "close", 26, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -8, -8)
    local well = Panel(f, true)
    well:SetPoint("TOPLEFT", 12, -40)
    well:SetPoint("BOTTOMRIGHT", -12, 12)
    local sf = ScrollArea(well)
    sf:SetPoint("TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", -24, 8)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(556)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    sf:SetScrollChild(eb)
    f.eb = eb
    tinsert(UISpecialFrames, "DealScoutExportFrame")
    self.exportFrame = f
  end
  f.title:SetText(title or L["Exportar JSON  -  Ctrl+C para copiar"])
  f.eb:SetText(text)
  f:Show()
  f.eb:SetFocus()
  f.eb:HighlightText()
  ns.Print(msg or string.format(L["JSON listo (%d KB). Ctrl+C para copiar."], math.floor(#text / 1024)))
end

------------------------------------------------------------------------
-- AJUSTES: perfiles de un clic + cada opción explicada en lenguaje llano
------------------------------------------------------------------------
-- kind: pct (%), gold (oro), goldauto (oro, 0 = automático), silver (plata), int, bool, choice
-- help: texto o función (para mostrar valores de ahora, p. ej. con tu oro)
-- advanced: solo se ve con "Más opciones". forever: solo en WoW Forever
local SETTINGS = {
  { section = L["Comprar"] },
  { key = "dealMaxPct", kind = "pct", label = L["Precio máximo de un chollo"],
    help = L["Solo compra si cuesta como mucho este % de lo que se vende de verdad. 65% = al menos un 35% más barato."] },
  { key = "minMargin", kind = "pct", label = L["Ganancia mínima"],
    help = L["Lo mínimo que ganas después de pagar la comisión y de ponerte por debajo del siguiente vendedor."] },
  { key = "maxShare", kind = "pct", label = L["Máximo de tu oro en un objeto"],
    help = function() return L["Reparte el riesgo. Con el oro que llevas ahora: hasta "] .. M(ns.DealBudget()) ..
      L[" por objeto (los chollos de vendedor pueden usar todo)."] end },
  { key = "minProfit", kind = "goldauto", label = L["Beneficio mínimo por chollo"],
    help = function() return L["Pon 'auto' para que se ajuste a tu oro (ahora "] .. M(ns.MinProfit()) ..
      L["). Así no pierdes clics por casi nada."] end },
  { key = "liquidityDays", kind = "int", unit = L["días"], label = L["Días que aceptas esperar para vender"],
    help = L["Solo compra lo que se vende de verdad en ese tiempo (contando que hay más vendedores que tú)."] },
  { key = "minDays", kind = "int", unit = L["días"], label = L["Días de precios antes de fiarse"],
    help = L["Un objeto necesita escaneos de estos días distintos para que DealScout se crea su precio."] },
  { key = "maxDrop", kind = "pct", label = L["No comprar si ha bajado más de"],
    help = L["Si el precio ha caído esto en los últimos días, no compra: puede seguir cayendo."] },
  { key = "maxDisp", kind = "pct", label = L["No comprar si el precio varía más de"],
    help = L["Hay objetos que salen a 18 plata un día y a 8 oro otro: ahí no hay precio fiable."] },
  { key = "minConfLevel", kind = "choice", label = L["Fiabilidad mínima"],
    choices = { { 1, L["Baja"] }, { 2, L["Media"] }, { 3, L["Alta"] } },
    help = L["Baja: también chollos sin ventas medidas o con pocos datos. Alta: solo los muy seguros."] },
  { key = "allowNoHistory", kind = "bool", label = L["Chollos sin historial"],
    help = L["Con solo el escaneo de hoy y solo descuentos enormes (mitad de precio o menos). Arriesgado."] },
  { key = "maxBuyPrice", kind = "gold", label = L["Tope fijo por compra (0 = sin tope)"],
    help = L["Además del % de tu oro: nunca gasta más de esto en una compra."] },
  { section = L["Filtro de chollos"] },
  { key = "includeGear", kind = "bool", label = L["Incluir armas y armaduras"],
    help = L["Se venden más despacio y su precio cambia mucho."] },
  { key = "gearStats", kind = "bool", label = L["Comparar el equipo por nivel y estadísticas"], forever = true,
    help = L["Cada pieza (y cada variante: del oso, del águila...) se compara con las de su nivel que sirven a los mismos jugadores. Si hay otra igual o mejor más barata, no es un chollo."] },
  { key = "gearMinLevel", kind = "int", unit = L["nivel"], label = L["Nivel mínimo del equipo"],
    help = L["Las piezas de nivel más bajo no salen: casi nadie las compra. 0 = todas."] },
  { key = "gearMinQuality", kind = "choice", label = L["Calidad mínima del equipo"],
    choices = { { 1, L["Blanco"] }, { 2, L["Verde"] }, { 3, L["Azul"] } } },
  { key = "skipJunk", kind = "bool", label = L["Quitar objetos sin salida"],
    help = L["Grises, de misión, llaves y consumibles de nivel bajo, si no se han medido ventas de verdad."] },
  { section = L["Vender"] },
  { key = "undercut", kind = "silver", label = L["Rebaja frente al más barato"],
    help = L["Cuánto te pones por debajo del siguiente vendedor para venderlo antes."] },
  { key = "sellFloorPct", kind = "pct", label = L["Precio mínimo de venta"],
    help = L["Nunca te propone vender por debajo de este % de lo normal (ni de lo que te costó)."] },
  { key = "sellHorizon", kind = "int", unit = L["días"], label = L["Días para vender lo que publicas"],
    help = L["Cuenta con volver a publicar lo que no se venda una vez al día. Más días = precio más alto, venta más lenta."] },
  { key = "postDuration", kind = "choice", label = L["Duración de las subastas"],
    choices = function()
      return { { 0, L["Auto"] }, { 1, ns.DurationLabel(1) }, { 2, ns.DurationLabel(2) }, { 3, ns.DurationLabel(3) } }
    end,
    help = L["Auto: la que más gana con cada objeto contando el depósito (se pierde si caduca sin venderse)."] },
  { key = "sellMaxPct", kind = "pct", label = L["Precio máximo de venta"], advanced = true,
    help = L["Aunque hoy todo esté carísimo, no pide más de este % de lo normal."] },
  { key = "sellBelowCost", kind = "bool", label = L["Permitir vender por debajo de lo que pagaste"],
    help = L["Por defecto no: el registro de compras sabe cuánto te costó cada cosa."] },
  { section = L["Bajadas trampa"] },
  { key = "antiTrap", kind = "bool", label = L["Detectar bajadas de precio trampa"],
    help = L["Unas pocas unidades muy baratas para que Auctionator te iguale y luego comprarlo todo. DealScout no las sigue."] },
  { key = "trapBuy", kind = "bool", label = L["Proponer comprar el cebo de una trampa clara"],
    help = L["Si el margen da, compras tú lo barato antes que el tramposo y lo vendes al precio normal."] },
  { section = L["Compartir precios"] },
  { key = "syncRealm", kind = "bool", label = L["Compartir precios con todo el reino"],
    help = L["Tras tu escaneo completo, manda lo que ha sacado de cada objeto (precio, mínimo, unidades, ventas) a quien tenga DealScout por un canal oculto, y recibe lo suyo. Al entrar, pide lo que te falte. Lo tuyo siempre manda."],
    onChange = function() if ns.Sync then ns.Sync:ApplySettings() end end },
  { key = "syncGuild", kind = "bool", label = L["Compartir precios con la hermandad"],
    help = L["Lo mismo con tu hermandad (solo si alguno no recibe el canal del reino). Se ignora lo de hace más de 24 h y los precios de más de 2,5 veces lo normal. Estado: /dealscout share"],
    onChange = function() if ns.Sync then ns.Sync:ApplySettings() end end },
  { section = L["Fabricar y vendedor (NPC)"] },
  { key = "craftDeals", kind = "bool", label = L["Buscar materiales baratos para tus recetas"],
    help = L["Compras, fabricas y vendes: solo lo que se vende del producto."] },
  { key = "craftMargin", kind = "pct", label = L["Ganancia mínima al fabricar"],
    help = L["Lo que tiene que quedarte después de pagar todos los materiales y la comisión."] },
  { key = "vendorDeals", kind = "bool", label = L["Chollos de vendedor (riesgo cero)"],
    help = L["Subastas más baratas de lo que te paga cualquier NPC: compras y se lo vendes al vendedor."] },
  { key = "minVendorProfit", kind = "goldauto", label = L["Beneficio mínimo de vendedor"],
    help = function() return L["'auto' se ajusta a tu oro (ahora "] .. M(ns.MinVendorProfit()) .. ")." end },
  { section = L["Aspecto"] },
  { key = "uiScale", kind = "choice", label = L["Tamaño de la ventana"],
    choices = { { 0.8, "80%" }, { 0.9, "90%" }, { 1, "100%" }, { 1.15, "115%" } },
    help = L["Más pequeña para tener a la vista la casa de subastas; más grande para leer mejor."],
    onChange = function() UI:ApplyScale() end },
  { key = "compactNav", kind = "bool", label = L["Menú lateral plegado (solo iconos)"],
    onChange = function() UI:ApplyNav() end },
  { key = "skinAH", kind = "bool", label = L["Estilo de DealScout en la casa de subastas"],
    help = L["Al desactivarlo hace falta /reload."], onChange = function(v) if v and ns.ahOpen then ns.Skin:Apply() end end },
  { key = "autoScan", kind = "bool", label = L["Escanear el mercado al abrir la casa de subastas"],
    help = L["Escaneo completo automático si ya han pasado los 15 min que pone Blizzard. Actualiza tus precios y los comparte."] },
  { key = "autoShow", kind = "bool", label = L["Abrir DealScout con la casa de subastas"] },
  { key = "showMinimap", kind = "bool", label = L["Botón en el minimapa"],
    onChange = function() UI:UpdateMinimapButton() end },
  { section = L["Privacidad"] },
  { key = "shareStats", kind = "bool", label = L["Compartir estadísticas anónimas"],
    help = L["Sin nombres. Ayuda a ajustar DealScout con datos de muchos jugadores. Detalles: /dealscout stats"],
    setter = function(v) ns.Telemetry:SetEnabled(v) end },
  { section = L["Más opciones"], advanced = true },
  { key = "capByLiquidity", kind = "bool", label = L["No comprar más de lo que se vende"], advanced = true,
    help = L["Recomendado. Si lo quitas, compra todo lo barato aunque tarde semanas en venderse."] },
  { key = "avoidLosers", kind = "bool", label = L["Evitar lo que ya te hizo perder oro"], advanced = true,
    help = L["No recomienda objetos con los que perdiste o que se te quedaron sin vender."] },
  { key = "neutralCut", kind = "pct", label = L["Comisión de la casa neutral"], advanced = true,
    help = L["Gadgetzan, Bahía del Botín y Vista Eterna cobran más que la de tu facción."] },
  { key = "alertSound", kind = "bool", label = L["Sonido cuando hay chollos"], advanced = true },
  { key = "scanReadySound", kind = "bool", label = L["Avisar cuando el escaneo completo vuelve a estar listo"], advanced = true },
  { key = "useOtherScans", kind = "bool", label = L["Aprovechar el escaneo completo de otros addons"], advanced = true,
    help = L["Si Auctionator u otro pide un escaneo completo, DealScout lo lee también."] },
}
UI.SETTINGS = SETTINGS

local UNIT = { pct = "%", gold = L["oro"], goldauto = L["oro"], silver = L["plata"] }

local function ToDisplay(kind, v)
  if kind == "pct" then return tostring(math.floor(v * 100 + 0.5))
  elseif kind == "goldauto" and (v or 0) == 0 then return "auto"
  elseif kind == "gold" or kind == "goldauto" then return tostring(v / 10000)
  elseif kind == "silver" then return tostring(v / 100)
  else return tostring(v) end
end

local function FromDisplay(kind, text)
  text = (text or ""):lower():gsub("%s+", "")
  if kind == "goldauto" and (text == "" or text:find("^a")) then return 0 end
  local n = tonumber((text:gsub(",", ".")))
  if not n or n < 0 then return nil end
  if kind == "pct" then return n / 100
  elseif kind == "gold" or kind == "goldauto" then return math.floor(n * 10000)
  elseif kind == "silver" then return math.floor(n * 100)
  else return math.floor(n) end
end
UI.SettingToDisplay, UI.SettingFromDisplay = ToDisplay, FromDisplay

-- Guarda un ajuste; si es de los que fija el perfil, el perfil pasa a "Personalizado" (o al que coincida)
function UI:SetSetting(def, v)
  if def.setter then def.setter(v) else ns.settings[def.key] = v end
  if ns.PROFILE_KEYS[def.key] then ns.settings.profile = ns.DetectProfile() end
  if def.onChange then def.onChange(v) end
  self:RefreshSettings()
end

function UI:BuildSettings(page)
  self.settingWidgets = {}
  self.settingRows = {}

  -- Perfiles (un clic)
  local title = Label(page, L["Tu forma de invertir"], "head")
  title:SetPoint("TOPLEFT", 0, 0)
  local note = Label(page, "", "small", C.dim)
  note:SetPoint("LEFT", title, "RIGHT", 12, 0)
  note:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  note:SetWordWrap(false)
  self.profileNote = note
  self.profileCards = {}
  local cardW = math.floor((PAGE_W - 16) / 3)
  for i, p in ipairs(ns.PROFILES) do
    local card = CreateFrame("Button", nil, page)
    card:SetSize(cardW, 74)
    card:SetPoint("TOPLEFT", (i - 1) * (cardW + 8), -20)
    card.bg, card.edge = St.Box(card, C.raised, C.line)
    St.Hover(card, 0.06)
    card.name = Label(card, p.name, "title")
    card.name:SetPoint("TOPLEFT", 10, -8)
    card.check = Label(card, "", "head")
    card.check:SetPoint("TOPRIGHT", -10, -9)
    card.desc = Label(card, p.desc, "small", C.dim)
    card.desc:SetPoint("TOPLEFT", 10, -28)
    card.desc:SetPoint("RIGHT", -10, 0)
    card.desc:SetJustifyV("TOP")
    card.desc:SetHeight(42)
    card.id = p.id
    card:SetScript("OnClick", function()
      ns.ApplyProfile(p.id)
      ns.Print(L["Perfil "] .. p.name .. ": " .. p.desc)
      UI:RefreshSettings()
    end)
    self.profileCards[i] = card
  end
  local summary = Label(page, "", "small")
  summary:SetPoint("TOPLEFT", 0, -102)
  summary:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  summary:SetWordWrap(false)
  self.settingSummary = summary

  -- Lista de opciones con scroll
  local sf = ScrollArea(page)
  sf:SetPoint("TOPLEFT", 0, -122)
  sf:SetPoint("BOTTOMRIGHT", -24, 34)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(836, 10)
  sf:SetScrollChild(content)
  self.settingContent, self.settingScroll = content, sf

  local defs = {}
  for _, def in ipairs(SETTINGS) do if ns.isForever or not def.forever then defs[#defs + 1] = def end end
  for _, def in ipairs(defs) do
    local row = CreateFrame("Frame", nil, content)
    row.def = def
    if def.section then
      row.h = 28
      row:SetHeight(row.h)
      local h = Label(row, def.section, "head")
      h:SetPoint("BOTTOMLEFT", 0, 6)
      local line = row:CreateTexture(nil, "ARTWORK")
      St.Paint(line, C.line)
      line:SetPoint("BOTTOMLEFT", 0, 2)
      line:SetPoint("BOTTOMRIGHT", 0, 2)
      line:SetHeight(1)
    else
      row.h = def.help and 42 or 26
      row:SetHeight(row.h)
      local l = Label(row, def.label, "body")
      l:SetPoint("TOPLEFT", 8, -4)
      l:SetWidth(540)
      l:SetWordWrap(false)
      if def.help then
        row.help = Label(row, "", "small", C.dim)
        row.help:SetPoint("TOPLEFT", 8, -21)
        row.help:SetWidth(570)
      end
      if def.kind == "bool" then
        local cb = Switch(row, function(self) UI:SetSetting(def, self:GetChecked() and true or false) end)
        cb:SetPoint("TOPLEFT", 600, -4)
        self.settingWidgets[def.key] = { def = def, w = cb, row = row }
      elseif def.kind == "choice" then
        local btns = {}
        local choices = type(def.choices) == "function" and def.choices() or def.choices
        local bw = #choices > 3 and 50 or 64 -- que quepan en el panel
        for j, ch in ipairs(choices) do
          local b = Button(row, ch[2], bw, 22, function() UI:SetSetting(def, ch[1]) end)
          b:SetPoint("TOPLEFT", 600 + (j - 1) * (bw + 4), -2)
          b.value = ch[1]
          btns[j] = b
        end
        self.settingWidgets[def.key] = { def = def, btns = btns, row = row }
      else
        local e = EditBox(row, 70)
        e:SetPoint("TOPLEFT", 600, -1)
        local unit = Label(row, def.unit or UNIT[def.kind] or "", "small", C.dim)
        unit:SetPoint("LEFT", e, "RIGHT", 6, 0)
        local function save(self)
          local v = FromDisplay(def.kind, self:GetText())
          if v and v ~= ns.settings[def.key] then UI:SetSetting(def, v) end
          self:SetText(ToDisplay(def.kind, ns.settings[def.key]))
          self:ClearFocus()
        end
        e:SetScript("OnEnterPressed", save)
        e:HookScript("OnEditFocusLost", save) -- (con SetScript se perdería el borde iluminado)
        self.settingWidgets[def.key] = { def = def, w = e, row = row }
      end
    end
    self.settingRows[#self.settingRows + 1] = row
  end

  local back = Button(page, L["Volver"], 100, 26, function() UI:ShowTab("deals") end)
  back:SetPoint("BOTTOMRIGHT")
  local report = Button(page, L["Informe de errores"], 150, 26, function() ns.Report:Show() end)
  report:SetPoint("RIGHT", back, "LEFT", -8, 0)
  Tip(report, "ANCHOR_TOP", L["Informe de diagnóstico"],
    L["Estado, errores y registro de lo que ha hecho DealScout, listo para copiar y pegar."] ..
    L[" También: /dealscout report"])
  self.advancedBtn = Button(page, L["Más opciones"], 130, 26, function()
    UI.showAdvanced = not UI.showAdvanced
    UI:RefreshSettings()
  end, "ghost")
  self.advancedBtn:SetPoint("BOTTOMLEFT")
end

-- Coloca las filas (las avanzadas solo si se piden) y ajusta la altura del scroll
function UI:LayoutSettings()
  local y = 0
  for _, row in ipairs(self.settingRows or {}) do
    local show = not row.def.advanced or self.showAdvanced
    if show then
      -- las ayudas largas ocupan dos líneas: la fila crece lo que haga falta
      if row.help then row.h = 30 + math.max(12, math.ceil(tonumber(row.help:GetStringHeight()) or 12)) end
      row:SetHeight(row.h or 26)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", self.settingContent, "TOPLEFT", 0, -y)
      row:SetWidth(834)
      row:Show()
      y = y + (row.h or 26)
    else
      row:Hide()
    end
  end
  self.settingContent:SetHeight(math.max(10, y + 8))
end

function UI:RefreshSettings()
  if not self.settingWidgets then return end
  local s = ns.settings
  for key, sw in pairs(self.settingWidgets) do
    local def = sw.def
    if def.kind == "bool" then sw.w:SetChecked(s[key])
    elseif def.kind == "choice" then
      for _, b in ipairs(sw.btns) do
        local on = b.value == s[key]
        SetOn(b, on)
      end
    elseif not (sw.w.HasFocus and sw.w:HasFocus()) then
      sw.w:SetText(ToDisplay(def.kind, s[key]))
    end
    if sw.row and sw.row.help then
      local h = def.help
      if type(h) == "function" then local ok, txt = pcall(h) h = ok and txt or "" end
      sw.row.help:SetText(h or "")
    end
  end
  -- Perfil activo
  local active = s.profile
  for _, card in ipairs(self.profileCards or {}) do
    local on = card.id == active
    SetOn(card, on)
    card.check:SetText(on and (St.Tag("check", 12, C.accent) .. " " .. L["|cffffffffElegido|r"]) or "")
    local c = on and C.text or C.dim
    card.desc:SetTextColor(c[1], c[2], c[3])
  end
  if self.profileNote then
    self.profileNote:SetText(active == "custom" and
      (ORANGE .. L["Personalizado:|r has cambiado opciones a mano. Pulsa un perfil para volver a sus valores."])
      or L["Pulsa un perfil para cambiar todas las opciones de compra y venta de golpe."])
  end
  if self.settingSummary then
    local capped = (s.maxBuyPrice or 0) > 0 and s.maxBuyPrice < ns.Liquid() * (s.maxShare or 0.25)
    self.settingSummary:SetText(string.format(L["Con tu oro (%s): hasta |cffffffff%s|r por objeto%s  -  beneficio mínimo |cffffffff%s|r"] ..
      L["  -  solo lo que se vende en |cffffffff%d días|r"], M(ns.Liquid()), M(ns.DealBudget()),
      capped and (ORANGE .. L[" (lo limita tu tope fijo)|r"]) or "", M(ns.MinProfit()), s.liquidityDays or 0))
  end
  if self.advancedBtn then self.advancedBtn:SetText(self.showAdvanced and L["Menos opciones"] or L["Más opciones"]) end
  self:LayoutSettings()
end

------------------------------------------------------------------------
-- Refresco general (p. ej. cuando el juego termina de cargar nombres de objetos)
------------------------------------------------------------------------
function UI:RefreshAll()
  if self.frame and self.frame:IsShown() then
    local t = self.activeTab
    if t == "deals" then self:RefreshDeals()
    elseif t == "market" then self.marketDirty = true -- (llegan nombres de objetos: se agrupan en MarketTick)
    elseif t == "watch" then self:RefreshWatch()
    elseif t == "invest" then self:RefreshInvest()
    elseif t == "sell" then self:RefreshSell()
    elseif t == "owned" then self:RefreshOwned()
    elseif t == "craft" then self:RefreshCraft()
    elseif t == "ledger" then self:RefreshLedger()
    elseif t == "history" then self:RefreshHistory()
    elseif t == "wealth" then self:RefreshWealth() end
  end
  if self.card and self.card:IsShown() and self.card.info then self:RenderCard() end
end

------------------------------------------------------------------------
-- Buscar un objeto en la ventana de la casa de subastas de Blizzard
------------------------------------------------------------------------
-- Lanza la búsqueda en la ventana de Blizzard. Antes quita la categoría y los filtros que hubiera puestos:
-- se suman a la búsqueda (con "Armas" elegida, buscar una tela no encontraba nada).
local function BlizzardSearch(text)
  local ah = AuctionHouseFrame
  local ok = pcall(function()
    if ah.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
      ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
    local bar, cats = ah.SearchBar, ah.CategoriesList
    if cats and cats.SetSelectedCategory then pcall(cats.SetSelectedCategory, cats, nil) end
    if bar.FilterButton and bar.FilterButton.Reset then pcall(bar.FilterButton.Reset, bar.FilterButton) end
    bar.SearchBox:SetText(text)
    bar:StartSearch()
  end)
  if not ok then
    C_AuctionHouse.SendBrowseQuery({ searchString = (text:gsub('"', "")), sorts = {
      { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }, filters = {}, itemClassFilters = {} })
  end
end

-- itemID (opcional): para saber si lo encontrado es ese objeto y para el nombre sin sufijo
function UI:SearchInAH(name, itemID, try)
  name = ns.CleanName(name)
  if not name then
    -- el juego aún no ha cargado el nombre: se espera un momento (como mucho 5 veces)
    try = (try or 0) + 1
    if itemID and ns.ahOpen and try <= 5 then
      local token = {}
      self.searchToken = token
      C_Timer.After(0.5, function()
        if UI.searchToken == token then UI:SearchInAH(ns.KnownName(itemID), itemID, try) end
      end)
    end
    return
  end
  if not ns.ahOpen or not AuctionHouseFrame then
    ns.Print(L["Abre la casa de subastas para buscar"], name)
    return
  end
  -- 1) entre comillas = búsqueda exacta; 2) si no sale, el nombre base sin comillas (los objetos con sufijo,
  -- "del oso", están a la venta con el nombre base)
  local texts = { '"' .. name .. '"', itemID and itemID ~= 82800 and ns.KnownName(itemID) or name } -- (82800: jaula de mascota)
  local token = {}
  self.searchToken = token
  ns.Scanner:DropJobs("ui")
  if ns.Scanner.quickScanning then
    UI:SetStatus(L["Escaneo rápido en marcha: la búsqueda saldrá en cuanto termine de leer la lista."])
  end
  local function Try(i)
    ns.Scanner:BrowseUI(function() BlizzardSearch(texts[i]) end, function(results, _, _, err)
      if UI.searchToken ~= token then return end -- ya has pedido otra
      if err then return UI:SetStatus(L["La casa de subastas no ha contestado a la búsqueda. Prueba otra vez."]) end
      local found = false
      for _, r in ipairs(results or {}) do
        if not itemID or (r.itemKey and r.itemKey.itemID == itemID) then found = true break end
      end
      if found then return end
      if texts[i + 1] then return Try(i + 1) end
      UI:SetStatus(string.format(L["Nadie vende %s ahora mismo."], name))
    end)
  end
  Try(1)
end

------------------------------------------------------------------------
-- FICHA DE ANÁLISIS de un objeto
------------------------------------------------------------------------
function UI:BuildCard()
  if self.card then return self.card end
  local f = CreateFrame("Frame", "DealScoutItemCard", UIParent)
  f:SetSize(420, 540)
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  f:SetScale(tonumber(ns.settings.uiScale) or 1)
  St.Shadow(f)
  St.Box(f, C.window, C.line)
  tinsert(UISpecialFrames, "DealScoutItemCard")

  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(56)
  local iconBtn = CreateFrame("Button", nil, head)
  iconBtn:SetSize(38, 38)
  iconBtn:SetPoint("LEFT", 10, 0)
  f.iconEdge = St.Fill(iconBtn, C.line, "BACKGROUND", 0)
  f.icon = iconBtn:CreateTexture(nil, "ARTWORK")
  f.icon:SetPoint("TOPLEFT", 2, -2)
  f.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  iconBtn:SetScript("OnEnter", function(self)
    local info = f.info
    if not info then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if info.link then GameTooltip:SetHyperlink(info.link) elseif info.itemID then GameTooltip:SetItemByID(info.itemID) end
    GameTooltip:Show()
  end)
  iconBtn:SetScript("OnLeave", GameTooltip_Hide)
  f.name = Label(head, "", "title")
  f.name:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 10, -2)
  f.name:SetWidth(310)
  f.name:SetWordWrap(false)
  f.sub = Label(head, "", "hint")
  f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
  local close = IconButton(head, "close", 26, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", -8, -8)

  f.tiles = Tiles(f, { { "mv", L["Mercado"] }, { "vel", L["Ventas/día"] }, { "trend", L["Tendencia"] },
    { "conf", L["Fiabilidad"] } }, -62, 400)
  for _, t in pairs(f.tiles) do
    local p, rel, rp, x, y = t:GetPoint(1)
    t:SetPoint(p, rel, rp, x + 10, y)
    SetFont(t.value, "body")
  end

  f.text = Label(f, "", "small")
  f.text:SetPoint("TOPLEFT", 14, -126)
  f.text:SetWidth(392)
  f.text:SetJustifyV("TOP")
  if f.text.SetSpacing then f.text:SetSpacing(3) end

  local chart = Panel(f, true)
  chart:SetPoint("BOTTOMLEFT", 10, 46)
  chart:SetSize(400, 72)
  f.chartTitle = Label(f, L["Valor diario, 30 días (derecha = hoy)"], "hint")
  f.chartTitle:SetPoint("BOTTOMLEFT", chart, "TOPLEFT", 2, 3)
  f.chartMax = Label(f, "", "hint")
  f.chartMax:SetPoint("BOTTOMRIGHT", chart, "TOPRIGHT", -2, 3)
  f.bars = {}
  for i = 1, 30 do
    local t = chart:CreateTexture(nil, "ARTWORK")
    t:SetWidth(10)
    t:SetPoint("BOTTOMLEFT", 6 + (30 - i) * 13, 6)
    f.bars[i] = t
  end

  local search = Button(f, L["Buscar en la subasta"], 160, 28, function()
    if f.info then UI:SearchInAH(f.info.searchName, f.info.itemID) end
  end, "primary")
  search:SetPoint("BOTTOMLEFT", 10, 10)
  local watch = Button(f, L["Vigilar"], 90, 28, function()
    local info = f.info
    if info then ns.Scanner:AddWatch(info.link or tostring(info.itemID), nil, info) end
  end)
  watch:SetPoint("LEFT", search, "RIGHT", 6, 0)
  local refresh = Button(f, L["Ver subastas"], 110, 28, function() UI:LoadCardLive() end)
  refresh:SetPoint("LEFT", watch, "RIGHT", 6, 0)
  self.card = f
  return f
end

-- info = {itemID, link, key, name, species, suffix, loc}
function UI:ShowItemCard(info, doSearch)
  local f = self:BuildCard()
  if not info.itemID and info.link then
    local _, id = ns.KeyFromLink(info.link)
    info.itemID = id
  end
  if not info.key then
    if info.link then
      local key, _, species, suffix, ilvl = ns.KeyFromLink(info.link)
      info.key, info.species, info.suffix = key, info.species or species, info.suffix or suffix
      info.ilvl = info.ilvl or ilvl
    else
      info.key = tostring(info.itemID)
    end
  end
  local linkName = ns.LinkName(info.link)
  info.display = linkName or ns.ItemName(info.itemID, info.name)
  info.searchName = linkName or ns.CleanName(info.name) or (not info.species and ns.KnownName(info.itemID)) or nil
  f.info, f.live = info, nil
  f:Show()
  self:RenderCard()
  self:PlaceCard()
  if ns.ahOpen then
    self:LoadCardLive()
    if doSearch then self:SearchInAH(info.searchName, info.itemID) end
  end
end

-- La ficha va al lado de la ventana donde quepa; si no cabe en ninguno, encima de su borde derecho
function UI:PlaceCard()
  local f, main = self.card, self.frame
  f:ClearAllPoints()
  if not (main and main:IsShown()) then f:SetPoint("CENTER", UIParent, "CENTER", 250, 0) return end
  local sc = tonumber(f:GetScale()) or 1
  local need, left = (tonumber(f:GetWidth()) or 420) + 6, tonumber(main:GetLeft())
  local right, screen = tonumber(main:GetRight()), (tonumber(UIParent:GetWidth()) or 0) / sc
  if left and right and right + need > screen and left >= need then
    f:SetPoint("TOPRIGHT", main, "TOPLEFT", -6, 0)
  else
    f:SetPoint("TOPLEFT", main, "TOPRIGHT", 6, 0)
  end
end

function UI:LoadCardLive()
  local f = self.card
  local info = f and f.info
  if not info or not ns.ahOpen then return end
  local itemKey
  if info.loc and C_AuctionHouse.GetItemKeyFromItem then
    local ok, k = pcall(C_AuctionHouse.GetItemKeyFromItem, info.loc)
    if ok then itemKey = k end
  end
  f.live = { loading = true }
  self:RenderCard()
  ns.Scanner:DropJobs("card") -- la ficha anterior ya no interesa
  ns.Scanner:FindAuctions({ itemID = info.itemID, species = info.species, suffix = info.suffix, ilvl = info.ilvl,
    name = info.searchName, itemKey = itemKey,
    variant = ns.Gear.On() and info.link and ns.Gear.Variant(info.itemID, info.link, info.name) or nil },
    function(results, isCommodity, _, err)
    if f.info ~= info then return end
    if err then
      f.live = { failed = true }
      return UI:RenderCard()
    end
    local comp, levels, total = {}, {}, 0
    for _, r in ipairs(results or {}) do
      local q = r.qty - (r.ownQty or 0)
      if q > 0 then
        comp[#comp + 1] = { unit = r.unit, qty = q, owner = r.owner }
        total = total + q
        local last = levels[#levels]
        if last and last.unit == r.unit then last.qty = last.qty + q
        else levels[#levels + 1] = { unit = r.unit, qty = q } end
      end
    end
    local owned = C_Item.GetItemCount(info.itemID, false) or 0
    local pseudo = { key = info.key, itemID = info.itemID, link = info.link, qty = math.max(1, owned),
      commodity = isCommodity, single = isCommodity == false, locs = info.loc and { info.loc } or {} }
    local price, pinfo = ns.Seller:OptimalPrice(pseudo, comp, ns.PriceDB:GetStats(info.key))
    f.live = { comp = comp, levels = levels, total = total, price = price, pinfo = pinfo,
      owned = owned, found = results ~= nil }
    UI:RenderCard()
  end, { front = true, tag = "card" })
end

function UI:RenderCard()
  local f = self.card
  local info = f and f.info
  if not info then return end
  local s, cut = ns.settings, ns.Cut()
  local quality = info.itemID and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(info.itemID)
  local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  local ec = color and type(color.r) == "number" and { color.r, color.g, color.b, 1 } or C.line
  St.Paint(f.iconEdge, ec)
  f.icon:SetTexture((info.itemID and C_Item.GetItemIconByID(info.itemID)) or 134400)
  local nc = info.itemID and QualityColor(info.itemID) or C.text
  f.name:SetText(info.display or "?")
  f.name:SetTextColor(nc[1], nc[2], nc[3])
  -- info.src: abierta desde Mercado mirando solo lo tuyo o solo lo compartido
  f.sub:SetText(L["Casa "] .. ns.AHLabel() .. (info.src == "own" and L["  -  solo tus escaneos"]
    or info.src == "shared" and L["  -  solo lo compartido"] or ""))

  local st = ns.PriceDB:GetStats(info.key, info.src)
  f.tiles.mv:Set(M(st and st.mv))
  f.tiles.vel:Set(Vel(st and st.vel))
  f.tiles.trend:Set(Trend(st and st.trend))
  f.tiles.conf:Set(CONF[ns.PriceDB.Confidence(st)] or "-")

  local LS = {}
  local function add(t) LS[#LS + 1] = t end
  if st and st.mv then
    local resale, why = ns.PriceDB.Resale(st)
    add(string.format(L["Último escaneo: mínimo %s  -  %d uds a la venta"], M(st.min), st.qty or 0))
    add(string.format(L["Volatilidad %s  -  %d días de datos"], st.cv and Pct(st.cv) or "-", st.days) ..
      ((st.shared or 0) > 0 and (GREY .. string.format(L["  (%d de otros jugadores)"], st.shared) .. "|r") or ""))
    add(L["Ventas medidas: "] .. (st.vel and (Vel(st.vel) .. L[" /día"]) or (GREY .. L["aún sin medir|r"])) ..
      GREY .. (st.velShared and L["  (medidas por otros jugadores)"] or string.format(L["  (%.0f h observadas)"], st.velH or 0)) .. "|r")
    add(L["Precio real de venta medido: "] .. (st.sp and M(st.sp) or (GREY .. L["aún sin medir|r"])))
    if st.recent and st.trend and st.trend < -0.08 then
      add(ORANGE .. L["Bajando: los últimos días está a "] .. M(st.recent) .. "|r")
    end
    add(" ")
    add(L["|cff6cc4ffComprar|r"])
    add(L["  Reventa prudente: "] .. M(resale) .. " /u" .. (#why > 0 and (GREY .. " (" .. table.concat(why, ", ") .. ")|r") or ""))
    add(L["  Para ganar un "] .. Pct(s.minMargin) .. L[" paga como mucho "] .. M(resale * (1 - cut) / (1 + s.minMargin)) .. " /u")
  else
    add(ORANGE .. L["Sin datos de precio todavía: haz un escaneo completo.|r"])
  end
  local vp = ns.VendorPrice(info.itemID)
  if vp then add(L["  Un vendedor (NPC) te paga "] .. M(vp) .. L[" /u: comprar por debajo es beneficio seguro"]) end
  -- equipo: lo que valen hoy las piezas de su nivel y sus estadísticas (Gear.lua)
  local gear = not info.species and ns.Gear:Describe(info.itemID, info.link, info.name)
  if gear then
    local e, q = gear.e, gear.quote
    add(" ")
    add(string.format(L["|cff6cc4ffPor nivel y estadísticas|r  -  nivel %d%s"], e.lvl,
      e.unknown and "" or e.useless and "" or L[", para "] .. ns.Gear.ForWhom(e)))
    if e.unknown then add(GREY .. L["  El juego no da sus estadísticas: no se puede comparar|r"])
    elseif e.useless then add(ORANGE .. L["  Casi nadie quiere sus estadísticas: difícil de vender|r"])
    elseif q then
      add(string.format(L["  %d piezas parecidas, a unos %s  -  se podría vender a %s"], q.n, M(q.alike), M(q.sell)))
      if q.rival then add(L["  Igual o mejor más barata: "] .. ns.Gear.Name(q.rival) .. " (" .. M(q.rival.p) .. ")") end
      if gear.e.var then
        add(GREY .. L["  (el precio de mercado de arriba junta todas sus variantes)|r"])
      end
    else add(GREY .. (ns.Gear:Pool() and L["  No hay piezas parecidas a la venta con las que compararla|r"]
      or L["  Haz un escaneo completo para compararla|r"])) end
  end
  local cost, hold = ns.Ledger:CostBasis(info.key)
  if cost then
    add(string.format(L["  En stock (registro): %d uds a %s /u, la más antigua de %s"], hold.qty, M(cost),
      Ago(hold.oldest)))
  else
    local avg = ns.Ledger:AvgCost(info.key)
    if avg then add(L["  Coste medio de lo que compraste: "] .. M(avg) .. L[" /u (ya no te queda nada)"]) end
  end
  local status, res = ns.Ledger:Status(info.key)
  if status then
    local txt = { gana = GREEN .. L["te ha dado beneficio|r"], pierde = RED .. L["has perdido oro con él|r"],
      atascado = ORANGE .. L["lo compraste y no se vende|r"], pendiente = GREY .. L["aún sin vender|r"] }
    add(string.format(L["  Tu historial: %s (comprado %d, vendido %d)"], txt[status] or status, res.bq, res.sq))
  end

  local made, used = {}, {}
  for charName, ch in pairs(ns.realm.chars or {}) do
    for _, r in pairs(ch.recipes or {}) do
      if r.o == info.itemID and #made < 2 then
        local ev = ns.Crafting:Evaluate(r, "now")
        if ev then made[#made + 1] = string.format(L["  Fabricar (%s): coste %s, beneficio %s"], charName, M(ev.cost), Profit(ev.profit)) end
      end
      if r.l and #used < 2 then
        for i, slot in ipairs(r.r) do
          for _, id in ipairs(slot.ids) do
            if id == info.itemID then
              local ev = ns.Crafting:Evaluate(r, "market")
              if ev then
                local be = (ev.value - (ev.cost - ev.costs[i].total)) / slot.q
                used[#used + 1] = string.format(L["  Para %s: puedes pagar hasta %s /u"], r.n, M(be))
              end
            end
          end
        end
      end
    end
  end
  if #made > 0 or #used > 0 then
    add(" ")
    add(L["|cff6cc4ffProfesiones|r"])
    for _, t in ipairs(made) do add(t) end
    for _, t in ipairs(used) do add(t) end
  end

  local live = f.live
  add(" ")
  if not ns.ahOpen then
    add(GREY .. L["Abre la casa de subastas para ver la competencia y el precio óptimo.|r"])
  elseif not live or live.loading then
    add(GREY .. L["Leyendo subastas actuales...|r"])
  elseif live.failed then
    add(ORANGE .. L["La casa de subastas no ha contestado: pulsa 'Ver subastas'.|r"])
  else
    if not live.found or live.total == 0 then
      add(L["|cff6cc4ffVender|r  -  nadie lo vende ahora"])
    else
      add(string.format(L["|cff6cc4ffVender|r  -  %d uds a la venta en %d precios"], live.total, #live.levels))
      local parts = {}
      for i = 1, math.min(4, #live.levels) do
        parts[#parts + 1] = string.format(L["%d a %s"], live.levels[i].qty, M(live.levels[i].unit))
      end
      add("  " .. table.concat(parts, "   "))
    end
    if live.price then
      local pi = live.pinfo or {}
      add(string.format(L["  Precio óptimo para tus %d uds: "] .. GREEN .. "%s|r /u", math.max(1, live.owned), M(live.price)))
      if pi.expQ then
        add(string.format(L["  Venderías ~%.1f en %d días  -  beneficio esperado %s"], pi.expQ, pi.horizon or 0, M(pi.exp)))
      end
      if pi.status then add("  " .. pi.status) end
    end
  end
  f.text:SetText(table.concat(LS, "\n"))
  -- la ficha crece con el texto (antes, con muchas líneas, se montaba encima del gráfico)
  local th = tonumber(f.text:GetStringHeight()) or 0
  f:SetHeight(math.max(440, math.ceil(126 + th + 24 + 72 + 46 + 4)))

  local hist = st and st.hist or {}
  -- Los días cebo (anuncios carísimos para bots que compran oro) no marcan la escala: se dibujan
  -- enteros en morado y no cuentan para el valor de mercado
  local odd = st and st.odd or {}
  local maxV, nOdd = 0, 0
  for i = 1, 30 do
    local v = hist[i]
    if v and odd[i] then nOdd = nOdd + 1
    elseif v and v > maxV then maxV = v end
  end
  f.chartMax:SetText(maxV > 0 and (L["máx "] .. M(maxV) .. (nOdd > 0 and string.format(
    L["  |cffc48cff(%d %s cebo para bots, no cuenta%s)|r"], nOdd, nOdd == 1 and L["día"] or L["días"], nOdd == 1 and "" or "n") or ""))
    or L["sin historial"])
  for i = 1, 30 do
    local bar, v = f.bars[i], hist[i]
    if v and maxV > 0 and odd[i] then
      bar:SetHeight(56)
      St.Paint(bar, C.bait)
      bar:Show()
    elseif v and maxV > 0 then
      bar:SetHeight(math.max(2, 56 * math.min(1, v / maxV)))
      if st.mv and v < st.mv * 0.9 then St.Paint(bar, C.good)
      elseif st.mv and v > st.mv * 1.1 then St.Paint(bar, C.bad)
      else St.Paint(bar, C.accent) end
      bar:Show()
    else
      bar:Hide()
    end
  end
end

------------------------------------------------------------------------
-- Clic derecho en las bolsas (con la casa de subastas abierta) y Alt+clic en enlaces
------------------------------------------------------------------------
local lastBagClick = 0
local function FromBag(bag, slot)
  if not ns.ahOpen or not bag or not slot then return end
  local now = GetTime()
  if now - lastBagClick < 0.3 then return end
  lastBagClick = now
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if info and info.itemID then
    UI:ShowItemCard({ itemID = info.itemID, link = info.hyperlink, loc = ItemLocation:CreateFromBagAndSlot(bag, slot) }, false)
  end
end

function UI:OnInit()
  self:UpdateMinimapButton()
  if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", FromBag)
  end
  if HandleModifiedItemClick then
    hooksecurefunc("HandleModifiedItemClick", function(link)
      if IsAltKeyDown() and type(link) == "string" and (link:find("|Hitem:") or link:find("|Hbattlepet:")) then
        UI:ShowItemCard({ link = link }, true)
      end
    end)
  end
end

function UI:HookAuctionHouse()
  if self.ahHooked or not AuctionHouseFrame then return end
  self.ahHooked = true
  if AuctionHouseFrame.SetPostItem then
    hooksecurefunc(AuctionHouseFrame, "SetPostItem", function(_, loc)
      if loc and loc.IsBagAndSlot and loc:IsBagAndSlot() then FromBag(loc:GetBagAndSlot()) end
    end)
  end
end

------------------------------------------------------------------------
-- RESUMEN > Patrimonio
------------------------------------------------------------------------
function UI:BuildWealth(page)
  self.wealthTiles = Tiles(page, { { "total", L["Patrimonio total"] }, { "gold", L["Oro (todos tus personajes)"] },
    { "items", L["Objetos en bolsas"] }, { "auctions", L["En subastas"] }, { "week", L["Últimos 7 días"] } }, 0)
  self.wealthSession = Label(page, "", "small", C.dim)
  self.wealthSession:SetPoint("TOPLEFT", 0, -58)
  self.wealthSession:SetPoint("RIGHT", page, "RIGHT", 0, 0)

  local chart = Panel(page, true)
  chart:SetPoint("TOPLEFT", 0, -92)
  chart:SetPoint("TOPRIGHT", 0, -92)
  chart:SetHeight(100)
  local title = Label(page, L["Patrimonio de los últimos 30 días (derecha = hoy)"], "hint")
  title:SetPoint("BOTTOMLEFT", chart, "TOPLEFT", 2, 3)
  self.wealthMax = Label(page, "", "hint")
  self.wealthMax:SetPoint("BOTTOMRIGHT", chart, "TOPRIGHT", -2, 3)
  self.wealthBars = {}
  for i = 1, 30 do
    local t = chart:CreateTexture(nil, "ARTWORK")
    t:SetWidth(20)
    t:SetPoint("BOTTOMLEFT", 18 + (30 - i) * 27.8, 6)
    self.wealthBars[i] = t
  end

  self.wealthList = CreateList(page, {
    { t = L["Personaje"], w = 170 }, { t = L["Oro"], w = 130, j = "RIGHT" }, { t = L["Bolsas"], w = 120, j = "RIGHT" },
    { t = L["Subastas"], w = 120, j = "RIGHT" }, { t = L["Total"], w = 130, j = "RIGHT" }, { t = L["Actualizado"], w = 100 },
  }, nil, L["Cada personaje se actualiza al conectarte con él. Las subastas, al abrir la pestaña de subastas."])
  self.wealthList:SetPoint("TOPLEFT", 0, -200)
  self.wealthList:SetPoint("BOTTOMRIGHT")
end

function UI:RefreshWealth()
  if not self.wealthList then return end
  local snap = ns.Wealth:Snapshot()
  local t = self.wealthTiles
  t.total:Set(Big(snap.total))
  t.gold:Set(Big(snap.gold))
  t.items:Set(Big(snap.items))
  t.auctions:Set(Big(snap.auctions))
  local week = ns.Wealth:Change(7)
  t.week:Set(week and Profit(week) or (GREY .. L["faltan datos|r"]))
  local gain, since = ns.Wealth:SessionGain()
  self.wealthSession:SetText(gain and string.format(L["Esta sesión (desde las %s): %s"], date("%H:%M", since), Profit(gain))
    or "")

  local worth, today, maxV = ns.realm.worth, ns.Today(), 0
  for i = 1, 30 do
    local w = worth[today - i + 1]
    if w and w.total > maxV then maxV = w.total end
  end
  self.wealthMax:SetText(maxV > 0 and (L["máx "] .. M(maxV)) or "")
  local prev
  for i = 30, 1, -1 do
    local bar, w = self.wealthBars[i], worth[today - i + 1]
    if w and maxV > 0 then
      bar:SetHeight(math.max(2, 84 * w.total / maxV))
      if prev and w.total < prev then St.Paint(bar, C.bad)
      else St.Paint(bar, C.good) end
      bar:Show()
      prev = w.total
    else
      bar:Hide()
    end
  end

  local data = {}
  for _, r in ipairs(snap.rows) do
    data[#data + 1] = {
      ref = r, icon = 133784, sv = { nil, r.money, r.bags, r.auctions, r.total, r.updated or 0 },
      cols = { r.name == ns.Wealth.me and ("|cff6cc4ff" .. r.name .. "|r") or r.name, M(r.money), M(r.bags), M(r.auctions),
        M(r.total), r.updated and date("%d/%m %H:%M", r.updated) or "-" },
    }
  end
  self.wealthList:SetData(data, L["Conéctate con tus personajes para ver su patrimonio."])
end

------------------------------------------------------------------------
-- Botón del minimapa (arrástralo para moverlo)
------------------------------------------------------------------------
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

function UI:UpdateMinimapButton()
  if not Minimap then return end
  if not ns.settings.showMinimap then
    if self.mmb then self.mmb:Hide() end
    return
  end
  local b = self.mmb
  if not b then
    b = CreateFrame("Button", "DealScoutMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture(St.MEDIA .. "logo")
    icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local function Place()
      local a = math.rad(ns.db.minimapAngle or 215)
      b:ClearAllPoints()
      b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
    end
    b.Place = Place
    b:SetScript("OnDragStart", function(self)
      self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local sc = Minimap:GetEffectiveScale()
        ns.db.minimapAngle = math.deg(atan2(cy / sc - my, cx / sc - mx))
        Place()
      end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnClick", function(_, button)
      if button == "RightButton" then
        UI:Build()
        UI.frame:Show()
        UI:ShowTab("wealth")
      else
        UI:Toggle()
      end
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("|cff6cc4ffDealScout|r")
      GameTooltip:AddLine(L["Clic: abrir/cerrar  -  Clic derecho: patrimonio  -  Arrastrar: mover"], 1, 1, 1, true)
      local w = ns.realm and ns.realm.worth and ns.realm.worth[ns.Today()]
      if w then GameTooltip:AddDoubleLine(L["Patrimonio"], M(w.total), 0.8, 0.8, 0.8, 1, 1, 1) end
      local last = ns.Scanner:LastScan()
      local lt = last and (last.t or (last.quick and last.quick.t)) -- solo escaneos rápidos: no hay last.t
      if lt then
        GameTooltip:AddDoubleLine(L["Último escaneo"], Ago(lt) .. "  -  " .. #(last.list or {}) .. L[" chollos"], 0.8, 0.8, 0.8, 1, 1, 1)
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    self.mmb = b
  end
  b.Place()
  b:Show()
end

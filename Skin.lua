-- DealScout: rediseño de la ventana de la casa de subastas de Blizzard con el estilo de DealScout
-- Solo cambia el ASPECTO (texturas y colores): comprar, vender y buscar siguen siendo de Blizzard.
-- Todo va protegido: si un parche cambia la ventana, lo que no encaje se queda con su aspecto original.
local _, ns = ...
local L = ns.L
local Skin = ns.Module("Skin")

local St = ns.Style
local C = St.C

-- Lo ya retocado se apunta aquí (no en los marcos de Blizzard, para no "contaminarlos")
local done = setmetatable({}, { __mode = "k" })
local tabs = setmetatable({}, { __mode = "k" })

local function Hide(t)
  if t and t.SetAlpha then pcall(t.SetAlpha, t, 0) end
end

local function IsTexture(t)
  return type(t) == "table" and t.GetObjectType and t:GetObjectType() == "Texture"
end

local BG_KEYS = { "Background", "Bg", "BackgroundTexture", "TopTileStreaks", "InsetBg", "Background2" }
local BUTTON_PARTS = { "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
  "LeftDisabled", "MiddleDisabled", "RightDisabled" }
local CORNER_PARTS = { "TopLeft", "TopRight", "BottomLeft", "BottomRight", "TopMiddle", "MiddleLeft",
  "MiddleRight", "BottomMiddle", "MiddleMiddle" }

-- Paneles (marcos con borde de Blizzard): superficie plana con borde fino
local function SkinPanel(f)
  if done[f] then return end
  local had = false
  if f.NineSlice then Hide(f.NineSlice) had = true end
  for _, k in ipairs(BG_KEYS) do
    if IsTexture(f[k]) then Hide(f[k]) had = true end
  end
  if not had then return end
  done[f] = true
  St.Box(f, C.well, C.line)
end

-- Botones normales de Blizzard: planos, como los de DealScout
local function SkinButton(b)
  if done[b] then return end
  local parts = 0
  for _, k in ipairs(BUTTON_PARTS) do if IsTexture(b[k]) then parts = parts + 1 end end
  for _, k in ipairs(CORNER_PARTS) do if IsTexture(b[k]) then parts = parts + 1 end end
  if parts < 3 then return end
  done[b] = true
  for _, k in ipairs(BUTTON_PARTS) do if IsTexture(b[k]) then Hide(b[k]) end end
  for _, k in ipairs(CORNER_PARTS) do if IsTexture(b[k]) then Hide(b[k]) end end
  Hide(b.GetNormalTexture and b:GetNormalTexture())
  Hide(b.GetPushedTexture and b:GetPushedTexture())
  Hide(b.GetDisabledTexture and b:GetDisabledTexture())
  local hl = b.GetHighlightTexture and b:GetHighlightTexture()
  if hl then pcall(hl.SetColorTexture, hl, 1, 1, 1, 0.08) end
  St.ButtonLook(b, "normal")
  -- letra clara en vez de dorada (solo si es un botón con texto)
  if b.GetFontString and b:GetFontString() then
    if b.SetNormalFontObject then pcall(b.SetNormalFontObject, b, "GameFontHighlight") end
  end
end

-- Cajas de texto (búsqueda, precios...)
local function SkinEditBox(e)
  if done[e] then return end
  local parts = 0
  for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do if IsTexture(e[k]) then parts = parts + 1 end end
  if parts < 2 then return end
  done[e] = true
  for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do if IsTexture(e[k]) then Hide(e[k]) end end
  St.Box(e, C.well, C.line, true)
end

-- Pestañas inferiores (Comprar / Vender / Subastas y las de otros addons)
local function SkinTab(t)
  if done[t] then return end
  done[t] = true
  for _, k in ipairs(BUTTON_PARTS) do if IsTexture(t[k]) then Hide(t[k]) end end
  local hl = t.GetHighlightTexture and t:GetHighlightTexture()
  if hl then pcall(hl.SetColorTexture, hl, 1, 1, 1, 0.06) end
  local bg, edge = St.Box(t, C.surface, C.line, true)
  -- raya celeste en la pestaña activa
  local line = t:CreateTexture(nil, "ARTWORK", nil, 6)
  line:SetPoint("BOTTOMLEFT", 8, 2)
  line:SetPoint("BOTTOMRIGHT", -8, 2)
  line:SetHeight(2)
  St.Paint(line, C.accent)
  line:Hide()
  tabs[t] = { line = line, bg = bg, edge = edge }
end

-- Marca la pestaña activa
function Skin:UpdateTabs()
  local frame = AuctionHouseFrame
  if not frame then return end
  local selected = PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(frame)
  for i, t in ipairs(frame.Tabs or {}) do
    local deco = tabs[t]
    if deco then
      local on = (selected == i) or (t.GetID and selected == t:GetID())
      deco.line:SetShown(on and true or false)
      St.Paint(deco.bg, on and C.active or C.surface)
      local fs = t.GetFontString and t:GetFontString()
      if fs then
        local c = on and C.text or C.dim
        fs:SetTextColor(c[1], c[2], c[3])
      end
    end
  end
end

-- Recorre la ventana y retoca todo lo que reconoce
local function Walk(f, depth)
  if not f or depth > 8 or (f.IsForbidden and f:IsForbidden()) then return end
  local kind = f.GetObjectType and f:GetObjectType()
  if kind == "Button" then
    SkinButton(f)
  elseif kind == "EditBox" then
    SkinEditBox(f)
  elseif kind == "Frame" or kind == "ScrollFrame" then
    SkinPanel(f)
  end
  if f.GetChildren then
    for _, child in ipairs({ f:GetChildren() }) do
      pcall(Walk, child, depth + 1) -- un hijo raro no detiene el resto
    end
  end
end

function Skin:Apply()
  local frame = AuctionHouseFrame
  if not frame or not ns.settings.skinAH then return end
  local ok, err = pcall(function()
    -- Ventana principal
    if not done[frame] then
      done[frame] = true
      Hide(frame.NineSlice)
      for _, k in ipairs(BG_KEYS) do if IsTexture(frame[k]) then Hide(frame[k]) end end
      Hide(frame.PortraitContainer)
      Hide(frame.portrait)
      Hide(_G.AuctionHouseFramePortrait)
      if frame.TopTileStreaks then Hide(frame.TopTileStreaks) end
      St.Shadow(frame)
      St.Box(frame, C.window, C.line)
      -- barra de título
      local head = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
      head:SetPoint("TOPLEFT", 1, -1)
      head:SetPoint("TOPRIGHT", -1, -1)
      head:SetHeight(22)
      St.Shape(head, C.side)
      local title = frame.TitleContainer and frame.TitleContainer.TitleText or frame.TitleText
      if title and title.SetTextColor then title:SetTextColor(C.text[1], C.text[2], C.text[3]) end
    end
    -- Pestañas
    for _, t in ipairs(frame.Tabs or {}) do pcall(SkinTab, t) end
    -- Todo lo demás (listas, botones, buscador, filtros...)
    Walk(frame, 0)
    Skin:UpdateTabs()
    -- Lo que Blizzard crea más tarde o cambia al cambiar de pestaña
    if not self.hooked then
      self.hooked = true
      if frame.SetDisplayMode then
        hooksecurefunc(frame, "SetDisplayMode", function()
          C_Timer.After(0, function()
            for _, t in ipairs(frame.Tabs or {}) do pcall(SkinTab, t) end
            pcall(Walk, frame, 0)
            Skin:UpdateTabs()
          end)
        end)
      end
      if PanelTemplates_SetTab then
        hooksecurefunc("PanelTemplates_SetTab", function(f)
          if f == frame then Skin:UpdateTabs() end
        end)
      end
    end
  end)
  if not ok then ns.Print(L["No se pudo aplicar del todo el estilo a la casa de subastas: "] .. tostring(err)) end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  -- un instante después, cuando Blizzard ya ha montado la ventana
  C_Timer.After(0, function() Skin:Apply() end)
end)

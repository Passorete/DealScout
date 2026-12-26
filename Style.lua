-- DealScout: estilo visual común (ventana de DealScout y casa de subastas)
-- Azul noche, superficies planas con esquinas redondeadas y un solo color de acento (celeste). El dorado queda
-- solo para el oro. Las formas y los iconos son texturas propias (carpeta Media, ver tools/make_media.py): van
-- en blanco y aquí se les da color. Si el cliente no sabe estirarlas por trozos, salen rectas: nunca da error.
local _, ns = ...
local S = {}
ns.Style = S

local MEDIA = "Interface\\AddOns\\DealScout\\Media\\"
S.MEDIA = MEDIA

S.C = {
  window    = { 0.090, 0.122, 0.169, 0.985 }, -- fondo de las ventanas
  side      = { 0.063, 0.090, 0.129, 1 },     -- menú lateral y barra de estado
  surface   = { 0.122, 0.165, 0.224, 1 },     -- tarjetas y paneles
  well      = { 0.071, 0.098, 0.137, 1 },     -- huecos: listas, gráficos y cajas de texto
  raised    = { 0.176, 0.231, 0.310, 1 },     -- botones y cabeceras de lista
  line      = { 0.227, 0.294, 0.384, 1 },     -- bordes
  accent    = { 0.424, 0.769, 1.000, 1 },     -- celeste: lo activo
  primary   = { 0.149, 0.447, 0.769, 1 },     -- botón principal
  danger    = { 0.698, 0.247, 0.220, 1 },
  active    = { 0.137, 0.263, 0.396, 1 },     -- opción elegida
  text      = { 0.910, 0.937, 0.965 },
  dim       = { 0.640, 0.710, 0.790 },
  faint     = { 0.480, 0.555, 0.645 },
  good      = { 0.384, 0.835, 0.549, 1 },
  bad       = { 1.000, 0.490, 0.431, 1 },
  bait      = { 0.769, 0.549, 1.000, 1 },
}
local C = S.C

-- Da color a una textura, sea lisa o de las nuestras (blancas)
function S.Paint(t, c, alpha)
  local a = alpha or c[4] or 1
  if t.dsShape then t:SetVertexColor(c[1], c[2], c[3], a) else t:SetColorTexture(c[1], c[2], c[3], a) end
  return t
end

-- Convierte una textura en rectángulo redondeado (esquina de 6, o de 3 con small)
function S.Shape(t, c, small)
  if t.SetTextureSliceMargins then
    t:SetTexture(MEDIA .. (small and "round3" or "round"))
    local m = small and 5 or 8
    if pcall(t.SetTextureSliceMargins, t, m, m, m, m) then t.dsShape = true end
  end
  return S.Paint(t, c)
end

function S.Fill(f, c, layer, sub)
  local t = f:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -8)
  t:SetAllPoints()
  return S.Paint(t, c)
end

-- Caja redondeada con borde de 1 píxel (dos capas: el borde detrás y el relleno encima). Devuelve relleno y borde.
function S.Box(f, fill, border, small, sub)
  sub = sub or -6
  local edge
  if border then
    edge = f:CreateTexture(nil, "BACKGROUND", nil, sub - 1)
    edge:SetAllPoints()
    S.Shape(edge, border, small)
  end
  local bg = f:CreateTexture(nil, "BACKGROUND", nil, sub)
  local i = border and 1 or 0
  bg:SetPoint("TOPLEFT", i, -i)
  bg:SetPoint("BOTTOMRIGHT", -i, i)
  S.Shape(bg, fill, small)
  return bg, edge
end

-- Sombra difuminada alrededor de una ventana
function S.Shadow(f)
  local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  if not (t.SetTextureSliceMargins and pcall(t.SetTextureSliceMargins, t, 28, 28, 28, 28)) then t:Hide() return end
  t:SetTexture(MEDIA .. "shadow")
  t:SetVertexColor(0, 0, 0, 0.75)
  t:SetPoint("TOPLEFT", -18, 16)
  t:SetPoint("BOTTOMRIGHT", 18, -20)
  return t
end

-- Brillo al pasar el ratón
function S.Hover(b, alpha, small)
  local t = b:CreateTexture(nil, "HIGHLIGHT")
  t:SetAllPoints()
  S.Shape(t, { 1, 1, 1, alpha or 0.08 }, small)
  return t
end

-- Aspecto de botón: "normal", "primary", "danger". Devuelve la textura del fondo.
S.BUTTON = {
  normal  = { C.raised, C.line },
  primary = { C.primary, { 0.310, 0.600, 0.910, 1 } },
  danger  = { C.danger, { 0.860, 0.400, 0.360, 1 } },
  ghost   = { C.window, C.line },
}
function S.ButtonLook(b, style)
  local st = S.BUTTON[style or "normal"] or S.BUTTON.normal
  return S.Box(b, st[1], st[2], true)
end

------------------------------------------------------------------------
-- Iconos (hoja de 4x4 en Media/icons.tga; el orden es el de tools/make_media.py)
------------------------------------------------------------------------
S.ICONS = { deals = 0, watch = 1, invest = 2, sell = 3, owned = 4, craft = 5, ledger = 6, wealth = 7,
  history = 8, settings = 9, close = 10, search = 11, up = 12, down = 13, check = 14, menu = 15,
  market = 11 }

function S.SetIcon(t, name, c)
  local i = S.ICONS[name] or 0
  local x, y = i % 4, math.floor(i / 4)
  t:SetTexture(MEDIA .. "icons")
  t:SetTexCoord(x / 4, (x + 1) / 4, y / 4, (y + 1) / 4)
  if c then t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
  return t
end

function S.Icon(f, name, size, c, layer)
  local t = f:CreateTexture(nil, layer or "ARTWORK")
  t:SetSize(size, size)
  return S.SetIcon(t, name, c or C.dim)
end

-- Icono para meter dentro de un texto
function S.Tag(name, size, c)
  c = c or C.text
  local r, g, b = math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)
  if name == "dot" then
    return string.format("|T%sdot:%d:%d:0:0:16:16:0:16:0:16:%d:%d:%d|t", MEDIA, size, size, r, g, b)
  end
  local i = S.ICONS[name] or 0
  local x, y = (i % 4) * 32, math.floor(i / 4) * 32
  return string.format("|T%sicons:%d:%d:0:0:128:128:%d:%d:%d:%d:%d:%d:%d|t", MEDIA, size, size, x, x + 32, y, y + 32,
    r, g, b)
end

-- Idioma del addon. Los textos del código están en español y sirven de clave; en cualquier cliente que no
-- esté en español se muestran en inglés (Locales/enUS.lua). Un texto sin traducir sale tal cual.
local _, ns = ...

local locale = (GetLocale and GetLocale()) or "enUS"
ns.locale = locale
ns.isSpanish = (locale == "esES" or locale == "esMX")

local EN = {}
ns.LocaleEN = EN

ns.L = setmetatable({}, {
  __index = function(_, k)
    if ns.isSpanish then return k end
    return EN[k] or k
  end,
})

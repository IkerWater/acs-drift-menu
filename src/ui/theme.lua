-- Colores, acento, opacidad e iconos de CSP. Sin logica de negocio.
-- Los controles (botones, listas, textos...) estan en ui/kit.
local M = {}

-- Color a partir de su codigo hexadecimal ('d8232a') y su opacidad.
local function hex(code, alpha)
  local function channel(from) return tonumber(code:sub(from, from + 1), 16) / 255 end
  return rgbm(channel(1), channel(3), channel(5), alpha or 1)
end
M.hex = hex

M.C = {
  text       = hex('f1f3f5'),
  dim        = hex('a8afb9'), -- texto secundario
  faint      = hex('8b929c'), -- titulos de grupo y datos descartados
  line       = rgbm(1, 1, 1, 0.09),
  card       = rgbm(1, 1, 1, 0.045),
  cardHover  = rgbm(1, 1, 1, 0.085),
  shade      = rgbm(0, 0, 0, 0.22), -- navegacion y barra de accion
  field      = rgbm(1, 1, 1, 0.07),
  fieldLine  = rgbm(1, 1, 1, 0.13),
  button     = hex('272a35'),
  buttonHi   = hex('353947'),
  segment    = hex('3a3e4c'),
  track      = rgbm(1, 1, 1, 0.12), -- fondo de barras de progreso y deslizadores
  cap        = hex('e8eaee'), -- teclas
  capText    = hex('14151b'),
  green      = hex('35b868'),
  greenBtn   = hex('1f7a45'),
  greenBtnHi = hex('27935a'),
  greenBg    = hex('1d4c31'),
  greenText  = hex('9ff0bf'),
  greenSoft  = hex('35b868', 0.13),
  redBg      = hex('5b1d22'),
  redText    = hex('ffb3b5'),
  dangerLine = hex('8e3a40'),
  dangerText = hex('ff8b8e'),
  dangerSoft = hex('8e3a40', 0.35),
  amber      = hex('e8b021'),
  amberBg    = hex('54400f'),
  amberBgHi  = hex('6b5215'),
  amberText  = hex('ffdc85'),
  border     = rgbm(1, 1, 1, 0.08),
  white      = rgbm(1, 1, 1, 1),
}
local C = M.C

-- Fondo de las ventanas sin opacidad, para recalcularlo cuando cambia.
local BG = hex('0d0e14')

-- Colores de acento: c = seleccion y accion principal; hover = raton encima; hi = textos y detalles.
M.ACCENTS = {
  { name = 'color.green',  c = hex('2f9e5b'), hover = hex('38b56a'), hi = hex('5fd68f') },
  { name = 'color.purple', c = hex('7c4fd0'), hover = hex('9068e0'), hi = hex('b48cff') },
  { name = 'color.orange', c = hex('c2621c'), hover = hex('d9772b'), hi = hex('ffa45c') },
  { name = 'color.blue',   c = hex('1f7f95'), hover = hex('2797b0'), hi = hex('55cfe6') },
  { name = 'color.red',    c = hex('d8232a'), hover = hex('ea3b42'), hi = hex('ff4a4f') },
}

-- Indice del acento por defecto (rojo). Debe coincidir con accentIndex en core.lua.
M.DEFAULT_ACCENT = 5

function M.applyAccent(index)
  local a = M.ACCENTS[index] or M.ACCENTS[M.DEFAULT_ACCENT]
  C.accent, C.accentHover, C.accentHi = a.c, a.hover, a.hi
  C.accentSoft = rgbm(a.c.r, a.c.g, a.c.b, 0.17)    -- fila elegida
  C.accentStrong = rgbm(a.c.r, a.c.g, a.c.b, 0.24)  -- piloto o batalla en la salida
end
M.applyAccent(M.DEFAULT_ACCENT)

-- Opacidad minima del fondo (tambien es el minimo del deslizador de Ajustes).
M.MIN_BG_ALPHA = 0.15

function M.applyBgAlpha(alpha)
  C.bg = rgbm(BG.r, BG.g, BG.b, math.max(M.MIN_BG_ALPHA, math.min(1, alpha)))
end
M.applyBgAlpha(0.92)

-- Dibuja el primer icono de CSP que exista de la lista de nombres (ui.Icons.<nombre>)
-- centrado en 'center'. Devuelve false si ninguno existe en este CSP (para usar un fallback).
local iconCache = {}
function M.icon(candidates, center, size, color)
  local key = table.concat(candidates, ',')
  local id = iconCache[key]
  if id == nil then
    id = false
    if ui.Icons and ui.drawIcon then
      for _, name in ipairs(candidates) do
        local ok, v = pcall(function() return ui.Icons[name] end)
        if ok and v ~= nil then id = v break end
      end
    end
    iconCache[key] = id
  end
  if not id then return false end
  local half = vec2(size / 2, size / 2)
  local ok = pcall(ui.drawIcon, id, center - half, center + half, color)
  if not ok then iconCache[key] = false end
  return ok
end

return M

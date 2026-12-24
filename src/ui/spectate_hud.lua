-- Ventana de telemetria del espectador (se ve aunque el menu este cerrado).
-- Una columna por coche en el plano (objetivo y acompanante). Cada columna: nombre, angulo,
-- velocidad y marcha, volante (opcion "volante") y barras de pedales (opcion "pedales").
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local COL_W, PAD = 266, 16
local HEADER_H = 106
local BAR_ROW = 20
local MARGIN_X, MARGIN_BOTTOM = 32, 84

-- Contacto entre los dos coches del plano: el fondo parpadea en rojo FLASH_PULSES veces.
local FLASH_TIME = 0.7
local FLASH_PULSES = 2
local FLASH_BG = rgbm(0.75, 0.06, 0.06, 0.92)

local PEDALS = {
  { key = 'gas',       label = 'spectate.hud_gas',       color = T.hex('35c76b') },
  { key = 'brake',     label = 'spectate.hud_brake',     color = T.hex('ff5558') },
  { key = 'clutch',    label = 'spectate.hud_clutch',    color = T.hex('4c93ff') },
  { key = 'handbrake', label = 'spectate.hud_handbrake', color = T.hex('ffb02e') },
}

local function gearText(g)
  if g == nil then return '-' end
  if g < 0 then return 'R' end
  if g == 0 then return 'N' end
  return tostring(g)
end

-- Punto sobre la circunferencia: angulo 0 arriba, positivo en sentido horario.
local function onCircle(cx, cy, r, a) return cx + math.sin(a) * r, cy - math.cos(a) * r end

local function drawWheel(steer, cx, cy)
  local r, a = 25, math.rad(steer or 0)
  local ring = T.hex('e6e9ec')
  ui.drawCircle(vec2(cx, cy), r, ring, 48, 5)
  -- Radios: izquierda, derecha y abajo (como un volante de 3 brazos).
  for _, offset in ipairs({ -math.pi / 2, math.pi / 2, math.pi }) do
    local x, y = onCircle(cx, cy, r - 2, a + offset)
    K.line(cx, cy, x, y, ring, 5)
  end
  -- Marca de centro arriba, en el color de acento.
  local x1, y1 = onCircle(cx, cy, r - 5, a)
  local x2, y2 = onCircle(cx, cy, r + 4, a)
  K.line(x1, y1, x2, y2, C.accentHi, 7)
end

-- Cifra con su unidad debajo. Devuelve la x donde empieza la siguiente.
local function figure(value, unit, x, y, size, weight)
  local width = K.text(value, x, y + 17, size, C.text, weight)
  local unitWidth = K.text(unit, x, y + 42, 13, C.dim)
  return x + math.max(width, unitWidth, size * 1.3) + 16
end

local function drawPedals(t, x, y)
  local w = COL_W - PAD * 2
  for n, p in ipairs(PEDALS) do
    local cy = y + (n - 0.5) * BAR_ROW
    K.text(I18N.get(p.label), x, cy, 13, C.dim, nil, 62)
    local value = t[p.key]
    if value ~= nil then
      value = math.max(0, math.min(1, value))
      K.rect(x + 68, cy - 4, w - 102, 8, C.track, 4)
      if value > 0.005 then K.rect(x + 68, cy - 4, math.max(6, (w - 102) * value), 8, p.color, 4) end
      K.textRight(string.format('%d', math.floor(value * 100 + 0.5)), x + w, cy, 13, C.text)
    else
      K.rect(x + 68, cy - 4, w - 102, 8, C.card, 4)
      K.textRight('—', x + w, cy, 13, C.dim)
    end
  end
end

local function drawColumn(index, left, settings)
  local t = spectate.telemetryFor(index)
  if not t then return end
  local x, right = left + PAD, left + COL_W - PAD
  local nameRight
  if index == spectate.data.target then
    nameRight = K.pill(I18N.get('spectate.on_camera'), right, 24, 'red')
  else
    local pressed
    pressed, nameRight = K.buttonRight('spect_eye_' .. index, I18N.get('spectate.hud_focus'), right, 12, 24, { icon = 'eye' })
    if pressed then spectate.focus(index) end
  end
  K.text(ac.getDriverName(index) or '', x, 24, 15, C.text, K.SEMIBOLD, nameRight - x - 8)

  if spectate.isHiddenGhost(index) then
    K.wrap(I18N.get('spectate.ghost_waiting'), x, 46, COL_W - PAD * 2, 13, C.dim)
    return
  end
  local next = figure(string.format('%d°', math.floor(math.abs(t.drift or 0) + 0.5)), I18N.get('spectate.hud_angle'), x, 42, 32, K.BOLD)
  next = figure(tostring(math.floor((t.speed or 0) + 0.5)), 'km/h', next, 42, 22, K.SEMIBOLD)
  figure(gearText(t.gear), I18N.get('spectate.hud_gear'), next, 42, 22, K.SEMIBOLD)
  if settings.showWheel then drawWheel(t.steer, right - 29, 70) end
  if settings.showPedals then drawPedals(t, x, HEADER_H) end
end

-- 0..1: intensidad del parpadeo rojo (|sin| da un pulso por cada medio periodo).
local function flashAmount()
  local at = spectate.data.contactAt
  if not at then return 0 end
  local e = os.clock() - at
  if e < 0 or e >= FLASH_TIME then return 0 end
  return math.abs(math.sin(e / FLASH_TIME * FLASH_PULSES * math.pi))
end

local function mix(a, b, k)
  return rgbm(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k,
      a.mult + (b.mult - a.mult) * k)
end

function M.draw()
  local data = spectate.data
  if not data.active or not data.target then return end
  -- Sin pedales ni volante se siguen viendo el nombre, las cifras y el boton para cambiar de coche.
  local columns = { data.target }
  if data.companion then columns[2] = data.companion end

  local width = #columns * COL_W
  local height = HEADER_H + (data.settings.showPedals and #PEDALS * BAR_ROW + 12 or 0)
  local sw, sh = K.screenSize()
  local flash = flashAmount()
  K.window('clippingpoint/spectate_hud', math.max(0, sw - width - MARGIN_X), math.max(0, sh - height - MARGIN_BOTTOM), width, height,
      { bg = flash > 0 and mix(C.bg, FLASH_BG, flash) or C.bg }, function()
    for n, index in ipairs(columns) do
      if n > 1 then K.line((n - 1) * COL_W, 0, (n - 1) * COL_W, height) end
      drawColumn(index, (n - 1) * COL_W, data.settings)
    end
  end)
end

return M

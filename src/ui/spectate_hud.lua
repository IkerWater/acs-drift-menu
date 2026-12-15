-- Ventana de telemetria del espectador (se ve aunque el menu este cerrado).
-- Una columna por coche en el plano (objetivo y acompanante). Cada columna: cabecera,
-- barras de pedales (casilla "pedales") y volante (casilla "volante").
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C = T.C

local M = {}

local COL_W = 230
local GAP = 12
local PAD = vec2(12, 10)
local HEADER_H = 50
local PEDALS_H = 132
local WHEEL_H = 124
local BAR_H = 92
local EYE_W, EYE_H = 32, 24

-- Contacto entre los dos coches del plano: el fondo parpadea en rojo FLASH_PULSES veces.
local FLASH_TIME = 0.7
local FLASH_PULSES = 2
local FLASH_BG = rgbm(0.75, 0.06, 0.06, 0.92)
local FLASH_BORDER = rgbm(1.00, 0.20, 0.20, 1)

local NO_DATA = rgbm(0.35, 0.35, 0.40, 0.6)
local TRACK = rgbm(1, 1, 1, 0.08)
local WHEEL_RING = rgbm(0.92, 0.95, 0.925, 0.85)
local PEDALS = {
  { key = 'gas',       label = 'spectate.hud_gas',       color = rgbm(0.30, 0.90, 0.40, 1) },
  { key = 'brake',     label = 'spectate.hud_brake',     color = rgbm(1.00, 0.30, 0.30, 1) },
  { key = 'clutch',    label = 'spectate.hud_clutch',    color = rgbm(0.30, 0.60, 1.00, 1) },
  { key = 'handbrake', label = 'spectate.hud_handbrake', color = rgbm(1.00, 0.70, 0.20, 1) },
}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function gearText(g)
  if g == nil then return '-' end
  if g < 0 then return 'R' end
  if g == 0 then return 'N' end
  return tostring(g)
end

local function textAt(text, pos, color, font)
  ui.setCursor(pos)
  if font then ui.pushFont(font) end
  ui.textColored(text, color)
  if font then ui.popFont() end
end

local function centeredText(text, centerX, y, color)
  local w = T.textWidth(text)
  textAt(text, vec2(centerX - w / 2, y), color)
end

-- Boton del ojo: solo en los coches que NO son el foco (pulsarlo cambia el foco a ese coche).
-- Que falte el boton ya indica cual es el piloto que se esta viendo.
local function eyeButton(index, pos)
  ui.setCursor(pos)
  if T.styledButton('##spect_eye_' .. index, vec2(EYE_W, EYE_H), false) then
    spectate.focus(index)
  end
  if ui.itemHovered() then
    ui.setTooltip(I18N.get('spectate.hud_focus'))
  end
  local center = pos + vec2(EYE_W / 2, EYE_H / 2)
  if not T.icon({ 'Eye' }, center, 16, C.text) then
    centeredText('o', center.x, center.y - 8, C.text)
  end
end

local function drawHeader(index, t, origin)
  local name = ac.getDriverName(index) or ''
  local nameRight = origin.x + COL_W
  if index ~= spectate.data.target then
    eyeButton(index, vec2(origin.x + COL_W - EYE_W, origin.y))
    nameRight = nameRight - EYE_W - 6
  end
  ui.pushClipRect(origin, vec2(nameRight, origin.y + 26), true)
  textAt(name, origin, C.text, ui.Font.Title)
  ui.popClipRect()
  if spectate.isHiddenGhost(index) then
    textAt(I18N.get('spectate.ghost_waiting'), origin + vec2(0, 26), C.dim)
    return
  end
  local line = string.format('%d km/h   %s   %s %d°', math.floor((t.speed or 0) + 0.5),
      I18N.get('spectate.hud_gear', gearText(t.gear)), I18N.get('spectate.hud_angle'),
      math.floor(math.abs(t.drift or 0) + 0.5))
  textAt(line, origin + vec2(0, 26), C.dim)
end

local function drawPedals(t, origin)
  local slotW = COL_W / #PEDALS
  local barW = 22
  for n, p in ipairs(PEDALS) do
    local cx = origin.x + slotW * (n - 0.5)
    local top = origin.y
    local bottom = top + BAR_H
    local x1, x2 = cx - barW / 2, cx + barW / 2
    ui.drawRectFilled(vec2(x1, top), vec2(x2, bottom), TRACK, 4)
    local v = t[p.key]
    if v ~= nil then
      v = math.max(0, math.min(1, v))
      if v > 0.005 then
        ui.drawRectFilled(vec2(x1, bottom - BAR_H * v), vec2(x2, bottom), p.color, 4)
      end
      centeredText(string.format('%d', math.floor(v * 100 + 0.5)), cx, bottom + 4, C.text)
    else
      ui.drawRectFilled(vec2(x1, top), vec2(x2, bottom), NO_DATA, 4)
      centeredText('—', cx, bottom + 4, C.dim)
    end
    centeredText(I18N.get(p.label), cx, bottom + 20, C.dim)
  end
end

-- Punto sobre la circunferencia: angulo 0 arriba, positivo en sentido horario.
local function onCircle(c, r, a)
  return c + vec2(math.sin(a) * r, -math.cos(a) * r)
end

local function drawWheel(t, origin)
  local r = 44
  local c = vec2(origin.x + COL_W / 2, origin.y + r + 4)
  local steer = t.steer or 0
  local a = math.rad(steer)
  local ring = WHEEL_RING
  ui.drawCircle(c, r, ring, 48, 7)
  -- Radios: izquierda, derecha y abajo (como un volante de 3 brazos).
  for _, off in ipairs({ -math.pi / 2, math.pi / 2, math.pi }) do
    ui.drawLine(onCircle(c, 9, a + off), onCircle(c, r - 3, a + off), ring, 5)
  end
  ui.drawCircleFilled(c, 10, ring, 24)
  -- Marca de centro arriba, en el color de acento.
  ui.drawLine(onCircle(c, r - 6, a), onCircle(c, r + 4, a), C.accentHi, 7)
  centeredText(string.format('%d°', math.floor(steer + 0.5)), c.x, c.y + r + 8, C.text)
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

local function columnHeight(s)
  local h = HEADER_H
  if s.showPedals then h = h + PEDALS_H end
  if s.showWheel then h = h + WHEEL_H end
  return h
end

local function drawColumn(index, x0, s)
  local t = spectate.telemetryFor(index)
  if not t then return end
  local y = PAD.y
  drawHeader(index, t, vec2(x0, y))
  y = y + HEADER_H
  if s.showPedals then
    drawPedals(t, vec2(x0, y))
    y = y + PEDALS_H
  end
  if s.showWheel then
    drawWheel(t, vec2(x0, y))
  end
end

function M.draw()
  local data = spectate.data
  local s = data.settings
  if not data.active or not data.target then return end
  -- Sin pedales ni volante se sigue mostrando la cabecera de cada coche (nombre, datos y el
  -- boton del ojo para cambiar el foco).

  local columns = { data.target }
  if data.companion then columns[2] = data.companion end

  local width = PAD.x * 2 + #columns * COL_W + (#columns - 1) * GAP
  local height = PAD.y * 2 + columnHeight(s)
  local sw, sh = screenSize()
  -- Abajo a la derecha, separado del borde.
  local position = vec2(math.max(0, sw - width - 24), math.max(0, sh - height - 120))

  local flash = flashAmount()
  ui.pushStyleColor(ui.StyleColor.WindowBg, flash > 0 and mix(C.bg, FLASH_BG, flash) or C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, flash > 0 and mix(C.accent, FLASH_BORDER, flash) or C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/spectate_hud', position, vec2(width, height), false, true, function()
    for n, index in ipairs(columns) do
      drawColumn(index, PAD.x + (n - 1) * (COL_W + GAP), s)
    end
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

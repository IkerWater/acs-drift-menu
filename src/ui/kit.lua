-- Controles del menu, dibujados en posiciones absolutas dentro de la ventana actual: textos,
-- botones, filas, listas, etiquetas, deslizadores... Sin logica de negocio.
-- Convenciones: x, y = esquina superior izquierda; cy = centro vertical; xr = borde derecho.
-- Los controles se identifican con 'id', que tiene que ser unico dentro de su ventana.
local core = import('core')
local T = import('ui/theme')
local C = T.C

local M = {}

-- ------------------------------------------------------------------ pantalla y fundidos
function M.screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

-- Opacidad global de lo que se dibuja con este modulo (fundidos de entrada y salida).
local fade = 1
function M.setFade(value) fade = value end

local function shade(color)
  if fade >= 1 then return color end
  return rgbm(color.r, color.g, color.b, color.mult * fade)
end
M.shade = shade

-- ------------------------------------------------------------------ texto
-- DirectWrite con Segoe UI; si este CSP no lo ofrece se usa la fuente normal del juego.
local HAS_DWRITE = ui.pushDWriteFont and ui.popDWriteFont and ui.dwriteDrawText
    and ui.measureDWriteText and true or false

M.SEMIBOLD, M.BOLD = 'SemiBold', 'Bold'
local FONT = 'Segoe UI'

local function withFont(weight, fn, ...)
  ui.pushDWriteFont(weight and (FONT .. ';Weight=' .. weight) or FONT)
  local ok, result = pcall(fn, ...)
  ui.popDWriteFont()
  return ok and result or nil
end

-- Medidas y textos recortados en cache. Se vacia al crecer: hay textos que cambian cada segundo.
local sizes, cuts, wraps, cached = {}, {}, {}, 0
local function remember(cache, key, value)
  cached = cached + 1
  if cached > 4000 then
    sizes, cuts, wraps, cached = {}, {}, {}, 0
    return value
  end
  cache[key] = value
  return value
end

-- Ancho y alto de un texto.
function M.measure(text, size, weight)
  size = size or 15
  local key = size .. (weight or '') .. '\1' .. text
  local found = sizes[key]
  if not found then
    local measured
    if HAS_DWRITE then
      measured = withFont(weight, ui.measureDWriteText, text, size)
    else
      local ok, value = pcall(ui.measureText, text)
      measured = ok and value or nil
    end
    if measured and measured.x then
      found = { measured.x, measured.y }
    else
      found = { #text * size * 0.55, size * 1.33 }
    end
    remember(sizes, key, found)
  end
  return found[1], found[2]
end

-- Recorta el texto con puntos suspensivos si no cabe, sin partir caracteres UTF-8.
function M.fit(text, maxWidth, size, weight)
  if not maxWidth or M.measure(text, size, weight) <= maxWidth then return text end
  local key = math.floor(maxWidth) .. '\1' .. (size or 15) .. (weight or '') .. '\1' .. text
  local found = cuts[key]
  if found then return found end
  local ends = {}
  for position in text:gmatch('()[%z\1-\127\194-\244][\128-\191]*') do ends[#ends + 1] = position - 1 end
  local low, high = 0, #ends
  while low < high do
    local middle = math.ceil((low + high) / 2)
    if M.measure(text:sub(1, ends[middle]) .. '…', size, weight) <= maxWidth then low = middle else high = middle - 1 end
  end
  local head = low > 0 and text:sub(1, ends[low]):gsub('%s+$', '') or ''
  return remember(cuts, key, head .. '…')
end

local function drawRaw(text, x, y, size, color, weight)
  local at = vec2(math.floor(x + 0.5), math.floor(y + 0.5))
  if HAS_DWRITE then
    withFont(weight, ui.dwriteDrawText, text, size, at, shade(color))
  else
    ui.drawText(text, at, shade(color))
  end
end

-- Texto en una linea, centrado en vertical en cy. Devuelve su ancho.
function M.text(text, x, cy, size, color, weight, maxWidth)
  size = size or 15
  text = M.fit(tostring(text), maxWidth, size, weight)
  local w, h = M.measure(text, size, weight)
  drawRaw(text, x, cy - h / 2, size, color or C.text, weight)
  return w
end

function M.textRight(text, xr, cy, size, color, weight, maxWidth)
  text = M.fit(tostring(text), maxWidth, size, weight)
  return M.text(text, xr - M.measure(text, size, weight), cy, size, color, weight)
end

function M.textCenter(text, cx, cy, size, color, weight, maxWidth)
  text = M.fit(tostring(text), maxWidth, size, weight)
  return M.text(text, cx - M.measure(text, size, weight) / 2, cy, size, color, weight)
end

local function wrapLines(text, width, size, weight)
  local key = math.floor(width) .. '\2' .. size .. (weight or '') .. '\2' .. text
  local lines = wraps[key]
  if lines then return lines end
  lines = {}
  local current = ''
  for word in text:gmatch('%S+') do
    local candidate = current == '' and word or current .. ' ' .. word
    if current ~= '' and M.measure(candidate, size, weight) > width then
      lines[#lines + 1] = current
      current = word
    else
      current = candidate
    end
  end
  lines[#lines + 1] = current
  return remember(wraps, key, lines)
end

local function lineHeight(size) return math.floor(size * 1.36 + 0.5) end

function M.wrapHeight(text, width, size, weight)
  return #wrapLines(text, width, size or 15, weight) * lineHeight(size or 15)
end

-- Texto en varias lineas a partir de y. Devuelve el alto ocupado.
function M.wrap(text, x, y, width, size, color, weight, centered)
  size = size or 15
  local step = lineHeight(size)
  local lines = wrapLines(text, width, size, weight)
  for n, line in ipairs(lines) do
    local cy = y + (n - 0.5) * step
    if centered then
      M.textCenter(line, x + width / 2, cy, size, color, weight, width)
    else
      M.text(line, x, cy, size, color, weight, width)
    end
  end
  return #lines * step
end

-- ------------------------------------------------------------------ formas e iconos
function M.rect(x, y, w, h, color, radius)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), shade(color), radius or 0)
end

function M.outline(x, y, w, h, color, radius, thickness)
  thickness = thickness or 1
  local inset = thickness / 2
  ui.drawRect(vec2(x + inset, y + inset), vec2(x + w - inset, y + h - inset), shade(color), radius or 0, nil, thickness)
end

function M.line(x1, y1, x2, y2, color, thickness)
  ui.drawLine(vec2(x1, y1), vec2(x2, y2), shade(color or C.line), thickness or 1)
end

function M.card(x, y, w, h, color) M.rect(x, y, w, h, color or C.card, 10) end

-- Banda de color a la izquierda de una ventana con esquinas redondeadas.
function M.edge(height, color)
  ui.pushClipRect(vec2(0, 0), vec2(5, height), true)
  M.rect(0, 0, 40, height, color, 14)
  ui.popClipRect()
end

-- Iconos dibujados con lineas: no dependen de los que traiga CSP.
local function stroke(points, cx, cy, size, color)
  for n = 1, #points - 2, 2 do
    M.line(cx + points[n] * size, cy + points[n + 1] * size, cx + points[n + 2] * size, cy + points[n + 3] * size,
        color, math.max(1.5, size / 8))
  end
end

local SHAPES = {
  check = function(...) stroke({ -0.38, 0.02, -0.12, 0.3, 0.4, -0.3 }, ...) end,
  close = function(...)
    stroke({ -0.3, -0.3, 0.3, 0.3 }, ...)
    stroke({ -0.3, 0.3, 0.3, -0.3 }, ...)
  end,
  minus = function(...) stroke({ -0.35, 0, 0.35, 0 }, ...) end,
  plus = function(...)
    stroke({ -0.35, 0, 0.35, 0 }, ...)
    stroke({ 0, -0.35, 0, 0.35 }, ...)
  end,
  right = function(...) stroke({ -0.15, -0.32, 0.17, 0, -0.15, 0.32 }, ...) end,
  down = function(...) stroke({ -0.32, -0.15, 0, 0.17, 0.32, -0.15 }, ...) end,
  up = function(...) stroke({ -0.32, 0.15, 0, -0.17, 0.32, 0.15 }, ...) end,
  arrowUp = function(...)
    stroke({ -0.3, -0.08, 0, -0.38, 0.3, -0.08 }, ...)
    stroke({ 0, -0.38, 0, 0.4 }, ...)
  end,
  dot = function(cx, cy, size, color) ui.drawCircleFilled(vec2(cx, cy), size * 0.4, shade(color), 24) end,
  dots = function(cx, cy, size, color)
    for n = -1, 1 do ui.drawCircleFilled(vec2(cx, cy + n * size * 0.34), size * 0.1, shade(color), 12) end
  end,
}

-- Iconos de CSP: nombres a probar en orden.
local ICONS = {
  car = { 'Car', 'SteeringWheel', 'Steering' },
  palette = { 'Palette', 'Paintbrush' },
  location = { 'Location', 'Crosshair', 'Pin' },
  ghost = { 'Ghost', 'Person', 'User' },
  eye = { 'Eye' },
  track = { 'Road', 'Map' },
  layouts = { 'Layers', 'List', 'ListAlt' },
  trophy = { 'Trophy' },
  shield = { 'Shield', 'Key' },
  settings = { 'Settings' },
  people = { 'Group', 'Person', 'User' },
  refresh = { 'Restart', 'Reset' },
  search = { 'Search' },
  file = { 'File', 'Document' },
  download = { 'Download' },
  trash = { 'Trash', 'Delete' },
  warning = { 'Warning' },
}

-- Devuelve false si este CSP no tiene el icono.
function M.icon(name, cx, cy, size, color)
  color = color or C.text
  if SHAPES[name] then
    SHAPES[name](cx, cy, size, color)
    return true
  end
  return T.icon(ICONS[name] or { name }, vec2(math.floor(cx + 0.5), math.floor(cy + 0.5)), size, shade(color))
end

-- ------------------------------------------------------------------ zonas pulsables
-- Devuelve si se ha pulsado, si el raton esta encima y si se mantiene pulsada.
local function hit(id, x, y, w, h)
  ui.setCursor(vec2(x, y))
  local pressed = ui.invisibleButton('##' .. id, vec2(w, h))
  local hovered = ui.itemHovered()
  local ok, active = pcall(ui.itemActive)
  if hovered and ui.setMouseCursor and ui.MouseCursor then ui.setMouseCursor(ui.MouseCursor.Hand) end
  return pressed, hovered, ok and active == true
end
M.hit = hit

-- ------------------------------------------------------------------ botones
local KINDS = {
  default = { bg = 'button', hover = 'buttonHi', text = 'text' },
  primary = { bg = 'accent', hover = 'accentHover', text = 'white' },
  ok      = { bg = 'greenBtn', hover = 'greenBtnHi', text = 'white' },
  amber   = { bg = 'amberBg', hover = 'amberBgHi', text = 'amberText' },
  danger  = { hover = 'dangerSoft', text = 'dangerText', line = 'dangerLine' },
  ghost   = { hover = 'cardHover', text = 'text' }, -- sin fondo
}
local NO_OPTIONS = {}

local function buttonText(h)
  if h <= 26 then return 13 end
  if h <= 32 then return 14 end
  return h >= 44 and 17 or 15
end

-- Ancho natural de un boton segun su texto e icono.
function M.buttonWidth(label, h, icon)
  local w = M.measure(label, buttonText(h), M.SEMIBOLD) + (h <= 32 and 24 or 32)
  return math.ceil(icon and w + 24 or w)
end

-- options: kind (ver KINDS), icon, disabled, tooltip, selected (contorno de elegido).
-- Con label = '' queda solo el icono. Devuelve true al pulsarlo.
function M.button(id, label, x, y, w, h, options)
  options = options or NO_OPTIONS
  local kind = KINDS[options.kind or 'default']
  local pressed, hovered = false, false
  local previous = fade
  if options.disabled then
    fade = fade * 0.45
  else
    pressed, hovered = hit(id, x, y, w, h)
  end
  local bg = hovered and kind.hover or kind.bg
  if bg then M.rect(x, y, w, h, C[bg], 8) end
  if kind.line then M.outline(x, y, w, h, C[kind.line], 8, 1) end
  if options.selected then M.outline(x, y, w, h, C.white, 8, 2) end

  local cx, cy = x + w / 2, y + h / 2
  local color = C[kind.text]
  local iconSize = h >= 34 and 16 or 14
  if label == '' then
    M.icon(options.icon, cx, cy, iconSize, color)
  else
    local size = buttonText(h)
    local room = w - 12 - (options.icon and iconSize + 8 or 0)
    local text = M.fit(label, room, size, M.SEMIBOLD)
    local textWidth = M.measure(text, size, M.SEMIBOLD)
    local left = cx - textWidth / 2
    if options.icon then
      local total = textWidth + iconSize + 8
      if M.icon(options.icon, cx - total / 2 + iconSize / 2, cy, iconSize, color) then
        left = cx - total / 2 + iconSize + 8
      end
    end
    M.text(text, left, cy, size, color, M.SEMIBOLD)
  end
  fade = previous
  if hovered and options.tooltip then ui.setTooltip(options.tooltip) end
  return pressed
end

-- Boton de ancho natural pegado por la derecha a xr. Devuelve si se ha pulsado y su x izquierda.
function M.buttonRight(id, label, xr, y, h, options)
  local w = label == '' and h or M.buttonWidth(label, h, options and options.icon)
  return M.button(id, label, xr - w, y, w, h, options), xr - w
end

-- ------------------------------------------------------------------ filas
-- Una fila puede llevar botones propios, y en CSP recibe el raton lo que se envia primero. Por eso
-- se pinta con el estado del fotograma anterior (rowBackground), despues van sus botones y al final
-- su zona pulsable (rowHit).
local hoveredRows = {}

function M.rowBackground(id, x, y, w, h, selected)
  local color = selected and C.accentSoft or (hoveredRows[id] and C.cardHover or C.card)
  M.rect(x, y, w, h, color, 8)
  if selected then M.outline(x, y, w, h, C.accent, 8, 2) end
end

function M.rowHit(id, x, y, w, h)
  local pressed, hovered = hit(id, x, y, w, h)
  hoveredRows[id] = hovered or nil
  return pressed
end

-- Fila sin botones dentro.
function M.row(id, x, y, w, h, selected)
  M.rowBackground(id, x, y, w, h, selected)
  return M.rowHit(id, x, y, w, h)
end

-- ------------------------------------------------------------------ etiquetas y teclas
local PILLS = {
  default = { rgbm(1, 1, 1, 0.1), C.text },
  green = { C.greenBg, C.greenText },
  red = { C.redBg, C.redText },
  amber = { C.amberBg, C.amberText },
}

function M.pillWidth(text) return math.ceil(M.measure(text, 13)) + 18 end

-- Etiqueta redondeada pegada por la derecha a xr. Devuelve su x izquierda.
function M.pill(text, xr, cy, kind)
  local w = M.pillWidth(text)
  local style = PILLS[kind or 'default']
  M.rect(xr - w, cy - 11, w, 22, style[1], 11)
  M.text(text, xr - w + 9, cy, 13, style[2])
  return xr - w
end

function M.keyWidth(text, h) return math.max(h, math.ceil(M.measure(text, h >= 24 and 14 or 12, M.SEMIBOLD)) + (h >= 24 and 16 or 10)) end

-- Tecla del teclado. Devuelve su ancho.
function M.key(text, x, cy, h)
  h = h or 26
  local w = M.keyWidth(text, h)
  M.rect(x, cy - h / 2, w, h, C.cap, h >= 24 and 6 or 4)
  M.textCenter(text, x + w / 2, cy, h >= 24 and 14 or 12, C.capText, M.SEMIBOLD)
  return w
end

-- ------------------------------------------------------------------ selectores
-- options: { { value, label, icon? }, ... }. Con w = nil cada opcion ocupa lo que su texto.
function M.segmentWidth(options, h)
  local size, w = h >= 34 and 15 or 14, 4
  for _, o in ipairs(options) do w = w + math.ceil(M.measure(o[2], size, M.SEMIBOLD)) + (h >= 34 and 28 or 22) end
  return w
end

-- Devuelve el valor pulsado, o nil si no se ha pulsado ninguno.
function M.segment(id, options, current, x, y, w, h)
  local natural = M.segmentWidth(options, h)
  local size, pad = h >= 34 and 15 or 14, h >= 34 and 28 or 22
  M.rect(x, y, w or natural, h, rgbm(1, 1, 1, 0.06), 9)
  local result
  local left = x + 2
  for n, o in ipairs(options) do
    local width = w and (w - 4) / #options or math.ceil(M.measure(o[2], size, M.SEMIBOLD)) + pad
    local selected = o[1] == current
    local pressed, hovered = hit(id .. '_' .. n, left, y, width, h)
    if selected then
      M.rect(left, y + 2, width, h - 4, C.segment, 7)
    elseif hovered then
      M.rect(left, y + 2, width, h - 4, C.cardHover, 7)
    end
    local weight = selected and M.SEMIBOLD or nil
    local color = selected and C.white or C.text
    local textWidth = M.measure(o[2], size, weight)
    local start = left + (width - textWidth) / 2
    if o[3] and M.icon(o[3], start - 12, y + h / 2, 16, color) then start = start + 4 end
    M.text(o[2], start, y + h / 2, size, color, weight)
    if pressed then result = o[1] end
    left = left + width
  end
  return result
end

-- Interruptor pegado por la derecha a xr. Devuelve true al pulsarlo.
function M.toggle(id, value, xr, cy)
  local x, y = xr - 40, cy - 11
  local pressed = hit(id, x - 4, y - 4, 48, 30)
  M.rect(x, y, 40, 22, value and C.accent or T.hex('4a4e5c'), 11)
  ui.drawCircleFilled(vec2(value and x + 29 or x + 11, cy), 8, shade(C.white), 24)
  return pressed
end

-- Deslizador. Devuelve el valor (nuevo si se esta moviendo) y si ha cambiado.
function M.slider(id, value, min, max, x, cy, w)
  local _, hovered, active = hit(id, x - 9, cy - 12, w + 18, 24)
  if active then
    local position = (ui.mousePos().x - ui.windowPos().x - x) / w
    value = min + (max - min) * math.max(0, math.min(1, position))
  end
  local fraction = math.max(0, math.min(1, (value - min) / (max - min)))
  M.rect(x, cy - 3, w, 6, C.segment, 3)
  if fraction > 0 then M.rect(x, cy - 3, w * fraction, 6, C.accent, 3) end
  ui.drawCircleFilled(vec2(x + w * fraction, cy), (active or hovered) and 10 or 9, shade(C.white), 32)
  return value, active
end

function M.progress(x, y, w, fraction, color)
  fraction = math.max(0, math.min(1, fraction))
  M.rect(x, y, w, 8, C.track, 4)
  if fraction > 0 then M.rect(x, y, math.max(8, w * fraction), 8, color or C.green, 4) end
end

-- ------------------------------------------------------------------ campos
local CLEAR = rgbm(0, 0, 0, 0)

-- Campo de texto de una linea. options: hint, icon, flags. Devuelve texto, Enter y si se esta editando.
function M.input(id, text, x, y, w, h, options)
  options = options or NO_OPTIONS
  local left = options.icon and 36 or 10
  M.rect(x, y, w, h, C.field, 8)
  local flags = options.flags or 0
  local label = '##' .. id
  if options.hint then
    label = options.hint .. label
    flags = bit.bor(flags, (ui.InputTextFlags and ui.InputTextFlags.Placeholder) or 0)
  end
  local ok, measured = pcall(ui.measureText, 'A')
  local fontHeight = ok and measured and measured.y or 14
  ui.setCursor(vec2(x + left - 6, y))
  ui.setNextItemWidth(w - left + 2)
  ui.pushStyleColor(ui.StyleColor.FrameBg, CLEAR)
  ui.pushStyleColor(ui.StyleColor.FrameBgHovered, CLEAR)
  ui.pushStyleColor(ui.StyleColor.FrameBgActive, CLEAR)
  ui.pushStyleColor(ui.StyleColor.Text, C.text)
  ui.pushStyleVar(ui.StyleVar.FramePadding, vec2(6, math.max(0, (h - fontHeight) / 2)))
  local value, _, enter = ui.inputText(label, text, flags)
  ui.popStyleVar(1)
  ui.popStyleColor(4)
  local known, active = pcall(ui.itemActive)
  active = known and active == true
  if active then core.state.typing = true end -- que las teclas del menu no actuen mientras se escribe
  M.outline(x, y, w, h, active and C.accentHi or C.fieldLine, 8, active and 2 or 1)
  if options.icon then M.icon(options.icon, x + 20, y + h / 2, 16, C.dim) end
  return value, enter == true, active
end

-- Asignacion de tecla o boton de CSP (ac.ControlButton), con el estilo de los botones pequenos.
function M.control(button, x, y, w, h)
  ui.setCursor(vec2(x, y))
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 8)
  ui.pushStyleColor(ui.StyleColor.Button, C.button)
  ui.pushStyleColor(ui.StyleColor.ButtonHovered, C.buttonHi)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.button)
  button:control(vec2(w, h))
  ui.popStyleColor(3)
  ui.popStyleVar(1)
end

-- ------------------------------------------------------------------ zonas con scroll
local LIST_FLAGS = (ui.WindowFlags and ui.WindowFlags.ThinScrollbar) or 0
local FIXED_FLAGS = bit.bor(ui.WindowFlags.NoScrollbar, ui.WindowFlags.NoScrollWithMouse)
M.FIXED_FLAGS = FIXED_FLAGS

-- Ventana hija sin fondo ni margenes. fn dibuja desde (0, 0).
function M.child(id, x, y, w, h, flags, fn)
  ui.setCursor(vec2(x, y))
  ui.pushStyleColor(ui.StyleColor.ChildBg, CLEAR)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.childWindow(id, vec2(w, h), false, flags, fn)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

-- Lista con scroll si el contenido no cabe. fn(ancho) dibuja desde (0, 0) con el ancho que queda
-- libre junto a la barra de scroll.
function M.list(id, x, y, w, h, contentHeight, fn)
  local scrolls = contentHeight > h + 0.5
  M.child(id, x, y, w, math.max(1, h), scrolls and LIST_FLAGS or FIXED_FLAGS, function()
    fn(scrolls and w - 12 or w)
    if scrolls then
      ui.setCursor(vec2(0, contentHeight - 1))
      ui.dummy(vec2(1, 1))
    end
  end)
end

-- ------------------------------------------------------------------ bloques
-- Titulo de una pantalla con su explicacion. Devuelve la y inferior.
function M.heading(title, subtitle, x, y, w)
  M.text(title, x, y + 13, 19, C.text, M.SEMIBOLD, w)
  if not subtitle or subtitle == '' then return y + 26 end
  M.text(subtitle, x, y + 35, 13, C.dim, nil, w)
  return y + 44
end

-- Titulo pequeno con una linea debajo, centrados juntos en cy.
function M.pair(title, subtitle, x, cy, w)
  if not subtitle or subtitle == '' then
    M.text(title, x, cy, 15, C.text, M.SEMIBOLD, w)
    return
  end
  M.text(title, x, cy - 9, 15, C.text, M.SEMIBOLD, w)
  M.text(subtitle, x, cy + 10, 13, C.dim, nil, w)
end

-- Aviso con un boton opcional (sin conexion, listas vacias...). Devuelve y inferior y si se ha pulsado.
function M.notice(id, text, action, x, y, w)
  local height = M.wrapHeight(text, w - 28, 15)
  local total = height + 28 + (action and 46 or 0)
  M.card(x, y, w, total)
  M.wrap(text, x + 14, y + 14, w - 28, 15, C.dim)
  local pressed = false
  if action then
    pressed = M.button(id, action, x + 14, y + 14 + height + 10, M.buttonWidth(action, 36), 36, { kind = 'primary' })
  end
  return y + total, pressed
end

-- Fila de ajustes dentro de una tarjeta: texto a la izquierda y linea separadora debajo.
function M.setting(label, x, y, w, h, last)
  M.text(label, x, y + h / 2, 15, C.text)
  if not last then M.line(x, y + h, x + w, y + h, C.line) end
  return y + h / 2
end

-- Pasos de un proceso: hechos en verde y el actual con el acento. Ocupa 27 px de alto.
function M.steps(names, current, x, y, w)
  local gap = 6
  local width = (w - gap * (#names - 1)) / #names
  for n, name in ipairs(names) do
    local left = x + (n - 1) * (width + gap)
    M.rect(left, y, width, 3, n < current and C.green or (n == current and C.accent or C.segment), 1)
    M.text(name, left, y + 17, 13, n < current and C.text or (n == current and C.white or C.faint),
        n == current and M.SEMIBOLD or nil, width)
  end
end

-- ------------------------------------------------------------------ ventanas flotantes
-- options: bg, border, passive (no recibe el raton). fn dibuja desde (0, 0), sin margenes.
function M.window(id, x, y, w, h, options, fn)
  options = options or NO_OPTIONS
  ui.pushStyleColor(ui.StyleColor.WindowBg, shade(options.bg or C.bg))
  ui.pushStyleColor(ui.StyleColor.Border, shade(options.border or C.border))
  ui.pushStyleVar(ui.StyleVar.WindowRounding, options.rounding or 14)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow(id, vec2(math.floor(x), math.floor(y)), vec2(w, math.ceil(h)), false, not options.passive, fn)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

-- Los avisos de arriba (centro y derecha) se colocan uno debajo de otro, en el orden en que se
-- dibujan. beginFrame se llama una vez por fotograma, antes de dibujar nada.
local STACK_TOP, STACK_GAP = 32, 12
local nextCenter, nextRight = STACK_TOP, STACK_TOP

function M.beginFrame() nextCenter, nextRight = STACK_TOP, STACK_TOP end

function M.placeCenter(w, h)
  local y = nextCenter
  nextCenter = y + h + STACK_GAP
  return math.max(0, (M.screenSize() - w) / 2), y
end

function M.placeRight(w, h)
  local y = nextRight
  nextRight = y + h + STACK_GAP
  return math.max(STACK_TOP, M.screenSize() - w - STACK_TOP), y
end

-- Arrastre de una ventana por su cabecera. state = { x, y, dragging }; reserved = ancho a la derecha
-- que ocupan los botones. Mantiene la ventana en pantalla y devuelve true al soltarla.
function M.drag(state, w, h, headerHeight, reserved)
  local sw, sh = M.screenSize()
  local mouse = ui.mousePos()
  local over = mouse.x >= state.x and mouse.x <= state.x + w - reserved
      and mouse.y >= state.y and mouse.y <= state.y + headerHeight
  if not state.dragging and over and ui.mouseClicked(ui.MouseButton.Left) then state.dragging = true end
  local released = false
  if state.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ui.mouseDelta()
      state.x, state.y = state.x + delta.x, state.y + delta.y
    else
      state.dragging, released = false, true
    end
  end
  state.x = math.max(0, math.min(math.max(0, sw - w), state.x))
  state.y = math.max(0, math.min(math.max(0, sh - h), state.y))
  return released
end

-- Numero guardado en CSP, o el valor por defecto si no es valido.
function M.validNumber(value, default)
  if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge then return default end
  return value
end

return M

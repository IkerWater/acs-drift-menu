-- Mensaje de bienvenida en el centro de la pantalla al entrar al servidor (una vez por sesion).
-- Indica la tecla configurada para abrir el menu. Desaparece al abrir el menu o tras unos segundos.
local core = import('core')
local T = import('ui/theme')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 460
local DURATION = 12 -- segundos visible (sin contar el fundido)
local FADE = 0.8    -- segundos de fundido de entrada/salida
local TITLE_A, TITLE_B, TITLE_SIZE = 'Clipping', 'Point', 35
local GREETING_SIZE = 24 -- tamano de "Bienvenido a"

local height = 200 -- se ajusta al contenido
local shownAt       -- os.clock() del primer frame en pista (nil = aun no)
local closingAt     -- os.clock() en que empezo el fundido de salida
local done = false
local titleWidthA, titleWidthB

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function measureTitle(text, fallback)
  if ui.measureDWriteText then
    local ok, size = pcall(ui.measureDWriteText, text, TITLE_SIZE)
    if ok and size and size.x > 0 then return math.ceil(size.x) end
  end
  return fallback
end

local function faded(color, alpha)
  return rgbm(color.r, color.g, color.b, color.mult * alpha)
end

-- Titulo "ClippingPoint" centrado, igual que la cabecera del menu.
local function title(alpha)
  if not titleWidthA then
    titleWidthA = measureTitle(TITLE_A, 136)
    titleWidthB = measureTitle(TITLE_B, 86)
  end
  local rowHeight = 42
  if not ui.dwriteTextAligned then
    T.bigText(TITLE_A .. TITLE_B, TITLE_SIZE, faded(C.accentHi, alpha))
    return
  end
  local leftSpace = math.max(0, (ui.availableSpaceX() - titleWidthA - titleWidthB) / 2)
  if leftSpace > 0 then ui.indent(leftSpace) end
  ui.dwriteTextAligned(TITLE_A, TITLE_SIZE, ui.Alignment.Start, ui.Alignment.Center,
      vec2(titleWidthA, rowHeight), false, faded(C.text, alpha))
  ui.sameLine(0, 0)
  ui.dwriteTextAligned(TITLE_B, TITLE_SIZE, ui.Alignment.Start, ui.Alignment.Center,
      vec2(titleWidthB, rowHeight), false, faded(C.accentHi, alpha))
  if leftSpace > 0 then ui.unindent(leftSpace) end
end

local function centeredText(text, color)
  local x = math.max(0, (ui.availableSpaceX() - T.textWidth(text)) / 2)
  if x > 0 then ui.indent(x) end
  ui.textColored(text, color)
  if x > 0 then ui.unindent(x) end
end

function M.draw()
  if done then return end
  local now = os.clock()
  if not shownAt then shownAt = now end
  -- Abrir el menu (o agotar el tiempo) inicia el fundido de salida.
  if not closingAt and (core.state.open or now - shownAt > DURATION) then closingAt = now end

  local alpha = math.min(1, (now - shownAt) / FADE)
  if closingAt then
    alpha = math.min(alpha, 1 - (now - closingAt) / FADE)
    if alpha <= 0 then done = true return end
  end

  local sw, sh = screenSize()
  local position = vec2(math.max(0, (sw - WIDTH) / 2), math.max(0, (sh - height) / 2))
  local key = core.state.settings.toggleKeyName

  ui.pushStyleColor(ui.StyleColor.WindowBg, faded(C.bg, alpha))
  ui.pushStyleColor(ui.StyleColor.Border, faded(C.accent, alpha))
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 16)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(18, 14))
  ui.toolWindow('clippingpoint/welcome', position, vec2(WIDTH, height), false, false, function()
    local greeting = I18N.get('welcome.title')
    if ui.dwriteTextAligned then
      ui.dwriteTextAligned(greeting, GREETING_SIZE, ui.Alignment.Center, ui.Alignment.Center,
          vec2(ui.availableSpaceX(), 30), false, faded(C.dim, alpha))
    else
      ui.pushFont(ui.Font.Title)
      centeredText(greeting, faded(C.dim, alpha))
      ui.popFont()
    end
    title(alpha)
    local p, w = ui.getCursor(), ui.availableSpaceX()
    ui.drawRectFilled(p, p + vec2(w, 2), faded(C.accent, alpha), 1)
    ui.dummy(vec2(0, 8))
    ui.pushFont(ui.Font.Title)
    centeredText(I18N.get('welcome.key', key), faded(C.text, alpha))
    ui.popFont()
    height = math.max(120, math.min(320, ui.getCursor().y + 14))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

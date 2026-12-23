-- Ventana principal: cabecera, barra lateral de pestanas, barra de estado y pie.
-- Para anadir una pestana: crea ui/tabs/<nombre>.lua y anadela a TABS
-- (icon = nombres de ui.Icons a probar en orden; si no hay ninguno se dibuja la inicial).
local core = import('core')
local CONFIG = import('config')
local admin = import('features/admin')
local comp = import('features/competition')
local T = import('ui/theme')
local I18N = import('i18n')
local C, accentLine, styledButton = T.C, T.accentLine, T.styledButton
T.applyBgAlpha(core.state.settings.bgAlpha)
T.applyAccent(core.state.settings.accentIndex)

-- visible es opcional; sin ella la pestana siempre se muestra.
-- bottom = true la ancla abajo del todo de la barra lateral (en este orden: Competicion, Admin, Ajustes).
local TABS = {
  { id = 'car',      label = 'tab.car',      height = 640, draw = import('ui/tabs/car'),
    icon = { 'Car', 'Steering', 'SteeringWheel', 'Wrench' } },
  { id = 'skin',     label = 'tab.skin',     height = 640, draw = import('ui/tabs/skin'),
    icon = { 'Palette', 'Paintbrush', 'Brush', 'Paint' } },
  { id = 'track',    label = 'tab.track',    height = 860, draw = import('ui/tabs/track'),
    icon = { 'Map', 'Earth', 'Globe', 'Road' } },
  { id = 'layouts',  label = 'tab.layouts',  height = 640, draw = import('ui/tabs/layouts'),
    icon = { 'Layers', 'Grid', 'List', 'Folder' } },
  { id = 'teleport', label = 'tab.teleport', height = 540, draw = import('ui/tabs/teleport'),
    icon = { 'Crosshair', 'Target', 'Pin', 'Location' } },
  { id = 'spectate', label = 'tab.spectate', height = 760, draw = import('ui/tabs/spectate'),
    icon = { 'Eye', 'Binoculars', 'Search' } },
  -- Competicion de drift: la crean los admins (juez); el resto solo la ve cuando hay una
  -- (para unirse y seguirla). Anclada abajo, encima de Admin / Ajustes.
  { id = 'competition', label = 'tab.competition', height = 760, draw = import('ui/tabs/competition'),
    icon = { 'Trophy', 'Cup', 'Award', 'Medal', 'Flag' }, bottom = true,
    visible = function()
      return admin.data.isAdmin or comp.exists()
    end },
  { id = 'admin',    label = 'tab.admin',    height = 680, draw = import('ui/tabs/admin'),
    icon = { 'Shield', 'Key', 'Lock', 'Hammer' }, bottom = true,
    visible = function()
      return admin.data.isAdmin or admin.data.pluginConnection == 'unavailable'
    end },
  -- Solo administradores (el servidor rechaza las acciones del resto)
  { id = 'ghost',    label = 'tab.ghost',    height = 700, draw = import('ui/tabs/ghost'),
    icon = { 'Ghost', 'Person', 'User', 'Video' },
    visible = function()
      return admin.data.isAdmin
    end },
  { id = 'settings', label = 'tab.settings', height = 720, draw = import('ui/tabs/settings'),
    icon = { 'Settings', 'Gear', 'Cog' }, bottom = true },
}

local M = {}
local dragging = false

-- Solo las pestanas que tocan mostrarse ahora mismo (admin.data.isAdmin puede
-- cambiar en caliente: se recalcula cada vez, es barato con esta pocas pestanas).
local function visibleTabs()
  local out = {}
  for _, t in ipairs(TABS) do
    if not t.visible or t.visible() then out[#out + 1] = t end
  end
  return out
end

local MAX_WIN_H    = 960
local MIN_WIN_H    = 560
local MIN_W        = 420   -- ancho minimo aunque todo quepa en menos
local WIDTH_EXTRA  = 80    -- holgura extra de ancho para la columna principal
local PAD_X        = 16    -- margen derecho de la columna principal
local PAD_Y        = 12    -- margen superior/inferior de la columna principal
local WINDOW_PADDING = vec2(16, 12) -- padding de las ventanas hijas con borde (como antes)
local BTN_PAD      = 28    -- margen interior extra de cada boton respecto a su texto
local GAP_SWATCH   = 5
local SIDEBAR_W       = 58  -- ancho de la barra lateral colapsada (solo iconos)
local SIDEBAR_GAP     = 10  -- separacion entre la barra y el contenido
local SIDEBAR_BTN_H   = 46
local SIDEBAR_BTN_GAP = 6
-- Color de la barra; su opacidad es la del fondo del menu (Ajustes). Como se pinta
-- encima del fondo de la ventana, la barra siempre queda algo mas opaca que el resto.
local SIDEBAR_R, SIDEBAR_G, SIDEBAR_B = 0.055, 0.055, 0.085
local LABEL_FONT      = 'Segoe UI;Weight=Bold'
local LABEL_SIZE      = 17
local SIDEBAR_PAD     = 4   -- margen interior horizontal de la barra
local SIDEBAR_PAD_Y   = 14  -- margen arriba/abajo (libra las esquinas redondeadas de la ventana)
local ICON_SIZE       = 24
local STATUS_HEIGHT = 54
local FOOTER_HEIGHT = 38
local CONTENT_BOTTOM_MARGIN = 20

local function footerText()
  return I18N.get('menu.footer', core.state.settings.toggleKeyName)
end
local function requiredHeight(tabs)
  local h = MIN_WIN_H
  for _, tab in ipairs(tabs) do
    local tabHeight = type(tab.height) == 'function' and tab.height(tab) or tab.height
    h = math.max(h, tabHeight)
  end
  return math.min(MAX_WIN_H, h)
end

-- Ancho de la ventana: barra lateral colapsada + el mayor entre el minimo, la fila
-- de colores de acento y el pie (las partes que no pueden partirse) + holgura.
-- Tambien calcula el ancho de la barra desplegada (icono + etiqueta mas larga).
-- Se cachea por idioma, tecla y pestanas visibles (Admin/Ghost aparecen en caliente).
local cachedWidth, cachedWidthKey
local sidebarExpandedW = SIDEBAR_W

-- Etiquetas de la barra en negrita con DirectWrite; si este CSP no lo soporta,
-- cae a la fuente Title normal.
local HAS_DWRITE = ui.pushDWriteFont and ui.popDWriteFont and ui.dwriteDrawText
    and ui.measureDWriteText and true or false

local labelSizeCache = {}
local function measureLabel(text)
  if HAS_DWRITE then
    ui.pushDWriteFont(LABEL_FONT)
    local ok, size = pcall(ui.measureDWriteText, text, LABEL_SIZE)
    ui.popDWriteFont()
    if ok and size and size.x then return size end
  end
  ui.pushFont(ui.Font.Title)
  local ok, size = pcall(ui.measureText, text)
  ui.popFont()
  if ok and size and size.x then return size end
  return vec2(#text * 9, 16)
end

local function labelSize(text)
  local size = labelSizeCache[text]
  if not size then
    size = measureLabel(text)
    labelSizeCache[text] = size
  end
  return size
end

local function drawLabel(text, pos, color)
  if HAS_DWRITE then
    ui.pushDWriteFont(LABEL_FONT)
    local ok = pcall(ui.dwriteDrawText, text, LABEL_SIZE, pos, color)
    ui.popDWriteFont()
    if ok then return end
  end
  ui.pushFont(ui.Font.Title)
  ui.drawText(text, pos, color)
  ui.popFont()
end
local function tabsKey(tabs)
  local parts = {
    core.state.settings.language,
    core.state.settings.toggleKeyName,
  }
  for _, t in ipairs(tabs) do parts[#parts + 1] = t.id end
  return table.concat(parts, ',')
end

local function requiredWidth(tabs)
  local key = tabsKey(tabs)
  if cachedWidth and cachedWidthKey == key then return cachedWidth end

  local widestTabLabel = 0
  for _, t in ipairs(tabs) do
    widestTabLabel = math.max(widestTabLabel, labelSize(I18N.get(t.label)).x)
  end
  sidebarExpandedW = math.ceil(SIDEBAR_W + widestTabLabel + 22)

  local maxAccent = 0
  for _, a in ipairs(T.ACCENTS) do
    maxAccent = math.max(maxAccent, T.textWidth('> ' .. I18N.get(a.name)))
  end
  local accentW = #T.ACCENTS * (maxAccent + BTN_PAD) + (#T.ACCENTS - 1) * GAP_SWATCH

  local footerW = T.textWidth(footerText()) + 16
  local mainW = math.max(MIN_W, accentW, footerW) + WIDTH_EXTRA

  cachedWidth = math.ceil(SIDEBAR_W + SIDEBAR_GAP + mainW + PAD_X)
  cachedWidthKey = key
  return cachedWidth
end

-- Tamano de la pantalla en pixeles (con valor por defecto si el SDK no lo da).
local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

-- Titulo "ClippingPoint": "Clipping" en color de texto y "Point" en el acento.
local TITLE_A, TITLE_B, TITLE_SIZE = 'Clipping', 'Point', 35
local titleWidthA, titleWidthB

local function measureTitle(text, fallback)
  if ui.measureDWriteText then
    local ok, size = pcall(ui.measureDWriteText, text, TITLE_SIZE)
    if ok and size and size.x > 0 then return math.ceil(size.x) end
  end
  return fallback
end

local function header()
  ui.dummy(vec2(0, 2))
  if not titleWidthA then
    titleWidthA = measureTitle(TITLE_A, 136)
    titleWidthB = measureTitle(TITLE_B, 86)
  end
  local versionWidth, gap, rowHeight = 42, 4, 42
  local titleWidth = titleWidthA + titleWidthB
  local leftSpace = math.max(0, (ui.availableSpaceX() - titleWidth) / 2)
  ui.indent(leftSpace)
  ui.dwriteTextAligned(TITLE_A, TITLE_SIZE, ui.Alignment.Start, ui.Alignment.Center,
      vec2(titleWidthA, rowHeight), false, C.text)
  ui.sameLine(0, 0)
  ui.dwriteTextAligned(TITLE_B, TITLE_SIZE, ui.Alignment.Start, ui.Alignment.Center,
      vec2(titleWidthB, rowHeight), false, C.accentHi)
  ui.sameLine(0, gap)
  ui.dwriteTextAligned(CONFIG.version, 16, ui.Alignment.Start, ui.Alignment.End,
      vec2(versionWidth, rowHeight), false, C.accentHi)
  ui.unindent(leftSpace)
  ui.dummy(vec2(0, 6))
  accentLine()
end

-- Barra lateral: ocupa todo el alto de la ventana y al pasar el raton se despliega
-- por encima de cabecera, contenido y pie.
local sidebarHover = false

local function ensureActiveTab(tabs)
  -- Si la pestana activa dejo de estar visible (p.ej. Admin al perder el admin), cae a la primera.
  for _, t in ipairs(tabs) do
    if t.id == core.state.tab then return end
  end
  if tabs[1] then core.state.tab = tabs[1].id end
end

-- Boton de la barra: fondo con styledButton y encima icono (columna fija) + etiqueta si esta desplegada.
local function sidebarButton(id, width, selected, drawIcon, label)
  local p = ui.getCursor()
  local pressed = styledButton('##sidebar_' .. id, vec2(width, SIDEBAR_BTN_H), selected)
  local iconCenter = p + vec2((SIDEBAR_W - SIDEBAR_PAD * 2) / 2, SIDEBAR_BTN_H / 2)
  drawIcon(iconCenter)
  if label then
    local textPos = p + vec2(SIDEBAR_W - SIDEBAR_PAD, (SIDEBAR_BTN_H - labelSize(label).y) / 2)
    drawLabel(label, textPos, C.text)
  end
  return pressed
end

local function tabIconDrawer(t)
  return function(center)
    if T.icon(t.icon or {}, center, ICON_SIZE, C.text) then return end
    -- Fallback: inicial de la etiqueta.
    local initial = string.upper(string.sub(I18N.get(t.label), 1, 1))
    drawLabel(initial, center - labelSize(initial) / 2, C.text)
  end
end

local function drawSidebar(tabs, width, height, expanded)
  local btnW = width - SIDEBAR_PAD * 2
  local function place(y) ui.setCursor(vec2(SIDEBAR_PAD, y)) end
  local function select(t) core.state.tab = t.id end

  ui.drawRectFilled(vec2(0, 0), vec2(width, height),
      rgbm(SIDEBAR_R, SIDEBAR_G, SIDEBAR_B, T.bgAlpha), 16)

  local y = SIDEBAR_PAD_Y
  local bottom = {}
  for _, t in ipairs(tabs) do
    if t.bottom then
      bottom[#bottom + 1] = t
    else
      place(y)
      if sidebarButton(t.id, btnW, core.state.tab == t.id, tabIconDrawer(t),
          expanded and I18N.get(t.label) or nil) then
        select(t)
      end
      y = y + SIDEBAR_BTN_H + SIDEBAR_BTN_GAP
    end
  end

  -- Las pestanas 'bottom' (Competicion, Admin y Ajustes) se apilan desde abajo del todo.
  local by = height - SIDEBAR_PAD_Y - #bottom * SIDEBAR_BTN_H - (#bottom - 1) * SIDEBAR_BTN_GAP
  for _, t in ipairs(bottom) do
    place(math.max(y, by))
    if sidebarButton(t.id, btnW, core.state.tab == t.id, tabIconDrawer(t),
        expanded and I18N.get(t.label) or nil) then
      select(t)
    end
    by = by + SIDEBAR_BTN_H + SIDEBAR_BTN_GAP
  end

  if expanded then
    -- Linea de acento en el borde derecho para separarla del contenido que tapa.
    ui.drawRectFilled(vec2(width - 2, 16), vec2(width, height - 16), C.accent, 1)
  end
end

local function drawStatus()
  local state = core.state
  if state.message ~= '' and os.clock() - state.messageTime < 6 then
    ui.dummy(vec2(0, 8))
    ui.pushStyleColor(ui.StyleColor.ChildBg, C.surface)
    ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
    ui.childWindow('cp_status', vec2(-0.1, 46), false, function()
      ui.dummy(vec2(0, 2))
      ui.indent(8)
      ui.pushFont(ui.Font.Small)
      ui.textWrapped(state.message)
      ui.popFont()
    end)
    ui.popStyleVar(1)
    ui.popStyleColor(1)
  else
    ui.dummy(vec2(0, STATUS_HEIGHT))
  end
end

--Si el fondo sale descolocado o doble, pon OWN_BG = false para volver al comportamiento anterior.
local OWN_BG = true

local function drawBackground()
  ui.drawRectFilled(vec2(0, 0), ui.windowSize(), C.bg, 16)
end

local NO_SCROLL = bit.bor(ui.WindowFlags.NoScrollbar, ui.WindowFlags.NoScrollWithMouse)

-- Columna principal (a la derecha de la barra colapsada): cabecera, contenido, estado y pie.
local function drawMainColumn(activeTab)
  header()
  local reservedHeight = FOOTER_HEIGHT + STATUS_HEIGHT
  local contentHeight = math.max(1,
      ui.availableSpaceY() - reservedHeight - CONTENT_BOTTOM_MARGIN)
  ui.childWindow('cp_menu_tab_content', vec2(-0.1, contentHeight), false, function()
    if activeTab then activeTab.draw() end
  end)

  drawStatus()
  ui.dummy(vec2(0, 6))
  ui.pushStyleColor(ui.StyleColor.Text, C.accentHi)
  ui.textAligned(footerText(), vec2(0.5, 0.5), vec2(ui.availableSpaceX(), 32))
  ui.popStyleColor(1)
end

local function drawMenu()
  local tabs = visibleTabs()
  if OWN_BG then drawBackground() end
  ensureActiveTab(tabs)
  local activeTab
  for _, tab in ipairs(tabs) do
    if core.state.tab == tab.id then
      activeTab = tab
      break
    end
  end

  local winSize = ui.windowSize()

  -- Hover con el ancho actual (desplegada si ya lo estaba) para no parpadear en el borde.
  local currentW = sidebarHover and sidebarExpandedW or SIDEBAR_W
  local origin = ui.windowPos()
  local mouse = ui.mousePos()
  sidebarHover = mouse.x >= origin.x and mouse.x <= origin.x + currentW
      and mouse.y >= origin.y and mouse.y <= origin.y + winSize.y
  local sidebarW = sidebarHover and sidebarExpandedW or SIDEBAR_W

  -- La ventana va sin padding (para que la barra llegue al borde); las hijas con borde
  -- de las pestanas siguen usando el padding de siempre.
  ui.pushStyleVar(ui.StyleVar.WindowPadding, WINDOW_PADDING)
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0))

  -- Columna principal primero...
  local mainX = SIDEBAR_W + SIDEBAR_GAP
  ui.setCursor(vec2(mainX, PAD_Y))
  ui.childWindow('cp_menu_main', vec2(winSize.x - mainX - PAD_X, winSize.y - PAD_Y * 2),
      false, NO_SCROLL, function() drawMainColumn(activeTab) end)
  ui.popStyleColor(1)

  -- ...y la barra despues, para que al desplegarse quede por encima y reciba el raton.
  ui.setCursor(vec2(0, 0))
  -- ChildBg transparente: el fondo lo pinta drawSidebar (si no, la opacidad se sumaria dos veces).
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 16)
  ui.childWindow('cp_menu_sidebar', vec2(sidebarW, winSize.y), false, NO_SCROLL, function()
    drawSidebar(tabs, sidebarW, winSize.y, sidebarHover)
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(1)
end

function M.drawWindow()
  local s = core.state.settings
  local tabs = visibleTabs()
  local w = requiredWidth(tabs)
  local sw, sh = screenSize()
  local h = math.min(requiredHeight(tabs) + 40, math.max(320, sh - 24))
  -- % del espacio libre: 0% pega la ventana al borde, 100% al borde opuesto (nunca se sale).
  local maxX, maxY = math.max(0, sw - w), math.max(0, sh - h)
  local x = s.posX * maxX
  local y = s.posY * maxY

  local mouse = ui.mousePos()
  -- La cabecera empieza a la derecha de la barra lateral (y no cuenta si la barra esta desplegada).
  local overHeader = not sidebarHover
      and mouse.x >= x + SIDEBAR_W and mouse.x <= x + w
      and mouse.y >= y + 12 and mouse.y <= y + 82
  if ui.mouseClicked(ui.MouseButton.Left) and overHeader then
    dragging = true
  end
  if dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ui.mouseDelta()
      x = math.max(0, math.min(maxX, x + delta.x))
      y = math.max(0, math.min(maxY, y + delta.y))
      s.posX = maxX > 0 and x / maxX or 0
      s.posY = maxY > 0 and y / maxY or 0
      core.persistSettings()
    else
      dragging = false
    end
  end

  ui.pushStyleColor(ui.StyleColor.WindowBg, OWN_BG and rgbm(0, 0, 0, 0) or C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 16)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/main', vec2(x, y), vec2(w, h), false, true, drawMenu)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

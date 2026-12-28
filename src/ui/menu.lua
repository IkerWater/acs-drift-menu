-- Ventana principal: cabecera, navegacion con nombres, contenido de la pestana y barra de accion.
-- Para anadir una pestana: crea ui/tabs/<nombre>.lua y anadela a TABS. Cada una devuelve:
--   draw(x, y, w, h) -> y inferior del contenido (h = alto disponible; si no cabe hay scroll)
--   bar(x, cy, w)    -> opcional: barra de accion fija de abajo, centrada en cy
--   hasBar()         -> opcional: si la barra se muestra ahora mismo (por defecto, si hay bar)
local CONFIG = import('config')
local core = import('core')
local admin = import('features/admin')
local comp = import('features/competition')
local mapvote = import('features/mapvote')
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C
T.applyBgAlpha(core.state.settings.bgAlpha)
T.applyAccent(core.state.settings.accentIndex)

-- group: apartado de la navegacion (nil = abajo del todo). visible es opcional.
local TABS = {
  { id = 'car',      label = 'tab.car',      icon = 'car',      group = 'nav.drive',  view = import('ui/tabs/car') },
  { id = 'teleport', label = 'tab.teleport', icon = 'location', group = 'nav.drive',  view = import('ui/tabs/teleport') },
  -- Solo administradores (el servidor rechaza las acciones del resto)
  { id = 'ghost',    label = 'tab.ghost',    icon = 'ghost',    group = 'nav.drive',  view = import('ui/tabs/ghost'),
    visible = function() return admin.data.isAdmin end },
  { id = 'spectate', label = 'tab.spectate', icon = 'eye',      group = 'nav.drive',  view = import('ui/tabs/spectate') },
  { id = 'track',    label = 'tab.track',    icon = 'track',    group = 'nav.server', view = import('ui/tabs/track'),
    alert = function() return mapvote.data.status and mapvote.data.status.active end },
  { id = 'layouts',  label = 'tab.layouts',  icon = 'layouts',  group = 'nav.server', view = import('ui/tabs/layouts') },
  -- Competicion de drift: la crean los admins (juez); el resto solo la ve cuando hay una.
  { id = 'competition', label = 'tab.competition', icon = 'trophy', group = 'nav.server', view = import('ui/tabs/competition'),
    visible = function() return admin.data.isAdmin or comp.exists() end,
    alert = function() return comp.showInvite() end },
  { id = 'admin',    label = 'tab.admin',    icon = 'shield',   group = 'nav.server', view = import('ui/tabs/admin'),
    visible = function() return admin.data.isAdmin or admin.data.pluginConnection == 'unavailable' end },
  { id = 'settings', label = 'tab.settings', icon = 'settings', view = import('ui/tabs/settings') },
}

local M = {}

local WIDTH, HEIGHT = 690, 720
local HEADER_H, NAV_W, BAR_H = 56, 164, 64
local PAD_X, PAD_Y = 18, 16
local NAV_ROW, NAV_GAP = 36, 2
local TOAST_TIME = 6 -- s que se ve un aviso del menu

-- Solo las pestanas que tocan mostrarse ahora mismo (admin.data.isAdmin puede cambiar en caliente).
local function visibleTabs()
  local out = {}
  for _, t in ipairs(TABS) do
    if not t.visible or t.visible() then out[#out + 1] = t end
  end
  return out
end

-- Pestana abierta; si dejo de estar visible (p.ej. al perder el admin), cae a la primera.
local function activeTab(tabs)
  for _, t in ipairs(tabs) do
    if t.id == core.state.tab then return t end
  end
  core.state.tab = tabs[1].id
  return tabs[1]
end

-- ------------------------------------------------------------------ cabecera
local closeWidth = 0

local function header()
  local cy = HEADER_H / 2
  local x = PAD_X + K.text('Clipping', PAD_X, cy, 22, C.text)
  x = x + K.text('Point', x, cy, 22, C.accentHi) + 7
  local titleEnd = x + K.text(CONFIG.version, x, cy + 3, 13, C.accentHi)

  -- Cerrar, con su tecla
  local label, key = I18N.get('menu.close'), core.state.settings.toggleKeyName
  local textW, keyW = K.measure(label, 14, K.SEMIBOLD), K.keyWidth(key, 20)
  closeWidth = math.ceil(textW + keyW + 32)
  local left = WIDTH - 12 - closeWidth
  if K.button('menu_close', '', left, cy - 15, closeWidth, 30) then core.state.open = false end
  K.text(label, left + 12, cy, 14, C.text, K.SEMIBOLD)
  K.key(key, left + closeWidth - 12 - keyW, cy, 20)

  -- Pilotos conectados y circuito actual
  local count = #spectate.players() + 1
  local people = I18N.get(count == 1 and 'menu.driver' or 'menu.drivers', count)
  local right = left - 16
  right = right - K.textRight(people, right, cy, 14, C.dim)
  if K.icon('people', right - 13, cy, 14, C.dim) then right = right - 22 end
  local status = mapvote.data.status
  if status and status.current then
    K.textRight(mapvote.cleanName(status.current.name), right - 16, cy, 14, C.dim, nil, right - 16 - titleEnd - 16)
  end
  K.line(0, HEADER_H, WIDTH, HEADER_H)
end

-- ------------------------------------------------------------------ navegacion
local function navItem(t, y, selected)
  local x, w = 8, NAV_W - 16
  local pressed, hovered = K.hit('nav_' .. t.id, x, y, w, NAV_ROW)
  if selected then
    K.rect(x, y, w, NAV_ROW, C.accent, 8)
  elseif hovered then
    K.rect(x, y, w, NAV_ROW, C.cardHover, 8)
  end
  local cy = y + NAV_ROW / 2
  local color = selected and C.white or C.text
  local label = I18N.get(t.label)
  if not K.icon(t.icon, x + 18, cy, 16, color) then
    K.textCenter(label:match('^[%z\1-\127\194-\244][\128-\191]*') or '', x + 18, cy, 14, color, K.BOLD)
  end
  K.text(label, x + 36, cy, 15, color, selected and K.SEMIBOLD or nil, w - 42)
  if not selected and t.alert and t.alert() then
    ui.drawCircleFilled(vec2(x + w - 12, cy), 4, C.accentHi, 16)
  end
  if pressed then core.state.tab = t.id end
end

local function navigation(tabs, selected, height)
  local y = HEADER_H + 10
  local group
  for _, t in ipairs(tabs) do
    if t.group then
      if t.group ~= group then
        y = y + (group and 10 or 2)
        K.text(I18N.get(t.group), 18, y + 8, 12, C.faint, K.SEMIBOLD)
        y = y + 20 + NAV_GAP
        group = t.group
      end
      navItem(t, y, t == selected)
      y = y + NAV_ROW + NAV_GAP
    else
      navItem(t, math.max(y, height - 10 - NAV_ROW), t == selected)
    end
  end
end

-- ------------------------------------------------------------------ avisos
-- Ultimo aviso del menu (core.notify), sobre el contenido. Es una ventana hija para quedar encima
-- de las listas, y se dibuja la ultima.
local function toast(bottom)
  local state = core.state
  if state.message == '' or os.clock() - state.messageTime > TOAST_TIME then return end
  local x, w = NAV_W + PAD_X, WIDTH - NAV_W - PAD_X * 2
  local h = K.wrapHeight(state.message, w - 32, 14) + 20
  K.child('cp_menu_toast', x, bottom - h - 10, w, h, K.FIXED_FLAGS, function()
    K.rect(0, 0, w, h, T.hex('2b2f3c'), 10)
    K.outline(0, 0, w, h, C.fieldLine, 10)
    K.rect(0, 8, 3, h - 16, C.accent, 1)
    K.wrap(state.message, 16, 10, w - 32, 14, C.text)
  end)
end

-- ------------------------------------------------------------------ ventana
local function drawMenu(height)
  local tabs = visibleTabs()
  local tab = activeTab(tabs)
  local view = tab.view
  local hasBar = view.bar ~= nil and (not view.hasBar or view.hasBar())
  local bottom = height - (hasBar and BAR_H or 0)
  local mainW = WIDTH - NAV_W

  -- El fondo se pinta aqui y no con WindowBg para que respete las esquinas redondeadas.
  K.rect(0, 0, WIDTH, height, C.bg, 14)
  local corners = ui.CornerFlags or {}
  ui.drawRectFilled(vec2(0, HEADER_H), vec2(NAV_W, height), C.shade, 14, corners.BottomLeft)
  if hasBar then
    ui.drawRectFilled(vec2(NAV_W, bottom), vec2(WIDTH, height), C.shade, 14, corners.BottomRight)
    K.line(NAV_W, bottom, WIDTH, bottom)
  end
  K.line(NAV_W, HEADER_H, NAV_W, height)

  header()
  navigation(tabs, tab, height)

  local areaH = bottom - HEADER_H - 1
  K.list('cp_menu_' .. tab.id, NAV_W + 1, HEADER_H + 1, mainW - 1, areaH, tab.contentHeight or 0, function(w)
    tab.contentHeight = view.draw(PAD_X, PAD_Y, w - PAD_X * 2, areaH - PAD_Y * 2) + PAD_Y
  end)
  if hasBar then view.bar(NAV_W + PAD_X, bottom + BAR_H / 2, mainW - PAD_X * 2) end
  toast(bottom)
end

local drag = { x = 0, y = 0, dragging = false }

function M.drawWindow()
  local s = core.state.settings
  local sw, sh = K.screenSize()
  local height = math.min(HEIGHT, math.max(320, sh - 24))
  -- La posicion se guarda como fraccion del espacio libre: 0 pega la ventana al borde izquierdo o
  -- superior y 1 al opuesto, asi vale para cualquier resolucion.
  local maxX, maxY = math.max(0, sw - WIDTH), math.max(0, sh - height)
  drag.x, drag.y = s.posX * maxX, s.posY * maxY
  local released = K.drag(drag, WIDTH, height, HEADER_H, closeWidth + 12)
  if drag.dragging then
    s.posX = maxX > 0 and drag.x / maxX or 0
    s.posY = maxY > 0 and drag.y / maxY or 0
  end
  if released then core.persistSettings() end

  K.window('clippingpoint/main', drag.x, drag.y, WIDTH, height, { bg = rgbm(0, 0, 0, 0) }, function()
    drawMenu(height)
  end)
end

return M

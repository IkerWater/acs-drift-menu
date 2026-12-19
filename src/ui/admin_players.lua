-- Ventana flotante del administrador: jugadores conectados con las acciones de cada uno (espectar,
-- advertir, expulsar y banear). Se abre desde la pestana Admin, se arrastra por la cabecera y sigue
-- visible con el menu cerrado.
local core = import('core')
local admin = import('features/admin')
local players = import('features/players')
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C, styledButton = T.C, T.styledButton

local M = {}

local WIDTH = 540
local HEIGHT = 460
local PAD = vec2(14, 10)
local HEADER_H = 40      -- zona de arrastre (la cabecera, sin el boton de cerrar)
local CLOSE_W = 30
local STATUS_H = 24
local ROW_H = 38
local PANEL_H = 78       -- panel de la advertencia, bajo la fila del jugador
local BTN_W, BTN_H, GAP = 34, 30, 6

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones. Por defecto a la
-- derecha: el panel del juez (que tambien es admin) sale a la izquierda.
local DEFAULT_X = screenSize() - WIDTH - 24
local stored = ac.storage({ posX = DEFAULT_X, posY = 90 }, 'clippingPoint.adminPlayers.')
local function validNumber(v, default)
  if type(v) ~= 'number' or v ~= v or v == math.huge or v == -math.huge then return default end
  return v
end
local pos = vec2(validNumber(stored.posX, DEFAULT_X), validNumber(stored.posY, 90))
local dragging = false

-- Fila con el panel de advertencia abierto: { sessionID, name, text }
local warnPanel = nil

-- Arrastre por la cabecera (mismo patron que ui/comp_judge.lua).
local function updatePosition()
  local sw, sh = screenSize()
  local mouse = ui.mousePos()
  local overHeader = mouse.x >= pos.x and mouse.x <= pos.x + WIDTH - CLOSE_W - PAD.x
      and mouse.y >= pos.y and mouse.y <= pos.y + HEADER_H
  if not dragging and overHeader and ui.mouseClicked(ui.MouseButton.Left) then dragging = true end
  if dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ui.mouseDelta()
      pos.x, pos.y = pos.x + delta.x, pos.y + delta.y
    else
      dragging = false
      stored.posX, stored.posY = pos.x, pos.y
    end
  end
  pos.x = math.max(0, math.min(math.max(0, sw - WIDTH), pos.x))
  pos.y = math.max(0, math.min(math.max(0, sh - HEIGHT), pos.y))
end

local function panelOpen(p)
  return warnPanel ~= nil and warnPanel.sessionID == p.sessionID and warnPanel.name == p.name
end

-- Boton cuadrado con icono; letter es el respaldo si este CSP no tiene el icono.
local function iconButton(id, at, icon, letter, tooltip, selected)
  ui.setCursor(at)
  local pressed = styledButton('##players_' .. id, vec2(BTN_W, BTN_H), selected)
  if ui.itemHovered() then ui.setTooltip(tooltip) end
  local center = at + vec2(BTN_W / 2, BTN_H / 2)
  if not T.icon({ icon }, center, 18, C.text) then
    ui.setCursor(center - vec2(T.textWidth(letter) / 2, 8))
    ui.textColored(letter, C.text)
  end
  return pressed
end

local function drawRow(p, y, width)
  local slot = p.sessionID
  local buttons = p.isMe and 0 or (p.isGhost and 1 or 4)
  local x = width - 8 - buttons * BTN_W - math.max(0, buttons - 1) * GAP
  local by = y + (ROW_H - BTN_H) / 2

  local label = p.name
  if p.isMe then label = label .. '  (' .. I18N.get('players.you') .. ')' end
  if p.car ~= '' then label = label .. '  ·  ' .. p.car end
  ui.pushClipRect(vec2(10, y), vec2(x - 8, y + ROW_H), true)
  ui.setCursor(vec2(10, y + (ROW_H - 18) / 2))
  ui.textColored(label, C.text)
  ui.popClipRect()

  if p.isMe then return end
  local watching = spectate.data.active and spectate.data.target == p.index
  if iconButton('eye_' .. slot, vec2(x, by), 'Eye', 'o',
      I18N.get(watching and 'players.unwatch' or 'players.watch'), watching) then
    players.watch(p)
  end
  if p.isGhost then return end

  x = x + BTN_W + GAP
  if iconButton('warn_' .. slot, vec2(x, by), 'Warning', '!', I18N.get('players.warn'), panelOpen(p)) then
    warnPanel = not panelOpen(p) and { sessionID = slot, name = p.name, text = '' } or nil
  end
  x = x + BTN_W + GAP
  if iconButton('kick_' .. slot, vec2(x, by), 'Kick', 'K', I18N.get('players.kick'), false) then
    warnPanel = nil
    players.ask('kick', p)
  end
  x = x + BTN_W + GAP
  if iconButton('ban_' .. slot, vec2(x, by), 'Ban', 'B', I18N.get('players.ban'), false) then
    warnPanel = nil
    players.ask('ban', p)
  end
end

local function drawWarnPanel(p, y, width)
  local function warn(reason, text)
    if players.warn(p, reason, text) then warnPanel = nil end
  end
  ui.drawRectFilled(vec2(6, y), vec2(width - 6, y + PANEL_H - 4), C.surface, 9)

  local half = (width - 28 - GAP) / 2
  ui.setCursor(vec2(14, y + 6))
  if styledButton(I18N.get('players.reason_blocking') .. '##warn_blocking', vec2(half, 28), true) then
    warn(players.REASON_BLOCKING)
  end
  ui.setCursor(vec2(14 + half + GAP, y + 6))
  if styledButton(I18N.get('players.reason_behaviour') .. '##warn_behaviour', vec2(half, 28), true) then
    warn(players.REASON_BEHAVIOUR)
  end
  if not warnPanel then return end

  local sendW = 90
  ui.setCursor(vec2(14, y + 42))
  ui.setNextItemWidth(width - 28 - sendW - GAP)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surfaceHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 7)
  local text, _, enter = ui.inputText(I18N.get('players.custom_hint') .. '##warn_text', warnPanel.text,
      (ui.InputTextFlags and ui.InputTextFlags.Placeholder) or 0)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  warnPanel.text = text
  -- Mientras se escribe, la tecla del menu no lo abre ni lo cierra.
  local ok, active = pcall(ui.itemActive)
  if ok and active then core.state.typing = true end

  ui.setCursor(vec2(width - 14 - sendW, y + 40))
  local pressed = styledButton(I18N.get('players.send') .. '##warn_send', vec2(sendW, 28), true,
      not text:find('%S'))
  if pressed or enter then warn(players.REASON_CUSTOM, text) end
end

local function content()
  local list = players.list()

  ui.setCursor(vec2(PAD.x, PAD.y + 6))
  ui.textColored(string.upper(I18N.get('players.title', #list)), C.accentHi)
  ui.setCursor(vec2(WIDTH - PAD.x - CLOSE_W, PAD.y))
  if styledButton('x##players_close', vec2(CLOSE_W, 28), false) then admin.data.playersOpen = false end

  ui.setCursor(vec2(PAD.x, PAD.y + 36))
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.childWindow('cp_admin_players', vec2(WIDTH - PAD.x * 2, HEIGHT - PAD.y * 2 - 36 - STATUS_H), false, function()
    local width = ui.availableSpaceX()
    local y = 4
    local panelDrawn = false
    for _, p in ipairs(list) do
      drawRow(p, y, width)
      y = y + ROW_H
      if panelOpen(p) then
        panelDrawn = true
        drawWarnPanel(p, y, width)
        y = y + PANEL_H
      end
    end
    -- El jugador del panel se ha ido (o se acaba de cerrar): no dejarlo abierto para quien entre.
    if not panelDrawn then warnPanel = nil end
    ui.setCursor(vec2(0, y))
    ui.dummy(vec2(1, 4))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(1)

  -- Ultimo aviso del menu: con el menu cerrado no se veria en otro sitio.
  local state = core.state
  if state.message ~= '' and os.clock() - state.messageTime < 6 then
    ui.pushClipRect(vec2(PAD.x, HEIGHT - PAD.y - STATUS_H), vec2(WIDTH - PAD.x, HEIGHT), true)
    ui.setCursor(vec2(PAD.x, HEIGHT - PAD.y - STATUS_H + 6))
    ui.textColored(state.message, C.dim)
    ui.popClipRect()
  end
end

-- Llamar despues de compJudge.draw(), que pone core.state.typing a false en cada frame.
function M.draw()
  if not admin.data.isAdmin then admin.data.playersOpen = false end
  if not admin.data.playersOpen then
    dragging, warnPanel = false, nil
    players.cancel()
    return
  end
  -- Con la confirmacion abierta (ui/admin_confirm) esta ventana no responde al raton.
  local blocked = players.pending() ~= nil
  if blocked then dragging = false else updatePosition() end
  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, PAD)
  ui.toolWindow('clippingpoint/admin_players', pos, vec2(WIDTH, HEIGHT), false, not blocked, content)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

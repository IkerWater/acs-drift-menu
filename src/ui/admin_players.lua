-- Ventana flotante del administrador: jugadores conectados. Al pulsar uno se despliegan sus acciones
-- (espectar, advertir, expulsar y banear). Se abre desde la pestana Administrar, se arrastra por la
-- cabecera y sigue visible con el menu cerrado.
local core = import('core')
local admin = import('features/admin')
local players = import('features/players')
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 588
local HEADER_H, PAD = 52, 18
local ROW_H, GAP = 40, 4
local OPEN_H, OPEN_WARN_H, NOTE_H = 86, 126, 30
local MAX_LIST_H = 520

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones. Por defecto a la
-- derecha: el panel del juez (que tambien es admin) sale a la izquierda.
local DEFAULT_X = K.screenSize() - WIDTH - 32
local stored = ac.storage({ posX = DEFAULT_X, posY = 120 }, 'clippingPoint.adminPlayers.')
local window = { x = K.validNumber(stored.posX, DEFAULT_X), y = K.validNumber(stored.posY, 120), dragging = false }

-- Jugador desplegado, o nil. warning = se elige el motivo de la advertencia; text = texto libre.
---@type { sessionID: integer, name: string, warning: boolean, text: string }?
local open = nil

local function isOpen(p)
  return open ~= nil and open.sessionID == p.sessionID and open.name == p.name
end

local function rowHeight(p)
  if not open or not isOpen(p) then return ROW_H end
  return open.warning and OPEN_WARN_H or OPEN_H
end

local function warn(p, reason, text)
  if players.warn(p, reason, text) then
    core.notify(I18N.get('players.warned', p.name))
    if open then open.warning, open.text = false, '' end
  end
end

-- Motivo de la advertencia: dos habituales y texto libre.
local function drawReasons(p, y, w)
  local x = 12
  local id = p.sessionID
  for _, reason in ipairs({ { players.REASON_BLOCKING, 'players.short_blocking' }, { players.REASON_BEHAVIOUR, 'players.short_behaviour' } }) do
    local label = I18N.get(reason[2])
    local width = K.buttonWidth(label, 30)
    if K.button('reason_' .. reason[1] .. '_' .. id, label, x, y, width, 30, { kind = 'amber' }) then warn(p, reason[1]) end
    x = x + width + 8
  end
  if not open or not open.warning then return end
  local ready = open.text:find('%S') ~= nil
  local send, left = K.buttonRight('reason_send_' .. id, I18N.get('players.send'), w - 12, y, 30, { kind = 'amber', disabled = not ready })
  local text, enter = K.input('reason_text_' .. id, open.text, x, y, left - x - 8, 30, { hint = I18N.get('players.custom_hint') })
  open.text = text
  if send or (enter and text:find('%S')) then warn(p, players.REASON_CUSTOM, text) end
end

local function drawActions(p, y, w)
  if not open then return end
  local id = p.sessionID
  local watching = spectate.data.active and spectate.data.target == p.index
  local actions = {
    { 'watch', I18N.get(watching and 'players.unwatch' or 'players.watch'), { icon = 'eye' } },
  }
  if not p.isGhost then
    actions[2] = { 'warn', I18N.get('players.warn'), { kind = 'amber', icon = 'warning', selected = open.warning } }
    actions[3] = { 'kick', I18N.get('players.kick'), { kind = 'danger' } }
    actions[4] = { 'ban', I18N.get('players.ban'), { kind = 'danger' } }
  end
  local width = (w - 24 - 30) / 4
  for n, a in ipairs(actions) do
    local actionW = #actions == 1 and width * 1.5 or width
    if K.button(a[1] .. '_' .. id, a[2], 12 + (n - 1) * (width + 10), y, actionW, 30, a[3]) then
      if a[1] == 'watch' then
        players.watch(p)
      elseif a[1] == 'warn' then
        open.warning = not open.warning
      else
        players.ask(a[1], p)
      end
    end
  end
  if open.warning then drawReasons(p, y + 40, w) end
end

local function drawRow(p, y, w)
  local id = 'player_' .. p.sessionID
  local expanded = isOpen(p)
  local h = rowHeight(p)
  local cy = y + ROW_H / 2
  K.rowBackground(id, 0, y, w, h, expanded)
  local right = w - 12
  if p.isMe then
    right = K.pill(I18N.get('players.you'), right, cy) - 10
  else
    K.icon(expanded and 'up' or 'down', right - 8, cy, 14)
    right = right - 30
    if p.isGhost then right = K.pill(I18N.get('tab.ghost'), right, cy) - 10 end
    if spectate.data.active and spectate.data.target == p.index then
      right = K.pill(I18N.get('spectate.live'), right, cy, 'red') - 10
    end
  end
  local name = K.text(p.name, 12, cy, 15, C.text, K.SEMIBOLD, w * 0.45)
  K.text(p.car, 24 + name, cy, 15, C.dim, nil, right - name - 24)

  if expanded then drawActions(p, y + 44, w) end
  if not p.isMe and K.rowHit(id, 0, y, w, ROW_H) then
    open = not expanded and { sessionID = p.sessionID, name = p.name, warning = false, text = '' } or nil
  end
end

local function draw(list, listH, contentH, height, note)
  K.text(I18N.get('players.title'), PAD, HEADER_H / 2, 19, C.text, K.SEMIBOLD)
  local titleW = K.measure(I18N.get('players.title'), 19, K.SEMIBOLD)
  local count = tostring(#list)
  K.pill(count, PAD + titleW + 12 + K.pillWidth(count), HEADER_H / 2)
  if K.buttonRight('players_close', '', WIDTH - 12, 11, 30, { icon = 'close' }) then admin.data.playersOpen = false end
  K.line(0, HEADER_H, WIDTH, HEADER_H)

  K.list('cp_admin_players', PAD, HEADER_H + 16, WIDTH - PAD * 2, listH, contentH, function(w)
    local y = 0
    for _, p in ipairs(list) do
      local h = rowHeight(p) -- antes de dibujar: la fila puede abrirse o cerrarse en este fotograma
      drawRow(p, y, w)
      y = y + h + GAP
    end
  end)
  if note then K.text(note, PAD, height - 24, 13, C.dim, nil, WIDTH - PAD * 2) end
end

function M.draw()
  if not admin.data.isAdmin then admin.data.playersOpen = false end
  if not admin.data.playersOpen then
    window.dragging, open = false, nil
    players.cancel()
    return
  end
  local list = players.list()

  -- Si el jugador desplegado se ha ido, no dejarlo abierto para quien ocupe su plaza.
  local present, contentH = false, -GAP
  for _, p in ipairs(list) do
    present = present or isOpen(p)
    contentH = contentH + rowHeight(p) + GAP
  end
  if not present then open = nil end

  -- Ultimo aviso del menu: con el menu cerrado no se veria en otro sitio.
  local state = core.state
  local note = not state.open and state.message ~= '' and os.clock() - state.messageTime < 6 and state.message or nil

  local _, sh = K.screenSize()
  local listH = math.min(contentH, MAX_LIST_H, math.max(ROW_H * 3, sh - 160))
  local height = HEADER_H + 32 + listH + (note and NOTE_H or 0)
  -- Con la confirmacion abierta (ui/admin_confirm) esta ventana no responde al raton.
  local blocked = players.pending() ~= nil
  if blocked then
    window.dragging = false
  elseif K.drag(window, WIDTH, height, HEADER_H, 48) then
    stored.posX, stored.posY = window.x, window.y
  end
  K.window('clippingpoint/admin_players', window.x, window.y, WIDTH, height, { passive = blocked }, function()
    draw(list, listH, contentH, height, note)
  end)
end

return M

-- Gestion de jugadores (administradores): lista de conectados y acciones sobre ellos (advertir,
-- expulsar, banear). Las acciones van por evento online y el servidor vuelve a comprobar que quien
-- las pide es administrador. Tambien recibe la advertencia cuando el advertido es este jugador.
local core = import('core')
local spectate = import('features/spectate')
local I18N = import('i18n')

local M = {}

local ACTION_WARN, ACTION_KICK, ACTION_BAN = 1, 2, 3
M.REASON_BLOCKING, M.REASON_BEHAVIOUR, M.REASON_CUSTOM = 1, 2, 3

-- Bytes del texto libre. Tiene que coincidir con AdminWarningPacket.TextSize en el servidor: el
-- tamano forma parte de la firma del evento y, si no es igual, el mensaje no llega.
local TEXT_SIZE = 100
local WARNING_TIME = 10 -- s que se muestra la advertencia
local CONFIRM_DELAY = 0.5 -- s hasta que se puede confirmar: un doble clic no debe llegar a hacerlo

M.data = {
  confirm = nil, -- { action = 'kick' | 'ban', player, at } a la espera de la ventana de confirmacion
  warning = nil, -- { reason, text, at } advertencia recibida
}
local data = M.data

local actionEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_AdminPlayerAction'),
  action = ac.StructItem.uint8(),
  reason = ac.StructItem.uint8(),
  target = ac.StructItem.uint8(),
  text = ac.StructItem.string(TEXT_SIZE),
})

ac.OnlineEvent({
  ac.StructItem.key('ACP_AdminWarning'),
  reason = ac.StructItem.uint8(),
  text = ac.StructItem.string(TEXT_SIZE),
}, function(sender, message)
  if sender ~= nil then return end -- solo mensajes del propio servidor
  data.warning = { reason = message.reason, text = tostring(message.text or ''), at = os.clock() }
end)

-- ------------------------------------------------------------------ lista
local function row(index)
  local car = ac.getCar(index)
  if not car then return nil end
  return {
    index = index,
    sessionID = car.sessionID,
    name = ac.getDriverName(index) or ('#' .. tostring(index)),
    car = ac.getCarName(index) or '',
    isMe = index == 0,
    isGhost = index ~= 0 and spectate.isGhost(index),
  }
end

-- Todos los conectados (uno mismo primero), sin trafico IA.
function M.list()
  local out = { row(0) }
  for _, i in ipairs(spectate.players()) do out[#out + 1] = row(i) end
  return out
end

-- ------------------------------------------------------------------ acciones
-- Las plazas se reutilizan: si el jugador se ha ido y ha entrado otro, no se actua sobre el nuevo.
local function stillThere(sessionID, name)
  for _, p in ipairs(M.list()) do
    if p.sessionID == sessionID then return p.name == name end
  end
  return false
end

local function send(action, player, reason, text)
  if not stillThere(player.sessionID, player.name) then
    core.notify(I18N.get('players.gone', player.name))
    return false
  end
  local ok, err = pcall(function()
    actionEvent({ action = action, reason = reason or 0, target = player.sessionID, text = text or '' })
  end)
  if not ok then core.notify(I18N.get('players.send_error', tostring(err))) end
  return ok
end

-- Recorta a TEXT_SIZE bytes sin partir un caracter UTF-8 (tildes, enes...).
local function fit(text)
  text = text:gsub('%c', ' '):match('^%s*(.-)%s*$')
  if #text <= TEXT_SIZE then return text end
  local n = TEXT_SIZE
  while n > 0 do
    local following = text:byte(n + 1)
    if following < 0x80 or following >= 0xC0 then break end
    n = n - 1
  end
  return text:sub(1, n)
end

function M.warn(player, reason, text)
  if reason == M.REASON_CUSTOM then
    text = fit(text or '')
    if text == '' then return false end
  else
    text = ''
  end
  return send(ACTION_WARN, player, reason, text)
end

-- Expulsar y banear: ask() abre la ventana modal (ui/admin_confirm) y solo confirm() lo envia.
local CONFIRM_ACTIONS = { kick = ACTION_KICK, ban = ACTION_BAN }

function M.ask(action, player)
  if data.confirm then return end
  data.confirm = { action = action, player = player, at = os.clock() }
end

function M.cancel()
  data.confirm = nil
end

-- Confirmacion abierta o nil. Se cierra sola si el jugador se va.
function M.pending()
  local c = data.confirm
  if c and not stillThere(c.player.sessionID, c.player.name) then
    data.confirm = nil
    core.notify(I18N.get('players.gone', c.player.name))
  end
  return data.confirm
end

function M.canConfirm()
  return data.confirm ~= nil and os.clock() - data.confirm.at >= CONFIRM_DELAY
end

function M.confirm()
  local c = data.confirm
  if not c or not M.canConfirm() then return false end
  data.confirm = nil
  return send(CONFIRM_ACTIONS[c.action], c.player)
end

-- Ojo: empieza a ver a ese jugador, o deja de espectar si ya es el que se esta viendo.
function M.watch(player)
  local s = spectate.data
  if s.active and s.target == player.index then return spectate.stop() end
  if s.active then return spectate.focus(player.index) end
  s.selected = player.index
  spectate.start(player.index)
end

-- ------------------------------------------------------------------ advertencia recibida
-- Devuelve el texto a mostrar, o nil si no hay ninguna advertencia vigente.
function M.warningText()
  local w = data.warning
  if not w then return nil end
  if os.clock() - w.at > WARNING_TIME then
    data.warning = nil
    return nil
  end
  if w.reason == M.REASON_BLOCKING then return I18N.get('players.reason_blocking') end
  if w.reason == M.REASON_BEHAVIOUR then return I18N.get('players.reason_behaviour') end
  return w.text
end

return M

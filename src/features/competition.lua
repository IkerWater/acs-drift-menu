-- Competicion de drift con juez (servidor: CompetitionService del plugin).
-- El servidor es la autoridad: las acciones van por evento online (ACP_CompAction), los avisos
-- llegan por ACP_CompNotice y el estado completo se lee de /comp/state. Cada menu se reconoce
-- comparando su sessionID con los del estado (el HTTP no sabe que jugador pregunta).
-- Convenciones del estado: ids de inscrito desde 1 (0 = nadie), puntos x10 (-1 = sin puntuar),
-- sessionId -1 = desconectado. Sin null dentro de listas.
local core = import('core')
local net = import('net')
local admin = import('features/admin')
local I18N = import('i18n')

local M = {}

-- Campos en orden alfabetico, igual que en Packets.cs (CompActionPacket / CompNoticePacket).
local actionEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_CompAction'),
  action = ac.StructItem.uint8(),
  extra = ac.StructItem.uint8(),
  target = ac.StructItem.uint8(),
  value = ac.StructItem.uint16(),
})

local ACT = {
  create = 1, join = 2, decline = 3, remove = 4, startQualifying = 5, call = 6, score = 7,
  go = 8, tieUp = 9, closeQualifying = 10, callBattle = 11, winner = 12, omt = 13,
  cancel = 14, close = 15, takeOver = 16,
}

-- ACP_CompNotice.kind
local N = {
  invite = 1, qualifyingStarted = 2, called = 3, go = 4, score = 5, bracketReady = 6,
  battleCalled = 7, battleWinner = 8, omt = 9, podium = 10, cancelled = 11, error = 12,
  joined = 13, left = 14, judgeChanged = 15, tieBreak = 16,
}
M.N = N

local CLEAR_SCORE = 65535
local POLL_IDLE = 3      -- s entre consultas sin competicion
local POLL_ACTIVE = 1    -- s con competicion en marcha
local NOTICE_WAIT = 2    -- s maximos esperando el estado para poner nombres a un aviso
local NOTICE_TIME = 6    -- s en pantalla
local NOTICE_TIME_MINE = 10
local PODIUM_TIME = 15

local data = {
  state = nil, stateError = nil, stateAt = -100,
  byId = {}, battles = {},
  pollTimer = 0, polling = false,
  pending = {},        -- avisos recibidos esperando nombres
  notices = {},        -- { text, mine, at, time }
  lights = nil,        -- { goAt, a, b } semaforo de salida
  podiumAt = nil,
  inviteClosedFor = nil, -- id de competicion cuya invitacion se ha respondido en este cliente
  judgeOpen = false, judgeMin = false, viewerOpen = false,
  judgeButton = ac.ControlButton('__CLIPPINGPOINT_JUDGE'),
  inputs = {},         -- textos de los campos de puntos ([id .. '_' .. pasada])
  synced = {},         -- valor del servidor que se copio por ultima vez a cada campo
  activeInput = nil,
  selectedBattle = nil,
  confirmCancel = false,
  bracketByes = false, bracketSize = nil,
}
M.data = data

-- ------------------------------------------------------------------ identidad
local function mySession()
  local me = ac.getCar(0)
  return me and me.sessionID or -2
end

function M.phase()
  return data.state and data.state.phase or 'none'
end

-- Nombres de las fases en orden, para el indicador de pasos.
function M.phaseNames()
  return {
    I18N.get('comp.phase_registration'), I18N.get('comp.phase_qualifying'),
    I18N.get('comp.phase_bracket'), I18N.get('comp.podium_title'),
  }
end

function M.active()
  local p = M.phase()
  return p == 'registration' or p == 'qualifying' or p == 'bracket'
end

function M.exists()
  return M.phase() ~= 'none'
end

function M.isJudge()
  local s = data.state
  if not s then return false end
  local me = mySession()
  for _, j in ipairs(s.judges or {}) do
    if j.sessionId == me then return true end
  end
  return false
end

function M.judgeOnline()
  for _, j in ipairs(data.state and data.state.judges or {}) do
    if j.sessionId >= 0 then return true end
  end
  return false
end

function M.judgeName()
  local j = data.state and data.state.judges and data.state.judges[1]
  return j and j.name or '?'
end

function M.entrant(id)
  return data.byId[id]
end

function M.name(id)
  local e = data.byId[id]
  return e and e.name or '?'
end

function M.myEntrant()
  local me = mySession()
  for _, e in ipairs(data.state and data.state.entrants or {}) do
    if e.sessionId == me then return e end
  end
  return nil
end

function M.isMe(id)
  local e = data.byId[id]
  return e ~= nil and e.sessionId == mySession()
end

function M.battle(id)
  return data.battles[id]
end

function M.declinedByMe()
  local s = data.state
  if not s then return false end
  if data.inviteClosedFor == s.id then return true end
  local me = mySession()
  for _, sid in ipairs(s.declined or {}) do
    if sid == me then return true end
  end
  return false
end

-- Invitacion pendiente: inscripcion abierta, no soy juez, ni inscrito, ni la he rechazado.
function M.showInvite()
  return M.phase() == 'registration' and not M.isJudge() and M.myEntrant() == nil
      and not M.declinedByMe()
end

-- Indice de coche de un inscrito en ESTE cliente (para la camara de espectador), o nil.
function M.carIndex(id)
  local e = data.byId[id]
  if not e or e.sessionId < 0 then return nil end
  for i = 1, ac.getSim().carsCount - 1 do
    local car = ac.getCar(i)
    if car and car.isConnected and car.sessionID == e.sessionId then return i end
  end
  return nil
end

function M.formatScore(v)
  if type(v) ~= 'number' or v < 0 then return '—' end
  return string.format('%.1f', v / 10)
end

-- Texto del usuario -> puntos x10 (acepta coma decimal). nil si no es valido; false si esta vacio.
function M.parseScore(text)
  text = tostring(text or ''):gsub('%s', ''):gsub(',', '.')
  if text == '' then return false end
  local v = tonumber(text)
  if not v or v < 0 or v > 100 then return nil end
  return math.floor(v * 10 + 0.5)
end

-- ------------------------------------------------------------------ estado (HTTP)
local function indexState(s)
  data.byId, data.battles = {}, {}
  for _, e in ipairs(s.entrants or {}) do data.byId[e.id] = e end
  for _, b in ipairs(s.bracket and s.bracket.battles or {}) do data.battles[b.id] = b end
end

local flushNotices -- se define abajo

function M.refresh()
  if data.polling then return end
  data.polling = true
  -- stateAt = cuando se PIDIO el estado: un aviso solo se resuelve con un estado pedido despues.
  local requestedAt = os.clock()
  net.getJson('/comp/state', function(s, err)
    data.polling = false
    if not s then
      data.stateError = tostring(err)
      return
    end
    if requestedAt < data.stateAt then return end -- respuesta vieja que llega tarde
    local previousId = data.state and data.state.id
    data.state, data.stateError, data.stateAt = s, nil, requestedAt
    indexState(s)
    if previousId ~= s.id then
      -- Competicion nueva: se olvidan las decisiones locales de la anterior.
      data.inputs, data.synced, data.selectedBattle, data.confirmCancel = {}, {}, nil, false
    end
    if s.phase == 'none' then data.judgeOpen, data.viewerOpen = false, false end
    flushNotices(false)
  end)
end

function M.retry()
  data.polling = false
  M.refresh()
end

-- ------------------------------------------------------------------ acciones
-- Antispam: tras cada accion que maneja la competicion, sus botones quedan deshabilitados medio
-- segundo (ver M.busy). Las puntuaciones no cuentan: van por campos de texto y tienen su propio
-- control de duplicados (ui/comp_qualifying), y bloquearlas cortaria pasar de un campo al siguiente.
local COOLDOWN = 0.5
local lastActionAt = -math.huge

function M.busy()
  return os.clock() - lastActionAt < COOLDOWN
end

local function send(action, target, value, extra)
  if action ~= ACT.score then
    if M.busy() then return false end
    lastActionAt = os.clock()
  end
  local ok, err = pcall(function()
    actionEvent({ action = action, extra = extra or 0, target = target or 0, value = value or 0 })
  end)
  if not ok then
    core.notify(I18N.get('comp.action_error', tostring(err)))
    ac.log('[ClippingPoint] Competition action failed: ' .. tostring(err))
    return false
  end
  data.pollTimer = math.min(data.pollTimer, 0.3) -- ver el resultado enseguida
  return true
end

function M.create()
  if send(ACT.create) then data.judgeOpen, data.judgeMin = true, false end
end
function M.join()
  if send(ACT.join) and data.state then data.inviteClosedFor = data.state.id end
end
function M.decline()
  if send(ACT.decline) and data.state then data.inviteClosedFor = data.state.id end
end
function M.remove(id) send(ACT.remove, id) end
function M.startQualifying() send(ACT.startQualifying) end
function M.call(id) send(ACT.call, id) end
function M.go() send(ACT.go) end
function M.tieUp(id) send(ACT.tieUp, id) end
function M.closeQualifying(size, byes) send(ACT.closeQualifying, 0, size, byes and 1 or 0) end
function M.callBattle(id) send(ACT.callBattle, id) end
function M.winner(id, side) send(ACT.winner, id, 0, side) end
function M.omt(id) send(ACT.omt, id) end
function M.close() send(ACT.close) end
function M.takeOver()
  if send(ACT.takeOver) then data.judgeOpen, data.judgeMin = true, false end
end

-- score: puntos x10, o false para borrar la pasada.
function M.score(id, run, score)
  send(ACT.score, id, score == false and CLEAR_SCORE or score, run)
end

-- Primer clic pide confirmacion (como borrar un fantasma).
function M.cancel()
  if not data.confirmCancel then
    data.confirmCancel = true
    return
  end
  data.confirmCancel = false
  send(ACT.cancel)
end

-- ------------------------------------------------------------------ avisos (ACP_CompNotice)
local function push(text, mine, time)
  table.insert(data.notices, { text = text, mine = mine or false, at = os.clock(), time = time or NOTICE_TIME })
  while #data.notices > 5 do table.remove(data.notices, 1) end
end

-- Texto de un aviso ya con nombres. Devuelve nil si este cliente no tiene que verlo.
local function noticeText(n)
  local k, a, b = n.kind, n.a, n.b
  local judge = M.isJudge()
  if k == N.qualifyingStarted then return I18N.get('comp.n_qualifying') end
  if k == N.called then
    if M.isMe(a) then return I18N.get('comp.n_called_you'), true end
    return I18N.get('comp.n_called', M.name(a))
  end
  if k == N.score then
    return I18N.get('comp.n_score', M.name(a), b, M.formatScore(n.value)), M.isMe(a)
  end
  if k == N.bracketReady then return I18N.get('comp.n_bracket') end
  if k == N.battleCalled then
    if M.isMe(a) or M.isMe(b) then
      return I18N.get(M.isMe(a) and 'comp.n_battle_you_lead' or 'comp.n_battle_you_chase', M.name(M.isMe(a) and b or a)), true
    end
    return I18N.get('comp.n_battle', M.name(a), M.name(b))
  end
  if k == N.battleWinner then return I18N.get('comp.n_winner', M.name(a), M.name(b)), M.isMe(a) or M.isMe(b) end
  if k == N.omt then return I18N.get('comp.n_omt', M.name(a), M.name(b)), M.isMe(a) or M.isMe(b) end
  if k == N.cancelled then return I18N.get('comp.n_cancelled') end
  if k == N.error then return I18N.get('comp.err.' .. tostring(n.value)), true end
  if k == N.judgeChanged then return I18N.get('comp.n_judge', M.judgeName()) end
  if k == N.tieBreak then return I18N.get('comp.n_tie', M.name(a), M.name(b)), M.isMe(a) or M.isMe(b) end
  -- Altas y bajas: solo le interesan al juez.
  if k == N.joined and judge then return I18N.get('comp.n_joined', M.name(a)) end
  if k == N.left and judge then return I18N.get('comp.n_left', n.name or M.name(a)) end
  return nil
end

-- force: mostrar ya aunque no haya llegado el estado (con los nombres que haya).
flushNotices = function(force)
  local keep = {}
  for _, n in ipairs(data.pending) do
    if force or data.stateAt >= n.at then
      local text, mine = noticeText(n)
      if text then push(text, mine, mine and NOTICE_TIME_MINE or NOTICE_TIME) end
    else
      keep[#keep + 1] = n
    end
  end
  data.pending = keep
end

-- Medio ping de este cliente en s (lo que tarda en llegar el aviso). 0 si CSP no lo da.
local function halfPing()
  local ok, ping = pcall(function() return ac.getCar(0).ping end)
  if ok and type(ping) == 'number' and ping > 0 and ping < 1000 then return ping / 2000 end
  return 0
end

local function onNotice(n)
  if n.kind == N.go then
    -- La salida no espera al estado: los pilotos llamados van en el propio aviso.
    if M.isMe(n.a) or M.isMe(n.b) or M.isJudge() then
      data.lights = { goAt = os.clock() + n.value / 1000 - halfPing(), a = n.a, b = n.b }
    end
    return
  end
  if n.kind == N.invite then
    data.inviteClosedFor = nil
  elseif n.kind == N.podium then
    data.podiumAt = os.clock()
  elseif n.kind == N.cancelled then
    data.lights, data.podiumAt = nil, nil
  elseif n.kind == N.left then
    n.name = M.name(n.a) -- el estado nuevo ya no lo tendra
  end
  n.at = os.clock()
  table.insert(data.pending, n)
  data.pollTimer = 0
  data.polling = false -- una peticion en vuelo puede ser anterior al aviso
end

ac.OnlineEvent({
  ac.StructItem.key('ACP_CompNotice'),
  a = ac.StructItem.uint8(),
  b = ac.StructItem.uint8(),
  kind = ac.StructItem.uint8(),
  value = ac.StructItem.uint16(),
}, function(sender, message)
  if sender ~= nil then return end -- solo mensajes del propio servidor
  onNotice({ kind = message.kind, a = message.a, b = message.b, value = message.value })
end)

function M.podiumVisible()
  return data.podiumAt ~= nil and os.clock() - data.podiumAt < PODIUM_TIME
end

-- ------------------------------------------------------------------ bucle
function M.update(dt)
  if data.judgeButton:pressed() and not core.keyboardCaptured() then
    if M.isJudge() then
      data.judgeOpen = not data.judgeOpen or data.judgeMin
      data.judgeMin = false
    elseif M.exists() then
      data.viewerOpen = not data.viewerOpen
    end
  end

  data.pollTimer = data.pollTimer - dt
  if data.pollTimer <= 0 then
    data.pollTimer = M.exists() and POLL_ACTIVE or POLL_IDLE
    M.refresh()
    -- Juez que ha vuelto a entrar: el servidor solo le deja actuar como admin. features/admin solo
    -- pregunta con el menu abierto; aqui se pregunta tambien con el cerrado hasta que haga /admin.
    if M.isJudge() and not admin.data.isAdmin and not admin.data.statusRequestPending then
      admin.request()
    end
  end

  -- Avisos que llevan demasiado esperando el estado: salen con los nombres que haya.
  for _, n in ipairs(data.pending) do
    if os.clock() - n.at > NOTICE_WAIT then
      flushNotices(true)
      break
    end
  end

  local now = os.clock()
  for i = #data.notices, 1, -1 do
    if now - data.notices[i].at > data.notices[i].time then table.remove(data.notices, i) end
  end
  if data.lights and now - data.lights.goAt > 2 then data.lights = nil end
  if not admin.data.isAdmin and not M.isJudge() then data.confirmCancel = false end
end

return M

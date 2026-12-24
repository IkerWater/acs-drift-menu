-- ClippingPoint by Water - script ONLINE para CSP
-- GENERADO EL (2026-12-24 01:48).
-- Se carga desde el servidor via csp_extra_options.ini ([SCRIPT_1]). Tecla configurable: abrir/cerrar.

local __modules, __cache = {}, {}
local function import(name)
  local cached = __cache[name]
  if cached == nil then
    local loader = __modules[name]
    if not loader then error('modulo no encontrado: ' .. tostring(name)) end
    cached = loader()
    __cache[name] = cached == nil and true or cached
  end
  return cached
end

-- ===== modulo: config (src/config.lua) =====
__modules['config'] = function()
-- Configuracion editable del menu. Solo datos, sin logica.
return {
  version = 'v1.1',
  -- La lista de coches de la pestana "Coche" ya NO se edita aqui: se lee en vivo
  -- del entry list del servidor (features/car.lua -> GET /cars/list, servido por
  -- AcsDriftServerPlugin/CarListController). Para anadir o quitar coches, cambia el
  -- entry_list del preset/servidor; el menu lo recoge solo.

  -- Datos opcionales del servidor para reconectar. Dejando host y password vacios reconecta con los datos que tenia.
  server = { host = '', port = 9600, httpPort = 8081, password = '' },

  -- Comandos de chat del plugin AcsDriftServerPlugin (votacion de mapa independiente de los presets).
  commands = {
    mapStart = '/mapstart %d',
    mapYes   = '/mapyes',
    mapNo    = '/mapno',
  },
}
end

-- ===== modulo: core (src/core.lua) =====
__modules['core'] = function()
-- Estado compartido y utilidades basicas. No depende de ningun otro modulo.
local M = {}

local toggleKeyCandidates = {}
for key = ui.KeyIndex.A, ui.KeyIndex.Z do
  toggleKeyCandidates[#toggleKeyCandidates + 1] = {
    name = string.char(key),
    index = key,
  }
end
for digit = 0, 9 do
  local name = 'D' .. digit
  toggleKeyCandidates[#toggleKeyCandidates + 1] = {
    name = tostring(digit),
    index = ui.KeyIndex[name],
  }
end
for number = 1, 12 do
  local name = 'F' .. number
  toggleKeyCandidates[#toggleKeyCandidates + 1] = {
    name = name,
    index = ui.KeyIndex[name],
  }
end

local function isToggleKeyName(value)
  for _, candidate in ipairs(toggleKeyCandidates) do
    if candidate.name == value and candidate.index then return true end
  end
  return false
end

local storedSettings = ac.storage({
  language = 'en',
  accentIndex = 5, -- rojo (T.DEFAULT_ACCENT)
  bgAlpha = 0.5,
  closeOnGas = false,
  posX = 0.5,
  posY = 0.5,
  toggleKeyName = 'M',
}, 'clippingPoint.')

local function normalizedPosition(value)
  if type(value) ~= 'number' or value ~= value
      or value == math.huge or value == -math.huge then
    return 0.5
  end
  return math.max(0, math.min(1, value))
end

local function normalizedAlpha(value)
  if type(value) ~= 'number' or value ~= value
      or value == math.huge or value == -math.huge then
    return 0.5
  end
  return math.max(0.15, math.min(1, value)) -- minimo 15%: el fondo nunca es invisible
end

local language = storedSettings.language
if language ~= 'en' and language ~= 'es' then language = 'en' end

local accentIndex = storedSettings.accentIndex
if type(accentIndex) ~= 'number' or accentIndex ~= accentIndex then accentIndex = 5 end
accentIndex = math.max(1, math.min(5, math.floor(accentIndex)))

local closeOnGas = storedSettings.closeOnGas
if type(closeOnGas) ~= 'boolean' then closeOnGas = false end

local toggleKeyName = storedSettings.toggleKeyName
if not isToggleKeyName(toggleKeyName) then toggleKeyName = 'M' end

M.state = {
  open = false,
  awaitingToggleKey = false,
  tab = 'car',            -- id de la pestana activa (ver ui/menu.lua)
  carID = nil,            -- id del coche elegido en la pestana 'car' (lista leida del servidor)
  message = '', messageTime = 0,
  savedPoint = nil,
  typing = false,         -- un campo de puntos del juez esta activo (ver keyboardCaptured)
  -- Preferencias locales persistidas en CSP.
  settings = {
    language    = language, -- en | es; CSP Lua API does not expose a documented game-language getter.
    accentIndex = accentIndex, -- indice en T.ACCENTS
    bgAlpha     = normalizedAlpha(storedSettings.bgAlpha),
    closeOnGas  = closeOnGas, -- cerrar el menu al acelerar (ver main.lua)
    posX        = normalizedPosition(storedSettings.posX),
    posY        = normalizedPosition(storedSettings.posY),
    toggleKeyName = toggleKeyName,
  },
}

function M.persistSettings()
  local settings = M.state.settings
  storedSettings.language = settings.language
  storedSettings.accentIndex = settings.accentIndex
  storedSettings.bgAlpha = settings.bgAlpha
  storedSettings.closeOnGas = settings.closeOnGas
  storedSettings.posX = settings.posX
  storedSettings.posY = settings.posY
  storedSettings.toggleKeyName = settings.toggleKeyName
end

M.persistSettings()

function M.toggleKeyIndex()
  for _, candidate in ipairs(toggleKeyCandidates) do
    if candidate.name == M.state.settings.toggleKeyName then return candidate.index end
  end
  return ui.KeyIndex.M
end

function M.pressedToggleKeyName()
  for _, candidate in ipairs(toggleKeyCandidates) do
    if candidate.index and ui.keyboardButtonPressed(candidate.index, false) then
      return candidate.name
    end
  end
end

-- True mientras se escribe en cualquier campo de texto: los del menu, el chat de CSP o cualquier
-- otra ventana IMGUI (ac.getUI().wantCaptureKeyboard). Mientras tanto ninguna tecla del menu
-- (abrir/cerrar, volver al punto, grabar fantasma, panel del juez) debe actuar.
-- state.typing es un respaldo propio por si CSP no lo marcara en algun caso.
function M.keyboardCaptured()
  if M.state.typing then return true end
  local ok, captured = pcall(function() return ac.getUI().wantCaptureKeyboard end)
  return ok and captured == true
end

function M.notify(text)
  M.state.message, M.state.messageTime = text, os.clock()
  ac.log('[ClippingPoint] ' .. text)
end

-- Ejecuta fn protegida; si falla, avisa en el menu y devuelve false.
function M.safe(label, fn, unavailableText)
  local ok, err = pcall(fn)
  if not ok then
    M.notify(label .. ': ' .. (unavailableText or 'no disponible')
        .. ' (' .. tostring(err):sub(1, 70) .. ')')
  end
  return ok
end

return M
end

-- ===== modulo: features/admin (src/features/admin.lua) =====
__modules['features/admin'] = function()
-- Estado de administrador de ESTA conexion. No hay forma de saberlo por HTTP
-- (el servidor no sabe que jugador hay detras de una peticion web normal), asi
-- que se pide por online event (CSP), que si va atado a la conexion del cliente.
-- El estado puede cambiar en caliente (alguien escribe /admin <contraseña> en el
-- chat a mitad de partida), por eso se vuelve a pedir cada pocos segundos.
local core = import('core')
local net = import('net')
local I18N = import('i18n')

local M = {}

local state = {
  isAdmin = false,
  pluginConnection = 'checking',
  statusRequestPending = false,
  statusRequestAt = 0,
  presets = {},
  presetsState = 'idle',
  presetsError = nil,
  selectedPreset = nil,
  playersOpen = false, -- ventana de jugadores (ui/admin_players)
}
M.data = state

local presetChangeEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_AdminPresetChange'),
  presetId = ac.StructItem.uint16(),
})

local requestEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_AdminStatusRequest'),
  request = ac.StructItem.uint8(),
})

ac.OnlineEvent({
  ac.StructItem.key('ACP_AdminStatusResponse'),
  isAdmin = ac.StructItem.uint8(),
}, function(sender, message)
  if sender ~= nil then return end -- solo mensajes del propio servidor
  state.isAdmin = message.isAdmin == 1
  state.pluginConnection = 'available'
  state.statusRequestPending = false
end)

local pollTimer = 0

function M.request()
  state.statusRequestAt = os.clock()
  state.statusRequestPending = true
  local ok, err = pcall(function()
    requestEvent({ request = 0 })
  end)
  if not ok then
    state.pluginConnection = 'unavailable'
    state.statusRequestPending = false
    ac.log('[ClippingPoint] Admin status request failed: ' .. tostring(err))
  end
end

function M.loadPresets()
  state.presetsState = 'loading'
  net.getJson('/admin/presets', function(data, err)
    if data and type(data.presets) == 'table' then
      state.presets, state.presetsState, state.presetsError = data.presets, 'ok', nil
    else
      state.presetsState, state.presetsError = 'error', tostring(err or 'respuesta invalida')
      core.notify(I18N.get('admin.presets_error', state.presetsError))
    end
  end)
end

function M.changePreset(id)
  local ok, err = pcall(function()
    presetChangeEvent({ presetId = id })
  end)
  if not ok then
    core.notify(I18N.get('admin.preset_send_error', tostring(err)))
    return
  end
  state.selectedPreset = nil
  core.notify(I18N.get('admin.preset_sent'))
end

function M.retry()
  M.request()
  if state.isAdmin then M.loadPresets() end
end

function M.update(dt, active)
  -- La ventana de jugadores sigue abierta con el menu cerrado y depende de este estado.
  if not core.state.open and not state.playersOpen then
    pollTimer = 0
    return
  end

  if active and state.presetsState == 'idle' then M.loadPresets() end

  pollTimer = pollTimer - dt
  if pollTimer <= 0 then
    pollTimer = 5
    M.request()
  end

  if state.statusRequestPending and os.clock() - state.statusRequestAt >= 3 then
    state.pluginConnection = 'unavailable'
    state.statusRequestPending = false
  end
end

M.request() -- primer chequeo nada mas cargar el script

return M
end

-- ===== modulo: features/car (src/features/car.lua) =====
__modules['features/car'] = function()
-- Cambio de coche: la lista ya no se edita a mano (CONFIG.cars); se lee del
-- entry list real del servidor via AcsDriftServerPlugin (/cars/list), con cuantas
-- plazas de cada coche estan libres ahora mismo. El cambio sigue siendo una
-- reconexion (ac.reconnectTo): el servidor asigna la plaza libre que toque.
local CONFIG = import('config')
local core = import('core')
local net = import('net')
local I18N = import('i18n')

local M = {}

local state = {
  list = {}, status = 'idle',   -- idle | loading | ok | error
  pollTimer = 0,
}
M.data = state

function M.refresh()
  state.status = 'loading'
  net.getJson('/cars/list', function(data, err)
    if data then
      state.list, state.status = data, 'ok'
    else
      state.status = 'error'
      core.notify(I18N.get('car.list_error', tostring(err)))
    end
  end)
end

-- active = true cuando la pestana de coche esta visible (decide la UI, no este modulo).
function M.update(dt, active)
  if not active then return end
  if state.status == 'idle' then M.refresh() end
  state.pollTimer = state.pollTimer - dt
  if state.pollTimer <= 0 then
    state.pollTimer = 4 -- las plazas libres cambian poco: no hace falta sondear tan rapido como el mapa
    M.refresh()
  end
end

-- Imagen para la lista: preview de la primera skin local del coche o, si no hay,
-- su badge (logo). Devuelve nil si el coche no esta instalado. Se cachea por coche.
-- El segundo valor indica si es un badge (se dibuja entero, sin recortar).
local previewCache = {}
function M.preview(carID)
  local cached = previewCache[carID]
  if cached == nil then
    cached = false
    pcall(function()
      local carPath = ac.getFolder(ac.FolderID.ContentCars) .. '/' .. carID
      local skinsPath = carPath .. '/skins'
      if io.dirExists(skinsPath) then
        local dirs = io.scanDir(skinsPath, '*') or {}
        table.sort(dirs)
        for _, name in ipairs(dirs) do
          for _, file in ipairs({ 'preview.jpg', 'preview.png' }) do
            local p = skinsPath .. '/' .. name .. '/' .. file
            if io.fileExists(p) then
              cached = { path = p, badge = false }
              return
            end
          end
        end
      end
      local badge = carPath .. '/ui/badge.png'
      if io.fileExists(badge) then cached = { path = badge, badge = true } end
    end)
    previewCache[carID] = cached
  end
  if not cached then return nil, false end
  return cached.path, cached.badge
end

function M.changeCar(carID)
  if not carID or carID == '' then
    core.notify(I18N.get('car.invalid'))
    return false
  end

  local params = { carID = carID }
  if CONFIG.server.host ~= '' then
    params.serverIP = CONFIG.server.host
    params.serverPort = CONFIG.server.port
    params.serverHttpPort = CONFIG.server.httpPort
    params.serverPassword = CONFIG.server.password
  end

  return core.safe(I18N.get('car.change_error'), function()
    ac.reconnectTo(params)
  end, I18N.get('common.unavailable'))
end

return M
end

-- ===== modulo: features/competition (src/features/competition.lua) =====
__modules['features/competition'] = function()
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
end

-- ===== modulo: features/ghost (src/features/ghost.lua) =====
__modules['features/ghost'] = function()
-- Fantasma: grabar una pasada y reproducirla contra el resto (servidor: GhostService).
-- Solo administradores. Las acciones van por evento online (van atadas a la conexion) y la
-- lista y el estado se leen por HTTP. El estado de grabacion lo marca el ultimo ACP_GhostState
-- y se revisa contra /ghost/status, porque el servidor no avisa si el jugador se va a mitad.
local core = import('core')
local net = import('net')
local admin = import('features/admin')
local I18N = import('i18n')

local M = {}

local actionEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_GhostAction'),
  action = ac.StructItem.uint8(),
  id = ac.StructItem.uint16(),
})

-- Respuestas del servidor (solo a quien pidio la accion)
ac.OnlineEvent({
  ac.StructItem.key('ACP_GhostState'),
  state = ac.StructItem.uint8(),
  seconds = ac.StructItem.uint16(),
  code = ac.StructItem.uint8(),
  id = ac.StructItem.uint16(),
}, function(sender, message)
  if sender ~= nil then return end -- solo mensajes del propio servidor
  M.onServerState(message)
end)

-- Estado que lee la UI
local ghost = {
  list = {}, listState = 'idle',  -- idle | loading | ok | error
  listError = nil,
  status = nil, statusError = nil,
  recording = false, recStartedAt = 0,
  pending = nil, -- { seconds, at } grabacion terminada esperando a guardarse o descartarse
  pendingClosedAt = -10,
  pollTimer = 0, statusTimer = 0,
  selected = nil, confirmDelete = nil,
  recButton = ac.ControlButton('__CLIPPINGPOINT_GHOST_REC'),
}
M.data = ghost

function M.formatTime(seconds)
  -- LuaJIT (Lua 5.1): sin operador //
  seconds = math.max(0, math.floor(seconds or 0))
  return string.format('%d:%02d', math.floor(seconds / 60), seconds % 60)
end

function M.recSeconds()
  if not ghost.recording then return 0 end
  return os.clock() - ghost.recStartedAt
end

local function durationText(ms)
  return M.formatTime((ms or 0) / 1000)
end
M.durationText = durationText

-- ------------------------------------------------------------------ lectura (HTTP)
function M.refreshList()
  ghost.listState = 'loading'
  net.getJson('/ghost/list', function(data, err)
    if data then
      ghost.list, ghost.listState, ghost.listError = data, 'ok', nil
    else
      ghost.listState, ghost.listError = 'error', tostring(err)
      core.notify(I18N.get('ghost.list_error', ghost.listError))
    end
  end)
end

function M.refreshStatus()
  net.getJson('/ghost/status', function(data, err)
    if not data then
      ghost.statusError = tostring(err)
      return
    end
    ghost.status, ghost.statusError = data, nil

    if data.recording and not ghost.recording then
      -- Grabacion ya en marcha (p.ej. se reabrio el menu): seguir el contador del servidor.
      ghost.recording = true
      ghost.recStartedAt = os.clock() - (data.recordingSeconds or 0)
    elseif ghost.recording and not data.recording and os.clock() - ghost.recStartedAt > 3 then
      -- El servidor ya no graba (se fue el jugador o llego al maximo). Margen de 3 s por las peticiones en vuelo.
      ghost.recording = false
    end

    -- Grabacion pendiente de confirmar: la que diga el servidor (puede haberla resuelto otro admin o caducado).
    -- Margen de 3 s como arriba, para que una respuesta antigua no cierre la ventana recien abierta.
    if data.pending then
      if not ghost.pending and os.clock() - ghost.pendingClosedAt > 3 then ghost.pending = { seconds = data.pendingSeconds or 0, at = os.clock() } end
    elseif ghost.pending and os.clock() - ghost.pending.at > 3 then
      ghost.pending = nil
    end
  end)
end

function M.retry()
  M.refreshList()
  M.refreshStatus()
end

-- ------------------------------------------------------------------ acciones (evento online)
local function send(action, id)
  local ok, err = pcall(function()
    actionEvent({ action = action, id = id or 0 })
  end)
  if not ok then
    core.notify(I18N.get('ghost.action_error', tostring(err)))
    ac.log('[ClippingPoint] Ghost action failed: ' .. tostring(err))
    return false
  end
  ghost.statusTimer = 0.5 -- confirmar el estado enseguida
  return true
end

function M.startRecording() return send(1) end
function M.stopRecording() return send(2) end
function M.cancelRecording() return send(3) end
function M.load(id) return send(4, id) end
function M.unload() return send(5) end
function M.savePending() return send(7) end
function M.discardPending() return send(8) end

function M.delete(id)
  if ghost.confirmDelete ~= id then
    ghost.confirmDelete = id -- primer clic: pedir confirmacion
    return false
  end
  ghost.confirmDelete = nil
  return send(6, id)
end

local function closePending()
  if ghost.pending then ghost.pendingClosedAt = os.clock() end
  ghost.pending = nil
end

-- Respuesta del servidor (ACP_GhostState)
function M.onServerState(message)
  if message.state == 1 then
    ghost.recording = true
    ghost.recStartedAt = os.clock()
    closePending()
  elseif message.state == 2 then
    ghost.recording = false
    closePending()
    core.notify(I18N.get('ghost.saved', durationText(message.seconds * 1000)))
    ghost.listState = 'idle' -- que se recargue la lista con la pasada nueva
  elseif message.state == 0 then
    ghost.recording = false
    closePending()
    ghost.listState = 'idle' -- puede haberse borrado o cargado una pasada
    ghost.statusTimer = 0
  elseif message.state == 3 then
    ghost.recording = false
    core.notify(I18N.get('ghost.err.' .. tostring(message.code)))
  elseif message.state == 4 then
    -- Grabacion terminada: se abre la ventana de confirmacion (ui/ghost_confirm)
    ghost.recording = false
    ghost.pending = { seconds = message.seconds, at = os.clock() }
  end
end

-- ------------------------------------------------------------------ bucle
-- tabActive: la pestana Fantasma esta abierta (decide que se consulta).
function M.update(dt, tabActive)
  -- Con una grabacion pendiente la tecla no hace nada: hay que guardarla o descartarla antes.
  if ghost.recButton:pressed() and admin.data.isAdmin and not ghost.pending and not core.keyboardCaptured() then
    if ghost.recording then M.stopRecording() else M.startRecording() end
  end

  if tabActive and ghost.listState == 'idle' then M.refreshList() end

  ghost.statusTimer = ghost.statusTimer - dt
  if ghost.statusTimer <= 0 then
    ghost.statusTimer = 2
    if tabActive or ghost.recording or ghost.pending then M.refreshStatus() end
  end
end

return M
end

-- ===== modulo: features/layouts (src/features/layouts.lua) =====
__modules['features/layouts'] = function()
-- Descarga de layouts de DriftZonesEditor publicados por el servidor.
local core = import('core')
local mapvote = import('features/mapvote')
local net = import('net')
local I18N = import('i18n')

local M = {}
local state = {
  track = nil,
  layouts = {},
  status = 'idle', -- idle | loading | ok | error
  selected = nil,
  requestId = 0,
}
M.data = state

local function encodePathSegment(value)
  return (value:gsub('([^A-Za-z0-9_.~%-])', function(char)
    return string.format('%%%02X', string.byte(char))
  end))
end

local function validFileName(fileName)
  return type(fileName) == 'string'
      and fileName ~= ''
      and fileName ~= '.'
      and fileName ~= '..'
      and not fileName:find('[/\\:]')
      and fileName:lower():match('%.lua$') ~= nil
end

function M.suggestedDownloadDirectory()
  return 'steamapps\\common\\assettocorsa\\apps\\lua\\DriftZonesEditor\\tracks'
end

function M.refresh(track)
  state.requestId = state.requestId + 1
  local requestId = state.requestId
  state.track = track
  state.layouts = {}
  state.selected = nil
  state.status = track and 'loading' or 'idle'
  if not track then return end

  net.getJson('/layouts/' .. encodePathSegment(track), function(data, err)
    if requestId ~= state.requestId then return end
    if data and type(data.layouts) == 'table' then
      state.layouts, state.status = data.layouts, 'ok'
    else
      state.status = 'error'
      core.notify(I18N.get('layouts.load_error', tostring(err or 'respuesta invalida')))
    end
  end)
end

function M.update(_, active)
  if not active then return end

  local status = mapvote.data.status
  local track = status and status.current and status.current.track or nil
  if track ~= state.track then M.refresh(track) end
end

function M.download(fileName)
  if not validFileName(fileName) then return end

  local available = false
  for _, layout in ipairs(state.layouts) do
    if layout.name == fileName then available = true break end
  end
  if not available or not state.track then return end

  local openURL = type(os) == 'table' and os.openURL or nil
  if type(openURL) ~= 'function' then
    core.notify(I18N.get('layouts.open_unsupported'))
    return
  end

  local track = state.track
  local path = '/layouts/' .. encodePathSegment(track) .. '/' .. encodePathSegment(fileName)
  local url = net.serverBaseUrl() .. path
  local opened, result = pcall(openURL, url)
  if not opened then
    core.notify(I18N.get('layouts.open_error', tostring(result)))
    return
  elseif result == false then
    core.notify(I18N.get('layouts.open_error', I18N.get('layouts.open_rejected')))
    return
  end

  core.notify(I18N.get('layouts.browser_opened',
      fileName, M.suggestedDownloadDirectory()))
end

return M
end

-- ===== modulo: features/mapvote (src/features/mapvote.lua) =====
__modules['features/mapvote'] = function()
-- Votacion de mapa (servidor: AcsDriftServerPlugin).
-- La lista y el estado se leen por HTTP; las acciones se envian por evento online.
local core = import('core')
local net = import('net')
local I18N = import('i18n')

local M = {}

local actionEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_MapVoteAction'),
  action = ac.StructItem.uint8(),
  id = ac.StructItem.uint16(),
})

-- Estado que lee la UI
local mapvote = {
  tracks = {}, tracksState = 'idle',   -- idle | loading | ok | error
  status = nil, statusError = nil,
  filter = '', selected = nil,
  pollTimer = 0, myVote = nil, myVoteFor = nil,
  change = nil, -- { name, kind = 'track' | 'preset' | nil, endsAt } cambio en marcha (ui/change_notice)
}
M.data = mapvote

function M.loadTracks()
  mapvote.tracksState = 'loading'
  net.getJson('/mapvote/tracks', function(data, err)
    if data then
      mapvote.tracks, mapvote.tracksState = data, 'ok'
    else
      mapvote.tracksState = 'error'
      core.notify(I18N.get('track.list_error', tostring(err)))
    end
  end)
end

-- Un plugin antiguo no manda changeKind y deja de mandar el nombre al empezar el reinicio, y durante
-- el reinicio no hay respuesta: en esos casos se conserva el ultimo cambio conocido.
local function updateChange(status)
  if not status then return end
  if not status.changing then mapvote.change = nil return end
  if not status.changingTo then return end
  local endsAt = os.clock() + (status.changeInSeconds or 0)
  local previous = mapvote.change
  -- El servidor redondea a segundos: no mover la cuenta atras por diferencias pequenas.
  if previous and previous.name == status.changingTo and math.abs(previous.endsAt - endsAt) < 2 then
    endsAt = previous.endsAt
  end
  mapvote.change = { name = status.changingTo, kind = status.changeKind, endsAt = endsAt }
end

local function pollStatus()
  net.getJson('/mapvote/status', function(data, err)
    mapvote.status, mapvote.statusError = data, err
    updateChange(data)
    if data and not data.active then mapvote.myVote, mapvote.myVoteFor = nil, nil end
  end)
end

function M.retry()
  M.loadTracks()
  pollStatus()
end

local function sendAction(action, id)
  local ok, err = pcall(function()
    actionEvent({ action = action, id = id or 0 })
  end)
  if not ok then
    core.notify(I18N.get('track.action_error', tostring(err)))
    ac.log('[ClippingPoint] Track vote action failed: ' .. tostring(err))
    return false
  end
  mapvote.pollTimer = 0.4
  return true
end

function M.update(dt, active)
  if active and mapvote.tracksState == 'idle' then M.loadTracks() end
  mapvote.pollTimer = mapvote.pollTimer - dt
  if mapvote.pollTimer <= 0 then
    mapvote.pollTimer = 1.5
    pollStatus()
  end
end

function M.propose(entry)
  sendAction(1, entry.id)
end

function M.castVote(yes)
  if not sendAction(yes and 2 or 3) then return end
  mapvote.myVote = yes
  mapvote.myVoteFor = mapvote.status and mapvote.status.proposal and mapvote.status.proposal.id or nil
end

return M
end

-- ===== modulo: features/players (src/features/players.lua) =====
__modules['features/players'] = function()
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
  if not M.canConfirm() then return false end
  local c = data.confirm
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
end

-- ===== modulo: features/skin (src/features/skin.lua) =====
__modules['features/skin'] = function()
-- Skins locales: descubrimiento y aplicacion (solo cliente).
local I18N = import('i18n')
local M = {}

local TEXTURE_EXTENSIONS = {
  dds = true,
  jpg = true,
  jpeg = true,
  png = true,
  tga = true,
}

M.state = {
  carID = nil,
  skins = {},
  selected = 1,
  message = '',
}

local function loadLocalSkins(carID)
  local carsPath = ac.getFolder(ac.FolderID.ContentCars)
  local skinsPath = carsPath .. '/' .. carID .. '/skins'
  local skins = {}

  if not io.dirExists(skinsPath) then
    return skins
  end

  local dirs = io.scanDir(skinsPath, '*') or {}

  for _, name in ipairs(dirs) do
    local skinPath = skinsPath .. '/' .. name

    if io.dirExists(skinPath) then
      local label = name
      local preview = skinPath .. '/preview.jpg'
      local skinJson = skinPath .. '/ui_skin.json'

      if not io.fileExists(preview) then
        preview = skinPath .. '/preview.png'
        if not io.fileExists(preview) then
          preview = nil
        end
      end

      -- El nombre visible es opcional:
      -- si no existe ui_skin.json, usamos el nombre de carpeta.
      if io.fileExists(skinJson) then
        local ok, data = pcall(function()
          return JSON.parse(io.load(skinJson, ''))
        end)

        if ok and type(data) == 'table'
            and type(data.skinname) == 'string'
            and data.skinname ~= '' then
          label = data.skinname
        end
      end

      skins[#skins + 1] = { id = name, label = label, preview = preview }
    end
  end

  table.sort(skins, function(a, b)
    return a.label:lower() < b.label:lower()
  end)

  return skins
end

function M.refresh()
  local st = M.state
  local carID = ac.getCarID(0)

  st.carID = carID
  st.skins = loadLocalSkins(carID)
  st.selected = 1
  st.message = ''

  -- Seleccionar inicialmente la skin oficial del coche.
  local currentSkinID = ac.getCarSkinID(0)

  for i, skin in ipairs(st.skins) do
    if skin.id == currentSkinID then
      st.selected = i
      break
    end
  end
end

function M.apply(skin)
  if type(skin) ~= 'table' or type(skin.id) ~= 'string'
      or type(skin.label) ~= 'string' then
    M.state.message = I18N.get('skin.invalid')
    return false
  end

  local carID = ac.getCarID(0)
  local skinPath = ac.getFolder(ac.FolderID.ContentCars)
      .. '/' .. carID .. '/skins/' .. skin.id

  local ok, err = pcall(function()
    if not io.dirExists(skinPath) then
      error(I18N.get('skin.folder_missing'))
    end

    local replacements = {}
    for _, name in ipairs(io.scanDir(skinPath, '*') or {}) do
      local extension = name:match('%.([^%.]+)$')
      local texturePath = skinPath .. '/' .. name
      if extension and TEXTURE_EXTENSIONS[extension:lower()]
          and io.fileExists(texturePath) then
        replacements[name] = texturePath
      end
    end
    if next(replacements) == nil then
      error(I18N.get('skin.textures_missing'))
    end

    local carRoot = ac.findNodes('carRoot:0')
    if not carRoot then
      error(I18N.get('skin.car_missing'))
    end
    if type(carRoot.applySkin) ~= 'function' then
      error(I18N.get('skin.unsupported'))
    end
    if type(carRoot.resetSkin) ~= 'function' then
      error(I18N.get('skin.reset_unsupported'))
    end

    carRoot:resetSkin()
    carRoot:applySkin(replacements)
  end)

  if ok then
    M.state.message = I18N.get('skin.local_applied', skin.label)
  else
    M.state.message = I18N.get('skin.apply_error', tostring(err))
  end
  return ok
end

return M
end

-- ===== modulo: features/spectate (src/features/spectate.lua) =====
__modules['features/spectate'] = function()
-- Espectador: seguir a otro jugador con una camara cenital tipo dron y ver su telemetria.
-- La red de AC ya trae gas y volante de cada coche (ac.getCar), pero no freno, embrague ni
-- freno de mano. Esos los emite el propio menu de cada piloto (ACP_SpecTelem), y solo
-- mientras algun espectador se lo pide (ACP_SpecSub cada pocos segundos). El fantasma no
-- lleva menu: sus pedales los guarda el servidor al grabarlo y los reenvia (ACP_GhostTelem).
local core = import('core')
local I18N = import('i18n')
local teleport = import('features/teleport')
local ghost = import('features/ghost')

local M = {}

-- Si en la prueba el embrague sale al reves (sube al soltar el pedal), cambiar a true.
local INVERT_CLUTCH = false

local SUB_INTERVAL = 2       -- s entre suscripciones del espectador
local SUB_TIMEOUT = 5        -- s que un suscriptor sigue contando sin renovar
local TELEM_STALE = 1        -- s tras los que un paquete de telemetria se da por perdido
local COMPANION_RANGE = 60   -- m: el coche mas cercano dentro de este radio entra en el plano
local STOPPED_SPEED = 5      -- km/h: por debajo, el coche se considera parado
local STOPPED_TIME = 5       -- s parado tras los que deja de contar como acompanante automatico
local NO_TARGET = 255

local stored = ac.storage({
  showPedals = true,
  showWheel = true,
  height = 1.0,   -- multiplicador de altura de la camara
  pitch = 75,     -- inclinacion en grados (90 = vertical)
}, 'clippingPoint.spect.')

local function clamp(v, lo, hi)
  if type(v) ~= 'number' or v ~= v then return lo end
  return math.max(lo, math.min(hi, v))
end

local data = {
  active = false,
  target = nil,        -- indice del coche observado
  companion = nil,     -- indice del segundo coche en el plano (auto o manual)
  manualCompanion = nil, -- nil = automatico
  selected = nil,      -- seleccion en la lista de la pestana
  telemetry = {},      -- [carIndex] = { gas, brake, clutch, handbrake, steer, at }
  contactAt = nil,     -- os.clock() del ultimo contacto entre los coches del plano
  ghostPedalsSeen = {}, -- [sessionID del fantasma] = true si ha llegado ACP_GhostTelem
  subscribers = {},    -- [sessionID] = os.clock() de la ultima suscripcion
  settings = {
    showPedals = stored.showPedals ~= false,
    showWheel = stored.showWheel ~= false,
    height = clamp(stored.height, 0.5, 2.5),
    pitch = clamp(stored.pitch, 45, 88),
  },
}
M.data = data

function M.persist()
  local s = data.settings
  stored.showPedals = s.showPedals
  stored.showWheel = s.showWheel
  stored.height = s.height
  stored.pitch = s.pitch
end

-- ------------------------------------------------------------------ red
local sim = ac.getSim()
-- Sin servidor propio (AC original) los mensajes van por chat: minimo 200 ms entre envios.
local TELEM_INTERVAL = sim.directMessagingAvailable and (1 / 15) or 0.25

local function ownSessionID()
  local me = ac.getCar(0)
  return me and me.sessionID or -1
end

local subEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_SpecSub'),
  specA = ac.StructItem.uint8(),
  specB = ac.StructItem.uint8(),
}, function(sender, message)
  if sender == nil or sender.index == 0 then return end
  local me = ownSessionID()
  if message.specA == me or message.specB == me then
    data.subscribers[sender.sessionID] = os.clock()
  end
end)

local function onTelemetry(sender, message)
  if sender == nil or sender.index == 0 then return end
  data.telemetry[sender.index] = {
    gas = message.gas / 255,
    brake = message.brake / 255,
    clutch = message.clutch / 255,
    handbrake = message.handbrake / 255,
    steer = message.steer,
    at = os.clock(),
  }
end

local telemLayout = {
  ac.StructItem.key('ACP_SpecTelem'),
  gas = ac.StructItem.uint8(),
  brake = ac.StructItem.uint8(),
  clutch = ac.StructItem.uint8(),
  handbrake = ac.StructItem.uint8(),
  steer = ac.StructItem.int16(),
}
-- Por TCP a proposito: los eventos UDP admiten un 'range' (sin documentar) y el espectador
-- esta en pits, a menudo lejos del coche que mira. Son 6 bytes a 15 Hz, coste despreciable.
local telemEvent = ac.OnlineEvent(telemLayout, onTelemetry)

local function byte01(v)
  return math.floor(clamp(v, 0, 1) * 255 + 0.5)
end

local function hasSubscribers()
  local now = os.clock()
  for id, at in pairs(data.subscribers) do
    if now - at <= SUB_TIMEOUT then return true end
    data.subscribers[id] = nil
  end
  return false
end

-- Pedales y volante del propio coche, ya en el formato de los paquetes (bytes y grados).
local function ownPedals()
  local me = ac.getCar(0)
  if not me then return nil end
  local clutch = me.clutch
  if INVERT_CLUTCH then clutch = 1 - clutch end
  return {
    gas = byte01(me.gas),
    brake = byte01(me.brake),
    clutch = byte01(clutch),
    handbrake = byte01(me.handbrake),
    steer = math.floor(clamp(me.steer, -32000, 32000) + 0.5),
  }
end

local telemTimer = 0
local function updateEmitter(dt)
  telemTimer = telemTimer - dt
  if telemTimer > 0 or not hasSubscribers() then return end
  telemTimer = TELEM_INTERVAL
  local p = ownPedals()
  if p then pcall(telemEvent, p) end
end

-- ------------------------------------------------------------------ contactos
-- El espectador hace parpadear la telemetria si los dos coches del plano se tocan. Hay dos
-- fuentes, y vale cualquiera de las dos:
-- 1. Geometria (en el propio espectador): las cajas de los dos coches se solapan. No depende
--    de la red ni del menu de nadie, asi que sirve tambien con el fantasma.
-- 2. Aviso del piloto (ACP_SpecContact): la fisica de los coches remotos no se simula en el
--    equipo del espectador, pero cada piloto si ve sus choques y avisa con el sessionID del
--    otro coche (los indices de coche son distintos en cada cliente).
local CONTACT_RANGE = 10     -- m: el coche tocado tiene que estar a esta distancia
local CONTACT_COOLDOWN = 1   -- s entre avisos de la misma pareja (al enviar y al recibir)
-- Margen que se quita a cada semieje de la caja: hace falta solaparse el doble para que
-- cuente. A lo ancho es mayor porque la caja incluye los retrovisores. Subirlos si sigue
-- habiendo falsos positivos; bajarlos si se escapan toques reales.
local CONTACT_SHRINK_SIDE = 0.10 -- m (solape lateral de ~20 cm)
local CONTACT_SHRINK_LONG = 0.07 -- m (solape frontal/trasero de ~14 cm)
-- El solape tiene que durar al menos esto: la posicion de los coches remotos se extrapola y
-- a veces "salta" un instante uno sobre otro sin que se hayan tocado.
local CONTACT_MIN_TIME = 0.03    -- s
local CONTACT_MAX_DY = 1.5   -- m de diferencia de altura entre los centros

local function indexOfSession(id)
  for i = 1, ac.getSim().carsCount - 1 do
    local car = ac.getCar(i)
    if car and car.isConnected and car.sessionID == id then return i end
  end
  return nil
end

local contactSeen = {} -- [clave de la pareja] = os.clock() del ultimo aviso mostrado

-- Lanza el parpadeo si a y b son los dos coches del plano. Un mismo contacto puede llegar
-- por las dos fuentes (y del menu de los dos pilotos): se ignora lo repetido en 1 s.
local function flashContact(a, b, source)
  local t, c = data.target, data.companion
  if not a or not b or not c or not ((a == t and b == c) or (a == c and b == t)) then return end
  local key = math.min(a, b) * 256 + math.max(a, b)
  local now = os.clock()
  if contactSeen[key] and now - contactSeen[key] < CONTACT_COOLDOWN then return end
  contactSeen[key] = now
  data.contactAt = now
  ac.log(string.format('[ClippingPoint] contact %d-%d (%s)', a, b, source))
end

local contactEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_SpecContact'),
  other = ac.StructItem.uint8(),
}, function(sender, message)
  if sender == nil or sender.index == 0 or not data.active then return end
  local b = indexOfSession(message.other)
  ac.log(string.format('[ClippingPoint] ACP_SpecContact from car %d, other session %d -> car %s',
      sender.index, message.other, tostring(b)))
  flashContact(sender.index, b, 'driver')
end)

-- Huella del coche en planta: centro y semiejes de su caja, en coordenadas del mundo.
local function footprint(car)
  local size, center = car.aabbSize, car.aabbCenter
  if not size or not center or size.x <= 0 or size.z <= 0 then return nil end
  local look, side = car.look, car.side
  local ll = math.sqrt(look.x * look.x + look.z * look.z)
  local sl = math.sqrt(side.x * side.x + side.z * side.z)
  if ll < 1e-3 or sl < 1e-3 then return nil end
  local pos = car.position + side * center.x + car.up * center.y + look * center.z
  return {
    x = pos.x, y = pos.y, z = pos.z,
    lx = look.x / ll, lz = look.z / ll, hl = math.max(0, size.z / 2 - CONTACT_SHRINK_LONG),
    sx = side.x / sl, sz = side.z / sl, hs = math.max(0, size.x / 2 - CONTACT_SHRINK_SIDE),
  }
end

-- Radio de la huella proyectada sobre un eje (ax, az).
local function radius(f, ax, az)
  return f.hl * math.abs(f.lx * ax + f.lz * az) + f.hs * math.abs(f.sx * ax + f.sz * az)
end

-- Separacion de ejes en 2D (dos rectangulos orientados) mas un limite de altura.
local function footprintsOverlap(a, b)
  if math.abs(a.y - b.y) > CONTACT_MAX_DY then return false end
  local dx, dz = b.x - a.x, b.z - a.z
  for _, axis in ipairs({ { a.lx, a.lz }, { a.sx, a.sz }, { b.lx, b.lz }, { b.sx, b.sz } }) do
    local ax, az = axis[1], axis[2]
    if math.abs(dx * ax + dz * az) > radius(a, ax, az) + radius(b, ax, az) then return false end
  end
  return true
end

local overlapSince = nil -- os.clock() desde que los dos coches se solapan
local overlapFlashed = false
-- Llamado cada frame mientras se especta, despues de actualizar el acompanante.
local function checkGeometricContact(hidden)
  local a, b = data.target, data.companion
  local overlapping = false
  if a and b and not hidden(a) and not hidden(b) then
    local fa, fb = footprint(ac.getCar(a)), footprint(ac.getCar(b))
    overlapping = fa ~= nil and fb ~= nil and footprintsOverlap(fa, fb)
  end
  if not overlapping then
    overlapSince, overlapFlashed = nil, false
    return
  end
  local now = os.clock()
  overlapSince = overlapSince or now
  -- Una vez por solape (un roce largo no debe parpadear sin parar) y solo si dura lo minimo.
  if not overlapFlashed and now - overlapSince >= CONTACT_MIN_TIME then
    overlapFlashed = true
    flashContact(a, b, 'geometry')
  end
end

-- Coche con el que acabamos de chocar. collidedWith solo dice "0 = pista, otro = coche", sin
-- garantizar si es el indice o el indice + 1: se prueban los dos y se elige el mas cercano;
-- si ninguno encaja, el coche mas cercano dentro del radio.
local function contactPartner()
  local me = ac.getCar(0)
  if not me then return nil end
  local hint = me.collidedWith or 0
  if hint == 0 then return nil end
  local count = ac.getSim().carsCount
  local best, bestDist
  local function consider(i)
    if i < 1 or i >= count then return end
    local car = ac.getCar(i)
    if not car or not car.isConnected then return end
    local d = car.position:distance(me.position)
    if d <= CONTACT_RANGE and (not bestDist or d < bestDist) then best, bestDist = car, d end
  end
  consider(hint)
  consider(hint - 1)
  if not best then
    for i = 1, count - 1 do consider(i) end
  end
  return best
end

local contactSent = {} -- [sessionID del otro coche] = os.clock()
local function onOwnCollision()
  local me = ac.getCar(0)
  local other = contactPartner()
  ac.log(string.format('[ClippingPoint] own collision: collidedWith=%s, partner=%s',
      tostring(me and me.collidedWith), tostring(other and other.index)))
  if not other then return end
  local now = os.clock()
  local last = contactSent[other.sessionID]
  if last and now - last < CONTACT_COOLDOWN then return end
  contactSent[other.sessionID] = now
  pcall(contactEvent, { other = other.sessionID })
end

-- Se llama una vez al empezar cada choque (no en cada frame que dura).
if ac.onCarCollision then
  local ok, err = pcall(ac.onCarCollision, 0, function() pcall(onOwnCollision) end)
  if not ok then ac.log('[ClippingPoint] ac.onCarCollision failed: ' .. tostring(err)) end
else
  ac.log('[ClippingPoint] ac.onCarCollision not available')
end

-- ------------------------------------------------------------------ fantasma
-- Los paquetes de posicion de AC no llevan freno, embrague ni freno de mano. Mientras el
-- servidor nos graba un fantasma, el menu le manda los pedales (ACP_GhostPedals) y el
-- servidor los guarda en la pasada. Al reproducirla, los reenvia a todos (ACP_GhostTelem).
-- Las pasadas antiguas, o grabadas sin el menu, no los tienen: el servidor no manda nada.
-- El volante va como uint16 desplazado (grados + 32768), igual que en el servidor.
local STEER_OFFSET = 32768
local ghostPedalsEvent = ac.OnlineEvent({
  ac.StructItem.key('ACP_GhostPedals'),
  brake = ac.StructItem.uint8(),
  clutch = ac.StructItem.uint8(),
  handbrake = ac.StructItem.uint8(),
  steer = ac.StructItem.uint16(),
})

ac.OnlineEvent({
  ac.StructItem.key('ACP_GhostTelem'),
  slot = ac.StructItem.uint8(),
  gas = ac.StructItem.uint8(),
  brake = ac.StructItem.uint8(),
  clutch = ac.StructItem.uint8(),
  handbrake = ac.StructItem.uint8(),
  steer = ac.StructItem.uint16(),
}, function(sender, message)
  if sender ~= nil then return end -- solo mensajes del propio servidor
  local index = indexOfSession(message.slot)
  if not index then return end
  data.ghostPedalsSeen[message.slot] = true
  data.telemetry[index] = {
    gas = message.gas / 255,
    brake = message.brake / 255,
    clutch = message.clutch / 255,
    handbrake = message.handbrake / 255,
    steer = message.steer - STEER_OFFSET,
    at = os.clock(),
  }
end)

-- True si del fantasma en ese indice ha llegado alguna vez telemetria con pedales.
function M.ghostHasPedals(index)
  local car = index and ac.getCar(index)
  return car ~= nil and data.ghostPedalsSeen[car.sessionID] == true
end

local ghostPedalsTimer = 0
local function updateGhostPedals(dt)
  ghostPedalsTimer = ghostPedalsTimer - dt
  if ghostPedalsTimer > 0 or not ghost.data.recording then return end
  ghostPedalsTimer = TELEM_INTERVAL
  local p = ownPedals()
  if p then
    pcall(ghostPedalsEvent, {
      brake = p.brake, clutch = p.clutch, handbrake = p.handbrake, steer = p.steer + STEER_OFFSET,
    })
  end
end

local subTimer = 0
local function updateSubscription(dt)
  subTimer = subTimer - dt
  if subTimer > 0 then return end
  subTimer = SUB_INTERVAL
  if not data.active or not data.settings.showPedals then return end
  local function sid(index)
    local car = index and ac.getCar(index)
    return car and car.sessionID or NO_TARGET
  end
  pcall(subEvent, { specA = sid(data.target), specB = sid(data.companion) })
end

-- ------------------------------------------------------------------ jugadores
local function ghostSessionID()
  local status = ghost.data.status
  return status and status.ghost and status.ghost.slot or nil
end

-- El fantasma ocupa una plaza normal y llega como un jugador remoto mas: se puede espectar
-- para entrenar. Su nombre lo pone el servidor ("Ghost - autor"); el estado del fantasma
-- solo se pide cada 10 s, asi que el nombre sirve para reconocerlo mientras tanto.
local GHOST_PREFIX = 'Ghost - '
local GHOST_HIDE_DROP = 500 -- m: entre pasadas el servidor lo esconde 1000 m bajo el circuito

function M.isGhost(index)
  local car = index and ac.getCar(index)
  if not car then return false end
  if car.sessionID == ghostSessionID() then return true end
  local name = ac.getDriverName(index) or ''
  return name:sub(1, #GHOST_PREFIX) == GHOST_PREFIX
end

-- True mientras el fantasma espera la siguiente pasada (escondido bajo el circuito).
-- Se compara con la altura de nuestro coche, que esta en pits.
function M.isHiddenGhost(index)
  if not M.isGhost(index) then return false end
  local car, me = ac.getCar(index), ac.getCar(0)
  return car ~= nil and me ~= nil and car.position.y < me.position.y - GHOST_HIDE_DROP
end

local function isWatchable(car)
  return car and car.index ~= 0 and car.isConnected and car.isRemote
      and not car.isAIControlled
end

-- Lista de indices de coches que se pueden espectar ahora mismo.
function M.players()
  local out = {}
  for i = 1, ac.getSim().carsCount - 1 do
    if isWatchable(ac.getCar(i)) then out[#out + 1] = i end
  end
  return out
end

function M.label(index)
  local car = ac.getCar(index)
  local name = ac.getDriverName(index) or ('#' .. tostring(index))
  local carName = car and ac.getCarName(index) or ''
  return carName ~= '' and (name .. '  ·  ' .. carName) or name
end

-- Telemetria combinada: gas y volante de la red siempre; freno, embrague y freno de mano
-- solo si ha llegado un paquete reciente (si no, nil = sin datos).
function M.telemetryFor(index)
  local car = ac.getCar(index)
  if not car then return nil end
  local out = {
    gas = car.gas, steer = car.steer,
    speed = car.speedKmh, gear = car.gear,
    drift = 0,
  }
  local v = car.velocity
  local speed = v and math.sqrt(v.x * v.x + v.z * v.z) or 0
  if speed > 2 then
    local lx, lz = car.look.x, car.look.z
    local cross = lx * v.z - lz * v.x
    local dot = lx * v.x + lz * v.z
    out.drift = math.deg(math.atan2(cross, dot))
  end
  local t = data.telemetry[index]
  if t and os.clock() - t.at <= TELEM_STALE then
    out.gas, out.brake, out.clutch, out.handbrake = t.gas, t.brake, t.clutch, t.handbrake
    out.steer = t.steer
  end
  return out
end

-- ------------------------------------------------------------------ camara
local camera
local cam = { pos = nil, height = nil, heading = nil }

local function horizontal(v)
  local h = vec3(v.x, 0, v.z)
  local len = h:length()
  if len < 1e-3 then return nil end
  return h * (1 / len)
end

local function releaseCamera()
  if camera then pcall(function() camera:dispose() end) end
  camera = nil
end

-- [carIndex] = os.clock() de la ultima vez que el coche iba a STOPPED_SPEED o mas.
local movingAt = {}

-- True si el coche esta en el pitlane o lleva mas de STOPPED_TIME parado: el modo automatico
-- no lo elige como acompanante (el fijado a mano se respeta igualmente).
local function isIdle(car)
  if car.isInPitlane then return true end
  local now = os.clock()
  if car.speedKmh >= STOPPED_SPEED or not movingAt[car.index] then movingAt[car.index] = now end
  return now - movingAt[car.index] > STOPPED_TIME
end

local function nearestCompanion(target)
  local best, bestDist
  for _, i in ipairs(M.players()) do
    if i ~= data.target and not isIdle(ac.getCar(i)) then
      local car = ac.getCar(i)
      local d = car.position:distance(target.position)
      if d <= COMPANION_RANGE and (not bestDist or d < bestDist) then best, bestDist = i, d end
    end
  end
  -- El propio jugador no cuenta: esta en pits.
  return best
end

local function updateCamera(dt)
  local target = ac.getCar(data.target)
  if not target then return end

  if data.manualCompanion and isWatchable(ac.getCar(data.manualCompanion))
      and data.manualCompanion ~= data.target then
    data.companion = data.manualCompanion
  else
    data.companion = nearestCompanion(target)
  end
  if data.companion and M.isHiddenGhost(data.companion) then data.companion = nil end
  local companion = data.companion and ac.getCar(data.companion)

  -- Fantasma escondido entre pasadas: la camara se queda donde estaba y, al reaparecer en el
  -- inicio de la pasada, salta alli directamente (sin cruzar el mapa).
  if M.isHiddenGhost(data.target) then
    cam.pos = nil
    return
  end

  local center = target.position
  local dist = 0
  if companion then
    center = (target.position + companion.position) * 0.5
    dist = target.position:distance(companion.position)
  end

  -- Rumbo: direccion de la velocidad (mas estable que el morro en un derrape).
  local dir = target.speedKmh > 10 and horizontal(target.velocity) or horizontal(target.look)
  dir = dir or vec3(0, 0, 1)

  local height = clamp(18 + dist * 0.9, 18, 70) * data.settings.height
  if not cam.pos then
    cam.pos, cam.height, cam.heading = center:clone(), height, dir:clone()
  else
    local function k(rate) return 1 - math.exp(-rate * dt) end
    cam.pos = cam.pos + (center - cam.pos) * k(4)
    cam.height = cam.height + (height - cam.height) * k(1.5)
    cam.heading = horizontal(cam.heading + (dir - cam.heading) * k(1.2)) or dir
  end

  if not camera then return end
  local pitch = math.rad(data.settings.pitch)
  local back = cam.height / math.tan(pitch)
  local eye = cam.pos - cam.heading * back + vec3(0, cam.height, 0)
  local look = (cam.pos - eye):normalize()
  camera.transform.position:set(eye)
  camera.transform.look:set(look)
  camera.transform.up:set(0, 1, 0)
  camera.fov = 50
end

-- ------------------------------------------------------------------ entrar / salir
function M.start(index)
  if not isWatchable(ac.getCar(index)) then
    return core.notify(I18N.get('spectate.not_available'))
  end
  if not data.active then
    teleport.teleportToPits()
    movingAt = {}
  end
  data.active, data.target = true, index
  data.contactAt = nil
  cam.pos = nil
  subTimer = 0
  pcall(ac.focusCar, index)
  if not camera then
    local ok, grabbed, err = pcall(ac.grabCamera, 'ClippingPoint spectate')
    if ok and grabbed then
      camera = grabbed
    else
      core.notify(I18N.get('spectate.camera_error', tostring(ok and err or grabbed)))
      pcall(ac.setCurrentCamera, ac.CameraMode.Drivable)
    end
  end
end

-- Cambia el foco a otro coche del plano sin salir del espectador (boton del ojo del HUD).
-- Si el nuevo foco era el acompanante fijado, se intercambian: el anterior pasa a fijado.
function M.focus(index)
  if not data.active or index == data.target then return end
  local previous = data.target
  if data.manualCompanion == index then data.manualCompanion = previous end
  data.selected = index
  M.start(index)
end

function M.stop()
  if not data.active then return end
  releaseCamera()
  data.active, data.target, data.companion = false, nil, nil
  pcall(ac.focusCar, 0)
end

local ghostTimer = 0

-- Llamado cada frame (tambien sin espectar: puede que alguien nos este mirando a nosotros).
function M.update(dt)
  updateEmitter(dt)
  updateGhostPedals(dt)
  if not data.active then return end
  if not isWatchable(ac.getCar(data.target)) then
    M.stop()
    return core.notify(I18N.get('spectate.target_left'))
  end
  if camera and not camera:active() then
    -- Otro script se ha quedado la camara: salir para no dejar el estado a medias.
    camera = nil
    M.stop()
    return core.notify(I18N.get('spectate.camera_lost'))
  end
  -- El estado del fantasma solo se refresca en la pestana Fantasma (admins): pedirlo aqui
  -- para reconocer su plaza.
  ghostTimer = ghostTimer - dt
  if ghostTimer <= 0 then
    ghostTimer = 10
    pcall(ghost.refreshStatus)
  end
  updateSubscription(dt)
  updateCamera(dt)
  checkGeometricContact(M.isHiddenGhost)
end

return M
end

-- ===== modulo: features/teleport (src/features/teleport.lua) =====
__modules['features/teleport'] = function()
-- Punto de reaparicion, TP a pits y boton configurable de retorno.
local core = import('core')
local I18N = import('i18n')

local M = {}

-- Boton configurable para volver al punto guardado (se asigna en la pestana TP).
-- El id debe ser unico; CSP guarda la asignacion por id.
M.returnButton = ac.ControlButton('__CLIPPINGPOINT_RETURN')

function M.savePoint()
  local car = ac.getCar(0)
  if not car or not car.position or not car.look then
    return core.notify(I18N.get('teleport.save_error'))
  end
  core.state.savedPoint = { pos = car.position:clone(), dir = car.look:clone() }
  core.notify(I18N.get('teleport.saved'))
end

function M.teleportToPoint()
  local p = core.state.savedPoint
  if not p then return core.notify(I18N.get('teleport.no_point')) end
  core.safe(I18N.get('teleport.action_error'), function()
    physics.setCarPosition(0, p.pos, (p.dir * -1))
  end, I18N.get('common.unavailable'))
end

function M.teleportToPits()
  core.safe(I18N.get('teleport.pits_error'), function()
    physics.teleportCarTo(0, ac.SpawnSet.Pits)
  end, I18N.get('common.unavailable'))
end

-- Escucha el boton de retorno aunque el menu este cerrado (no mientras se escribe).
function M.update(dt)
  if M.returnButton:pressed() and not core.keyboardCaptured() then
    M.teleportToPoint()
  end
end

return M
end

-- ===== modulo: i18n (src/i18n.lua) =====
__modules['i18n'] = function()
local core = import('core')

local M = {}

local strings = {
  en = {
    ['color.green'] = 'Green',
    ['color.purple'] = 'Purple',
    ['color.orange'] = 'Orange',
    ['color.blue'] = 'Blue',
    ['color.red'] = 'Red',
    ['tab.car'] = 'Car',
    ['tab.skin'] = 'Skin',
    ['tab.track'] = 'Track',
    ['tab.layouts'] = 'Layouts',
    ['tab.teleport'] = 'TP',
    ['tab.settings'] = 'Settings',
    ['tab.admin'] = 'Admin',
    ['menu.footer'] = '[%s] to open/close | ClippingPoint Menu by Water',
    ['welcome.title'] = 'Welcome to',
    ['welcome.key'] = 'Press [%s] to open the menu',
    ['car.title'] = 'Car',
    ['car.loading'] = 'Loading available cars...',
    ['car.server_error'] = 'Could not reach the server.',
    ['common.retry'] = 'RETRY',
    ['plugin.connection_warning'] = 'Cannot connect to the ClippingPoint server plugin. It may not be installed or enabled on this server.',
    ['plugin.retry'] = 'RETRY CONNECTION',
    ['common.unavailable'] = 'unavailable',
    ['common.sent'] = 'Sent: %s',
    ['car.empty'] = 'The server has no cars configured in its entry list.',
    ['car.free'] = '%s  (%d/%d free)##car_%s',
    ['car.reload'] = 'RELOAD LIST',
    ['car.reconnect_note'] = 'Changing car reconnects you to the server.',
    ['car.current'] = 'Current car: %s',
    ['car.count'] = 'Available cars: %d',
    ['car.apply'] = 'APPLY  (reconnects)',
    ['car.no_slots'] = 'That car has no free slots right now.',
    ['car.list_error'] = 'Car list: %s',
    ['car.invalid'] = 'Could not change car: invalid selection.',
    ['car.change_error'] = 'Car change',
    ['skin.title'] = 'Change skin',
    ['skin.local_only'] = 'This change is only visible to you; it does not affect the server.',
    ['skin.car'] = 'Car: %s',
    ['skin.not_found'] = 'No skin folders found.',
    ['skin.check_path'] = 'Check the local car folder.',
    ['skin.reload'] = 'RELOAD SKINS',
    ['skin.count'] = 'Local skins: %d',
    ['skin.reload_list'] = 'RELOAD LIST',
    ['skin.apply'] = 'APPLY SKIN',
    ['skin.invalid'] = 'Could not apply skin: invalid skin.',
    ['skin.local_applied'] = 'Skin applied locally (only visible to you): %s',
    ['skin.apply_error'] = 'Error applying skin: %s',
    ['skin.folder_missing'] = 'Local skin folder not found.',
    ['skin.textures_missing'] = 'The folder contains no supported textures.',
    ['skin.car_missing'] = 'Local car not found.',
    ['skin.unsupported'] = 'This CSP version does not support local skin changes.',
    ['skin.reset_unsupported'] = 'This CSP version does not support resetting the local skin.',
    ['track.current'] = 'Current track',
    ['track.connection_error'] = 'No connection to server: %s',
    ['common.loading'] = 'Loading...',
    ['track.changing'] = 'Track change in progress',
    ['track.changing_preset'] = 'Preset change in progress',
    ['change.track'] = 'Changing track to',
    ['change.preset'] = 'Changing preset to',
    ['change.generic'] = 'Server changing to',
    ['change.countdown'] = 'The server restarts in %d s.',
    ['change.now'] = 'The server is restarting...',
    ['change.track_hint'] = 'If you are not reconnected automatically, rejoin the server.',
    ['change.preset_hint'] = 'You will be disconnected: rejoin through Content Manager and choose a car.',
    ['track.restart'] = 'The server restarts in %d s. Rejoin the server.',
    ['track.vote_active'] = 'Vote in progress',
    ['track.vote_counts'] = 'Yes: %d  |  No: %d  |  %d needed',
    ['track.proposer'] = 'Proposed by: %s',
    ['track.votes'] = 'Yes: %d of %d required  |  Connected: %d',
    ['track.time_left'] = 'Time remaining: %d s',
    ['track.action_error'] = 'Could not send track vote action: %s',
    ['track.yes'] = 'YES',
    ['track.no'] = 'NO',
    ['track.propose_title'] = 'Propose track change',
    ['track.cooldown'] = 'You can start another vote in %d s',
    ['track.loading_list'] = 'Loading track list...',
    ['track.load_error'] = 'Could not load the track list.',
    ['track.filter_hint'] = 'Type above to filter tracks.',
    ['track.more_results'] = 'More results: refine your filter.',
    ['track.no_results'] = 'No results.',
    ['track.default_layout'] = 'Default',
    ['track.propose'] = 'PROPOSE CHANGE',
    ['track.already_current'] = 'You are already on this track.',
    ['track.reload'] = 'Reload list',
    ['track.list_error'] = 'Track list: %s',
    ['layouts.title'] = 'Drift layouts: %s',
    ['layouts.browser_hint'] = 'These Lua layouts are for DriftZonesEditor. The browser controls where downloads are saved; enable “Ask where to save each file” to choose a folder.',
    ['layouts.browser_path'] = 'Example destination folder: %s',
    ['layouts.track_unavailable'] = 'Could not determine the current track from the server.',
    ['layouts.loading'] = 'Loading layouts for this track...',
    ['layouts.load_error'] = 'Could not load layouts: %s',
    ['layouts.load_error_short'] = 'Could not load the layout list.',
    ['layouts.empty'] = 'No layouts are available for this track.',
    ['layouts.download'] = 'OPEN LAYOUT DOWNLOAD',
    ['layouts.browser_opened'] = 'Requested %s in your browser. Example destination folder: %s',
    ['layouts.open_unsupported'] = 'This CSP script context cannot open an external browser.',
    ['layouts.open_rejected'] = 'CSP rejected the request to open the browser.',
    ['layouts.open_error'] = 'Could not open the layout download: %s',
    ['layouts.reload'] = 'Reload list',
    ['teleport.title'] = 'Respawn / TP',
    ['teleport.save'] = 'Save current point',
    ['teleport.return'] = 'Return to saved point',
    ['teleport.pits'] = 'Go to pits',
    ['teleport.button_title'] = 'Return button',
    ['teleport.assign_hint'] = 'Assign a key or button to return to the saved point.',
    ['teleport.assigned'] = 'Assigned to: %s',
    ['teleport.unassigned'] = 'Not assigned: click the box, then press a key/button.',
    ['teleport.save_error'] = 'Could not save the point',
    ['teleport.saved'] = 'Point saved',
    ['teleport.no_point'] = 'No saved point',
    ['teleport.action_error'] = 'Teleport',
    ['teleport.pits_error'] = 'Teleport to pits',
    ['admin.description'] = 'Admin actions (requires signing in with /admin).',
    ['admin.cancel'] = 'Cancel current vote / track change',
    ['admin.reload'] = 'Reload track list',
    ['admin.send_error'] = 'Could not send: %s',
    ['admin.presets'] = 'Server presets',
    ['admin.presets_description'] = 'Choose a preset to switch the server car lineup and restart.',
    ['admin.presets_loading'] = 'Loading server presets...',
    ['admin.presets_load_error'] = 'Could not load presets: %s',
    ['admin.presets_error'] = 'Preset list: %s',
    ['admin.presets_empty'] = 'No server presets were found.',
    ['admin.preset_current'] = 'current',
    ['admin.preset_apply'] = 'CHANGE PRESET & RESTART',
    ['admin.preset_sent'] = 'Preset change requested. The server will announce the restart.',
    ['admin.preset_send_error'] = 'Could not request preset change: %s',
    ['players.manage'] = 'MANAGE PLAYERS',
    ['players.title'] = 'Players (%d)',
    ['players.you'] = 'you',
    ['players.watch'] = 'Spectate',
    ['players.unwatch'] = 'Stop spectating',
    ['players.warn'] = 'Warn',
    ['players.kick'] = 'Kick',
    ['players.ban'] = 'Ban permanently',
    ['players.confirm_title'] = 'Confirm action',
    ['players.confirm_kick'] = 'Do you want to kick %s?',
    ['players.confirm_ban'] = 'Do you want to ban %s?',
    ['players.confirm'] = 'CONFIRM',
    ['players.cancel'] = 'CANCEL',
    ['players.reason_blocking'] = 'Blocking the track',
    ['players.reason_behaviour'] = 'Inappropriate behaviour',
    ['players.custom_hint'] = 'Write another message...',
    ['players.send'] = 'SEND',
    ['players.gone'] = '%s is no longer on the server.',
    ['players.send_error'] = 'Could not send the action: %s',
    ['players.warning_title'] = 'Warning from an administrator',
    ['players.warning_hint'] = 'Only you can see this message.',
    ['settings.general'] = 'General',
    ['settings.appearance'] = 'Appearance',
    ['tab.ghost'] = 'Ghost',
    ['ghost.record_title'] = 'Record a lap',
    ['ghost.record_hint'] = 'Drive one clean lap. The key below also starts and stops it with the menu closed.',
    ['ghost.start'] = 'START RECORDING',
    ['ghost.stop'] = 'STOP',
    ['ghost.confirm_title'] = 'Save this lap?',
    ['ghost.confirm_text'] = 'Recorded lap: %s (standing start trimmed to 1 s). Save it to the server or discard it.',
    ['ghost.confirm_save'] = 'SAVE',
    ['ghost.confirm_discard'] = 'DISCARD',
    ['ghost.pending'] = 'Recorded lap waiting for confirmation: %s',
    ['ghost.cancel'] = 'CANCEL',
    ['ghost.recording'] = 'Recording: %s',
    ['ghost.button_title'] = 'Record / stop key',
    ['ghost.button_hint'] = 'Assign a key or button to start and stop a recording without opening the menu.',
    ['ghost.active_title'] = 'Loaded ghost',
    ['ghost.active'] = '%s · %s · %s',
    ['ghost.none'] = 'No ghost loaded. Load a saved lap to race against it.',
    ['ghost.unload'] = 'REMOVE GHOST',
    ['ghost.saved_title'] = 'Saved laps (this track)',
    ['ghost.empty'] = 'No saved laps for this track and layout yet.',
    ['ghost.loaded'] = 'loaded',
    ['ghost.load'] = 'LOAD',
    ['ghost.delete'] = 'DELETE',
    ['ghost.confirm_delete'] = 'CONFIRM DELETE',
    ['ghost.reload'] = 'Reload list',
    ['ghost.list_error'] = 'Saved laps: %s',
    ['ghost.action_error'] = 'Could not send ghost action: %s',
    ['ghost.saved'] = 'Lap saved (%s). Load it to race against it.',
    ['ghost.hud_rec'] = 'REC %s',
    ['ghost.err.1'] = 'Ghosts are for administrators only.',
    ['ghost.err.2'] = 'Connect with a car before recording.',
    ['ghost.err.3'] = 'A lap is already being recorded.',
    ['ghost.err.4'] = 'That lap is too short to save.',
    ['ghost.err.5'] = 'No free slot for that car on the server. Free one first.',
    ['ghost.err.6'] = 'That lap no longer exists on this track.',
    ['ghost.err.7'] = 'Nothing is being recorded.',
    ['ghost.err.8'] = 'There is no recorded lap waiting to be saved.',
    ['settings.language'] = 'Language',
    ['settings.accent'] = 'Accent color',
    ['settings.accent_hint'] = 'Active buttons, borders and menu highlights.',
    ['settings.transparency'] = 'Background transparency',
    ['settings.opacity'] = 'Opacity: %.2f',
    ['settings.position'] = 'On-screen position',
    ['settings.position_hint'] = '0% = left/top edge, 100% = right/bottom edge.',
    ['settings.toggle_key'] = 'Menu toggle key',
    ['settings.toggle_key_change'] = 'CHANGE KEY  [%s]',
    ['settings.toggle_key_prompt'] = 'Press a letter, number or F1–F12 to assign it.',
    ['settings.toggle_key_cancel'] = 'CANCEL',
    ['settings.toggle_key_saved'] = 'Menu toggle key set to %s.',
    ['settings.close_gas'] = 'Close menu while accelerating',
    ['tab.spectate'] = 'Spectate',
    ['spectate.hint'] = 'Pick a driver and press WATCH to follow them with an overhead drone camera.',
    ['spectate.watching'] = 'Watching: %s',
    ['spectate.with'] = 'In frame with: %s',
    ['spectate.stop'] = 'STOP SPECTATING',
    ['spectate.show_title'] = 'Telemetry',
    ['spectate.show_pedals'] = 'Pedals and handbrake',
    ['spectate.show_wheel'] = 'Steering wheel',
    ['spectate.camera_title'] = 'Drone camera',
    ['spectate.height'] = 'Height',
    ['spectate.pitch'] = 'Tilt (90° = straight down)',
    ['spectate.players_title'] = 'Drivers',
    ['spectate.empty'] = 'No other drivers on the server right now.',
    ['spectate.live'] = 'watching',
    ['spectate.start'] = 'WATCH',
    ['spectate.companion_auto'] = 'SECOND CAR: AUTO',
    ['spectate.companion_manual'] = 'SECOND CAR: PINNED',
    ['spectate.pits_note'] = 'Your car is sent to the pits when you start spectating. Second car: auto picks the nearest car within 60 m; select a driver and press it to pin them.',
    ['spectate.not_available'] = 'That driver is no longer available.',
    ['spectate.target_left'] = 'The driver you were watching left. Camera returned.',
    ['spectate.camera_error'] = 'Could not take control of the camera (%s). Using the chase camera.',
    ['spectate.camera_lost'] = 'Another script took the camera. Spectating stopped.',
    ['spectate.hud_focus'] = 'Watch this driver',
    ['spectate.hud_gas'] = 'THR',
    ['spectate.hud_brake'] = 'BRK',
    ['spectate.hud_clutch'] = 'CLU',
    ['spectate.hud_handbrake'] = 'HB',
    ['spectate.hud_gear'] = 'Gear %s',
    ['spectate.hud_angle'] = 'Angle',
    ['spectate.ghost_waiting'] = 'Ghost: waiting for the next run',
    ['spectate.ghost_note'] = 'This ghost run has no brake, clutch or handbrake data: they are only saved in runs recorded with the updated menu and server plugin.',
    ['tab.competition'] = 'Competition',
    ['comp.action_error'] = 'Could not send the competition action: %s',
    ['comp.none'] = 'There is no drift competition right now.',
    ['comp.create_hint'] = 'Open a competition: every driver gets an invitation. You will be the judge: registrations, qualifying scores, the bracket and the starts are run from the judge panel, which also works on top of the spectator camera.',
    ['comp.create'] = 'CREATE COMPETITION',
    ['comp.status'] = 'Stage: %s  ·  Judge: %s',
    ['comp.phase_none'] = 'No competition',
    ['comp.phase_registration'] = 'Registration',
    ['comp.phase_qualifying'] = 'Qualifying',
    ['comp.phase_bracket'] = 'Battles',
    ['comp.phase_finished'] = 'Finished',
    ['comp.open_panel'] = 'OPEN JUDGE PANEL',
    ['comp.hide_panel'] = 'HIDE JUDGE PANEL',
    ['comp.cancel'] = 'CANCEL COMPETITION',
    ['comp.confirm_cancel'] = 'CLICK AGAIN TO CANCEL IT',
    ['comp.key_title'] = 'Panel key',
    ['comp.key_hint'] = 'Opens or hides the competition window even with the menu closed.',
    ['comp.join'] = 'JOIN',
    ['comp.decline'] = 'NO THANKS',
    ['comp.leave'] = 'LEAVE COMPETITION',
    ['comp.you_joined'] = 'You are registered. Wait for the judge to start qualifying.',
    ['comp.you_declined'] = 'You declined the invitation. You can still join while registration is open.',
    ['comp.your_rank'] = 'Your qualifying position: %d  (best run %s)',
    ['comp.spectator'] = 'You are not taking part in this competition.',
    ['comp.judge_offline'] = 'The judge is not connected.',
    ['comp.take_over'] = 'TAKE OVER AS JUDGE',
    ['comp.open_view'] = 'SHOW STANDINGS / BRACKET',
    ['comp.hide_view'] = 'HIDE STANDINGS / BRACKET',
    ['comp.standings'] = 'Qualifying standings',
    ['comp.registered'] = 'Registered drivers (%d)',
    ['comp.no_entrants'] = 'No drivers yet.',
    ['comp.declined_list'] = 'Declined: %s',
    ['comp.registration_hint'] = 'When everyone you need has joined, start qualifying: registration closes.',
    ['comp.start_qualifying'] = 'START QUALIFYING',
    ['comp.judge_title'] = 'Judge',
    ['comp.on_start'] = 'AT THE START LINE',
    ['comp.go'] = 'START',
    ['comp.call'] = 'CALL',
    ['comp.watch'] = 'Watch with the spectator camera',
    ['comp.remove'] = 'Remove from the competition',
    ['comp.tie_up'] = 'Tie: move this driver up',
    ['comp.offline'] = '(offline)',
    ['comp.not_on_track'] = '%s is not on the server right now.',
    ['comp.col_driver'] = 'DRIVER',
    ['comp.col_run'] = 'RUN %d',
    ['comp.col_best'] = 'BEST',
    ['comp.score_invalid'] = 'Scores go from 0 to 100 (one decimal).',
    ['comp.close_title'] = 'Close qualifying',
    ['comp.mode_top'] = 'TOP N',
    ['comp.mode_byes'] = 'BYES',
    ['comp.top_n'] = 'TOP %d',
    ['comp.top_hint'] = 'The last %d drivers of qualifying are out.',
    ['comp.byes_hint'] = 'Byes: the best %d drivers go straight to the second round.',
    ['comp.missing_scores'] = '%d drivers still need a score.',
    ['comp.tied_hint'] = 'There are ties on both runs (highlighted): use the arrow to set the order.',
    ['comp.close_qualifying'] = 'CLOSE QUALIFYING AND BUILD THE TOP %d',
    ['comp.close_qualifying_none'] = 'CLOSE QUALIFYING',
    ['comp.round_top'] = 'Top %d',
    ['comp.round_quarter'] = 'Quarterfinals',
    ['comp.round_semi'] = 'Semifinals',
    ['comp.round_final'] = 'Final',
    ['comp.round_third'] = '3rd place',
    ['comp.bye'] = 'BYE',
    ['comp.omt_badge'] = 'OMT %d',
    ['comp.omt_count'] = 'One More Time x%d',
    ['comp.select_battle'] = 'Select a battle in the bracket.',
    ['comp.battle_waiting'] = 'Waiting for the previous battles.',
    ['comp.battle_won'] = 'Winner: %s',
    ['comp.bye_pass'] = '%s goes through (bye).',
    ['comp.battle_order'] = 'Run 1: %s leads, %s chases. Run 2: swapped.',
    ['comp.third_first'] = 'Run the battle for 3rd place before the final.',
    ['comp.wins'] = '%s WINS',
    ['comp.omt'] = 'OMT',
    ['comp.close_competition'] = 'CLOSE COMPETITION',
    ['comp.invite_title'] = 'Drift competition',
    ['comp.invite_text'] = '%s has opened a drift competition. Do you want to take part?',
    ['comp.lights_ready'] = 'GET READY',
    ['comp.lights_go'] = 'GO!',
    ['comp.podium_title'] = 'Podium',
    ['comp.n_qualifying'] = 'Qualifying has started',
    ['comp.n_called_you'] = 'YOU ARE CALLED TO THE START LINE',
    ['comp.n_called'] = '%s to the start line',
    ['comp.n_score'] = '%s · run %d: %s points',
    ['comp.n_bracket'] = 'Qualifying closed: the bracket is ready',
    ['comp.n_battle'] = 'Battle: %s vs %s to the start line',
    ['comp.n_battle_you_lead'] = 'YOUR BATTLE vs %s: TO THE START LINE (you lead run 1)',
    ['comp.n_battle_you_chase'] = 'YOUR BATTLE vs %s: TO THE START LINE (you chase in run 1)',
    ['comp.n_winner'] = '%s beats %s',
    ['comp.n_omt'] = 'ONE MORE TIME: %s vs %s',
    ['comp.n_cancelled'] = 'The competition has been cancelled',
    ['comp.n_judge'] = '%s is now the judge',
    ['comp.n_joined'] = '%s joined the competition',
    ['comp.n_left'] = '%s left the competition',
    ['comp.n_tie'] = 'Tie-break by the judge: %s ahead of %s',
    ['comp.judge_need_admin'] = 'You are the judge, but this connection is not an administrator: type /admin <password> in the chat to keep judging.',
    ['comp.err.1'] = 'Only administrators can do that.',
    ['comp.err.2'] = 'Only the judge can do that.',
    ['comp.err.3'] = 'Not possible at this stage of the competition.',
    ['comp.err.4'] = 'That driver or battle no longer exists.',
    ['comp.err.5'] = 'Invalid value.',
    ['comp.err.6'] = 'A competition is already running.',
    ['comp.err.7'] = 'That battle is not ready (or nothing is called to the start line).',
    ['comp.err.8'] = 'Run the battle for 3rd place before the final.',
    ['comp.err.9'] = 'Every driver needs both qualifying scores.',
    ['comp.err.10'] = 'Invalid bracket size for the number of drivers.',
    ['comp.err.11'] = 'The judge is still connected.',
    ['comp.err.12'] = 'The competition is full.',
    ['comp.err.13'] = 'At least 2 drivers are needed.',
    ['comp.err.14'] = 'The judge cannot be a driver of the competition.',
  },
  es = {
    ['color.green'] = 'Verde',
    ['color.purple'] = 'Morado',
    ['color.orange'] = 'Naranja',
    ['color.blue'] = 'Azul',
    ['color.red'] = 'Rojo',
    ['tab.car'] = 'Coche',
    ['tab.skin'] = 'Skin',
    ['tab.track'] = 'Circuito',
    ['tab.layouts'] = 'Layouts',
    ['tab.teleport'] = 'TP',
    ['tab.settings'] = 'Ajustes',
    ['tab.admin'] = 'Admin',
    ['menu.footer'] = '[%s] para abrir/cerrar | ClippingPoint Menu by Water',
    ['welcome.title'] = 'Bienvenido a',
    ['welcome.key'] = 'Pulsa [%s] para abrir el menú',
    ['car.title'] = 'Coche',
    ['car.loading'] = 'Consultando coches disponibles...',
    ['car.server_error'] = 'No se pudo consultar el servidor.',
    ['common.retry'] = 'REINTENTAR',
    ['plugin.connection_warning'] = 'No se puede conectar con el plugin de ClippingPoint del servidor. Puede que no esté instalado o habilitado.',
    ['plugin.retry'] = 'REINTENTAR CONEXIÓN',
    ['common.unavailable'] = 'no disponible',
    ['common.sent'] = 'Enviado: %s',
    ['car.empty'] = 'El servidor no tiene coches configurados en el entry list.',
    ['car.free'] = '%s  (%d/%d libres)##car_%s',
    ['car.reload'] = 'RECARGAR LISTA',
    ['car.reconnect_note'] = 'Cambiar de coche te reconecta al servidor.',
    ['car.current'] = 'Coche actual: %s',
    ['car.count'] = 'Coches disponibles: %d',
    ['car.apply'] = 'APLICAR  (reconecta)',
    ['car.no_slots'] = 'Ese coche no tiene plazas libres ahora mismo.',
    ['car.list_error'] = 'Lista de coches: %s',
    ['car.invalid'] = 'No se ha podido cambiar de coche: seleccion no valida.',
    ['car.change_error'] = 'Cambio de coche',
    ['skin.title'] = 'Cambiar skin',
    ['skin.local_only'] = 'El cambio solo es visible para ti; no modifica el servidor.',
    ['skin.car'] = 'Coche: %s',
    ['skin.not_found'] = 'No se han encontrado carpetas de skins.',
    ['skin.check_path'] = 'Comprueba la ruta local del coche.',
    ['skin.reload'] = 'RECARGAR SKINS',
    ['skin.count'] = 'Skins locales: %d',
    ['skin.reload_list'] = 'RECARGAR LISTA',
    ['skin.apply'] = 'APLICAR SKIN',
    ['skin.invalid'] = 'No se ha podido aplicar: skin no valida.',
    ['skin.local_applied'] = 'Skin aplicada localmente (solo visible para ti): %s',
    ['skin.apply_error'] = 'Error al aplicar skin: %s',
    ['skin.folder_missing'] = 'No se encuentra la carpeta local de la skin.',
    ['skin.textures_missing'] = 'La carpeta no contiene texturas compatibles.',
    ['skin.car_missing'] = 'No se encontro el coche local.',
    ['skin.unsupported'] = 'Esta version de CSP no permite cambiar skins localmente.',
    ['skin.reset_unsupported'] = 'Esta version de CSP no permite restablecer la skin local.',
    ['track.current'] = 'Mapa actual',
    ['track.connection_error'] = 'Sin conexion con el servidor: %s',
    ['common.loading'] = 'Consultando...',
    ['track.changing'] = 'Cambiando de circuito',
    ['track.changing_preset'] = 'Cambiando de preset',
    ['change.track'] = 'Cambiando al circuito',
    ['change.preset'] = 'Cambiando al preset',
    ['change.generic'] = 'El servidor cambia a',
    ['change.countdown'] = 'El servidor se reinicia en %d s.',
    ['change.now'] = 'El servidor se está reiniciando...',
    ['change.track_hint'] = 'Si no se te reconecta automáticamente, vuelve a entrar al servidor.',
    ['change.preset_hint'] = 'Se te desconectará: vuelve a entrar desde Content Manager y elige coche.',
    ['track.restart'] = 'El servidor se reinicia en %d s. Vuelve a entrar al servidor.',
    ['track.vote_active'] = 'Votacion en curso',
    ['track.vote_counts'] = 'A favor: %d  |  En contra: %d  |  Necesarios: %d',
    ['track.proposer'] = 'Propone: %s',
    ['track.votes'] = 'A favor: %d de %d necesarios  |  Conectados: %d',
    ['track.time_left'] = 'Tiempo restante: %d s',
    ['track.action_error'] = 'No se pudo enviar la accion de votacion: %s',
    ['track.yes'] = 'A FAVOR',
    ['track.no'] = 'EN CONTRA',
    ['track.propose_title'] = 'Proponer cambio de mapa',
    ['track.cooldown'] = 'Podras iniciar otra votacion en %d s',
    ['track.loading_list'] = 'Cargando lista de mapas...',
    ['track.load_error'] = 'No se pudo cargar la lista de mapas.',
    ['track.filter_hint'] = 'Escribe arriba para filtrar mapas.',
    ['track.more_results'] = 'Hay mas resultados: afina el filtro.',
    ['track.no_results'] = 'Sin resultados.',
    ['track.default_layout'] = 'Por defecto',
    ['track.propose'] = 'PROPONER CAMBIO',
    ['track.already_current'] = 'Ya estas en ese mapa.',
    ['track.reload'] = 'Recargar lista',
    ['track.list_error'] = 'Lista de mapas: %s',
    ['layouts.title'] = 'Layouts de drift: %s',
    ['layouts.browser_hint'] = 'Estos layouts Lua son para DriftZonesEditor. El navegador controla dónde se guardan; activa «Preguntar dónde guardar cada archivo» para elegir carpeta.',
    ['layouts.browser_path'] = 'Ruta de destino de ejemplo: %s',
    ['layouts.track_unavailable'] = 'No se pudo determinar el circuito actual desde el servidor.',
    ['layouts.loading'] = 'Cargando layouts para este circuito...',
    ['layouts.load_error'] = 'No se pudieron cargar los layouts: %s',
    ['layouts.load_error_short'] = 'No se pudo cargar la lista de layouts.',
    ['layouts.empty'] = 'No hay layouts disponibles para este circuito.',
    ['layouts.download'] = 'ABRIR DESCARGA DEL LAYOUT',
    ['layouts.browser_opened'] = 'Se solicitó abrir %s en el navegador. Ruta de destino de ejemplo: %s',
    ['layouts.open_unsupported'] = 'Este contexto de script de CSP no puede abrir un navegador externo.',
    ['layouts.open_rejected'] = 'CSP rechazó la solicitud para abrir el navegador.',
    ['layouts.open_error'] = 'No se pudo abrir la descarga del layout: %s',
    ['layouts.reload'] = 'Recargar lista',
    ['teleport.title'] = 'Reaparicion / TP',
    ['teleport.save'] = 'Guardar punto actual',
    ['teleport.return'] = 'Volver al punto guardado',
    ['teleport.pits'] = 'Ir a pits',
    ['teleport.button_title'] = 'Boton de retorno',
    ['teleport.assign_hint'] = 'Asigna una tecla o boton para volver al punto guardado.',
    ['teleport.assigned'] = 'Asignado a: %s',
    ['teleport.unassigned'] = 'Sin asignar: pulsa el cuadro y luego la tecla/boton.',
    ['teleport.save_error'] = 'No se pudo guardar el punto',
    ['teleport.saved'] = 'Punto guardado',
    ['teleport.no_point'] = 'No hay punto guardado',
    ['teleport.action_error'] = 'Teleport',
    ['teleport.pits_error'] = 'Teleport a pits',
    ['admin.description'] = 'Acciones de administrador (requieren haber entrado con /admin).',
    ['admin.cancel'] = 'Cancelar votacion / cambio en curso',
    ['admin.reload'] = 'Recargar lista de circuitos',
    ['admin.send_error'] = 'No se pudo enviar: %s',
    ['admin.presets'] = 'Presets del servidor',
    ['admin.presets_description'] = 'Elige un preset para cambiar los coches del servidor y reiniciarlo.',
    ['admin.presets_loading'] = 'Cargando presets del servidor...',
    ['admin.presets_load_error'] = 'No se pudieron cargar los presets: %s',
    ['admin.presets_error'] = 'Lista de presets: %s',
    ['admin.presets_empty'] = 'No se encontraron presets en el servidor.',
    ['admin.preset_current'] = 'actual',
    ['admin.preset_apply'] = 'CAMBIAR PRESET Y REINICIAR',
    ['admin.preset_sent'] = 'Solicitud enviada. El servidor avisara del reinicio.',
    ['admin.preset_send_error'] = 'No se pudo solicitar el cambio de preset: %s',
    ['players.manage'] = 'GESTIONAR JUGADORES',
    ['players.title'] = 'Jugadores (%d)',
    ['players.you'] = 'tú',
    ['players.watch'] = 'Espectar',
    ['players.unwatch'] = 'Dejar de espectar',
    ['players.warn'] = 'Advertir',
    ['players.kick'] = 'Expulsar',
    ['players.ban'] = 'Banear permanentemente',
    ['players.confirm_title'] = 'Confirmar',
    ['players.confirm_kick'] = '¿Quieres expulsar a %s?',
    ['players.confirm_ban'] = '¿Quieres banear a %s?',
    ['players.confirm'] = 'CONFIRMAR',
    ['players.cancel'] = 'CANCELAR',
    ['players.reason_blocking'] = 'Bloquear pista',
    ['players.reason_behaviour'] = 'Comportamiento inadecuado',
    ['players.custom_hint'] = 'Escribe otro mensaje...',
    ['players.send'] = 'ENVIAR',
    ['players.gone'] = '%s ya no está en el servidor.',
    ['players.send_error'] = 'No se pudo enviar la acción: %s',
    ['players.warning_title'] = 'Advertencia de un administrador',
    ['players.warning_hint'] = 'Solo tú ves este mensaje.',
    ['settings.general'] = 'General',
    ['settings.appearance'] = 'Apariencia',
    ['tab.ghost'] = 'Fantasma',
    ['ghost.record_title'] = 'Grabar una vuelta',
    ['ghost.record_hint'] = 'Haz una vuelta limpia. La tecla de abajo también la inicia y la para con el menú cerrado.',
    ['ghost.start'] = 'GRABAR',
    ['ghost.stop'] = 'PARAR',
    ['ghost.confirm_title'] = '¿Guardar esta vuelta?',
    ['ghost.confirm_text'] = 'Vuelta grabada: %s (salida parada recortada a 1 s). Guárdala en el servidor o descártala.',
    ['ghost.confirm_save'] = 'GUARDAR',
    ['ghost.confirm_discard'] = 'DESCARTAR',
    ['ghost.pending'] = 'Vuelta grabada pendiente de confirmar: %s',
    ['ghost.cancel'] = 'CANCELAR',
    ['ghost.recording'] = 'Grabando: %s',
    ['ghost.button_title'] = 'Tecla de grabar / parar',
    ['ghost.button_hint'] = 'Asigna una tecla o botón para iniciar y parar una grabación sin abrir el menú.',
    ['ghost.active_title'] = 'Fantasma cargado',
    ['ghost.active'] = '%s · %s · %s',
    ['ghost.none'] = 'No hay fantasma cargado. Carga una vuelta guardada para correr contra ella.',
    ['ghost.unload'] = 'QUITAR FANTASMA',
    ['ghost.saved_title'] = 'Vueltas guardadas (este circuito)',
    ['ghost.empty'] = 'Todavía no hay vueltas guardadas en este circuito y layout.',
    ['ghost.loaded'] = 'cargado',
    ['ghost.load'] = 'CARGAR',
    ['ghost.delete'] = 'BORRAR',
    ['ghost.confirm_delete'] = 'CONFIRMAR BORRADO',
    ['ghost.reload'] = 'Recargar lista',
    ['ghost.list_error'] = 'Vueltas guardadas: %s',
    ['ghost.action_error'] = 'No se pudo enviar la acción del fantasma: %s',
    ['ghost.saved'] = 'Vuelta guardada (%s). Cárgala para correr contra ella.',
    ['ghost.hud_rec'] = 'REC %s',
    ['ghost.err.1'] = 'Los fantasmas son solo para administradores.',
    ['ghost.err.2'] = 'Conéctate con un coche antes de grabar.',
    ['ghost.err.3'] = 'Ya se está grabando una vuelta.',
    ['ghost.err.4'] = 'Esa vuelta es demasiado corta para guardarla.',
    ['ghost.err.5'] = 'No hay plaza libre de ese coche en el servidor. Libera una primero.',
    ['ghost.err.6'] = 'Esa vuelta ya no existe en este circuito.',
    ['ghost.err.7'] = 'No se está grabando nada.',
    ['ghost.err.8'] = 'No hay ninguna vuelta grabada pendiente de guardar.',
    ['settings.language'] = 'Idioma',
    ['settings.accent'] = 'Color de acento',
    ['settings.accent_hint'] = 'Botones activos, bordes y resaltados del menu.',
    ['settings.transparency'] = 'Transparencia del fondo',
    ['settings.opacity'] = 'Opacidad: %.2f',
    ['settings.position'] = 'Posicion en pantalla',
    ['settings.position_hint'] = '0% = pegado al borde izquierdo/superior, 100% = al derecho/inferior.',
    ['settings.toggle_key'] = 'Tecla para abrir/cerrar el menú',
    ['settings.toggle_key_change'] = 'CAMBIAR TECLA  [%s]',
    ['settings.toggle_key_prompt'] = 'Pulsa una letra, número o F1–F12 para asignarla.',
    ['settings.toggle_key_cancel'] = 'CANCELAR',
    ['settings.toggle_key_saved'] = 'Tecla del menú asignada: %s.',
    ['settings.close_gas'] = 'Cerrar el menu al acelerar',
    ['tab.spectate'] = 'Espectador',
    ['spectate.hint'] = 'Elige un piloto y pulsa VER para seguirlo con una cámara cenital tipo dron.',
    ['spectate.watching'] = 'Viendo a: %s',
    ['spectate.with'] = 'En plano con: %s',
    ['spectate.stop'] = 'DEJAR DE ESPECTAR',
    ['spectate.show_title'] = 'Telemetría',
    ['spectate.show_pedals'] = 'Pedales y freno de mano',
    ['spectate.show_wheel'] = 'Volante',
    ['spectate.camera_title'] = 'Cámara dron',
    ['spectate.height'] = 'Altura',
    ['spectate.pitch'] = 'Inclinación (90° = vertical)',
    ['spectate.players_title'] = 'Pilotos',
    ['spectate.empty'] = 'Ahora mismo no hay otros pilotos en el servidor.',
    ['spectate.live'] = 'viendo',
    ['spectate.start'] = 'VER',
    ['spectate.companion_auto'] = 'SEGUNDO COCHE: AUTO',
    ['spectate.companion_manual'] = 'SEGUNDO COCHE: FIJADO',
    ['spectate.pits_note'] = 'Al empezar a espectar tu coche va a pits. Segundo coche: en auto se elige el más cercano a menos de 60 m; selecciona un piloto y pulsa el botón para fijarlo.',
    ['spectate.not_available'] = 'Ese piloto ya no está disponible.',
    ['spectate.target_left'] = 'El piloto que estabas viendo se ha ido. Cámara devuelta.',
    ['spectate.camera_error'] = 'No se pudo controlar la cámara (%s). Se usa la de persecución.',
    ['spectate.camera_lost'] = 'Otro script ha tomado la cámara. Se deja de espectar.',
    ['spectate.hud_focus'] = 'Ver a este piloto',
    ['spectate.hud_gas'] = 'ACEL',
    ['spectate.hud_brake'] = 'FRENO',
    ['spectate.hud_clutch'] = 'EMBR',
    ['spectate.hud_handbrake'] = 'F.MANO',
    ['spectate.hud_gear'] = 'Marcha %s',
    ['spectate.hud_angle'] = 'Ángulo',
    ['spectate.ghost_waiting'] = 'Fantasma: esperando la siguiente pasada',
    ['spectate.ghost_note'] = 'Esta pasada no tiene freno, embrague ni freno de mano: solo se guardan en las grabadas con el menú y el plugin del servidor actualizados.',
    ['tab.competition'] = 'Competición',
    ['comp.action_error'] = 'No se pudo enviar la acción de la competición: %s',
    ['comp.none'] = 'Ahora mismo no hay ninguna competición de drift.',
    ['comp.create_hint'] = 'Abre una competición: todos los pilotos reciben una invitación. Tú serás el juez: inscripciones, puntos de clasificación, cuadro y salidas se llevan desde el panel de juez, que también funciona sobre la cámara de espectador.',
    ['comp.create'] = 'CREAR COMPETICIÓN',
    ['comp.status'] = 'Fase: %s  ·  Juez: %s',
    ['comp.phase_none'] = 'Sin competición',
    ['comp.phase_registration'] = 'Inscripción',
    ['comp.phase_qualifying'] = 'Clasificación',
    ['comp.phase_bracket'] = 'Batallas',
    ['comp.phase_finished'] = 'Terminada',
    ['comp.open_panel'] = 'ABRIR PANEL DE JUEZ',
    ['comp.hide_panel'] = 'OCULTAR PANEL DE JUEZ',
    ['comp.cancel'] = 'CANCELAR COMPETICIÓN',
    ['comp.confirm_cancel'] = 'PULSA OTRA VEZ PARA CANCELARLA',
    ['comp.key_title'] = 'Tecla del panel',
    ['comp.key_hint'] = 'Abre u oculta la ventana de la competición aunque el menú esté cerrado.',
    ['comp.join'] = 'UNIRME',
    ['comp.decline'] = 'NO, GRACIAS',
    ['comp.leave'] = 'SALIR DE LA COMPETICIÓN',
    ['comp.you_joined'] = 'Estás inscrito. Espera a que el juez empiece la clasificación.',
    ['comp.you_declined'] = 'Has rechazado la invitación. Puedes unirte mientras la inscripción siga abierta.',
    ['comp.your_rank'] = 'Tu puesto en la clasificación: %d  (mejor pasada %s)',
    ['comp.spectator'] = 'No participas en esta competición.',
    ['comp.judge_offline'] = 'El juez no está conectado.',
    ['comp.take_over'] = 'SER EL JUEZ',
    ['comp.open_view'] = 'VER CLASIFICACIÓN / CUADRO',
    ['comp.hide_view'] = 'OCULTAR CLASIFICACIÓN / CUADRO',
    ['comp.standings'] = 'Clasificación',
    ['comp.registered'] = 'Pilotos inscritos (%d)',
    ['comp.no_entrants'] = 'Todavía no hay pilotos.',
    ['comp.declined_list'] = 'Han rechazado: %s',
    ['comp.registration_hint'] = 'Cuando se hayan unido todos los que necesitas, empieza la clasificación: se cierran las inscripciones.',
    ['comp.start_qualifying'] = 'EMPEZAR CLASIFICACIÓN',
    ['comp.judge_title'] = 'Juez',
    ['comp.on_start'] = 'EN LA SALIDA',
    ['comp.go'] = 'SALIDA',
    ['comp.call'] = 'LLAMAR',
    ['comp.watch'] = 'Ver con la cámara de espectador',
    ['comp.remove'] = 'Quitar de la competición',
    ['comp.tie_up'] = 'Empate: subir a este piloto',
    ['comp.offline'] = '(desconectado)',
    ['comp.not_on_track'] = '%s no está en el servidor ahora mismo.',
    ['comp.col_driver'] = 'PILOTO',
    ['comp.col_run'] = 'PASADA %d',
    ['comp.col_best'] = 'MEJOR',
    ['comp.score_invalid'] = 'Los puntos van de 0 a 100 (con un decimal).',
    ['comp.close_title'] = 'Cerrar clasificación',
    ['comp.mode_top'] = 'TOP N',
    ['comp.mode_byes'] = 'BYES',
    ['comp.top_n'] = 'TOP %d',
    ['comp.top_hint'] = 'Los %d últimos de la clasificación quedan fuera.',
    ['comp.byes_hint'] = 'Byes: los %d mejores pasan directos a la segunda ronda.',
    ['comp.missing_scores'] = 'A %d pilotos les faltan puntos.',
    ['comp.tied_hint'] = 'Hay empates en las dos pasadas (resaltados): ordénalos con la flecha.',
    ['comp.close_qualifying'] = 'CERRAR CLASIFICACIÓN Y GENERAR EL TOP %d',
    ['comp.close_qualifying_none'] = 'CERRAR CLASIFICACIÓN',
    ['comp.round_top'] = 'Top %d',
    ['comp.round_quarter'] = 'Cuartos',
    ['comp.round_semi'] = 'Semifinales',
    ['comp.round_final'] = 'Final',
    ['comp.round_third'] = '3.er puesto',
    ['comp.bye'] = 'BYE',
    ['comp.omt_badge'] = 'OMT %d',
    ['comp.omt_count'] = 'One More Time x%d',
    ['comp.select_battle'] = 'Selecciona una batalla en el cuadro.',
    ['comp.battle_waiting'] = 'Esperando a las batallas anteriores.',
    ['comp.battle_won'] = 'Ganador: %s',
    ['comp.bye_pass'] = '%s pasa directo (bye).',
    ['comp.battle_order'] = 'Pasada 1: lidera %s, persigue %s. Pasada 2: al revés.',
    ['comp.third_first'] = 'Haz la batalla por el 3.er puesto antes de la final.',
    ['comp.wins'] = 'GANA %s',
    ['comp.omt'] = 'OMT',
    ['comp.close_competition'] = 'CERRAR COMPETICIÓN',
    ['comp.invite_title'] = 'Competición de drift',
    ['comp.invite_text'] = '%s ha abierto una competición de drift. ¿Quieres participar?',
    ['comp.lights_ready'] = 'PREPARADOS',
    ['comp.lights_go'] = '¡YA!',
    ['comp.podium_title'] = 'Podio',
    ['comp.n_qualifying'] = 'Empieza la clasificación',
    ['comp.n_called_you'] = 'TE LLAMAN A LA LÍNEA DE SALIDA',
    ['comp.n_called'] = '%s a la línea de salida',
    ['comp.n_score'] = '%s · pasada %d: %s puntos',
    ['comp.n_bracket'] = 'Clasificación cerrada: el cuadro está listo',
    ['comp.n_battle'] = 'Batalla: %s vs %s a la línea de salida',
    ['comp.n_battle_you_lead'] = 'TU BATALLA vs %s: A LA SALIDA (lideras la pasada 1)',
    ['comp.n_battle_you_chase'] = 'TU BATALLA vs %s: A LA SALIDA (persigues en la pasada 1)',
    ['comp.n_winner'] = '%s gana a %s',
    ['comp.n_omt'] = 'ONE MORE TIME: %s vs %s',
    ['comp.n_cancelled'] = 'La competición se ha cancelado',
    ['comp.n_judge'] = '%s es ahora el juez',
    ['comp.n_joined'] = '%s se ha unido a la competición',
    ['comp.n_left'] = '%s ha salido de la competición',
    ['comp.n_tie'] = 'Desempate del juez: %s por delante de %s',
    ['comp.judge_need_admin'] = 'Eres el juez, pero esta conexión no es administrador: escribe /admin <contraseña> en el chat para seguir juzgando.',
    ['comp.err.1'] = 'Solo los administradores pueden hacer eso.',
    ['comp.err.2'] = 'Solo el juez puede hacer eso.',
    ['comp.err.3'] = 'No es posible en esta fase de la competición.',
    ['comp.err.4'] = 'Ese piloto o batalla ya no existe.',
    ['comp.err.5'] = 'Valor no válido.',
    ['comp.err.6'] = 'Ya hay una competición en marcha.',
    ['comp.err.7'] = 'Esa batalla no está lista (o no hay nadie llamado a la salida).',
    ['comp.err.8'] = 'Haz la batalla por el 3.er puesto antes de la final.',
    ['comp.err.9'] = 'Todos los pilotos necesitan las dos pasadas puntuadas.',
    ['comp.err.10'] = 'Tamaño de cuadro no válido para el número de pilotos.',
    ['comp.err.11'] = 'El juez sigue conectado.',
    ['comp.err.12'] = 'La competición está llena.',
    ['comp.err.13'] = 'Hacen falta al menos 2 pilotos.',
    ['comp.err.14'] = 'El juez no puede ser piloto de la competición.',
  },
}

function M.get(key, ...)
  local language = core.state.settings.language
  local text = (strings[language] or strings.en)[key] or strings.en[key] or key
  if select('#', ...) > 0 then return string.format(text, ...) end
  return text
end

return M
end

-- ===== modulo: net (src/net.lua) =====
__modules['net'] = function()
-- Peticiones HTTP al API del servidor (AcsDriftServerPlugin: /mapvote/*, /cars/*).
-- Modulo compartido: cualquier feature consulta al servidor sin reimplementar
-- la URL base ni el parseo de JSON.
local CONFIG = import('config')

local M = {}

-- Llama a la primera funcion de CSP que exista y devuelva un valor util.
local function fromCsp(names, valid)
  for _, name in ipairs(names) do
    local fn = ac[name]
    if fn then
      local ok, v = pcall(fn)
      if ok and valid(v) then return v end
    end
  end
  return nil
end

-- URL del API del servidor al que esta conectado el jugador. Se obtiene siempre de
-- CSP (IP y puerto HTTP de la sesion actual), asi cada servidor clonado sirve sus
-- propios datos aunque compartan maquina/IP. CONFIG.server solo es el ultimo recurso.
-- Ojo: la funcion de CSP es ac.getServerPortHTTP (la misma que usa lua/mapvote.lua
-- del plugin). Antes se llamaba a ac.getServerHTTPPort, que no existe, y el menu
-- acababa siempre en el puerto 8081 del config, es decir, en el primer servidor.
function M.serverBaseUrl()
  local host = fromCsp({ 'getServerIP' }, function(v) return type(v) == 'string' and v ~= '' end)
    or CONFIG.server.host
  local port = fromCsp({ 'getServerPortHTTP', 'getServerHTTPPort' },
    function(v) return tonumber(v) and tonumber(v) > 0 end) or CONFIG.server.httpPort
  return string.format('http://%s:%d', host, tonumber(port))
end

function M.getJson(path, callback)
  local ok, err = pcall(function()
    web.get(M.serverBaseUrl() .. path, function(e, response)
      if e or not response or response.status ~= 200 then
        return callback(nil, tostring(e or (response and response.status) or 'sin respuesta'))
      end
      local parsedOk, data = pcall(JSON.parse, response.body)
      if parsedOk and type(data) == 'table' then callback(data) else callback(nil, 'JSON invalido') end
    end)
  end)
  if not ok then callback(nil, tostring(err)) end
end

return M
end

-- ===== modulo: ui/admin_confirm (src/ui/admin_confirm.lua) =====
__modules['ui/admin_confirm'] = function()
-- Ventana modal para confirmar una expulsion o un baneo. Cubre toda la pantalla, asi que mientras
-- esta abierta no se puede pulsar nada de lo que hay detras.
local players = import('features/players')
local T = import('ui/theme')
local I18N = import('i18n')
local C, sectionTitle, styledButton = T.C, T.sectionTitle, T.styledButton

local M = {}

local WIDTH, HEIGHT = 420, 170
local PAD = vec2(18, 12)
local BTN_H, GAP = 38, 10
local DIM = rgbm(0, 0, 0, 0.6)

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function dialog(c)
  local w, h = WIDTH - PAD.x * 2, HEIGHT - PAD.y * 2
  sectionTitle(I18N.get('players.confirm_title'), C.accentHi)
  ui.pushFont(ui.Font.Title)
  ui.textWrapped(I18N.get('players.confirm_' .. c.action, c.player.name))
  ui.popFont()

  local half = (w - GAP) / 2
  ui.setCursor(vec2(0, h - BTN_H))
  if styledButton(I18N.get('players.cancel') .. '##confirm_cancel', vec2(half, BTN_H), false) then
    players.cancel()
  end
  ui.setCursor(vec2(half + GAP, h - BTN_H))
  if styledButton(I18N.get('players.confirm') .. '##confirm_ok', vec2(half, BTN_H), true,
      not players.canConfirm()) then
    players.confirm()
  end
end

-- Llamar lo ultimo, despues de adminPlayers.draw(): tiene que quedar por encima de todo.
function M.draw()
  local c = players.pending()
  if not c then return end
  local sw, sh = screenSize()
  local box = vec2(math.floor((sw - WIDTH) / 2), math.floor((sh - HEIGHT) / 2))

  ui.pushStyleColor(ui.StyleColor.WindowBg, DIM)
  ui.pushStyleColor(ui.StyleColor.Border, rgbm(0, 0, 0, 0))
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0))
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 0)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/admin_confirm', vec2(0, 0), vec2(sw, sh), false, true, function()
    -- Fondo casi opaco aunque el menu sea transparente: es una decision importante.
    local bg = rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.95))
    ui.drawRectFilled(box, box + vec2(WIDTH, HEIGHT), bg, 12)
    ui.drawRect(box, box + vec2(WIDTH, HEIGHT), C.accentHi, 12)
    ui.setCursor(box + PAD)
    ui.childWindow('cp_admin_confirm', vec2(WIDTH - PAD.x * 2, HEIGHT - PAD.y * 2), false, function() dialog(c) end)
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(3)
end

return M
end

-- ===== modulo: ui/admin_players (src/ui/admin_players.lua) =====
__modules['ui/admin_players'] = function()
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
end

-- ===== modulo: ui/admin_warning (src/ui/admin_warning.lua) =====
__modules['ui/admin_warning'] = function()
-- Cuadro con la advertencia de un administrador. El servidor solo se la manda al piloto advertido,
-- asi que nadie mas la ve. Sale aunque el menu este cerrado.
local players = import('features/players')
local comp = import('features/competition')
local changeNotice = import('ui/change_notice')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle = T.C, T.smallText, T.sectionTitle

local M = {}

local WIDTH = 460
local TOP = 80
local height = 120 -- se ajusta al contenido (el texto libre puede ocupar varias lineas)

local function screenWidth()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then return info.windowSize.x end
  return 1920
end

-- Llamar despues de changeNotice.draw(): se coloca debajo de los avisos que ya haya arriba.
function M.draw()
  local text = players.warningText()
  if not text then return end

  local y = math.max(TOP, changeNotice.bottom + 10)
  if #comp.data.notices > 0 then
    y = math.max(y, 24 + #comp.data.notices * 46 + 10) -- avisos de la competicion (ui/comp_overlay)
  end
  local position = vec2(math.max(0, (screenWidth() - WIDTH) / 2), y)

  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/admin_warning', position, vec2(WIDTH, height), false, false, function()
    sectionTitle(I18N.get('players.warning_title'), C.accentHi)
    ui.pushFont(ui.Font.Title)
    ui.textWrapped(text)
    ui.popFont()
    smallText(I18N.get('players.warning_hint'))
    height = math.max(100, math.min(300, ui.getCursor().y + 10))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/change_notice (src/ui/change_notice.lua) =====
__modules['ui/change_notice'] = function()
-- Aviso para todos de que el servidor cambia de circuito o de preset (se ve aunque el menu este cerrado).
local mv = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle = T.C, T.smallText, T.sectionTitle

local M = {
  bottom = 0, -- borde inferior del cuadro en pantalla (0 = no se muestra)
}

local WIDTH = 460
local GRACE = 10 -- segundos que se mantiene tras la cuenta atras si el servidor ya no responde

local height = 150 -- se ajusta al contenido (los nombres largos ocupan varias lineas)

local function screenWidth()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then return info.windowSize.x end
  return 1920
end

function M.draw()
  M.bottom = 0
  local change = mv.data.change
  if not change then return end
  local left = change.endsAt - os.clock()
  if left < -GRACE then return end

  local kind = (change.kind == 'track' or change.kind == 'preset') and change.kind or nil
  -- centrado arriba, por debajo del indicador REC del fantasma
  local position = vec2(math.max(0, (screenWidth() - WIDTH) / 2), 80)

  M.bottom = position.y + height
  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/change_notice', position, vec2(WIDTH, height), false, false, function()
    sectionTitle(I18N.get('change.' .. (kind or 'generic')), C.accentHi)
    ui.pushFont(ui.Font.Title)
    ui.textWrapped(change.name)
    ui.popFont()
    smallText(left > 0 and I18N.get('change.countdown', math.ceil(left)) or I18N.get('change.now'), C.text)
    if kind then smallText(I18N.get('change.' .. kind .. '_hint')) end
    height = math.max(100, math.min(300, ui.getCursor().y + 10))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/comp_bracket (src/ui/comp_bracket.lua) =====
__modules['ui/comp_bracket'] = function()
-- Cuadro de eliminacion de la competicion: rondas en columnas (con scroll) y, para el juez,
-- las acciones de la batalla seleccionada (camara, llamar a la salida, salida, ganador, OMT).
-- Las posiciones se calculan en coordenadas del contenido de la ventana hija, que son las mismas
-- para ui.setCursor y para ui.draw* (asi el scroll mueve las tarjetas y las lineas a la vez).
local core = import('core')
local comp = import('features/competition')
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

-- Con estas medidas el Top 8 (3 columnas) cabe sin scroll horizontal en la ventana del juez.
local CARD_W, CARD_H = 160, 50
local COL_GAP, ROW_GAP = 26, 10
local HEAD_H = 24
local THIRD_GAP = 40
local LINE = rgbm(1, 1, 1, 0.18)
local SCROLL_FLAGS = (ui.WindowFlags and ui.WindowFlags.HorizontalScrollbar) or 0

function M.roundName(size, round, third)
  if third then return I18N.get('comp.round_third') end
  local left = math.floor(size / 2 ^ round)
  if left == 2 then return I18N.get('comp.round_final') end
  if left == 4 then return I18N.get('comp.round_semi') end
  if left == 8 then return I18N.get('comp.round_quarter') end
  return I18N.get('comp.round_top', left)
end

-- Pone en camara al primer piloto y fija al segundo como acompanante (si esta en pista).
function M.watch(a, b)
  local ia = comp.carIndex(a)
  if not ia then return core.notify(I18N.get('comp.not_on_track', comp.name(a))) end
  spectate.data.selected = ia
  spectate.data.manualCompanion = b and comp.carIndex(b) or nil
  spectate.start(ia)
end

-- Boton con el icono del ojo (como el HUD del espectador).
function M.eyeButton(id, size, disabled)
  local p = ui.getCursor()
  local pressed = styledButton('##eye_' .. id, size, false, disabled)
  if ui.itemHovered() then ui.setTooltip(I18N.get('comp.watch')) end
  local center = p + size / 2
  if not T.icon({ 'Eye' }, center, 16, disabled and C.dim or C.text) then
    ui.setCursor(center - vec2(4, 8))
    ui.textColored('o', C.text)
  end
  return pressed
end

local function cardCenter(round, slot)
  local unit = CARD_H + ROW_GAP
  return vec2(round * (CARD_W + COL_GAP), HEAD_H + (slot + 0.5) * 2 ^ round * unit)
end

local function drawRow(battle, id, y, x)
  local e = comp.entrant(id)
  local color = C.text
  if battle.winner ~= 0 then color = battle.winner == id and C.accentHi or C.dim end
  local seed, name
  if id == 0 then
    seed, name, color = '', battle.bye and I18N.get('comp.bye') or '—', C.dim
  else
    seed = e and e.seed > 0 and tostring(e.seed) or ''
    name = comp.name(id)
  end
  -- Marca de quien lidera la primera pasada (solo mientras no hay ganador).
  if battle.winner == 0 and id ~= 0 and battle.leader == id and battle.a ~= 0 and battle.b ~= 0 then
    ui.drawRectFilled(vec2(x + 2, y + 3), vec2(x + 5, y + 19), C.accentHi, 2)
  end
  ui.setCursor(vec2(x + 9, y + 3))
  ui.textColored(seed, C.dim)
  ui.pushClipRect(vec2(x + 32, y), vec2(x + CARD_W - 8, y + 22), true)
  ui.setCursor(vec2(x + 32, y + 3))
  ui.textColored(name, color)
  ui.popClipRect()
end

local function drawCard(battle, topLeft, judgeMode)
  local x, y = topLeft.x, topLeft.y
  ui.setCursor(topLeft)
  if styledButton('##battle_' .. battle.id, vec2(CARD_W, CARD_H), data.selectedBattle == battle.id) then
    data.selectedBattle = battle.id
  end
  local called = data.state.calledBattle == battle.id
  if called then
    ui.drawRect(topLeft, topLeft + vec2(CARD_W, CARD_H), C.accentHi, 9, nil, 2)
  end
  ui.drawLine(vec2(x + 6, y + CARD_H / 2), vec2(x + CARD_W - 6, y + CARD_H / 2), LINE, 1)
  drawRow(battle, battle.a, y + 2, x)
  drawRow(battle, battle.b, y + CARD_H / 2 + 1, x)
  if battle.omt > 0 then
    local label = I18N.get('comp.omt_badge', battle.omt)
    ui.setCursor(vec2(x + CARD_W - T.textWidth(label) - 8, y + CARD_H / 2 - 9))
    ui.textColored(label, C.accentHi)
  end
end

-- Cuadro completo en una ventana hija de alto 'height'.
function M.drawBracket(height, judgeMode)
  local b = data.state and data.state.bracket
  if not b then return end
  local rounds, size = b.rounds, b.size
  local unit = CARD_H + ROW_GAP
  local contentW = rounds * (CARD_W + COL_GAP) - COL_GAP + 4
  local contentH = HEAD_H + size / 2 * unit
  local finalCenter = cardCenter(rounds - 1, 0)
  local thirdTop = finalCenter.y + CARD_H / 2 + THIRD_GAP
  local third
  for _, battle in ipairs(b.battles) do
    if battle.third then third = battle end
  end
  if third then contentH = math.max(contentH, thirdTop + CARD_H + 6) end

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_bracket', vec2(-0.1, height), false, SCROLL_FLAGS, function()
    local origin = vec2(8, 6)
    for r = 0, rounds - 1 do
      ui.setCursor(origin + vec2(r * (CARD_W + COL_GAP), 0))
      ui.textColored(string.upper(M.roundName(size, r)), C.accentHi)
    end
    -- Lineas primero, para que queden debajo de las tarjetas.
    for _, battle in ipairs(b.battles) do
      if not battle.third and battle.round < rounds - 1 then
        local from = origin + cardCenter(battle.round, battle.slot) + vec2(CARD_W, 0)
        local to = origin + cardCenter(battle.round + 1, math.floor(battle.slot / 2))
        local midX = from.x + COL_GAP / 2
        local color = battle.winner ~= 0 and C.accent or LINE
        ui.drawLine(from, vec2(midX, from.y), color, 2)
        ui.drawLine(vec2(midX, from.y), vec2(midX, to.y), color, 2)
        ui.drawLine(vec2(midX, to.y), to, color, 2)
      end
    end
    for _, battle in ipairs(b.battles) do
      if not battle.third then
        drawCard(battle, origin + cardCenter(battle.round, battle.slot) - vec2(0, CARD_H / 2), judgeMode)
      end
    end
    if third then
      local x = origin.x + (rounds - 1) * (CARD_W + COL_GAP)
      ui.setCursor(vec2(x, origin.y + thirdTop - 20))
      ui.textColored(string.upper(M.roundName(size, 0, true)), C.accentHi)
      drawCard(third, vec2(x, origin.y + thirdTop), judgeMode)
    end
    -- Tamano del contenido para el scroll.
    ui.setCursor(origin + vec2(contentW, contentH))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

-- Panel bajo el cuadro con la batalla seleccionada.
function M.drawBattlePanel(judgeMode)
  local battle = comp.battle(data.selectedBattle)
  if not battle then
    smallText(I18N.get('comp.select_battle'))
    return
  end
  local size = data.state.bracket.size
  local a, b = battle.a, battle.b
  sectionTitle(M.roundName(size, battle.round, battle.third) .. '  ·  ' .. comp.name(a) .. '  vs  ' .. comp.name(b), C.accentHi)

  if battle.winner ~= 0 then
    smallText(battle.bye and I18N.get('comp.bye_pass', comp.name(battle.winner))
        or I18N.get('comp.battle_won', comp.name(battle.winner)), C.text)
    return
  end
  if a == 0 or b == 0 then
    smallText(I18N.get('comp.battle_waiting'))
    return
  end
  local chaser = battle.leader == a and b or a
  smallText(I18N.get('comp.battle_order', comp.name(battle.leader), comp.name(chaser)), C.text)
  if battle.omt > 0 then smallText(I18N.get('comp.omt_count', battle.omt), C.accentHi) end
  if not judgeMode then return end
  if battle.blocked then smallText(I18N.get('comp.third_first'), C.accentHi) end

  local called = data.state.calledBattle == battle.id
  local gap = 6
  ui.dummy(vec2(0, 2))
  local w = (ui.availableSpaceX() - 34 - gap * 2) / 2
  if M.eyeButton('battle_' .. battle.id, vec2(34, 32)) then M.watch(battle.leader, chaser) end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.call') .. '##battle_call', vec2(w, 32), called, battle.blocked or comp.busy()) then
    comp.callBattle(battle.id)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.go') .. '##battle_go', vec2(w, 32), true, not called or comp.busy()) then comp.go() end

  local w3 = (ui.availableSpaceX() - gap * 2) / 3
  if styledButton(I18N.get('comp.wins', comp.name(a)) .. '##win_a', vec2(w3, 34), false, battle.blocked or comp.busy()) then
    comp.winner(battle.id, 0)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.wins', comp.name(b)) .. '##win_b', vec2(w3, 34), false, battle.blocked or comp.busy()) then
    comp.winner(battle.id, 1)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.omt') .. '##omt', vec2(w3, 34), true, comp.busy()) then comp.omt(battle.id) end
end

return M
end

-- ===== modulo: ui/comp_judge (src/ui/comp_judge.lua) =====
__modules['ui/comp_judge'] = function()
-- Ventana flotante de la competicion. Para el juez es el panel de control (se ve aunque el menu
-- este cerrado, encima de la camara de espectador; por defecto a la izquierda y se puede arrastrar
-- por la cabecera); para el resto es una vista de solo lectura de la clasificacion o el cuadro.
-- Se abre desde la pestana Competicion o con la tecla configurable (features/competition).
local core = import('core')
local comp = import('features/competition')
local admin = import('features/admin')
local qualifying = import('ui/comp_qualifying')
local bracket = import('ui/comp_bracket')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

local WIDTH = 620
local MIN_H = 54
local PAD = vec2(14, 10)
local HEADER_H = 40      -- zona de arrastre (la cabecera, sin los botones de la derecha)
local BUTTONS_W = 2 * 30 + 6 + PAD.x

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones.
local stored = ac.storage({ posX = 24, posY = 90 }, 'clippingPoint.compJudge.')
local function validNumber(v, default)
  if type(v) ~= 'number' or v ~= v or v == math.huge or v == -math.huge then return default end
  return v
end
local pos = vec2(validNumber(stored.posX, 24), validNumber(stored.posY, 90))
local dragging = false

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

-- Arrastre por la cabecera (mismo patron que el menu principal, ver ui/menu.lua). La ventana
-- nunca se sale de la pantalla; se guarda la posicion al soltar.
local function updatePosition(height)
  local sw, sh = screenSize()
  local maxX, maxY = math.max(0, sw - WIDTH), math.max(0, sh - height)
  local mouse = ui.mousePos()
  local overHeader = mouse.x >= pos.x and mouse.x <= pos.x + WIDTH - BUTTONS_W
      and mouse.y >= pos.y and mouse.y <= pos.y + HEADER_H
  if not dragging and overHeader and ui.mouseClicked(ui.MouseButton.Left) then
    dragging = true
  end
  if dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ui.mouseDelta()
      pos.x, pos.y = pos.x + delta.x, pos.y + delta.y
    else
      dragging = false
      stored.posX, stored.posY = pos.x, pos.y
    end
  end
  pos.x = math.max(0, math.min(maxX, pos.x))
  pos.y = math.max(0, math.min(maxY, pos.y))
end

local PHASE_KEYS = {
  registration = 'comp.phase_registration',
  qualifying = 'comp.phase_qualifying',
  bracket = 'comp.phase_bracket',
  finished = 'comp.phase_finished',
}

local function header(judgeMode)
  local title = (judgeMode and I18N.get('comp.judge_title') or I18N.get('tab.competition'))
      .. '  ·  ' .. I18N.get(PHASE_KEYS[comp.phase()] or 'comp.phase_none')
  local y = ui.getCursor().y
  ui.setCursor(vec2(PAD.x, y + 6))
  ui.textColored(string.upper(title), C.accentHi)
  -- Minimizar y cerrar, arriba a la derecha.
  ui.setCursor(vec2(WIDTH - PAD.x - 2 * 30 - 6, y))
  if styledButton((data.judgeMin and '+' or '-') .. '##comp_min', vec2(30, 28), false) then
    data.judgeMin = not data.judgeMin
  end
  ui.sameLine(0, 6)
  if styledButton('x##comp_close', vec2(30, 28), false) then
    if judgeMode then data.judgeOpen = false else data.viewerOpen = false end
  end
  ui.setCursor(vec2(PAD.x, y + 34))
end

-- Barra fija del juez: quien esta llamado a la salida y el boton de SALIDA (semaforo para todos).
local function calledBar()
  local s = data.state
  local text
  if s.phase == 'qualifying' and s.calledEntrant ~= 0 then
    text = comp.name(s.calledEntrant)
  elseif s.phase == 'bracket' and s.calledBattle ~= 0 then
    local b = comp.battle(s.calledBattle)
    if b then
      local chaser = b.leader == b.a and b.b or b.a
      text = comp.name(b.leader) .. '  vs  ' .. comp.name(chaser)
    end
  end
  if not text then return end
  local w = ui.availableSpaceX()
  ui.pushStyleColor(ui.StyleColor.ChildBg, C.surface)
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_called', vec2(w, 46), false, function()
    ui.setCursor(vec2(10, 6))
    ui.pushFont(ui.Font.Small)
    ui.textColored(I18N.get('comp.on_start'), C.dim)
    ui.popFont()
    ui.setCursor(vec2(10, 22))
    ui.textColored(text, C.accentHi)
    local counting = data.lights and os.clock() < data.lights.goAt + 1
    ui.setCursor(vec2(w - 150, 7))
    if styledButton(I18N.get('comp.go') .. '##bar_go', vec2(140, 32), true, counting or comp.busy()) then comp.go() end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  ui.dummy(vec2(0, 4))
end

local function registration(judgeMode)
  local s = data.state
  local list = s.entrants or {}
  sectionTitle(I18N.get('comp.registered', #list), C.accentHi)
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_reg', vec2(-0.1, math.max(80, ui.availableSpaceY() - (judgeMode and 120 or 10))), false, function()
    if #list == 0 then
      ui.dummy(vec2(0, 6))
      ui.indent(8)
      smallText(I18N.get('comp.no_entrants'))
      ui.unindent(8)
    end
    for n, e in ipairs(list) do
      local y = (n - 1) * 32 + 4
      ui.setCursor(vec2(10, y + 7))
      ui.textColored(e.name, e.sessionId < 0 and C.dim or C.text)
      if judgeMode then
        ui.setCursor(vec2(ui.windowSize().x - 46, y + 2))
        if styledButton('x##reg_rm_' .. e.id, vec2(28, 26), false, comp.busy()) then comp.remove(e.id) end
        if ui.itemHovered() then ui.setTooltip(I18N.get('comp.remove')) end
      end
    end
    ui.setCursor(vec2(0, #list * 32 + 8))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  if not judgeMode then return end

  -- Quien ha rechazado (solo los que siguen conectados).
  local names = {}
  for _, sid in ipairs(s.declined or {}) do
    for i = 1, ac.getSim().carsCount - 1 do
      local car = ac.getCar(i)
      if car and car.isConnected and car.sessionID == sid then names[#names + 1] = ac.getDriverName(i) end
    end
  end
  if #names > 0 then smallText(I18N.get('comp.declined_list', table.concat(names, ', '))) end
  smallText(I18N.get('comp.registration_hint'))
  ui.dummy(vec2(0, 4))
  if styledButton(I18N.get('comp.start_qualifying') .. '##start_q', vec2(-0.1, 36), true, #list < 2 or comp.busy()) then
    comp.startQualifying()
  end
end

local function finished(judgeMode)
  local podium = data.state.bracket and data.state.bracket.podium or {}
  sectionTitle(I18N.get('comp.podium_title'), C.accentHi)
  for n = 1, 3 do
    if podium[n] and podium[n] ~= 0 then
      smallText(string.format('%d.  %s', n, comp.name(podium[n])), n == 1 and C.accentHi or C.text)
    end
  end
  ui.dummy(vec2(0, 4))
  bracket.drawBracket(math.max(120, ui.availableSpaceY() - (judgeMode and 50 or 6)), false)
  if judgeMode then
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('comp.close_competition') .. '##close_comp', vec2(-0.1, 34), true, comp.busy()) then comp.close() end
  end
end

local function body(judgeMode)
  local phase = comp.phase()
  if judgeMode and not admin.data.isAdmin then
    smallText(I18N.get('comp.judge_need_admin'), C.accentHi)
    ui.dummy(vec2(0, 4))
  end
  if judgeMode then calledBar() end
  if phase == 'registration' then
    registration(judgeMode)
  elseif phase == 'qualifying' then
    local reserve = judgeMode and 210 or 6
    qualifying.drawTable(math.max(120, ui.availableSpaceY() - reserve), judgeMode)
    if judgeMode then qualifying.drawClose() end
  elseif phase == 'bracket' then
    bracket.drawBracket(math.max(140, ui.availableSpaceY() - (judgeMode and 170 or 80)), judgeMode)
    ui.dummy(vec2(0, 4))
    bracket.drawBattlePanel(judgeMode)
  elseif phase == 'finished' then
    finished(judgeMode)
  end
end

function M.draw()
  core.state.typing = false -- lo vuelve a poner un campo de puntos activo (ui/comp_qualifying)
  local judgeMode = comp.isJudge()
  local show = (judgeMode and data.judgeOpen) or (not judgeMode and data.viewerOpen)
  if not show or not comp.exists() then
    dragging = false
    return
  end

  local _, sh = screenSize()
  local height = data.judgeMin and MIN_H or math.min(math.max(420, sh - 180), 780)
  updatePosition(height)
  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, PAD)
  ui.toolWindow('clippingpoint/comp_judge', pos, vec2(WIDTH, height), false, true, function()
    header(judgeMode)
    if not data.judgeMin then body(judgeMode) end
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/comp_overlay (src/ui/comp_overlay.lua) =====
__modules['ui/comp_overlay'] = function()
-- Ventanas de la competicion que ve cualquier jugador aunque el menu este cerrado:
-- invitacion (unirse / rechazar), avisos de las decisiones del juez, semaforo de salida y podio.
local comp = import('features/competition')
local mapvote = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

local LIGHT_OFF = rgbm(0.18, 0.05, 0.05, 1)
local LIGHT_RED = rgbm(1.00, 0.15, 0.12, 1)
local LIGHT_GO = rgbm(0.25, 0.95, 0.40, 1)
local MEDALS = {
  rgbm(1.00, 0.80, 0.20, 1), -- oro
  rgbm(0.80, 0.82, 0.86, 1), -- plata
  rgbm(0.80, 0.50, 0.25, 1), -- bronce
}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function window(id, pos, size, border, bg, fn)
  ui.pushStyleColor(ui.StyleColor.WindowBg, bg or C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, border or C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow(id, pos, size, false, true, fn)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

local function centeredText(text, width, y, color, size)
  if size and ui.dwriteTextAligned then
    ui.setCursor(vec2(0, y))
    ui.dwriteTextAligned(text, size, ui.Alignment.Center, ui.Alignment.Center, vec2(width, size * 1.4), false, color)
    return
  end
  ui.setCursor(vec2((width - T.textWidth(text)) / 2, y))
  ui.textColored(text, color)
end

-- ------------------------------------------------------------------ invitacion
local function drawInvite(sw)
  if not comp.showInvite() then return end
  local width, height, margin = 370, 150, 32
  -- Debajo de la votacion de circuito si hay una abierta (misma esquina).
  local status = mapvote.data.status
  local top = margin + ((status and status.active) and 200 or 0)
  window('clippingpoint/comp_invite', vec2(math.max(margin, sw - width - margin), top), vec2(width, height), nil, nil, function()
    sectionTitle(I18N.get('comp.invite_title'), C.accentHi)
    smallText(I18N.get('comp.invite_text', comp.judgeName()), C.text)
    ui.dummy(vec2(0, 6))
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('comp.join') .. '##invite_join', vec2(w, 34), true, comp.busy()) then comp.join() end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('comp.decline') .. '##invite_decline', vec2(w, 34), false, comp.busy()) then comp.decline() end
  end)
end

-- ------------------------------------------------------------------ avisos
local NOTICE_W, NOTICE_H, NOTICE_GAP = 480, 40, 6

local function drawNotices(sw)
  local list = data.notices
  if #list == 0 then return end
  local height = #list * (NOTICE_H + NOTICE_GAP) - NOTICE_GAP + 20
  local pos = vec2((sw - NOTICE_W) / 2, 24)
  ui.pushStyleColor(ui.StyleColor.WindowBg, rgbm(0, 0, 0, 0))
  ui.pushStyleColor(ui.StyleColor.Border, rgbm(0, 0, 0, 0))
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/comp_notices', pos, vec2(NOTICE_W, height), false, true, function()
    local now = os.clock()
    for n, item in ipairs(list) do
      local y = (n - 1) * (NOTICE_H + NOTICE_GAP)
      -- Entra y sale con un fundido corto.
      local left = item.time - (now - item.at)
      local fade = math.max(0, math.min(1, (now - item.at) / 0.2, left / 0.5))
      local bg = rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.85) * fade)
      local border = item.mine and C.accentHi or C.accent
      ui.drawRectFilled(vec2(0, y), vec2(NOTICE_W, y + NOTICE_H), bg, 10)
      ui.drawRect(vec2(0, y), vec2(NOTICE_W, y + NOTICE_H), rgbm(border.r, border.g, border.b, border.mult * fade), 10, nil, item.mine and 2 or 1)
      -- Barra de acento a la izquierda, como las secciones del menu.
      ui.drawRectFilled(vec2(0, y), vec2(5, y + NOTICE_H), rgbm(border.r, border.g, border.b, fade), 10)
      local color = item.mine and C.accentHi or C.text
      ui.pushClipRect(vec2(12, y), vec2(NOTICE_W - 10, y + NOTICE_H), true)
      ui.setCursor(vec2(16, y + (NOTICE_H - 18) / 2))
      ui.textColored(item.text, rgbm(color.r, color.g, color.b, fade))
      ui.popClipRect()
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(2)
end

-- ------------------------------------------------------------------ semaforo
-- 1 s de "preparados" con las luces apagadas, una luz roja por segundo y GO en verde.
local function drawLights(sw, sh)
  local l = data.lights
  if not l then return end
  local t = os.clock() - l.goAt -- negativo antes del GO
  if t < -4 then return end
  local width, height = 360, 150
  local pos = vec2((sw - width) / 2, sh * 0.22)
  local go = t >= 0
  window('clippingpoint/comp_lights', pos, vec2(width, height), go and LIGHT_GO or C.accent, nil, function()
    local title
    if go then
      title = I18N.get('comp.lights_go')
    elseif t < -3 then
      title = I18N.get('comp.lights_ready')
    else
      title = tostring(math.ceil(-t))
    end
    local r, gap = 22, 30
    local cy = 50
    local total = 3 * r * 2 + 2 * gap
    local x0 = (width - total) / 2 + r
    for n = 1, 3 do
      local on = go or t >= -3 + (n - 1)
      local color = go and LIGHT_GO or (on and LIGHT_RED or LIGHT_OFF)
      ui.drawCircleFilled(vec2(x0 + (n - 1) * (2 * r + gap), cy), r, color, 32)
    end
    centeredText(title, width, 92, go and LIGHT_GO or C.text, 30)
    local who = comp.name(l.a)
    if l.b ~= 0 then who = who .. '  ·  ' .. comp.name(l.b) end
    centeredText(who, width, 128, C.dim)
  end)
end

-- ------------------------------------------------------------------ podio
local function drawPodium(sw, sh)
  if not comp.podiumVisible() then return end
  local podium = data.state and data.state.bracket and data.state.bracket.podium or {}
  if #podium == 0 then return end
  local width, height = 420, 210
  window('clippingpoint/comp_podium', vec2((sw - width) / 2, sh * 0.18), vec2(width, height), C.accentHi, nil, function()
    centeredText(I18N.get('comp.podium_title'), width, 8, C.accentHi, 26)
    for n = 1, 3 do
      local id = podium[n]
      if id and id ~= 0 then
        local y = 56 + (n - 1) * 46
        ui.drawCircleFilled(vec2(60, y + 16), 15, MEDALS[n], 24)
        ui.setCursor(vec2(55, y + 7))
        ui.textColored(tostring(n), rgbm(0.1, 0.1, 0.1, 1))
        ui.setCursor(vec2(90, y + 4))
        ui.pushFont(ui.Font.Title)
        ui.textColored(comp.name(id), comp.isMe(id) and C.accentHi or C.text)
        ui.popFont()
      end
    end
  end)
end

function M.draw()
  local sw, sh = screenSize()
  drawInvite(sw)
  drawLights(sw, sh)
  drawPodium(sw, sh)
  drawNotices(sw)
end

return M
end

-- ===== modulo: ui/comp_qualifying (src/ui/comp_qualifying.lua) =====
__modules['ui/comp_qualifying'] = function()
-- Tabla de la clasificacion: posicion, piloto, las dos pasadas y la mejor. El juez ademas puede
-- escribir los puntos, desempatar (flecha), poner al piloto en camara, llamarlo a la salida,
-- quitarlo y cerrar la clasificacion eligiendo el cuadro.
local core = import('core')
local comp = import('features/competition')
local bracket = import('ui/comp_bracket')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

local ROW_H = 32
local GAP = 6
local INPUT_W = 60
local DECIMAL = (ui.InputTextFlags and ui.InputTextFlags.CharsDecimal) or 0

local function itemActive()
  local ok, v = pcall(ui.itemActive)
  return ok and v == true
end

-- Envia una pasada si el valor escrito es valido y distinto del que ya tiene el servidor.
-- Enter y salir del campo pueden enviar lo mismo dos veces antes de que llegue el estado: se ignora
-- el mismo valor repetido en 3 s.
local lastSent = {}
local function commit(e, run, text)
  local key = e.id .. '_' .. run
  local current = run == 1 and e.q1 or e.q2
  local v = comp.parseScore(text)
  if v == nil then
    return core.notify(I18N.get('comp.score_invalid'))
  end
  if v == false then v = -1 end
  if v == current then return end
  local last = lastSent[key]
  if last and last.v == v and os.clock() - last.at < 3 then return end
  lastSent[key] = { v = v, at = os.clock() }
  comp.score(e.id, run, v >= 0 and v or false)
end

local function scoreInput(e, run)
  local key = e.id .. '_' .. run
  local current = run == 1 and e.q1 or e.q2
  -- El campo se rellena con lo que dice el servidor solo cuando ese valor cambia (y no se esta
  -- editando): asi se puede escribir aunque CSP no diga si el campo esta activo.
  if data.synced[key] ~= current and data.activeInput ~= key then
    data.inputs[key] = current >= 0 and string.format('%.1f', current / 10) or ''
    data.synced[key] = current
  end
  ui.setNextItemWidth(INPUT_W)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surface)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 7)
  local text, _, enter = ui.inputText('##score_' .. key, data.inputs[key], DECIMAL)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  local active = itemActive()
  data.inputs[key] = text
  if active then
    -- Mientras se escribe, la tecla del menu no lo abre ni lo cierra (puede ser un numero).
    core.state.typing = true
    if enter then commit(e, run, text) end
    data.activeInput = key
  elseif data.activeInput == key then
    -- Al salir del campo (clic fuera o Tab) se envia lo escrito.
    data.activeInput = nil
    commit(e, run, text)
  end
end

local function cell(x, y, text, color)
  ui.setCursor(vec2(x, y + 7))
  ui.textColored(text, color or C.text)
end

-- Columnas (x) segun haya o no controles del juez.
local function columns(judgeMode, width)
  local c = { pos = 4, name = 34 }
  if judgeMode then
    c.nameW = math.max(90, width - 34 - (INPUT_W + GAP) * 2 - 50 - (26 + 34 + 78 + 26 + GAP * 4) - 18)
    c.q1 = c.name + c.nameW + GAP
    c.q2 = c.q1 + INPUT_W + GAP
    c.best = c.q2 + INPUT_W + GAP
    c.up = c.best + 50
    c.eye = c.up + 26 + GAP
    c.call = c.eye + 34 + GAP
    c.remove = c.call + 78 + GAP
  else
    c.nameW = math.max(90, width - 34 - 3 * 64 - 18)
    c.q1 = c.name + c.nameW + GAP
    c.q2 = c.q1 + 64
    c.best = c.q2 + 64
  end
  return c
end

function M.drawTable(height, judgeMode)
  local s = data.state
  local list = s and s.entrants or {}
  local width = ui.availableSpaceX()
  local c = columns(judgeMode, width)
  local qualifying = s and s.phase == 'qualifying'

  -- Cabecera
  local y0 = ui.getCursor().y
  local x0 = ui.getCursor().x
  ui.pushFont(ui.Font.Small)
  cell(x0 + c.pos, y0 - 6, '#', C.dim)
  cell(x0 + c.name, y0 - 6, I18N.get('comp.col_driver'), C.dim)
  cell(x0 + c.q1, y0 - 6, I18N.get('comp.col_run', 1), C.dim)
  cell(x0 + c.q2, y0 - 6, I18N.get('comp.col_run', 2), C.dim)
  cell(x0 + c.best, y0 - 6, I18N.get('comp.col_best'), C.dim)
  ui.popFont()
  ui.setCursor(vec2(x0, y0 + 20))

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_qualy', vec2(-0.1, height - 20), false, function()
    if #list == 0 then
      ui.dummy(vec2(0, 6))
      ui.indent(8)
      smallText(I18N.get('comp.no_entrants'))
      ui.unindent(8)
      return
    end
    for n, e in ipairs(list) do
      local y = (n - 1) * ROW_H + 4
      local mine = comp.isMe(e.id)
      local called = s.calledEntrant == e.id
      if called or mine then
        ui.drawRectFilled(vec2(0, y), vec2(width, y + ROW_H - 2), called and C.accent or C.surface, 7)
      end
      cell(c.pos, y, tostring(e.rank), C.dim)
      ui.pushClipRect(vec2(c.name, y), vec2(c.name + c.nameW, y + ROW_H), true)
      local nameColor = e.tied and C.accentHi or (e.sessionId < 0 and C.dim or C.text)
      cell(c.name, y, e.name .. (e.sessionId < 0 and ('  ' .. I18N.get('comp.offline')) or ''), nameColor)
      ui.popClipRect()
      if judgeMode and qualifying then
        ui.setCursor(vec2(c.q1, y + 2))
        scoreInput(e, 1)
        ui.setCursor(vec2(c.q2, y + 2))
        scoreInput(e, 2)
      else
        cell(c.q1, y, comp.formatScore(e.q1))
        cell(c.q2, y, comp.formatScore(e.q2))
      end
      cell(c.best, y, comp.formatScore(e.best), C.accentHi)

      if judgeMode and qualifying then
        if e.canMoveUp then
          ui.setCursor(vec2(c.up, y + 2))
          if styledButton('^##up_' .. e.id, vec2(26, ROW_H - 6), true, comp.busy()) then comp.tieUp(e.id) end
          if ui.itemHovered() then ui.setTooltip(I18N.get('comp.tie_up')) end
        end
        ui.setCursor(vec2(c.eye, y + 2))
        if bracket.eyeButton('q_' .. e.id, vec2(34, ROW_H - 6), e.sessionId < 0) then bracket.watch(e.id) end
        ui.setCursor(vec2(c.call, y + 2))
        if styledButton(I18N.get('comp.call') .. '##call_' .. e.id, vec2(78, ROW_H - 6), called, comp.busy()) then
          comp.call(e.id)
        end
        ui.setCursor(vec2(c.remove, y + 2))
        if styledButton('x##rm_' .. e.id, vec2(26, ROW_H - 6), false, comp.busy()) then comp.remove(e.id) end
        if ui.itemHovered() then ui.setTooltip(I18N.get('comp.remove')) end
      end
    end
    ui.setCursor(vec2(0, #list * ROW_H + 8))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

-- ------------------------------------------------------------------ cerrar clasificacion
local function nextPow2(n)
  local p = 1
  while p < n do p = p * 2 end
  return p
end

local function sizesFor(count, byes)
  if byes then
    local size = nextPow2(count)
    return size <= 32 and { size } or {}
  end
  local out = {}
  for _, size in ipairs({ 2, 4, 8, 16, 32 }) do
    if size <= count then out[#out + 1] = size end
  end
  return out
end

function M.drawClose()
  local s = data.state
  local list = s.entrants or {}
  local missing, tied = 0, false
  for _, e in ipairs(list) do
    if e.q1 < 0 or e.q2 < 0 then missing = missing + 1 end
    if e.tied then tied = true end
  end

  sectionTitle(I18N.get('comp.close_title'), C.accentHi)
  local w = (ui.availableSpaceX() - GAP) / 2
  if styledButton(I18N.get('comp.mode_top') .. '##mode_top', vec2(w, 28), not data.bracketByes) then
    data.bracketByes, data.bracketSize = false, nil
  end
  ui.sameLine(0, GAP)
  if styledButton(I18N.get('comp.mode_byes') .. '##mode_byes', vec2(w, 28), data.bracketByes) then
    data.bracketByes, data.bracketSize = true, nil
  end

  local sizes = sizesFor(#list, data.bracketByes)
  local valid = false
  for _, size in ipairs(sizes) do
    if size == data.bracketSize then valid = true end
  end
  if not valid then data.bracketSize = sizes[#sizes] end -- por defecto el mayor posible

  if #sizes > 0 then
    local bw = math.min(80, (ui.availableSpaceX() - GAP * (#sizes - 1)) / #sizes)
    for n, size in ipairs(sizes) do
      if n > 1 then ui.sameLine(0, GAP) end
      if styledButton(I18N.get('comp.top_n', size) .. '##size_' .. size, vec2(bw, 26), data.bracketSize == size) then
        data.bracketSize = size
      end
    end
  end
  if data.bracketByes and data.bracketSize then
    local byes = data.bracketSize - #list
    smallText(I18N.get('comp.byes_hint', byes))
  elseif data.bracketSize and data.bracketSize < #list then
    smallText(I18N.get('comp.top_hint', #list - data.bracketSize))
  end
  if missing > 0 then smallText(I18N.get('comp.missing_scores', missing), C.accentHi) end
  if tied then smallText(I18N.get('comp.tied_hint'), C.accentHi) end

  ui.dummy(vec2(0, 2))
  local label = data.bracketSize and I18N.get('comp.close_qualifying', data.bracketSize) or I18N.get('comp.close_qualifying_none')
  if styledButton(label .. '##close_q', vec2(-0.1, 34), true, missing > 0 or not data.bracketSize or comp.busy()) then
    comp.closeQualifying(data.bracketSize, data.bracketByes)
  end
end

return M
end

-- ===== modulo: ui/ghost_confirm (src/ui/ghost_confirm.lua) =====
__modules['ui/ghost_confirm'] = function()
-- Ventana para confirmar una grabacion recien terminada: guardarla en el servidor o descartarla.
-- Se ve aunque el menu este cerrado (la grabacion se puede parar con la tecla).
local ghost = import('features/ghost')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

function M.draw()
  local pending = ghost.data.pending
  if not pending then return end

  local screenWidth, screenHeight = screenSize()
  local width, height = 360, 150
  local position = vec2(math.max(0, (screenWidth - width) / 2), math.max(0, (screenHeight - height) / 2))

  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/ghost_confirm', position, vec2(width, height), false, true, function()
    sectionTitle(I18N.get('ghost.confirm_title'), C.accentHi)
    smallText(I18N.get('ghost.confirm_text', ghost.formatTime(pending.seconds)), C.text)
    ui.dummy(vec2(0, 6))

    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('ghost.confirm_save') .. '##ghost_confirm_save', vec2(w, 36), true) then
      ghost.savePending()
    end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('ghost.confirm_discard') .. '##ghost_confirm_discard', vec2(w, 36), false) then
      ghost.discardPending()
    end
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/ghost_hud (src/ui/ghost_hud.lua) =====
__modules['ui/ghost_hud'] = function()
-- Indicador "REC mm:ss" mientras se graba una pasada (se ve aunque el menu este cerrado).
local ghost = import('features/ghost')
local T = import('ui/theme')
local I18N = import('i18n')
local C = T.C

local M = {}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

function M.draw()
  if not ghost.data.recording then return end

  local screenWidth = screenSize()
  local width, height = 180, 44
  -- centrado arriba, donde no estorba al cuentakilometros
  local position = vec2(math.max(0, (screenWidth - width) / 2), 16)

  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, rgbm(1, 0.25, 0.25, 0.9))
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(12, 8))
  ui.toolWindow('clippingpoint/ghost_rec', position, vec2(width, height), false, true, function()
    ui.pushStyleColor(ui.StyleColor.Text, rgbm(1, 0.35, 0.35, 1))
    ui.pushFont(ui.Font.Title)
    ui.text(I18N.get('ghost.hud_rec', ghost.formatTime(ghost.recSeconds())))
    ui.popFont()
    ui.popStyleColor(1)
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/menu (src/ui/menu.lua) =====
__modules['ui/menu'] = function()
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
end

-- ===== modulo: ui/spectate_hud (src/ui/spectate_hud.lua) =====
__modules['ui/spectate_hud'] = function()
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
end

-- ===== modulo: ui/tabs/admin (src/ui/tabs/admin.lua) =====
__modules['ui/tabs/admin'] = function()
-- Pestana: Admin (solo visible si esta conexion entro con /admin <contraseña>).
-- Incluye acciones de chat y cambio directo de preset validado por el servidor.
local T = import('ui/theme')
local I18N = import('i18n')
local admin = import('features/admin')
local C, sectionTitle, styledButton, smallText = T.C, T.sectionTitle, T.styledButton, T.smallText

-- [VERIFICAR] nombre de la funcion de CSP para enviar un mensaje de chat local (se asume ac.sendChatMessage).
local function sendChat(cmd)
  local ok = pcall(ac.sendChatMessage, cmd)
  if not ok then ac.log(I18N.get('admin.send_error', cmd)) end
end

return function()
  local data = admin.data
  sectionTitle(I18N.get('tab.admin'), C.accentHi)
  -- Antes del aviso de conexion: un fallo al cargar los presets no debe ocultar este boton.
  if data.isAdmin then
    if styledButton(I18N.get('players.manage'), vec2(-0.1, 36), data.playersOpen) then
      data.playersOpen = not data.playersOpen
    end
    ui.dummy(vec2(0, 4))
  end
  if data.pluginConnection == 'unavailable' or data.presetsState == 'error' then
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 32), true) then admin.retry() end
    return
  end

  smallText(I18N.get('admin.description'))
  ui.dummy(vec2(0, 8))

  if styledButton(I18N.get('admin.cancel'), vec2(-0.1, 32)) then
    sendChat('/mapcancel')
  end
  if styledButton(I18N.get('admin.reload'), vec2(-0.1, 32)) then
    sendChat('/mapreload')
  end

  sectionTitle(I18N.get('admin.presets'), C.accentHi)
  smallText(I18N.get('admin.presets_description'))
  ui.dummy(vec2(0, 4))

  if data.presetsState == 'loading' then
    smallText(I18N.get('admin.presets_loading'))
  elseif data.presetsState == 'error' then
    smallText(I18N.get('admin.presets_load_error', data.presetsError or ''))
    if styledButton(I18N.get('common.retry'), vec2(-0.1, 30), true) then admin.loadPresets() end
  elseif #data.presets == 0 then
    smallText(I18N.get('admin.presets_empty'))
  else
    ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
    ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
    ui.childWindow('cp_admin_presets', vec2(-0.1, 190), false, function()
      for _, preset in ipairs(data.presets) do
        local label = preset.name
        if preset.current then
          label = label .. ' (' .. I18N.get('admin.preset_current') .. ')'
        end
        if styledButton(label .. '##preset_' .. preset.id, vec2(-0.1, 30),
            data.selectedPreset == preset.id, preset.current) then
          data.selectedPreset = preset.id
        end
      end
    end)
    ui.popStyleVar(1)
    ui.popStyleColor(1)

    ui.dummy(vec2(0, 6))
    if styledButton(I18N.get('admin.preset_apply'), vec2(-0.1, 36), true,
        data.selectedPreset == nil) then
      admin.changePreset(data.selectedPreset)
    end
  end
end
end

-- ===== modulo: ui/tabs/car (src/ui/tabs/car.lua) =====
__modules['ui/tabs/car'] = function()
-- Pestana: cambio de coche (lista de plazas libres leida del servidor).
-- Misma estructura que la de skins: textos, recargar, lista con imagen y aplicar.
local core = import('core')
local carFeat = import('features/car')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local cars = carFeat.data

return function()
  local state = core.state

  sectionTitle(I18N.get('car.title'), C.accentHi)
  smallText(I18N.get('car.reconnect_note'))
  smallText(I18N.get('car.current', tostring(ac.getCarID(0))), C.text)
  ui.dummy(vec2(0, 4))

  -- Sin lista: aviso y boton de recarga (como "sin skins")
  if cars.status == 'error' then
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 8))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 34), true) then carFeat.refresh() end
    return
  elseif cars.status == 'loading' and #cars.list == 0 then
    smallText(I18N.get('car.loading'))
    return
  elseif #cars.list == 0 then
    smallText(I18N.get('car.empty'))
    ui.dummy(vec2(0, 8))
    if styledButton(I18N.get('car.reload'), vec2(-0.1, 34), true) then carFeat.refresh() end
    return
  end

  -- Si la seleccion previa ya no existe en la lista (cambio de preset, etc.), se olvida.
  local selected
  for _, c in ipairs(cars.list) do
    if c.id == state.carID then selected = c break end
  end
  if not selected then state.carID = nil end

  smallText(I18N.get('car.count', #cars.list))
  ui.dummy(vec2(0, 4))

  if styledButton(I18N.get('car.reload'), vec2(-0.1, 28), false) then
    carFeat.refresh()
  end

  ui.dummy(vec2(0, 6))

  -- Lista con scroll para que no desborde la ventana si hay muchos coches
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(120, ui.availableSpaceY() - 62)
  ui.childWindow('cp_car_list', vec2(-0.1, listHeight), false, function()
    for _, c in ipairs(cars.list) do
      local buttonPos = ui.getCursor()
      local label = '          ' .. I18N.get('car.free', c.name, c.free, c.total, c.id)
      if styledButton(label, vec2(-0.1, 48), state.carID == c.id) then
        state.carID = c.id
      end
      local preview, isBadge = carFeat.preview(c.id)
      local previewMin = buttonPos + vec2(4, 1)
      local previewMax = buttonPos + vec2(72, 47)
      if isBadge then
        -- El badge es un logo: entero y con margen.
        ui.drawImage(preview, previewMin + vec2(14, 4), previewMax - vec2(14, 4),
            rgbm.colors.white, vec2(0, 0), vec2(1, 1), ui.ImageFit.Fit)
      else
        ui.drawImage(preview or 'color::30303A', previewMin, previewMax,
            rgbm.colors.white, vec2(0.18, 0.18), vec2(0.82, 0.82), ui.ImageFit.Fit)
      end
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 8))

  -- Sin plazas: el aviso va en el propio boton (desactivado) para no anadir lineas
  -- debajo que hagan aparecer scroll en la pestana.
  local noSlots = selected ~= nil and selected.free <= 0
  local canApply = selected ~= nil and not noSlots
  local applyLabel = noSlots and I18N.get('car.no_slots') or I18N.get('car.apply')
  if styledButton(applyLabel .. '##car_apply', vec2(-0.1, 38), true, not canApply) then
    carFeat.changeCar(state.carID)
  end
end
end

-- ===== modulo: ui/tabs/competition (src/ui/tabs/competition.lua) =====
__modules['ui/tabs/competition'] = function()
-- Pestana: competicion de drift. Los administradores la crean (y pasan a ser el juez); el resto se
-- une o la rechaza y sigue la clasificacion y el cuadro. El control del juez esta en la ventana
-- flotante (ui/comp_judge), que se ve tambien con el menu cerrado y sobre la camara de espectador.
local comp = import('features/competition')
local admin = import('features/admin')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local data = comp.data

local PHASE_KEYS = {
  registration = 'comp.phase_registration',
  qualifying = 'comp.phase_qualifying',
  bracket = 'comp.phase_bracket',
  finished = 'comp.phase_finished',
}

local function keySection()
  sectionTitle(I18N.get('comp.key_title'), C.accentHi)
  smallText(I18N.get('comp.key_hint'))
  ui.dummy(vec2(0, 4))
  data.judgeButton:control(vec2(ui.availableSpaceX(), 30))
  ui.dummy(vec2(0, 2))
  if data.judgeButton:configured() then
    smallText(I18N.get('teleport.assigned', tostring(data.judgeButton:boundTo())), C.accentHi)
  else
    smallText(I18N.get('teleport.unassigned'))
  end
end

local function judgeControls()
  if not admin.data.isAdmin then
    smallText(I18N.get('comp.judge_need_admin'), C.accentHi)
    ui.dummy(vec2(0, 4))
  end
  local open = data.judgeOpen and not data.judgeMin
  if styledButton((open and I18N.get('comp.hide_panel') or I18N.get('comp.open_panel')) .. '##judge_panel',
      vec2(-0.1, 36), true) then
    data.judgeOpen, data.judgeMin = not open, false
  end
  ui.dummy(vec2(0, 2))
  if comp.phase() ~= 'finished' then
    local label = data.confirmCancel and I18N.get('comp.confirm_cancel') or I18N.get('comp.cancel')
    if styledButton(label .. '##comp_cancel', vec2(-0.1, 30), data.confirmCancel, comp.busy()) then comp.cancel() end
  end
end

local function playerControls()
  local phase = comp.phase()
  local me = comp.myEntrant()
  if phase == 'registration' then
    if me then
      smallText(I18N.get('comp.you_joined'), C.accentHi)
      ui.dummy(vec2(0, 2))
      if styledButton(I18N.get('comp.leave') .. '##comp_leave', vec2(-0.1, 32), false, comp.busy()) then comp.decline() end
    else
      if comp.declinedByMe() then smallText(I18N.get('comp.you_declined')) end
      ui.dummy(vec2(0, 2))
      if styledButton(I18N.get('comp.join') .. '##comp_join', vec2(-0.1, 36), true, comp.busy()) then comp.join() end
    end
  elseif me then
    smallText(I18N.get('comp.your_rank', me.rank, comp.formatScore(me.best)), C.accentHi)
  elseif phase ~= 'finished' then
    smallText(I18N.get('comp.spectator'))
  end

  -- Admin sin juez conectado: puede quedarse con la competicion para que no se pierda.
  if admin.data.isAdmin and not comp.judgeOnline() and not me and phase ~= 'finished' then
    ui.dummy(vec2(0, 4))
    smallText(I18N.get('comp.judge_offline'), C.accentHi)
    if styledButton(I18N.get('comp.take_over') .. '##comp_take', vec2(-0.1, 32), true, comp.busy()) then comp.takeOver() end
  end

  if phase ~= 'registration' then
    ui.dummy(vec2(0, 4))
    local label = data.viewerOpen and I18N.get('comp.hide_view') or I18N.get('comp.open_view')
    if styledButton(label .. '##comp_view', vec2(-0.1, 32), false) then data.viewerOpen = not data.viewerOpen end
  end
end

-- Lista compacta de la clasificacion (o de los inscritos) dentro de la pestana.
local function standings()
  local s = data.state
  local list = s.entrants or {}
  sectionTitle(s.phase == 'registration' and I18N.get('comp.registered', #list) or I18N.get('comp.standings'), C.accentHi)
  if #list == 0 then
    smallText(I18N.get('comp.no_entrants'))
    return
  end
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_tab_list', vec2(-0.1, math.max(64, ui.availableSpaceY() - 8)), false, function()
    local width = ui.availableSpaceX()
    for n, e in ipairs(list) do
      local y = (n - 1) * 26 + 4
      if comp.isMe(e.id) then ui.drawRectFilled(vec2(0, y), vec2(width, y + 24), C.surface, 6) end
      ui.setCursor(vec2(8, y + 4))
      if s.phase == 'registration' then
        ui.textColored(e.name, C.text)
      else
        ui.textColored(string.format('%2d.  %s', e.rank, e.name), C.text)
        local scores = string.format('%s  /  %s', comp.formatScore(e.q1), comp.formatScore(e.q2))
        ui.setCursor(vec2(width - T.textWidth(scores) - 10, y + 4))
        ui.textColored(scores, C.dim)
      end
    end
    ui.setCursor(vec2(0, #list * 26 + 8))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

return function()
  sectionTitle(I18N.get('tab.competition'), C.accentHi)

  if data.stateError and not data.state then
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 32), true) then comp.retry() end
    return
  end
  if not data.state then
    smallText(I18N.get('common.loading'))
    return
  end

  if not comp.exists() then
    smallText(I18N.get('comp.none'))
    if admin.data.isAdmin then
      ui.dummy(vec2(0, 4))
      smallText(I18N.get('comp.create_hint'))
      ui.dummy(vec2(0, 4))
      if styledButton(I18N.get('comp.create') .. '##comp_create', vec2(-0.1, 38), true, comp.busy()) then comp.create() end
      keySection()
    end
    return
  end

  smallText(I18N.get('comp.status', I18N.get(PHASE_KEYS[comp.phase()] or 'comp.phase_none'), comp.judgeName()), C.text)
  ui.dummy(vec2(0, 4))
  if comp.isJudge() then
    judgeControls()
    keySection()
  else
    playerControls()
  end
  standings()
end
end

-- ===== modulo: ui/tabs/ghost (src/ui/tabs/ghost.lua) =====
__modules['ui/tabs/ghost'] = function()
-- Pestana: fantasma (grabar una pasada, cargarla o quitarla y gestionar las guardadas).
local ghost = import('features/ghost')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local data = ghost.data

return function()
  sectionTitle(I18N.get('tab.ghost'), C.accentHi)

  if data.statusError or data.listState == 'error' then
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 32), true) then ghost.retry() end
    return
  end

  -- Grabacion
  sectionTitle(I18N.get('ghost.record_title'), C.accentHi)
  if data.pending then
    -- Misma decision que la ventana de confirmacion (por si la cierra otro admin o se perdio el aviso)
    smallText(I18N.get('ghost.pending', ghost.formatTime(data.pending.seconds)), C.accentHi)
    ui.dummy(vec2(0, 4))
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('ghost.confirm_save') .. '##tab_save', vec2(w, 36), true) then ghost.savePending() end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('ghost.confirm_discard') .. '##tab_discard', vec2(w, 36), false) then ghost.discardPending() end
  elseif data.recording then
    smallText(I18N.get('ghost.recording', ghost.formatTime(ghost.recSeconds())), C.accentHi)
    ui.dummy(vec2(0, 4))
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('ghost.stop'), vec2(w, 36), true) then ghost.stopRecording() end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('ghost.cancel'), vec2(w, 36), false) then ghost.cancelRecording() end
  else
    smallText(I18N.get('ghost.record_hint'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('ghost.start'), vec2(-0.1, 36), true) then ghost.startRecording() end
  end

  -- Tecla para grabar/parar con el menu cerrado
  sectionTitle(I18N.get('ghost.button_title'), C.accentHi)
  smallText(I18N.get('ghost.button_hint'))
  ui.dummy(vec2(0, 4))
  data.recButton:control(vec2(ui.availableSpaceX(), 30))
  ui.dummy(vec2(0, 2))
  if data.recButton:configured() then
    smallText(I18N.get('teleport.assigned', tostring(data.recButton:boundTo())), C.accentHi)
  else
    smallText(I18N.get('teleport.unassigned'))
  end

  -- Pasada cargada
  sectionTitle(I18N.get('ghost.active_title'), C.accentHi)
  local active = data.status and data.status.ghost
  if active then
    smallText(I18N.get('ghost.active', active.author, active.car, ghost.durationText(active.durationMs)))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('ghost.unload'), vec2(-0.1, 32), false) then ghost.unload() end
  else
    smallText(I18N.get('ghost.none'))
  end

  -- Pasadas guardadas en este circuito
  sectionTitle(I18N.get('ghost.saved_title'), C.accentHi)
  if data.listState == 'loading' and #data.list == 0 then
    smallText(I18N.get('common.loading'))
  elseif #data.list == 0 then
    smallText(I18N.get('ghost.empty'))
  else
    local loadedId = active and active.id or nil
    ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
    ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
    -- Ocupa el hueco que queda (como skins/coches), reservando sitio para los botones
    -- de cargar/borrar y recargar de debajo, asi la pestana no necesita scroll general.
    local listHeight = math.max(64, ui.availableSpaceY() - 100)
    ui.childWindow('cp_ghost_list', vec2(-0.1, listHeight), false, function()
      for _, g in ipairs(data.list) do
        local label = string.format('%s  ·  %s  ·  %s', g.author, g.car, ghost.durationText(g.durationMs))
        if g.id == loadedId then label = label .. '  (' .. I18N.get('ghost.loaded') .. ')' end
        if styledButton(label .. '##ghost_' .. g.id, vec2(-0.1, 30), data.selected == g.id) then
          data.selected = g.id
          data.confirmDelete = nil
        end
      end
    end)
    ui.popStyleVar(1)
    ui.popStyleColor(1)

    local selected
    for _, g in ipairs(data.list) do
      if g.id == data.selected then selected = g end
    end

    ui.dummy(vec2(0, 6))
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('ghost.load'), vec2(w, 34), true,
        selected == nil or selected.id == loadedId) then
      ghost.load(selected.id)
    end
    ui.sameLine(0, 6)
    local confirming = selected ~= nil and data.confirmDelete == selected.id
    local deleteLabel = confirming and I18N.get('ghost.confirm_delete') or I18N.get('ghost.delete')
    if styledButton(deleteLabel .. '##ghost_delete', vec2(w, 34), confirming, selected == nil) then
      ghost.delete(selected.id)
    end
  end

  ui.dummy(vec2(0, 6))
  if styledButton(I18N.get('ghost.reload'), vec2(-0.1, 26), false) then ghost.refreshList() end
end
end

-- ===== modulo: ui/tabs/layouts (src/ui/tabs/layouts.lua) =====
__modules['ui/tabs/layouts'] = function()
-- Pestana: layouts de DriftZonesEditor publicados por el servidor.
local layoutsFeature = import('features/layouts')
local mapvote = import('features/mapvote')
local core = import('core')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton
local state = layoutsFeature.data

return function()
  local current = mapvote.data.status and mapvote.data.status.current
  if current then
    sectionTitle(I18N.get('layouts.title', current.name or current.track), C.accentHi)
  else
    sectionTitle(I18N.get('tab.layouts'), C.accentHi)
    smallText(I18N.get('layouts.track_unavailable'))
    return
  end

  smallText(I18N.get('layouts.browser_hint'))
  local downloadDirectory = layoutsFeature.suggestedDownloadDirectory()
  smallText(I18N.get('layouts.browser_path', downloadDirectory), C.accentHi)

  if state.status == 'loading' then
    smallText(I18N.get('layouts.loading'))
    return
  elseif state.status == 'error' then
    smallText(I18N.get('layouts.load_error_short'))
  elseif state.status == 'ok' and #state.layouts == 0 then
    smallText(I18N.get('layouts.empty'))
  end

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(120, ui.availableSpaceY() - 140)
  ui.childWindow('cp_layout_list', vec2(-0.1, listHeight), false, function()
    for _, layout in ipairs(state.layouts) do
      if styledButton(layout.name .. '##layout_' .. layout.name,
          vec2(-0.1, 32), state.selected == layout.name) then
        state.selected = layout.name
      end
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 8))
  if styledButton(I18N.get('layouts.download'),
      vec2(-0.1, 38), true, not state.selected) then
    layoutsFeature.download(state.selected)
  end

  ui.dummy(vec2(0, 6))
  if styledButton(I18N.get('layouts.reload'), vec2(-0.1, 26), false) then
    layoutsFeature.refresh(current.track)
  end
end
end

-- ===== modulo: ui/tabs/settings (src/ui/tabs/settings.lua) =====
__modules['ui/tabs/settings'] = function()
-- Pestana: ajustes del propio menu (acento, texto, transparencia, posicion).
local core   = import('core')
local T      = import('ui/theme')
local I18N   = import('i18n')
local C      = T.C

local function styledSlider(id, value, min, max, fmt)
  ui.pushStyleColor(ui.StyleColor.FrameBg,          C.surface)
  ui.pushStyleColor(ui.StyleColor.SliderGrab,        C.accent)
  ui.pushStyleColor(ui.StyleColor.SliderGrabActive,  C.accentHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 9)
  ui.setNextItemWidth(ui.availableSpaceX())
  local v = ui.slider(id, value, min, max, fmt)
  ui.popStyleVar(1)
  ui.popStyleColor(3)
  return v
end

-- Boton-muestra: fondo = color del preset, texto siempre blanco para legibilidad.
local WHITE = rgbm(1, 1, 1, 1)
local function swatchBtn(id, label, col, colHi, selected, w, h)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 9)
  ui.pushStyleColor(ui.StyleColor.Button,        col)
  ui.pushStyleColor(ui.StyleColor.ButtonHovered, colHi)
  ui.pushStyleColor(ui.StyleColor.ButtonActive,  colHi)
  ui.pushStyleColor(ui.StyleColor.Text,          WHITE)
  local tag = (selected and '> ' or '') .. label .. '##' .. id
  local pressed = ui.button(tag, vec2(w, h))
  ui.popStyleColor(4)
  ui.popStyleVar(1)
  return pressed
end

return function()
  local s = core.state.settings

  T.sectionTitle(I18N.get('settings.general'))
  T.smallText(I18N.get('settings.language'), C.accentHi)
  local languageWidth = (ui.availableSpaceX() - 6) / 2
  if T.styledButton('English', vec2(languageWidth, 32), s.language == 'en') then
    s.language = 'en'
    core.persistSettings()
  end
  ui.sameLine(0, 6)
  if T.styledButton('Español', vec2(languageWidth, 32), s.language == 'es') then
    s.language = 'es'
    core.persistSettings()
  end

  ui.dummy(vec2(0, 6))
  T.smallText(I18N.get('settings.toggle_key'), C.accentHi)
  if T.styledButton(I18N.get('settings.toggle_key_change',
      s.toggleKeyName), vec2(-0.1, 32), core.state.awaitingToggleKey) then
    core.state.awaitingToggleKey = true
  end
  if core.state.awaitingToggleKey then
    T.smallText(I18N.get('settings.toggle_key_prompt'))
    if T.styledButton(I18N.get('settings.toggle_key_cancel'),
        vec2(-0.1, 28), false) then
      core.state.awaitingToggleKey = false
    end
  end

  ui.dummy(vec2(0, 4))
  ui.pushStyleColor(ui.StyleColor.FrameBg,        C.surface)
  ui.pushStyleColor(ui.StyleColor.FrameBgHovered, C.surfaceHi)
  ui.pushStyleColor(ui.StyleColor.CheckMark,      C.accentHi)
  ui.pushStyleColor(ui.StyleColor.Text,           C.text)
  if ui.checkbox(I18N.get('settings.close_gas'), s.closeOnGas) then
    s.closeOnGas = not s.closeOnGas
    core.persistSettings()
  end
  ui.popStyleColor(4)

  T.sectionTitle(I18N.get('settings.appearance'))
  -- ── Color de acento ──────────────────────────────────────────────────────
  T.smallText(I18N.get('settings.accent'), C.accentHi)
  T.smallText(I18N.get('settings.accent_hint'))
  ui.dummy(vec2(0, 4))
  local n  = #T.ACCENTS
  local aw = (ui.availableSpaceX() - (n - 1) * 5) / n
  for i, a in ipairs(T.ACCENTS) do
    if i > 1 then ui.sameLine(0, 5) end
    if swatchBtn('ac'..i, I18N.get(a.name), a.c, a.hi, s.accentIndex == i, aw, 32) then
      s.accentIndex = i
      T.applyAccent(i)
      core.persistSettings()
    end
  end

  -- ── Transparencia del fondo ──────────────────────────────────────────────
  T.smallText(I18N.get('settings.transparency'), C.accentHi)
  local alpha = styledSlider('##bgalpha', s.bgAlpha, T.MIN_BG_ALPHA, 1.0, I18N.get('settings.opacity'))
  if alpha ~= s.bgAlpha then
    s.bgAlpha = alpha
    T.applyBgAlpha(alpha)
    core.persistSettings()
  end

  -- ── Posicion en pantalla (en % de la pantalla, valido para cualquier resolucion) ──
  T.smallText(I18N.get('settings.position'), C.accentHi)
  T.smallText(I18N.get('settings.position_hint'))
  ui.dummy(vec2(0, 4))
  local newX = styledSlider('##posx', s.posX * 100, 0, 100, 'X: %.0f%%')
  local newY = styledSlider('##posy', s.posY * 100, 0, 100, 'Y: %.0f%%')
  local positionChanged = false
  if newX ~= s.posX * 100 then
    s.posX = newX / 100
    positionChanged = true
  end
  if newY ~= s.posY * 100 then
    s.posY = newY / 100
    positionChanged = true
  end
  if positionChanged then core.persistSettings() end

end
end

-- ===== modulo: ui/tabs/skin (src/ui/tabs/skin.lua) =====
__modules['ui/tabs/skin'] = function()
-- Pestana: skins locales.
local skin = import('features/skin')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

return function()
  local skinState = skin.state

  sectionTitle(I18N.get('skin.title'), C.accentHi)
  smallText(I18N.get('skin.local_only'))

  local carID = ac.getCarID(0)

  -- Actualizar la lista cuando cambia el coche.
  if skinState.carID ~= carID then
    skin.refresh()
  end

  smallText(I18N.get('skin.car', tostring(carID)), C.text)
  ui.dummy(vec2(0, 4))

  -- Sin skins: aviso y boton de recarga
  if #skinState.skins == 0 then
    smallText(I18N.get('skin.not_found'))
    smallText(I18N.get('skin.check_path'))
    ui.dummy(vec2(0, 8))
    if styledButton(I18N.get('skin.reload'), vec2(-0.1, 34), true) then
      skin.refresh()
    end
    return
  end

  smallText(I18N.get('skin.count', #skinState.skins))
  ui.dummy(vec2(0, 4))

  if styledButton(I18N.get('skin.reload_list'), vec2(-0.1, 28), false) then
    skin.refresh()
  end

  ui.dummy(vec2(0, 6))

  -- Lista con scroll para que no desborde la ventana si hay muchas skins
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(120, ui.availableSpaceY() - 62)
  ui.childWindow('cp_skin_list', vec2(-0.1, listHeight), false, function()
    for i, s in ipairs(skinState.skins) do
      local buttonPos = ui.getCursor()
      local label = '          ' .. s.label .. '##skin_' .. s.id
      if styledButton(label, vec2(-0.1, 48), skinState.selected == i) then
        skinState.selected = i
      end
      local previewMin = buttonPos + vec2(4, 1)
      local previewMax = buttonPos + vec2(72, 47)
      ui.drawImage(s.preview or 'color::30303A', previewMin, previewMax,
          rgbm.colors.white, vec2(0.18, 0.18), vec2(0.82, 0.82), ui.ImageFit.Fit)
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 8))

  if styledButton(I18N.get('skin.apply'), vec2(-0.1, 38), true) then
    local selected = skinState.skins[skinState.selected]
    if selected then
      skin.apply(selected)
    end
  end

  if skinState.message ~= '' then
    ui.dummy(vec2(0, 6))
    ui.pushFont(ui.Font.Small)
    ui.textWrapped(skinState.message)
    ui.popFont()
  end
end
end

-- ===== modulo: ui/tabs/spectate (src/ui/tabs/spectate.lua) =====
__modules['ui/tabs/spectate'] = function()
-- Pestana: espectador (elegir piloto, camara dron y que telemetria mostrar).
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local data = spectate.data

local function styledCheckbox(label, value)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surface)
  ui.pushStyleColor(ui.StyleColor.CheckMark, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 5)
  local clicked = ui.checkbox(label, value)
  ui.popStyleVar(1)
  ui.popStyleColor(2)
  return clicked
end

local function styledSlider(id, value, min, max, fmt)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surface)
  ui.pushStyleColor(ui.StyleColor.SliderGrab, C.accent)
  ui.pushStyleColor(ui.StyleColor.SliderGrabActive, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 9)
  ui.setNextItemWidth(ui.availableSpaceX())
  local v, changed = ui.slider(id, value, min, max, fmt)
  ui.popStyleVar(1)
  ui.popStyleColor(3)
  return v, changed
end

return function()
  local s = data.settings
  sectionTitle(I18N.get('tab.spectate'), C.accentHi)

  -- Estado actual
  if data.active then
    smallText(I18N.get('spectate.watching', spectate.label(data.target)), C.accentHi)
    if data.companion then
      smallText(I18N.get('spectate.with', spectate.label(data.companion)))
    end
    -- Fantasma sin pedales (pasada antigua): avisar de por que salen sin datos.
    for _, i in ipairs({ data.target, data.companion }) do
      if spectate.isGhost(i) and not spectate.ghostHasPedals(i) then
        smallText(I18N.get('spectate.ghost_note'))
        break
      end
    end
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('spectate.stop'), vec2(-0.1, 34), true) then spectate.stop() end
  else
    smallText(I18N.get('spectate.hint'))
  end

  -- Telemetria a mostrar (cada casilla por separado)
  sectionTitle(I18N.get('spectate.show_title'), C.accentHi)
  if styledCheckbox(I18N.get('spectate.show_pedals'), s.showPedals) then
    s.showPedals = not s.showPedals
    spectate.persist()
  end
  if styledCheckbox(I18N.get('spectate.show_wheel'), s.showWheel) then
    s.showWheel = not s.showWheel
    spectate.persist()
  end

  -- Camara
  sectionTitle(I18N.get('spectate.camera_title'), C.accentHi)
  smallText(I18N.get('spectate.height'))
  local h, hChanged = styledSlider('##spect_height', s.height, 0.5, 2.5, '%.1fx')
  if hChanged then s.height = h spectate.persist() end
  smallText(I18N.get('spectate.pitch'))
  local p, pChanged = styledSlider('##spect_pitch', s.pitch, 45, 88, '%.0f°')
  if pChanged then s.pitch = p spectate.persist() end

  -- Lista de pilotos
  sectionTitle(I18N.get('spectate.players_title'), C.accentHi)
  local players = spectate.players()
  if #players == 0 then
    smallText(I18N.get('spectate.empty'))
    return
  end

  local selectedValid = false
  for _, i in ipairs(players) do
    if i == data.selected then selectedValid = true end
  end
  if not selectedValid then data.selected = nil end

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(64, ui.availableSpaceY() - 130)
  ui.childWindow('cp_spectate_list', vec2(-0.1, listHeight), false, function()
    for _, i in ipairs(players) do
      local label = spectate.label(i)
      if i == data.target then label = label .. '  (' .. I18N.get('spectate.live') .. ')' end
      if styledButton(label .. '##spect_' .. i, vec2(-0.1, 30), data.selected == i) then
        data.selected = i
      end
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 6))
  local w = (ui.availableSpaceX() - 6) / 2
  if styledButton(I18N.get('spectate.start'), vec2(w, 34), true,
      data.selected == nil or data.selected == data.target) then
    spectate.start(data.selected)
  end
  ui.sameLine(0, 6)
  -- Segundo coche del plano: automatico (el mas cercano) o fijado a mano.
  local manual = data.manualCompanion ~= nil
  local companionLabel = manual and I18N.get('spectate.companion_manual') or I18N.get('spectate.companion_auto')
  local canPin = data.selected ~= nil and data.selected ~= data.target
  if styledButton(companionLabel .. '##spect_companion', vec2(w, 34), manual, not (manual or canPin)) then
    data.manualCompanion = (not manual) and data.selected or nil
  end
  ui.dummy(vec2(0, 2))
  smallText(I18N.get('spectate.pits_note'))
end
end

-- ===== modulo: ui/tabs/teleport (src/ui/tabs/teleport.lua) =====
__modules['ui/tabs/teleport'] = function()
-- Pestana: reaparicion / TP y boton de retorno.
local teleport = import('features/teleport')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

return function()
  local returnButton = teleport.returnButton

  sectionTitle(I18N.get('teleport.title'), C.accentHi)
  if styledButton(I18N.get('teleport.save'), vec2(-0.1, 34), false) then teleport.savePoint() end
  if styledButton(I18N.get('teleport.return'), vec2(-0.1, 34), false) then teleport.teleportToPoint() end
  if styledButton(I18N.get('teleport.pits'), vec2(-0.1, 34), false) then teleport.teleportToPits() end

  sectionTitle(I18N.get('teleport.button_title'), C.accentHi)
  smallText(I18N.get('teleport.assign_hint'))
  ui.dummy(vec2(0, 4))
  returnButton:control(vec2(ui.availableSpaceX(), 30))
  ui.dummy(vec2(0, 2))
  if returnButton:configured() then
    smallText(I18N.get('teleport.assigned', tostring(returnButton:boundTo())), C.accentHi)
  else
    smallText(I18N.get('teleport.unassigned'))
  end
end
end

-- ===== modulo: ui/tabs/track (src/ui/tabs/track.lua) =====
__modules['ui/tabs/track'] = function()
-- Pestana: votacion de mapa.
local mv = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton, drawProgress =
  T.C, T.smallText, T.sectionTitle, T.styledButton, T.drawProgress

local mapvote = mv.data
mapvote.expanded = mapvote.expanded or {}   -- [track id] = true si el desplegable esta abierto

-- Agrupa las entradas (una por layout) por circuito. Se recalcula solo cuando cambia la lista.
local groupsCache, groupsSource = nil, nil

local function trim(s)
  return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end

-- Prefijo comun de todos los nombres, cortado en un limite de palabra
local function commonPrefix(names)
  local prefix = names[1] or ''
  for i = 2, #names do
    local n, j = names[i], 0
    while j < #prefix and j < #n and prefix:byte(j + 1) == n:byte(j + 1) do j = j + 1 end
    prefix = prefix:sub(1, j)
  end
  if #prefix < #(names[1] or '') then
    prefix = prefix:match('^(.*[%s%-%[%(])') or ''
  end
  return trim((prefix:gsub('[%s%-%[%(]+$', '')))
end

-- Nombre corto del layout dentro de su grupo ("Ebisu - North" -> "North")
local function layoutLabel(entry, groupName)
  local name = entry.name or ''
  if entry.layout == '' then return I18N.get('track.default_layout') end
  if groupName ~= '' and name:lower():sub(1, #groupName) == groupName:lower() then
    local rest = trim(name:sub(#groupName + 1):gsub('^[%s%-:]+', ''))
    rest = rest:match('^%[(.*)%]$') or rest
    if rest ~= '' then return rest end
  end
  return name
end

local function buildGroups(tracks)
  local byTrack, list = {}, {}
  for _, e in ipairs(tracks) do
    local key = e.track or e.name
    local g = byTrack[key]
    if not g then
      g = { key = key, entries = {} }
      byTrack[key] = g
      list[#list + 1] = g
    end
    g.entries[#g.entries + 1] = e
  end
  for _, g in ipairs(list) do
    local name
    for _, e in ipairs(g.entries) do
      if e.layout == '' then name = e.name break end
    end
    if not name and #g.entries > 1 then
      local names = {}
      for i, e in ipairs(g.entries) do names[i] = e.name or '' end
      name = commonPrefix(names)
      if #name < 3 then name = nil end
    end
    g.name = name or (#g.entries == 1 and g.entries[1].name) or tostring(g.key)
    g.lname = string.lower(g.name)
    for _, e in ipairs(g.entries) do
      e.label = layoutLabel(e, g.name)
      e.lname = string.lower(e.name or '')
    end
    -- La entrada por defecto primero, el resto en orden alfabetico
    table.sort(g.entries, function(a, b)
      if (a.layout == '') ~= (b.layout == '') then return a.layout == '' end
      return string.lower(a.label) < string.lower(b.label)
    end)
  end
  table.sort(list, function(a, b) return a.lname < b.lname end)
  return list
end

local function getGroups()
  if groupsSource ~= mapvote.tracks then
    groupsSource = mapvote.tracks
    groupsCache = buildGroups(mapvote.tracks or {})
  end
  return groupsCache or {}
end

-- Cabecera del desplegable: boton con flecha a la izquierda y numero de layouts
local function groupHeader(g, open, containsSelected)
  local p = ui.getCursor()
  local label = string.format('%s  (%d)##grp_%s', g.name, #g.entries, tostring(g.key))
  local pressed = styledButton(label, vec2(-0.1, 28), containsSelected and not open)
  local cx, cy, s = p.x + 14, p.y + 14, 4.5
  pcall(function()
    if open then
      ui.drawTriangleFilled(vec2(cx - s, cy - s * 0.6), vec2(cx + s, cy - s * 0.6), vec2(cx, cy + s * 0.7), C.text)
    else
      ui.drawTriangleFilled(vec2(cx - s * 0.6, cy - s), vec2(cx - s * 0.6, cy + s), vec2(cx + s * 0.7, cy), C.text)
    end
  end)
  return pressed
end

local function entryButton(e, label)
  if styledButton(label .. '##map_' .. e.id, vec2(-0.1, 28), mapvote.selected == e.id) then
    mapvote.selected = e.id
  end
end

return function()
  if mapvote.tracksState == 'error' or mapvote.statusError then
    sectionTitle(I18N.get('tab.track'), C.accentHi)
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 32), true) then mv.retry() end
    return
  end

  local st = mapvote.status

  sectionTitle(I18N.get('track.current'), C.accentHi)
  if st and st.current then
    ui.pushFont(ui.Font.Small)
    ui.textWrapped(st.current.name)
    ui.popFont()
  else
    smallText(I18N.get('common.loading'))
  end

  -- Cambio aprobado: cuenta atras
  if st and st.changing then
    sectionTitle(I18N.get(st.changeKind == 'preset' and 'track.changing_preset' or 'track.changing'), C.accentHi)
    smallText(I18N.get('track.restart', st.changeInSeconds or 0), C.accentHi)
    return
  end

  -- Votacion en curso
  if st and st.active and st.proposal then
    sectionTitle(I18N.get('track.vote_active'), C.accentHi)
    ui.pushFont(ui.Font.Small)
    ui.textWrapped(st.proposal.name)
    ui.popFont()
    smallText(I18N.get('track.proposer', tostring(st.proposer or '?')))
    smallText(I18N.get('track.votes', st.yes, st.needed, st.connectedAtStart))
    smallText(I18N.get('track.time_left', st.secondsLeft))
    ui.dummy(vec2(0, 4))
    drawProgress(st.yes / math.max(1, st.needed))

    local voted = mapvote.myVoteFor == st.proposal.id
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('track.yes'), vec2(w, 36), voted and mapvote.myVote == true) then mv.castVote(true) end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('track.no'), vec2(w, 36), voted and mapvote.myVote == false) then mv.castVote(false) end
    return
  end

  -- Sin votacion: elegir mapa y proponer
  local cooldown = st and st.cooldownLeft or 0
  sectionTitle(I18N.get('track.propose_title'), C.accentHi)
  if cooldown > 0 then
    smallText(I18N.get('track.cooldown', cooldown), C.accentHi)
  end

  if mapvote.tracksState == 'loading' then
    smallText(I18N.get('track.loading_list'))
  end

  ui.setNextItemWidth(ui.availableSpaceX())
  mapvote.filter = ui.inputText('##mapfilter', mapvote.filter)
  if mapvote.filter == '' then smallText(I18N.get('track.filter_hint')) end
  ui.dummy(vec2(0, 4))

  local needle = string.lower(mapvote.filter or '')
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(120, ui.availableSpaceY() - 160)
  ui.childWindow('cp_map_list', vec2(-0.1, listHeight), false, function()
    local shown, limited = 0, false
    for _, g in ipairs(getGroups()) do
      -- Con filtro: si coincide el circuito se ven todos sus layouts; si no, solo los que coinciden
      local groupMatch = needle == '' or string.find(g.lname, needle, 1, true) ~= nil
      local visible = {}
      for _, e in ipairs(g.entries) do
        if groupMatch or string.find(e.lname, needle, 1, true) then visible[#visible + 1] = e end
      end

      if #visible > 0 then
        shown = shown + 1
        if shown > 150 then limited = true break end

        if #g.entries == 1 then
          entryButton(g.entries[1], g.entries[1].name)
        else
          local containsSelected = false
          for _, e in ipairs(g.entries) do
            if e.id == mapvote.selected then containsSelected = true break end
          end
          -- Al filtrar por layout el grupo se abre solo para mostrar las coincidencias
          local forced = needle ~= '' and not groupMatch
          local open = forced or mapvote.expanded[g.key] == true
          if groupHeader(g, open, containsSelected) and not forced then
            mapvote.expanded[g.key] = not open
            open = not open
          end
          if open then
            ui.indent(16)
            for _, e in ipairs(visible) do entryButton(e, e.label) end
            ui.unindent(16)
            ui.dummy(vec2(0, 2))
          end
        end
      end
    end
    if limited then smallText(I18N.get('track.more_results')) end
    if shown == 0 then smallText(I18N.get('track.no_results')) end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 8))
  local entry
  for _, e in ipairs(mapvote.tracks) do
    if e.id == mapvote.selected then entry = e break end
  end
  local isCurrent = entry and st and st.current
      and entry.track == st.current.track and entry.layout == st.current.layout
  local canPropose = entry ~= nil and cooldown <= 0 and not isCurrent

  if styledButton(I18N.get('track.propose'), vec2(-0.1, 38), true, not canPropose) then mv.propose(entry) end
  if isCurrent then smallText(I18N.get('track.already_current')) end
  ui.dummy(vec2(0, 4))
  if styledButton(I18N.get('track.reload'), vec2(-0.1, 26), false) then mv.loadTracks() end
end
end

-- ===== modulo: ui/theme (src/ui/theme.lua) =====
__modules['ui/theme'] = function()
-- Colores y widgets reutilizables (tema oscuro moderno). Sin logica de negocio.
local M = {}

M.C = {
  bg        = rgbm(0.045, 0.045, 0.070, 0.96),
  surface   = rgbm(0.100, 0.100, 0.150, 1.00),
  surfaceHi = rgbm(0.150, 0.140, 0.220, 1.00),
  accent    = rgbm(0.600, 0.100, 0.100, 0.80),
  accentHi  = rgbm(1.000, 0.200, 0.200, 1.00),
  text      = rgbm(0.920, 0.950, 0.925, 1.00),
  dim       = rgbm(0.620, 0.680, 0.635, 1.00),
}
local C = M.C

-- RGB base del fondo (sin alpha) para poder recalcular al cambiar transparencia.
local BG_R, BG_G, BG_B = 0.045, 0.045, 0.070

-- Presets de color de acento (por defecto el rojo, T.DEFAULT_ACCENT). Tono oscuro
-- para botones/bordes (c) y version viva para hover y detalles (hi).
M.ACCENTS = {
  { name = 'color.green',  c = rgbm(0.120, 0.500, 0.280, 0.80), hi = rgbm(0.250, 0.950, 0.480, 1.00) },
  { name = 'color.purple', c = rgbm(0.360, 0.200, 0.620, 0.80), hi = rgbm(0.620, 0.400, 1.000, 1.00) },
  { name = 'color.orange', c = rgbm(0.620, 0.320, 0.100, 0.80), hi = rgbm(1.000, 0.600, 0.250, 1.00) },
  { name = 'color.blue',   c = rgbm(0.080, 0.400, 0.500, 0.80), hi = rgbm(0.250, 0.850, 0.950, 1.00) },
  { name = 'color.red',    c = rgbm(0.600, 0.100, 0.100, 0.80), hi = rgbm(1.000, 0.200, 0.200, 1.00) },
}

-- Indice del acento por defecto (rojo). Debe coincidir con accentIndex en core.lua.
M.DEFAULT_ACCENT = 5

function M.applyAccent(index)
  local a = M.ACCENTS[index] or M.ACCENTS[M.DEFAULT_ACCENT]
  C.accent, C.accentHi = a.c, a.hi
end

-- Opacidad minima del fondo (tambien es el minimo del slider de Ajustes).
M.MIN_BG_ALPHA = 0.15
M.bgAlpha = 1

function M.applyBgAlpha(alpha)
  M.bgAlpha = math.max(M.MIN_BG_ALPHA, math.min(1.0, alpha))
  C.bg = rgbm(BG_R, BG_G, BG_B, M.bgAlpha)
end

-- Ancho en pixeles de un texto con la fuente por defecto (con aproximacion si no hay measureText).
function M.textWidth(text)
  local ok, size = pcall(ui.measureText, text)
  if ok and size and size.x then return size.x end
  return #text * 8
end

-- Texto grande: usa dwrite si el SDK lo ofrece; si no, texto normal.
function M.bigText(text, size, color)
  if ui.dwriteText then
    ui.dwriteText(text, size, color)
  else
    ui.pushFont(ui.Font.Title)
    ui.textColored(text, color)
    ui.popFont()
  end
end

function M.smallText(text, color)
  ui.pushStyleColor(ui.StyleColor.Text, color or C.dim)
  ui.textWrapped(text)
  ui.popStyleColor(1)
end

-- Boton con estilo (selected = resaltado con el color de acento)
function M.styledButton(label, size, selected, disabled)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 9)
  ui.pushStyleColor(ui.StyleColor.Button,        selected and C.accent   or C.surface)
  ui.pushStyleColor(ui.StyleColor.ButtonHovered, selected and C.accentHi or C.surfaceHi)
  ui.pushStyleColor(ui.StyleColor.ButtonActive,  C.accent)
  ui.pushStyleColor(ui.StyleColor.Text,          C.text)
  local pressed = ui.button(label, size, disabled and ui.ButtonFlags.Disabled or 0)
  ui.popStyleColor(4)
  ui.popStyleVar(1)
  return pressed and not disabled
end

-- Dibuja el primer icono de CSP que exista de la lista de nombres (ui.Icons.<nombre>)
-- centrado en 'center'. Devuelve false si ninguno existe en este CSP (para usar un fallback).
local iconCache = {}
function M.icon(candidates, center, size, color)
  local key = table.concat(candidates, ',')
  local id = iconCache[key]
  if id == nil then
    id = false
    if ui.Icons and ui.drawIcon then
      for _, name in ipairs(candidates) do
        local ok, v = pcall(function() return ui.Icons[name] end)
        if ok and v ~= nil then id = v break end
      end
    end
    iconCache[key] = id
  end
  if not id then return false end
  local half = vec2(size / 2, size / 2)
  local ok = pcall(ui.drawIcon, id, center - half, center + half, color)
  if not ok then iconCache[key] = false end
  return ok
end

function M.sectionTitle(text, color)
  ui.dummy(vec2(0, 4))
  M.smallText(string.upper(text), color or C.accentHi)
  ui.dummy(vec2(0, 2))
end

function M.accentLine()
  local p = ui.getCursor()
  local w = ui.availableSpaceX()
  ui.drawRectFilled(p, p + vec2(w, 2), C.accent, 1)
  ui.dummy(vec2(0, 8))
end

function M.drawProgress(fraction)
  local p = ui.getCursor()
  local w = ui.availableSpaceX()
  ui.drawRectFilled(p, p + vec2(w, 8), C.surface, 4)
  ui.drawRectFilled(p, p + vec2(w * math.max(0, math.min(1, fraction)), 8), C.accent, 4)
  ui.dummy(vec2(0, 12))
end

return M
end

-- ===== modulo: ui/vote_window (src/ui/vote_window.lua) =====
__modules['ui/vote_window'] = function()
local mv = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton, drawProgress =
  T.C, T.smallText, T.sectionTitle, T.styledButton, T.drawProgress

local M = {}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

function M.draw()
  local status = mv.data.status
  if not status or not status.active or not status.proposal then return end

  local screenWidth = screenSize()
  local width, height, margin = 370, 190, 32
  local position = vec2(math.max(margin, screenWidth - width - margin), margin)

  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/track_vote', position, vec2(width, height), false, true, function()
    sectionTitle(I18N.get('track.vote_active'), C.accentHi)
    ui.pushFont(ui.Font.Small)
    ui.textWrapped(status.proposal.name)
    ui.popFont()
    smallText(I18N.get('track.proposer', tostring(status.proposer or '?')))
    smallText(I18N.get('track.vote_counts', status.yes, status.no, status.needed))
    smallText(I18N.get('track.time_left', status.secondsLeft))
    drawProgress(status.yes / math.max(1, status.needed))

    local voted = mv.data.myVoteFor == status.proposal.id
    local buttonWidth = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('track.yes'), vec2(buttonWidth, 32),
        voted and mv.data.myVote == true) then
      mv.castVote(true)
    end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('track.no'), vec2(buttonWidth, 32),
        voted and mv.data.myVote == false) then
      mv.castVote(false)
    end
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M
end

-- ===== modulo: ui/welcome (src/ui/welcome.lua) =====
__modules['ui/welcome'] = function()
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
end

-- ===== punto de entrada (src/main.lua) =====
__modules['__main'] = function()
-- Punto de entrada: engancha los callbacks de CSP. Aqui no hay logica propia.
local core = import('core')
local I18N = import('i18n')
local teleport = import('features/teleport')
local mapvote = import('features/mapvote')
local car = import('features/car')
local admin = import('features/admin')
local layouts = import('features/layouts')
local ghost = import('features/ghost')
local spectate = import('features/spectate')
local competition = import('features/competition')
local menu = import('ui/menu')
local voteWindow = import('ui/vote_window')
local changeNotice = import('ui/change_notice')
local ghostHud = import('ui/ghost_hud')
local ghostConfirm = import('ui/ghost_confirm')
local spectateHud = import('ui/spectate_hud')
local compJudge = import('ui/comp_judge')
local compOverlay = import('ui/comp_overlay')
local adminPlayers = import('ui/admin_players')
local adminWarning = import('ui/admin_warning')
local adminConfirm = import('ui/admin_confirm')
local welcome = import('ui/welcome')

function script.update(dt)
  local sim = ac.getSim()
  if sim.isReplayActive or sim.isPaused or sim.isInMainMenu then
    spectate.stop() -- devolver la camara a AC
    return
  end
  -- Cierre automatico al acelerar (se activa/desactiva en la pestana Ajustes).
  -- Mientras se espectea no aplica: el coche propio esta en pits.
  if core.state.open and core.state.settings.closeOnGas and not spectate.data.active then
    local car = ac.getCar(0)
    if car and car.gas > 0 then core.state.open = false end
  end
  teleport.update(dt)
  mapvote.update(dt, core.state.open and core.state.tab == 'track')
  car.update(dt, core.state.open and core.state.tab == 'car')
  admin.update(dt, core.state.open and core.state.tab == 'admin')
  layouts.update(dt, core.state.open and core.state.tab == 'layouts')
  ghost.update(dt, core.state.open and core.state.tab == 'ghost')
  spectate.update(dt)
  competition.update(dt)
end

function script.drawUI(dt)
  local waitingForToggleKey = core.state.awaitingToggleKey
  if waitingForToggleKey and core.state.open then
    local keyName = core.pressedToggleKeyName()
    if keyName then
      core.state.settings.toggleKeyName = keyName
      core.state.awaitingToggleKey = false
      core.persistSettings()
      core.notify(I18N.get('settings.toggle_key_saved', keyName))
    end
  elseif waitingForToggleKey then
    core.state.awaitingToggleKey = false
  elseif not core.keyboardCaptured() and ui.keyboardButtonPressed(core.toggleKeyIndex(), false) then
    -- Escribiendo en el menu o en el chat la tecla no abre ni cierra el menu.
    core.state.open = not core.state.open
  end
  if core.state.open then menu.drawWindow() end
  welcome.draw() -- bienvenida al entrar (una vez por sesion)
  voteWindow.draw()
  changeNotice.draw()
  ghostHud.draw()
  ghostConfirm.draw()
  spectateHud.draw()
  compJudge.draw()
  compOverlay.draw()
  adminPlayers.draw() -- despues de compJudge, que reinicia core.state.typing
  adminWarning.draw() -- despues de changeNotice, para colocarse debajo
  adminConfirm.draw() -- lo ultimo: ventana modal por encima de todo
end
end
import('__main')

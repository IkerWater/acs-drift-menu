-- ClippingPoint by Water - script ONLINE para CSP
-- GENERADO EL (2026-12-28 14:57).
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
  version = 'v1.2',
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
  bgAlpha = 0.92,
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
    return 0.92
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
  carView = 'car',        -- dentro de la pestana 'car': 'car' (cambiar de coche) | 'skin'
  carID = nil,            -- id del coche elegido en la pestana 'car' (lista leida del servidor)
  message = '', messageTime = 0,
  savedPoint = nil,
  typing = false,         -- se esta escribiendo en un campo del menu (ver keyboardCaptured)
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

-- Vuelve a la apariencia por defecto (color, opacidad y posicion). No toca idioma ni teclas.
function M.resetAppearance()
  local settings = M.state.settings
  settings.accentIndex, settings.bgAlpha = 5, 0.92
  settings.posX, settings.posY = 0.5, 0.5
  M.persistSettings()
end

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

-- Nombre visible de un coche a partir de su carpeta: el de la lista del servidor, el que da AC si
-- alguien lo lleva en pista o, si no se conoce, la propia carpeta.
local nameCache = {}
function M.displayName(carID)
  if type(carID) ~= 'string' then return '' end
  if nameCache[carID] then return nameCache[carID] end
  local name
  for _, car in ipairs(state.list) do
    if car.id == carID then name = car.name end
  end
  if not name then
    pcall(function()
      for i = 0, ac.getSim().carsCount - 1 do
        if ac.getCarID(i) == carID then name = ac.getCarName(i) break end
      end
    end)
  end
  if name and name ~= '' then nameCache[carID] = name return name end
  return carID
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
  change = nil, -- { name, kind = 'track' | 'preset' | nil, endsAt, total } cambio en marcha (ui/change_notice)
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
  local total = status.changeInSeconds or 0
  local endsAt = os.clock() + total
  local previous = mapvote.change
  -- El servidor redondea a segundos: no mover la cuenta atras por diferencias pequenas.
  if previous and previous.name == status.changingTo and math.abs(previous.endsAt - endsAt) < 2 then
    endsAt, total = previous.endsAt, previous.total
  end
  mapvote.change = { name = status.changingTo, kind = status.changeKind, endsAt = endsAt, total = total }
end

-- ------------------------------------------------------------------ nombres
-- Si un circuito no tiene nombre propio, el servidor pone su carpeta delante del layout
-- ("sr_shadowvalley - Shadow Valley"). La carpeta no le dice nada al jugador: se quita.
function M.cleanName(name)
  name = tostring(name or '')
  return name:match('^[%w%.]*_[%w_%.]* %- (.+)$') or name
end

local function trim(s)
  return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end

-- Principio comun a todos los nombres, sin partir palabras
local function commonPrefix(names)
  local prefix = names[1] or ''
  for i = 2, #names do
    local n, j = names[i], 0
    while j < #prefix and j < #n and prefix:byte(j + 1) == n:byte(j + 1) do j = j + 1 end
    prefix = prefix:sub(1, j)
  end
  local WORD = '[%w\128-\255]'
  local splitsWord = false
  for _, n in ipairs(names) do
    if n:sub(#prefix + 1, #prefix + 1):match(WORD) then splitsWord = true end
  end
  if splitsWord and prefix:match(WORD .. '$') then prefix = prefix:match('^(.*[%s%-%[%(])') or '' end
  return trim((prefix:gsub('[%s%-%[%(]+$', '')))
end

-- Nombre corto del layout dentro de su circuito ("Ebisu - North" -> "North"); nil si es el principal.
local function layoutLabel(entry, name, groupName)
  if entry.layout == '' or name:lower() == groupName:lower() then return nil end
  if groupName ~= '' and name:lower():sub(1, #groupName) == groupName:lower() then
    local rest = trim(name:sub(#groupName + 1):gsub('^[%s%-:]+', ''))
    rest = rest:match('^%[(.*)%]$') or rest:match('^%(([^()]*)%)$') or rest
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
      if e.layout == '' then name = M.cleanName(e.name) break end
    end
    if not name and #g.entries > 1 then
      local names = {}
      for i, e in ipairs(g.entries) do names[i] = M.cleanName(e.name) end
      name = commonPrefix(names)
      if #name < 3 then name = nil end
    end
    g.name = name or (#g.entries == 1 and M.cleanName(g.entries[1].name)) or tostring(g.key)
    g.lname = string.lower(g.name)
    for _, e in ipairs(g.entries) do
      local clean = M.cleanName(e.name)
      e.label = #g.entries > 1 and layoutLabel(e, clean, g.name) or nil -- nil = trazado principal
      e.groupName = g.name
      e.lname = string.lower(clean)
    end
    -- El trazado principal primero, el resto en orden alfabetico
    table.sort(g.entries, function(a, b)
      if (a.label == nil) ~= (b.label == nil) then return a.label == nil end
      return string.lower(a.label or a.lname) < string.lower(b.label or b.lname)
    end)
  end
  table.sort(list, function(a, b) return a.lname < b.lname end)
  return list
end

-- Circuitos con sus trazados: { key, name, lname, entries }. Se recalcula solo si cambia la lista.
local groupsCache, groupsSource = nil, nil
function M.groups()
  if groupsSource ~= mapvote.tracks then
    groupsSource = mapvote.tracks
    groupsCache = buildGroups(mapvote.tracks or {})
  end
  return groupsCache or {}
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
end

-- ===== modulo: features/skin (src/features/skin.lua) =====
__modules['features/skin'] = function()
-- Skins locales: descubrimiento y aplicacion (solo cliente).
local core = import('core')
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
  applied = nil, -- id de la skin que lleva puesta el coche en este cliente
  filter = '',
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

  -- Coche nuevo: lleva la skin oficial hasta que se aplique otra. Al recargar se conserva la aplicada.
  if st.carID ~= carID then
    st.applied = ac.getCarSkinID(0)
    st.filter = ''
  end
  st.carID = carID
  st.skins = loadLocalSkins(carID)
  st.selected = 1

  -- Seleccionar inicialmente la que lleva puesta.

  for i, skin in ipairs(st.skins) do
    if skin.id == st.applied then
      st.selected = i
      break
    end
  end
end

function M.apply(skin)
  if type(skin) ~= 'table' or type(skin.id) ~= 'string'
      or type(skin.label) ~= 'string' then
    core.notify(I18N.get('skin.invalid'))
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
    M.state.applied = skin.id
    core.notify(I18N.get('skin.local_applied', skin.label))
  else
    core.notify(I18N.get('skin.apply_error', tostring(err)))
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
    local car = ac.getCar(i)
    if car and i ~= data.target and not isIdle(car) then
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
function M.update()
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

    ['nav.drive'] = 'Drive',
    ['nav.server'] = 'Server',

    ['menu.close'] = 'Close',
    ['menu.driver'] = '%d driver',
    ['menu.drivers'] = '%d drivers',

    ['tab.car'] = 'Car and skin',
    ['tab.track'] = 'Track',
    ['tab.layouts'] = 'Layouts',
    ['tab.teleport'] = 'Teleport',
    ['tab.settings'] = 'Settings',
    ['tab.admin'] = 'Admin',
    ['tab.ghost'] = 'Ghost',
    ['tab.spectate'] = 'Spectate',
    ['tab.competition'] = 'Competition',

    ['welcome.title'] = 'Welcome to',
    ['welcome.key'] = 'Press %s to open the menu',
    ['welcome.note'] = 'Cars, skins, tracks and more, without leaving the track',

    ['common.retry'] = 'Retry',
    ['common.unavailable'] = 'unavailable',
    ['common.loading'] = 'Loading...',
    ['common.cancel'] = 'Cancel',
    ['common.change'] = 'Change',
    ['common.decimal'] = '.',
    ['common.no_results'] = 'No results.',
    ['common.reload'] = 'Reload the list',
    ['common.works_closed'] = 'Works with the menu closed',

    ['plugin.connection_warning'] = 'Cannot connect to the ClippingPoint server plugin. It may not be installed or enabled on this server.',

    ['car.title'] = 'Server cars',
    ['car.loading'] = 'Loading available cars...',
    ['car.empty'] = 'The server has no cars configured in its entry list.',
    ['car.free'] = '%d of %d free',
    ['car.reconnect_note'] = 'Reconnects you to the server',
    ['car.count'] = '%d models',
    ['car.apply'] = 'Switch to this car',
    ['car.no_slots'] = 'No free slots left',
    ['car.list_error'] = 'Car list: %s',
    ['car.invalid'] = 'Could not change car: invalid selection.',
    ['car.change_error'] = 'Car change',
    ['car.view_car'] = 'Change car',
    ['car.view_skin'] = 'Change skin',
    ['car.count_one'] = '1 model',
    ['car.full'] = 'Full',
    ['car.yours'] = 'Your car',
    ['car.pick'] = 'Pick a car',

    ['skin.title'] = 'Skins for your %s',
    ['skin.local_only'] = 'Only you see the change',
    ['skin.not_found'] = 'No skins found for this car. Check that it is installed in your Assetto Corsa folder.',
    ['skin.apply'] = 'Apply skin',
    ['skin.invalid'] = 'Could not apply skin: invalid skin.',
    ['skin.local_applied'] = 'Skin applied: %s. Only you can see it.',
    ['skin.apply_error'] = 'Error applying skin: %s',
    ['skin.folder_missing'] = 'Local skin folder not found.',
    ['skin.textures_missing'] = 'The folder contains no supported textures.',
    ['skin.car_missing'] = 'Local car not found.',
    ['skin.unsupported'] = 'This CSP version does not support local skin changes.',
    ['skin.reset_unsupported'] = 'This CSP version does not support resetting the local skin.',
    ['skin.filter'] = 'Search %d skins',
    ['skin.applied'] = 'In use',
    ['skin.apply_note'] = 'Applied instantly, no reconnect',

    ['track.changing'] = 'Changing track',
    ['track.changing_preset'] = 'Changing preset',
    ['track.restart'] = 'The server restarts in %d s. Rejoin the server.',
    ['track.vote_active'] = 'Vote in progress',
    ['track.proposer'] = 'Proposed by %s',
    ['track.action_error'] = 'Could not send track vote action: %s',
    ['track.yes'] = 'In favor',
    ['track.no'] = 'Against',
    ['track.propose_title'] = 'Propose another track',
    ['track.cooldown'] = 'You can propose again in %d s',
    ['track.loading_list'] = 'Loading track list...',
    ['track.filter_hint'] = 'Search tracks',
    ['track.more_results'] = 'More results: refine your search.',
    ['track.default_layout'] = 'Main',
    ['track.propose'] = 'Propose and vote',
    ['track.already_current'] = 'You are already on this track',
    ['track.list_error'] = 'Track list: %s',
    ['track.propose_hint'] = 'Connected drivers vote on the change',
    ['track.layout_count'] = '%d layouts',
    ['track.layout_count_one'] = '%d layout',
    ['track.here'] = 'You are here',
    ['track.pick'] = 'Pick a track',
    ['track.restart_note'] = 'If approved, the server restarts',
    ['track.you_are_at'] = 'You are now at %s',
    ['track.vote_question'] = 'Change to %s?',
    ['track.seconds'] = '%d s',
    ['track.votes_needed'] = 'of %d votes needed',
    ['track.votes_against'] = '%d against',
    ['track.wait_vote'] = 'You can propose another track when this vote ends.',

    ['change.track'] = 'Track change',
    ['change.preset'] = 'Preset change',
    ['change.generic'] = 'Server changing to',
    ['change.now'] = 'The server is restarting...',
    ['change.track_hint'] = 'If you are not reconnected automatically, rejoin the server.',
    ['change.preset_hint'] = 'You will be disconnected: rejoin through Content Manager and choose a car.',
    ['change.generic_hint'] = 'The server is about to restart.',

    ['layouts.title'] = 'Layouts for %s',
    ['layouts.track_unavailable'] = 'Could not determine the current track from the server.',
    ['layouts.loading'] = 'Loading layouts for this track...',
    ['layouts.load_error'] = 'Could not load layouts: %s',
    ['layouts.load_error_short'] = 'Could not load the layout list.',
    ['layouts.empty'] = 'No layouts are available for this track.',
    ['layouts.download'] = 'Download',
    ['layouts.browser_opened'] = 'Download opened in your browser: %s. Save it in %s',
    ['layouts.open_unsupported'] = 'This CSP script context cannot open an external browser.',
    ['layouts.open_rejected'] = 'CSP rejected the request to open the browser.',
    ['layouts.open_error'] = 'Could not open the layout download: %s',
    ['layouts.hint'] = 'Drift zones for DriftZonesEditor',
    ['layouts.how'] = 'How to install it',
    ['layouts.step_1'] = 'Press Download: your browser opens.',
    ['layouts.step_2'] = 'Save the file in this game folder:',
    ['layouts.pick'] = 'Pick a layout',
    ['layouts.pick_note'] = 'Downloads through your browser',

    ['teleport.save'] = 'Save point here',
    ['teleport.return'] = 'Return to point',
    ['teleport.pits'] = 'Go to pits',
    ['teleport.save_error'] = 'Could not save the point',
    ['teleport.saved'] = 'Point saved',
    ['teleport.no_point'] = 'No saved point',
    ['teleport.action_error'] = 'Teleport',
    ['teleport.pits_error'] = 'Teleport to pits',
    ['teleport.point'] = 'Your respawn point',
    ['teleport.has_point'] = 'Saved',
    ['teleport.no_point_pill'] = 'Not saved',
    ['teleport.save_new'] = 'Save a new point here',
    ['teleport.key'] = 'Key to return to the point',
    ['teleport.pits_title'] = 'Pits',
    ['teleport.pits_note'] = 'Sends your car to the pits',

    ['ghost.start'] = 'Record lap',
    ['ghost.stop'] = 'Stop',
    ['ghost.confirm_title'] = 'Save this lap?',
    ['ghost.confirm_text'] = 'The standing start was trimmed to 1 s.',
    ['ghost.confirm_save'] = 'Save',
    ['ghost.confirm_discard'] = 'Discard',
    ['ghost.pending'] = 'Unsaved lap: %s',
    ['ghost.recording'] = 'Recording: %s',
    ['ghost.active'] = 'On track: %s',
    ['ghost.none'] = 'No ghost on track.',
    ['ghost.unload'] = 'Remove',
    ['ghost.saved_title'] = 'Saved laps on this track',
    ['ghost.empty'] = 'No saved laps on this track yet.',
    ['ghost.loaded'] = 'On track',
    ['ghost.load'] = 'Race against it',
    ['ghost.delete'] = 'Delete',
    ['ghost.confirm_delete'] = 'Delete?',
    ['ghost.list_error'] = 'Saved laps: %s',
    ['ghost.action_error'] = 'Could not send ghost action: %s',
    ['ghost.saved'] = 'Lap saved (%s). Load it to race against it.',
    ['ghost.hud_rec'] = 'Recording',
    ['ghost.err.1'] = 'Ghosts are for administrators only.',
    ['ghost.err.2'] = 'Connect with a car before recording.',
    ['ghost.err.3'] = 'A lap is already being recorded.',
    ['ghost.err.4'] = 'That lap is too short to save.',
    ['ghost.err.5'] = 'No free slot for that car on the server. Free one first.',
    ['ghost.err.6'] = 'That lap no longer exists on this track.',
    ['ghost.err.7'] = 'Nothing is being recorded.',
    ['ghost.err.8'] = 'There is no recorded lap waiting to be saved.',
    ['ghost.hint'] = 'Record a lap and race against it',
    ['ghost.also_key'] = 'Also with',
    ['ghost.recorded_by'] = 'Recorded by %s',
    ['ghost.pick'] = 'Pick a lap',
    ['ghost.replaces'] = 'Replaces the current ghost',
    ['ghost.appears'] = 'Shows up on track for everyone',
    ['ghost.is_active'] = 'Already on track',

    ['spectate.hint'] = 'Drone camera. Your car goes to the pits',
    ['spectate.watching'] = 'Watching %s',
    ['spectate.with'] = 'In frame with %s',
    ['spectate.stop'] = 'Stop watching',
    ['spectate.show_pedals'] = 'Show pedals',
    ['spectate.show_wheel'] = 'Show steering wheel',
    ['spectate.height'] = 'Camera height',
    ['spectate.pitch'] = 'Tilt',
    ['spectate.empty'] = 'No other drivers on the server right now.',
    ['spectate.live'] = 'On camera',
    ['spectate.start'] = 'Watch %s',
    ['spectate.companion_auto'] = 'Nearest',
    ['spectate.companion_manual'] = 'Choose',
    ['spectate.pits_note'] = 'Your car will go to the pits',
    ['spectate.not_available'] = 'That driver is no longer available.',
    ['spectate.target_left'] = 'The driver you were watching left. Camera returned.',
    ['spectate.camera_error'] = 'Could not take control of the camera (%s). Using the chase camera.',
    ['spectate.camera_lost'] = 'Another script took the camera. Spectating stopped.',
    ['spectate.hud_focus'] = 'Watch',
    ['spectate.hud_gas'] = 'Throttle',
    ['spectate.hud_brake'] = 'Brake',
    ['spectate.hud_clutch'] = 'Clutch',
    ['spectate.hud_handbrake'] = 'Handbrk.',
    ['spectate.hud_gear'] = 'gear',
    ['spectate.hud_angle'] = 'angle',
    ['spectate.ghost_waiting'] = 'Ghost: waiting for the next run',
    ['spectate.ghost_note'] = 'This ghost run has no brake, clutch or handbrake data: they are only saved in runs recorded with the updated menu and server plugin.',
    ['spectate.title'] = 'Watch another driver',
    ['spectate.on_camera'] = 'On camera',
    ['spectate.second_car'] = 'Second car',
    ['spectate.pin'] = 'Pin',
    ['spectate.second_car_label'] = 'Second car in frame',
    ['spectate.start_none'] = 'Watch',
    ['spectate.pick'] = 'Pick a driver',

    ['comp.action_error'] = 'Could not send the competition action: %s',
    ['comp.none'] = 'There is no drift competition right now.',
    ['comp.create_hint'] = 'Open a competition: every driver gets an invitation. You will be the judge: registrations, qualifying scores, the bracket and the starts are run from the judge panel, which also works on top of the spectator camera.',
    ['comp.create'] = 'Create competition',
    ['comp.phase_registration'] = 'Registration',
    ['comp.phase_qualifying'] = 'Qualifying',
    ['comp.phase_bracket'] = 'Battles',
    ['comp.open_panel'] = 'Open judge panel',
    ['comp.hide_panel'] = 'Hide panel',
    ['comp.cancel'] = 'Cancel competition',
    ['comp.confirm_cancel'] = 'Yes, cancel it',
    ['comp.key_title'] = 'Open with the menu closed',
    ['comp.join'] = 'Take part',
    ['comp.decline'] = 'Not now',
    ['comp.leave'] = 'Leave',
    ['comp.you_joined'] = 'You are registered',
    ['comp.you_declined'] = 'You said no, but you can still join',
    ['comp.your_rank'] = 'You are in position %d',
    ['comp.spectator'] = 'You are not taking part',
    ['comp.judge_offline'] = 'The judge is not connected.',
    ['comp.take_over'] = 'Become the judge',
    ['comp.open_view'] = 'Show results',
    ['comp.hide_view'] = 'Hide results',
    ['comp.registered'] = '%d drivers registered',
    ['comp.no_entrants'] = 'No drivers yet.',
    ['comp.declined_list'] = 'Declined: %s',
    ['comp.registration_hint'] = 'Starting closes registration',
    ['comp.start_qualifying'] = 'Start qualifying',
    ['comp.judge_title'] = 'Judge panel',
    ['comp.on_start'] = 'At the start',
    ['comp.go'] = 'Give the start',
    ['comp.call'] = 'Call',
    ['comp.watch'] = 'Watch on camera',
    ['comp.remove'] = 'Remove',
    ['comp.tie_up'] = 'Tie: move this driver up',
    ['comp.offline'] = '(offline)',
    ['comp.not_on_track'] = '%s is not on the server right now.',
    ['comp.col_driver'] = 'Driver',
    ['comp.col_run'] = 'Run %d',
    ['comp.col_best'] = 'Best',
    ['comp.score_invalid'] = 'Scores go from 0 to 100 (one decimal).',
    ['comp.mode_byes'] = 'Byes',
    ['comp.top_hint'] = 'The last %d are out',
    ['comp.byes_hint'] = 'The best %d go straight through',
    ['comp.close_qualifying'] = 'Build bracket',
    ['comp.round_top'] = 'Top %d',
    ['comp.round_quarter'] = 'Quarterfinals',
    ['comp.round_semi'] = 'Semifinals',
    ['comp.round_final'] = 'Final',
    ['comp.round_third'] = 'Third place',
    ['comp.bye'] = 'Bye',
    ['comp.omt_badge'] = 'OMT %d',
    ['comp.omt_count'] = 'One More Time %d',
    ['comp.select_battle'] = 'Select a battle in the bracket.',
    ['comp.battle_waiting'] = 'Waiting for the previous battles.',
    ['comp.battle_won'] = 'Winner: %s',
    ['comp.bye_pass'] = '%s goes through (bye).',
    ['comp.battle_order'] = 'Run 1: %s leads. Run 2: %s leads',
    ['comp.third_first'] = 'Run the third place battle first.',
    ['comp.omt'] = 'Rerun (OMT)',
    ['comp.close_competition'] = 'Close competition',
    ['comp.invite_title'] = 'Will you take part?',
    ['comp.invite_text'] = '%s has opened a drift competition.',
    ['comp.lights_ready'] = 'Get ready',
    ['comp.lights_go'] = 'Go!',
    ['comp.podium_title'] = 'Podium',
    ['comp.n_qualifying'] = 'Qualifying has started',
    ['comp.n_called_you'] = 'You are called to the start line',
    ['comp.n_called'] = '%s to the start line',
    ['comp.n_score'] = '%s · run %d: %s points',
    ['comp.n_bracket'] = 'Qualifying closed: the bracket is ready',
    ['comp.n_battle'] = 'Battle: %s against %s, to the start line',
    ['comp.n_battle_you_lead'] = 'Your battle against %s: to the start, you lead',
    ['comp.n_battle_you_chase'] = 'Your battle against %s: to the start, you chase',
    ['comp.n_winner'] = '%s beats %s',
    ['comp.n_omt'] = 'One More Time: %s against %s',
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
    ['comp.err.8'] = 'Run the third place battle first.',
    ['comp.err.9'] = 'Every driver needs both qualifying scores.',
    ['comp.err.10'] = 'Invalid bracket size for the number of drivers.',
    ['comp.err.11'] = 'The judge is still connected.',
    ['comp.err.12'] = 'The competition is full.',
    ['comp.err.13'] = 'At least 2 drivers are needed.',
    ['comp.err.14'] = 'The judge cannot be a driver of the competition.',
    ['comp.heading'] = 'Drift competition',
    ['comp.judge'] = 'Judge: %s',
    ['comp.you_judge'] = 'You are the judge',
    ['comp.you_judge_note'] = 'Scores, track calls and battles',
    ['comp.keep'] = 'No',
    ['comp.you_joined_note'] = 'Wait for qualifying to start',
    ['comp.registration_open'] = 'Registration is open',
    ['comp.your_best'] = 'Your best run: %s',
    ['comp.spectator_note'] = 'You can follow the results',
    ['comp.registered_one'] = '1 driver registered',
    ['comp.registration_ready'] = 'Is everyone in?',
    ['comp.watch_short'] = 'Watch',
    ['comp.more'] = 'More actions',
    ['comp.missing'] = '%d runs missing',
    ['comp.missing_one'] = '1 run missing',
    ['comp.missing_note'] = 'Score them to build the bracket',
    ['comp.tied'] = 'There are ties',
    ['comp.tied_note'] = 'Order them with the arrow',
    ['comp.ready'] = 'All scored',
    ['comp.ready_note'] = 'Every driver goes through',
    ['comp.byes_none'] = 'No empty spots: no byes',
    ['comp.to_be_decided'] = 'To be decided',
    ['comp.versus'] = '%s against %s',
    ['comp.watch_battle'] = 'Watch battle',
    ['comp.call_battle'] = 'Call to the start',
    ['comp.both_on_start'] = 'Both at the start',
    ['comp.who_wins'] = 'Who wins?',
    ['comp.finished'] = 'Competition finished',
    ['comp.finished_note'] = 'Closing it removes it for everyone',
    ['comp.leads'] = 'Leads',
    ['comp.chases'] = 'Chases',

    ['admin.cancel'] = 'Cancel vote',
    ['admin.reload'] = 'Reload track list',
    ['admin.send_error'] = 'Could not send: %s',
    ['admin.presets'] = 'Server preset',
    ['admin.presets_error'] = 'Preset list: %s',
    ['admin.presets_empty'] = 'No server presets were found.',
    ['admin.preset_current'] = 'Active',
    ['admin.preset_apply'] = 'Switch and restart',
    ['admin.preset_sent'] = 'Preset change requested. The server will announce the restart.',
    ['admin.preset_send_error'] = 'Could not request preset change: %s',
    ['admin.title'] = 'Manage server',
    ['admin.players_note'] = 'Warn, kick or ban',
    ['admin.tracks'] = 'Tracks',
    ['admin.no_vote'] = 'No vote in progress',
    ['admin.vote_active'] = 'Voting: %s',
    ['admin.presets_note'] = 'Sets the available cars',
    ['admin.preset_pick'] = 'Pick another preset',
    ['admin.preset_pick_note'] = 'Changing it restarts the server',
    ['admin.preset_change'] = 'Switch to “%s”',
    ['admin.preset_kicks'] = 'Disconnects all %d drivers',
    ['admin.preset_kicks_one'] = 'Disconnects you from the server',

    ['players.manage'] = 'Manage %d players',
    ['players.title'] = 'Players',
    ['players.you'] = 'You',
    ['players.watch'] = 'Spectate',
    ['players.unwatch'] = 'Stop watching',
    ['players.warn'] = 'Warn',
    ['players.kick'] = 'Kick',
    ['players.ban'] = 'Ban',
    ['players.confirm_kick'] = 'Kick %s?',
    ['players.confirm_ban'] = 'Ban %s?',
    ['players.reason_blocking'] = 'Do not block the track',
    ['players.reason_behaviour'] = 'Inappropriate behaviour',
    ['players.custom_hint'] = 'Another message',
    ['players.send'] = 'Send',
    ['players.gone'] = '%s is no longer on the server.',
    ['players.send_error'] = 'Could not send the action: %s',
    ['players.warning_title'] = 'Notice from an administrator, only for you',
    ['players.manage_one'] = 'Manage players',
    ['players.close'] = 'Close window',
    ['players.warned'] = 'Warning sent to %s.',
    ['players.short_blocking'] = 'Blocking track',
    ['players.short_behaviour'] = 'Behaviour',
    ['players.confirm_kick_note'] = 'They will leave the server now, but can join again.',
    ['players.confirm_ban_note'] = 'They will leave the server and will not be able to join again. To only remove them now, use Kick.',
    ['players.do_kick'] = 'Kick %s',
    ['players.do_ban'] = 'Ban %s',

    ['settings.appearance'] = 'Appearance',
    ['settings.language'] = 'Language',
    ['settings.accent'] = 'Color',
    ['settings.opacity'] = 'Background opacity',
    ['settings.position'] = 'On-screen position',
    ['settings.position_hint'] = 'Or drag the menu by its header',
    ['settings.toggle_key'] = 'Key to open the menu',
    ['settings.toggle_key_prompt'] = 'Press a letter, number or F1–F12 to assign it.',
    ['settings.toggle_key_saved'] = 'Menu toggle key set to %s.',
    ['settings.close_gas'] = 'Close the menu when accelerating',
    ['settings.saved'] = 'Changes save automatically. ClippingPoint %s',
    ['settings.reset'] = 'Reset',
    ['settings.reset_hint'] = 'Original color, opacity and position',
  },
  es = {
    ['color.green'] = 'Verde',
    ['color.purple'] = 'Morado',
    ['color.orange'] = 'Naranja',
    ['color.blue'] = 'Azul',
    ['color.red'] = 'Rojo',

    ['nav.drive'] = 'Conducir',
    ['nav.server'] = 'Servidor',

    ['menu.close'] = 'Cerrar',
    ['menu.driver'] = '%d piloto',
    ['menu.drivers'] = '%d pilotos',

    ['tab.car'] = 'Coche y skin',
    ['tab.track'] = 'Circuito',
    ['tab.layouts'] = 'Layouts',
    ['tab.teleport'] = 'Teletransporte',
    ['tab.settings'] = 'Ajustes',
    ['tab.admin'] = 'Administrar',
    ['tab.ghost'] = 'Fantasma',
    ['tab.spectate'] = 'Espectador',
    ['tab.competition'] = 'Competición',

    ['welcome.title'] = 'Bienvenido a',
    ['welcome.key'] = 'Pulsa %s para abrir el menú',
    ['welcome.note'] = 'Coches, skins, circuitos y más, sin salir de la pista',

    ['common.retry'] = 'Reintentar',
    ['common.unavailable'] = 'no disponible',
    ['common.loading'] = 'Cargando...',
    ['common.cancel'] = 'Cancelar',
    ['common.change'] = 'Cambiar',
    ['common.decimal'] = ',',
    ['common.no_results'] = 'Sin resultados.',
    ['common.reload'] = 'Recargar la lista',
    ['common.works_closed'] = 'Funciona con el menú cerrado',

    ['plugin.connection_warning'] = 'No se puede conectar con el plugin de ClippingPoint del servidor. Puede que no esté instalado o activado.',

    ['car.title'] = 'Coches del servidor',
    ['car.loading'] = 'Consultando los coches disponibles...',
    ['car.empty'] = 'El servidor no tiene coches configurados en el entry list.',
    ['car.free'] = '%d de %d libres',
    ['car.reconnect_note'] = 'Te reconecta al servidor',
    ['car.count'] = '%d modelos',
    ['car.apply'] = 'Cambiar a este coche',
    ['car.no_slots'] = 'No quedan plazas libres',
    ['car.list_error'] = 'Lista de coches: %s',
    ['car.invalid'] = 'No se ha podido cambiar de coche: selección no válida.',
    ['car.change_error'] = 'Cambio de coche',
    ['car.view_car'] = 'Cambiar de coche',
    ['car.view_skin'] = 'Cambiar de skin',
    ['car.count_one'] = '1 modelo',
    ['car.full'] = 'Sin plazas',
    ['car.yours'] = 'Tu coche',
    ['car.pick'] = 'Elige un coche',

    ['skin.title'] = 'Skins de tu %s',
    ['skin.local_only'] = 'Solo tú ves el cambio',
    ['skin.not_found'] = 'No se han encontrado skins de este coche. Comprueba que está instalado en tu carpeta de Assetto Corsa.',
    ['skin.apply'] = 'Aplicar skin',
    ['skin.invalid'] = 'No se ha podido aplicar: skin no válida.',
    ['skin.local_applied'] = 'Skin puesta: %s. Solo la ves tú.',
    ['skin.apply_error'] = 'Error al aplicar la skin: %s',
    ['skin.folder_missing'] = 'No se encuentra la carpeta local de la skin.',
    ['skin.textures_missing'] = 'La carpeta no contiene texturas compatibles.',
    ['skin.car_missing'] = 'No se encontró el coche local.',
    ['skin.unsupported'] = 'Esta versión de CSP no permite cambiar skins localmente.',
    ['skin.reset_unsupported'] = 'Esta versión de CSP no permite restablecer la skin local.',
    ['skin.filter'] = 'Buscar entre %d skins',
    ['skin.applied'] = 'Puesta ahora',
    ['skin.apply_note'] = 'Se aplica al momento, sin reconectar',

    ['track.changing'] = 'Cambiando de circuito',
    ['track.changing_preset'] = 'Cambiando de preset',
    ['track.restart'] = 'El servidor se reinicia en %d s. Vuelve a entrar al servidor.',
    ['track.vote_active'] = 'Votación en curso',
    ['track.proposer'] = 'Lo propone %s',
    ['track.action_error'] = 'No se pudo enviar la acción de votación: %s',
    ['track.yes'] = 'A favor',
    ['track.no'] = 'En contra',
    ['track.propose_title'] = 'Proponer otro circuito',
    ['track.cooldown'] = 'Podrás proponer otro en %d s',
    ['track.loading_list'] = 'Cargando la lista de circuitos...',
    ['track.filter_hint'] = 'Buscar circuito',
    ['track.more_results'] = 'Hay más resultados: afina la búsqueda.',
    ['track.default_layout'] = 'Principal',
    ['track.propose'] = 'Proponer y votar',
    ['track.already_current'] = 'Ya estáis en este circuito',
    ['track.list_error'] = 'Lista de circuitos: %s',
    ['track.propose_hint'] = 'Los pilotos conectados votan el cambio',
    ['track.layout_count'] = '%d trazados',
    ['track.layout_count_one'] = '%d trazado',
    ['track.here'] = 'Estáis aquí',
    ['track.pick'] = 'Elige un circuito',
    ['track.restart_note'] = 'Si se aprueba, el servidor se reinicia',
    ['track.you_are_at'] = 'Ahora estáis en %s',
    ['track.vote_question'] = '¿Cambiar a %s?',
    ['track.seconds'] = '%d s',
    ['track.votes_needed'] = 'de %d votos necesarios',
    ['track.votes_against'] = '%d en contra',
    ['track.wait_vote'] = 'Podréis proponer otro circuito cuando termine esta votación.',

    ['change.track'] = 'Cambio de circuito',
    ['change.preset'] = 'Cambio de preset',
    ['change.generic'] = 'El servidor cambia a',
    ['change.now'] = 'El servidor se está reiniciando...',
    ['change.track_hint'] = 'Si no vuelves a entrar automáticamente, reconéctate al servidor.',
    ['change.preset_hint'] = 'Se te desconectará: vuelve a entrar desde Content Manager y elige coche.',
    ['change.generic_hint'] = 'El servidor se va a reiniciar.',

    ['layouts.title'] = 'Layouts de %s',
    ['layouts.track_unavailable'] = 'No se pudo determinar el circuito actual desde el servidor.',
    ['layouts.loading'] = 'Cargando layouts para este circuito...',
    ['layouts.load_error'] = 'No se pudieron cargar los layouts: %s',
    ['layouts.load_error_short'] = 'No se pudo cargar la lista de layouts.',
    ['layouts.empty'] = 'No hay layouts disponibles para este circuito.',
    ['layouts.download'] = 'Descargar',
    ['layouts.browser_opened'] = 'Descarga abierta en tu navegador: %s. Guárdalo en %s',
    ['layouts.open_unsupported'] = 'Este contexto de script de CSP no puede abrir un navegador externo.',
    ['layouts.open_rejected'] = 'CSP rechazó la solicitud para abrir el navegador.',
    ['layouts.open_error'] = 'No se pudo abrir la descarga del layout: %s',
    ['layouts.hint'] = 'Zonas de drift para DriftZonesEditor',
    ['layouts.how'] = 'Cómo instalarlo',
    ['layouts.step_1'] = 'Pulsa Descargar: se abre tu navegador.',
    ['layouts.step_2'] = 'Guarda el archivo en esta carpeta del juego:',
    ['layouts.pick'] = 'Elige un layout',
    ['layouts.pick_note'] = 'Se descarga con tu navegador',

    ['teleport.save'] = 'Guardar aquí el punto',
    ['teleport.return'] = 'Volver al punto',
    ['teleport.pits'] = 'Ir a boxes',
    ['teleport.save_error'] = 'No se pudo guardar el punto',
    ['teleport.saved'] = 'Punto guardado',
    ['teleport.no_point'] = 'No hay punto guardado',
    ['teleport.action_error'] = 'Teletransporte',
    ['teleport.pits_error'] = 'Teletransporte a boxes',
    ['teleport.point'] = 'Tu punto de reaparición',
    ['teleport.has_point'] = 'Guardado',
    ['teleport.no_point_pill'] = 'Sin guardar',
    ['teleport.save_new'] = 'Guardar aquí un punto nuevo',
    ['teleport.key'] = 'Tecla para volver al punto',
    ['teleport.pits_title'] = 'Boxes',
    ['teleport.pits_note'] = 'Lleva tu coche a boxes',

    ['ghost.start'] = 'Grabar vuelta',
    ['ghost.stop'] = 'Parar',
    ['ghost.confirm_title'] = '¿Guardar esta vuelta?',
    ['ghost.confirm_text'] = 'La salida parada se ha recortado a 1 s.',
    ['ghost.confirm_save'] = 'Guardar',
    ['ghost.confirm_discard'] = 'Descartar',
    ['ghost.pending'] = 'Vuelta sin guardar: %s',
    ['ghost.recording'] = 'Grabando: %s',
    ['ghost.active'] = 'En pista: %s',
    ['ghost.none'] = 'No hay ningún fantasma en pista.',
    ['ghost.unload'] = 'Quitar',
    ['ghost.saved_title'] = 'Vueltas guardadas en este circuito',
    ['ghost.empty'] = 'Todavía no hay vueltas guardadas en este circuito.',
    ['ghost.loaded'] = 'En pista',
    ['ghost.load'] = 'Correr contra ella',
    ['ghost.delete'] = 'Borrar',
    ['ghost.confirm_delete'] = '¿Borrar?',
    ['ghost.list_error'] = 'Vueltas guardadas: %s',
    ['ghost.action_error'] = 'No se pudo enviar la acción del fantasma: %s',
    ['ghost.saved'] = 'Vuelta guardada (%s). Cárgala para correr contra ella.',
    ['ghost.hud_rec'] = 'Grabando',
    ['ghost.err.1'] = 'Los fantasmas son solo para administradores.',
    ['ghost.err.2'] = 'Conéctate con un coche antes de grabar.',
    ['ghost.err.3'] = 'Ya se está grabando una vuelta.',
    ['ghost.err.4'] = 'Esa vuelta es demasiado corta para guardarla.',
    ['ghost.err.5'] = 'No hay plaza libre de ese coche en el servidor. Libera una primero.',
    ['ghost.err.6'] = 'Esa vuelta ya no existe en este circuito.',
    ['ghost.err.7'] = 'No se está grabando nada.',
    ['ghost.err.8'] = 'No hay ninguna vuelta grabada pendiente de guardar.',
    ['ghost.hint'] = 'Graba una vuelta y corre contra ella',
    ['ghost.also_key'] = 'También con',
    ['ghost.recorded_by'] = 'Grabada por %s',
    ['ghost.pick'] = 'Elige una vuelta',
    ['ghost.replaces'] = 'Sustituye al fantasma actual',
    ['ghost.appears'] = 'Aparece en pista para todos',
    ['ghost.is_active'] = 'Ya está en pista',

    ['spectate.hint'] = 'Cámara de dron. Tu coche se va a boxes',
    ['spectate.watching'] = 'Viendo a %s',
    ['spectate.with'] = 'En el plano con %s',
    ['spectate.stop'] = 'Dejar de ver',
    ['spectate.show_pedals'] = 'Mostrar pedales',
    ['spectate.show_wheel'] = 'Mostrar volante',
    ['spectate.height'] = 'Altura de la cámara',
    ['spectate.pitch'] = 'Inclinación',
    ['spectate.empty'] = 'Ahora mismo no hay otros pilotos en el servidor.',
    ['spectate.live'] = 'En cámara',
    ['spectate.start'] = 'Ver a %s',
    ['spectate.companion_auto'] = 'El más cercano',
    ['spectate.companion_manual'] = 'Elegir',
    ['spectate.pits_note'] = 'Tu coche se irá a boxes',
    ['spectate.not_available'] = 'Ese piloto ya no está disponible.',
    ['spectate.target_left'] = 'El piloto que estabas viendo se ha ido. Cámara devuelta.',
    ['spectate.camera_error'] = 'No se pudo controlar la cámara (%s). Se usa la de persecución.',
    ['spectate.camera_lost'] = 'Otro script ha tomado la cámara. Se deja de espectar.',
    ['spectate.hud_focus'] = 'Ver',
    ['spectate.hud_gas'] = 'Gas',
    ['spectate.hud_brake'] = 'Freno',
    ['spectate.hud_clutch'] = 'Embrague',
    ['spectate.hud_handbrake'] = 'F. mano',
    ['spectate.hud_gear'] = 'marcha',
    ['spectate.hud_angle'] = 'ángulo',
    ['spectate.ghost_waiting'] = 'Fantasma: esperando la siguiente pasada',
    ['spectate.ghost_note'] = 'Esta pasada no tiene freno, embrague ni freno de mano: solo se guardan en las grabadas con el menú y el plugin del servidor actualizados.',
    ['spectate.title'] = 'Ver a otro piloto',
    ['spectate.on_camera'] = 'En cámara',
    ['spectate.second_car'] = 'Segundo coche',
    ['spectate.pin'] = 'Fijar',
    ['spectate.second_car_label'] = 'Segundo coche en el plano',
    ['spectate.start_none'] = 'Ver',
    ['spectate.pick'] = 'Elige un piloto',

    ['comp.action_error'] = 'No se pudo enviar la acción de la competición: %s',
    ['comp.none'] = 'Ahora mismo no hay ninguna competición de drift.',
    ['comp.create_hint'] = 'Abre una competición: todos los pilotos reciben una invitación. Tú serás el juez: inscripciones, puntos de clasificación, cuadro y salidas se llevan desde el panel de juez, que también funciona sobre la cámara de espectador.',
    ['comp.create'] = 'Crear competición',
    ['comp.phase_registration'] = 'Inscripción',
    ['comp.phase_qualifying'] = 'Clasificación',
    ['comp.phase_bracket'] = 'Batallas',
    ['comp.open_panel'] = 'Abrir panel de juez',
    ['comp.hide_panel'] = 'Ocultar panel',
    ['comp.cancel'] = 'Cancelar competición',
    ['comp.confirm_cancel'] = 'Sí, cancelarla',
    ['comp.key_title'] = 'Abrir con el menú cerrado',
    ['comp.join'] = 'Participar',
    ['comp.decline'] = 'Ahora no',
    ['comp.leave'] = 'Salir',
    ['comp.you_joined'] = 'Estás inscrito',
    ['comp.you_declined'] = 'Dijiste que no, pero aún puedes unirte',
    ['comp.your_rank'] = 'Vas en el puesto %d',
    ['comp.spectator'] = 'No participas',
    ['comp.judge_offline'] = 'El juez no está conectado.',
    ['comp.take_over'] = 'Ser el juez',
    ['comp.open_view'] = 'Ver resultados',
    ['comp.hide_view'] = 'Ocultar resultados',
    ['comp.registered'] = '%d pilotos inscritos',
    ['comp.no_entrants'] = 'Todavía no hay pilotos.',
    ['comp.declined_list'] = 'Han rechazado: %s',
    ['comp.registration_hint'] = 'Al empezar se cierra la inscripción',
    ['comp.start_qualifying'] = 'Empezar clasificación',
    ['comp.judge_title'] = 'Panel de juez',
    ['comp.on_start'] = 'En la salida',
    ['comp.go'] = 'Dar la salida',
    ['comp.call'] = 'Llamar',
    ['comp.watch'] = 'Ver con la cámara',
    ['comp.remove'] = 'Quitar',
    ['comp.tie_up'] = 'Empate: subir a este piloto',
    ['comp.offline'] = '(desconectado)',
    ['comp.not_on_track'] = '%s no está en el servidor ahora mismo.',
    ['comp.col_driver'] = 'Piloto',
    ['comp.col_run'] = 'Pasada %d',
    ['comp.col_best'] = 'Mejor',
    ['comp.score_invalid'] = 'Los puntos van de 0 a 100 (con un decimal).',
    ['comp.mode_byes'] = 'Byes',
    ['comp.top_hint'] = 'Los %d últimos quedan fuera',
    ['comp.byes_hint'] = 'Los %d mejores pasan directos',
    ['comp.close_qualifying'] = 'Generar cuadro',
    ['comp.round_top'] = 'Top %d',
    ['comp.round_quarter'] = 'Cuartos',
    ['comp.round_semi'] = 'Semifinales',
    ['comp.round_final'] = 'Final',
    ['comp.round_third'] = 'Tercer puesto',
    ['comp.bye'] = 'Bye',
    ['comp.omt_badge'] = 'OMT %d',
    ['comp.omt_count'] = 'One More Time %d',
    ['comp.select_battle'] = 'Selecciona una batalla en el cuadro.',
    ['comp.battle_waiting'] = 'Esperando a las batallas anteriores.',
    ['comp.battle_won'] = 'Ganador: %s',
    ['comp.bye_pass'] = '%s pasa directo (bye).',
    ['comp.battle_order'] = 'Pasada 1: lidera %s. Pasada 2: lidera %s',
    ['comp.third_first'] = 'Haz antes la batalla por el tercer puesto.',
    ['comp.omt'] = 'Repetir (OMT)',
    ['comp.close_competition'] = 'Cerrar competición',
    ['comp.invite_title'] = '¿Participas en la competición?',
    ['comp.invite_text'] = '%s ha abierto una competición de drift.',
    ['comp.lights_ready'] = 'Preparados',
    ['comp.lights_go'] = '¡Ya!',
    ['comp.podium_title'] = 'Podio',
    ['comp.n_qualifying'] = 'Empieza la clasificación',
    ['comp.n_called_you'] = 'Te llaman a la línea de salida',
    ['comp.n_called'] = '%s a la línea de salida',
    ['comp.n_score'] = '%s · pasada %d: %s puntos',
    ['comp.n_bracket'] = 'Clasificación cerrada: el cuadro está listo',
    ['comp.n_battle'] = 'Batalla: %s contra %s, a la salida',
    ['comp.n_battle_you_lead'] = 'Tu batalla contra %s: a la salida, lideras',
    ['comp.n_battle_you_chase'] = 'Tu batalla contra %s: a la salida, persigues',
    ['comp.n_winner'] = '%s gana a %s',
    ['comp.n_omt'] = 'One More Time: %s contra %s',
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
    ['comp.err.8'] = 'Haz antes la batalla por el tercer puesto.',
    ['comp.err.9'] = 'Todos los pilotos necesitan las dos pasadas puntuadas.',
    ['comp.err.10'] = 'Tamaño de cuadro no válido para el número de pilotos.',
    ['comp.err.11'] = 'El juez sigue conectado.',
    ['comp.err.12'] = 'La competición está llena.',
    ['comp.err.13'] = 'Hacen falta al menos 2 pilotos.',
    ['comp.err.14'] = 'El juez no puede ser piloto de la competición.',
    ['comp.heading'] = 'Competición de drift',
    ['comp.judge'] = 'Juez: %s',
    ['comp.you_judge'] = 'Eres el juez',
    ['comp.you_judge_note'] = 'Puntos, llamadas a pista y batallas',
    ['comp.keep'] = 'No',
    ['comp.you_joined_note'] = 'Espera a que empiece la clasificación',
    ['comp.registration_open'] = 'La inscripción está abierta',
    ['comp.your_best'] = 'Tu mejor pasada: %s',
    ['comp.spectator_note'] = 'Puedes seguir los resultados',
    ['comp.registered_one'] = '1 piloto inscrito',
    ['comp.registration_ready'] = '¿Estáis todos?',
    ['comp.watch_short'] = 'Ver',
    ['comp.more'] = 'Más acciones',
    ['comp.missing'] = 'Faltan %d pasadas',
    ['comp.missing_one'] = 'Falta 1 pasada',
    ['comp.missing_note'] = 'Puntúalas para generar el cuadro',
    ['comp.tied'] = 'Hay empates',
    ['comp.tied_note'] = 'Ordénalos con la flecha',
    ['comp.ready'] = 'Todo puntuado',
    ['comp.ready_note'] = 'Pasan todos los pilotos',
    ['comp.byes_none'] = 'No sobra ningún hueco: sin byes',
    ['comp.to_be_decided'] = 'Por decidir',
    ['comp.versus'] = '%s contra %s',
    ['comp.watch_battle'] = 'Ver batalla',
    ['comp.call_battle'] = 'Llamar a la salida',
    ['comp.both_on_start'] = 'Los dos en la salida',
    ['comp.who_wins'] = '¿Quién gana?',
    ['comp.finished'] = 'Competición terminada',
    ['comp.finished_note'] = 'Al cerrarla desaparece para todos',
    ['comp.leads'] = 'Lidera',
    ['comp.chases'] = 'Persigue',

    ['admin.cancel'] = 'Cancelar votación',
    ['admin.reload'] = 'Recargar la lista de circuitos',
    ['admin.send_error'] = 'No se pudo enviar: %s',
    ['admin.presets'] = 'Preset del servidor',
    ['admin.presets_error'] = 'Lista de presets: %s',
    ['admin.presets_empty'] = 'No se encontraron presets en el servidor.',
    ['admin.preset_current'] = 'Activo',
    ['admin.preset_apply'] = 'Cambiar y reiniciar',
    ['admin.preset_sent'] = 'Solicitud enviada. El servidor avisará del reinicio.',
    ['admin.preset_send_error'] = 'No se pudo solicitar el cambio de preset: %s',
    ['admin.title'] = 'Administrar servidor',
    ['admin.players_note'] = 'Advertir, expulsar o banear',
    ['admin.tracks'] = 'Circuitos',
    ['admin.no_vote'] = 'No hay ninguna votación en curso',
    ['admin.vote_active'] = 'Se vota: %s',
    ['admin.presets_note'] = 'Define los coches disponibles',
    ['admin.preset_pick'] = 'Elige otro preset',
    ['admin.preset_pick_note'] = 'El servidor se reinicia al cambiarlo',
    ['admin.preset_change'] = 'Cambiar a «%s»',
    ['admin.preset_kicks'] = 'Desconecta a los %d pilotos',
    ['admin.preset_kicks_one'] = 'Te desconecta del servidor',

    ['players.manage'] = 'Gestionar %d jugadores',
    ['players.title'] = 'Jugadores',
    ['players.you'] = 'Tú',
    ['players.watch'] = 'Espectar',
    ['players.unwatch'] = 'Dejar de ver',
    ['players.warn'] = 'Advertir',
    ['players.kick'] = 'Expulsar',
    ['players.ban'] = 'Banear',
    ['players.confirm_kick'] = '¿Expulsar a %s?',
    ['players.confirm_ban'] = '¿Banear a %s?',
    ['players.reason_blocking'] = 'No bloquees la pista',
    ['players.reason_behaviour'] = 'Comportamiento inadecuado',
    ['players.custom_hint'] = 'Otro mensaje',
    ['players.send'] = 'Enviar',
    ['players.gone'] = '%s ya no está en el servidor.',
    ['players.send_error'] = 'No se pudo enviar la acción: %s',
    ['players.warning_title'] = 'Aviso de un administrador, solo para ti',
    ['players.manage_one'] = 'Gestionar jugadores',
    ['players.close'] = 'Cerrar ventana',
    ['players.warned'] = 'Advertencia enviada a %s.',
    ['players.short_blocking'] = 'Bloquear pista',
    ['players.short_behaviour'] = 'Comportamiento',
    ['players.confirm_kick_note'] = 'Saldrá del servidor ahora, pero podrá volver a entrar.',
    ['players.confirm_ban_note'] = 'Saldrá del servidor y no podrá volver a entrar. Si solo quieres echarlo ahora, usa Expulsar.',
    ['players.do_kick'] = 'Expulsar a %s',
    ['players.do_ban'] = 'Banear a %s',

    ['settings.appearance'] = 'Apariencia',
    ['settings.language'] = 'Idioma',
    ['settings.accent'] = 'Color',
    ['settings.opacity'] = 'Opacidad del fondo',
    ['settings.position'] = 'Posición en pantalla',
    ['settings.position_hint'] = 'O arrastra el menú por la cabecera',
    ['settings.toggle_key'] = 'Tecla para abrir el menú',
    ['settings.toggle_key_prompt'] = 'Pulsa una letra, número o F1–F12 para asignarla.',
    ['settings.toggle_key_saved'] = 'Tecla del menú asignada: %s.',
    ['settings.close_gas'] = 'Cerrar el menú al acelerar',
    ['settings.saved'] = 'Los cambios se guardan solos. ClippingPoint %s',
    ['settings.reset'] = 'Restablecer',
    ['settings.reset_hint'] = 'Color, opacidad y posición originales',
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
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, PAD = 460, 22
local DIM = rgbm(0, 0, 0, 0.6)

-- Llamar lo ultimo, despues de adminPlayers.draw(): tiene que quedar por encima de todo.
function M.draw()
  local c = players.pending()
  if not c then return end
  local sw, sh = K.screenSize()
  local w = WIDTH - PAD * 2
  local title = I18N.get('players.confirm_' .. c.action, c.player.name)
  local note = I18N.get('players.confirm_' .. c.action .. '_note')
  local titleH, noteH = K.wrapHeight(title, w, 19, K.SEMIBOLD), K.wrapHeight(note, w, 15)
  local height = 20 + titleH + 10 + noteH + 18 + 36 + 20
  local x, y = math.floor((sw - WIDTH) / 2), math.floor((sh - height) / 2)

  K.window('clippingpoint/admin_confirm', 0, 0, sw, sh, { bg = DIM, border = rgbm(0, 0, 0, 0), rounding = 0 }, function()
    -- Fondo casi opaco aunque el menu sea transparente: es una decision importante.
    K.rect(x, y, WIDTH, height, rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.96)), 14)
    K.outline(x, y, WIDTH, height, C.border, 14)
    local left, top = x + PAD, y + 20
    top = top + K.wrap(title, left, top, w, 19, C.text, K.SEMIBOLD) + 10
    top = top + K.wrap(note, left, top, w, 15, C.dim) + 18
    local half = (w - 10) / 2
    if K.button('confirm_cancel', I18N.get('common.cancel'), left, top, half, 36) then players.cancel() end
    if K.button('confirm_ok', I18N.get('players.do_' .. c.action, c.player.name), left + half + 10, top, half, 36,
        { kind = 'primary', disabled = not players.canConfirm() }) then
      players.confirm()
    end
  end)
end

return M
end

-- ===== modulo: ui/admin_players (src/ui/admin_players.lua) =====
__modules['ui/admin_players'] = function()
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
end

-- ===== modulo: ui/admin_warning (src/ui/admin_warning.lua) =====
__modules['ui/admin_warning'] = function()
-- Cuadro con la advertencia de un administrador. El servidor solo se la manda al piloto advertido,
-- asi que nadie mas la ve. Sale aunque el menu este cerrado.
local players = import('features/players')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 460

function M.draw()
  local text = players.warningText()
  if not text then return end
  local textW = WIDTH - 82
  local textH = K.wrapHeight(text, textW, 19, K.SEMIBOLD)
  local height = textH + 50
  local x, y = K.placeCenter(WIDTH, height)
  K.window('clippingpoint/admin_warning', x, y, WIDTH, height, { passive = true }, function()
    K.edge(height, C.amber)
    if not K.icon('warning', 38, height / 2, 30, T.hex('ffcf4d')) then
      K.textCenter('!', 38, height / 2, 34, T.hex('ffcf4d'), K.BOLD)
    end
    K.text(I18N.get('players.warning_title'), 64, 24, 13, C.dim, nil, textW)
    K.wrap(text, 64, 35, textW, 19, C.text, K.SEMIBOLD)
  end)
end

return M
end

-- ===== modulo: ui/change_notice (src/ui/change_notice.lua) =====
__modules['ui/change_notice'] = function()
-- Aviso para todos de que el servidor cambia de circuito o de preset (se ve aunque el menu este cerrado).
local mv = import('features/mapvote')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 460
local GRACE = 10 -- segundos que se mantiene tras la cuenta atras si el servidor ya no responde

function M.draw()
  local change = mv.data.change
  if not change then return end
  local left = change.endsAt - os.clock()
  if left < -GRACE then return end

  local kind = (change.kind == 'track' or change.kind == 'preset') and change.kind or 'generic'
  local name = kind == 'preset' and change.name or mv.cleanName(change.name)
  local hint = left <= 0 and I18N.get('change.now') or I18N.get('change.' .. kind .. '_hint')
  local textW = WIDTH - 40
  local nameH = K.wrapHeight(name, textW - 90, 19, K.SEMIBOLD)
  local height = 14 + 20 + nameH + 10 + 8 + 10 + K.wrapHeight(hint, textW, 13) + 14

  local x, y = K.placeCenter(WIDTH, height)
  K.window('clippingpoint/change_notice', x, y, WIDTH, height, { passive = true }, function()
    K.edge(height, C.amber)
    K.text(I18N.get('change.' .. kind), 22, 24, 13, C.dim)
    K.wrap(name, 22, 34, textW - 90, 19, C.text, K.SEMIBOLD)
    if left > 0 then
      K.textRight(I18N.get('track.seconds', math.ceil(left)), WIDTH - 18, 34, 34, C.text, K.BOLD)
    end
    K.progress(22, 44 + nameH, textW, left / math.max(1, change.total or left), C.amber)
    K.wrap(hint, 22, 62 + nameH, textW, 13, C.dim)
  end)
end

return M
end

-- ===== modulo: ui/comp_bracket (src/ui/comp_bracket.lua) =====
__modules['ui/comp_bracket'] = function()
-- Cuadro de eliminacion de la competicion: rondas en columnas (con scroll si no caben) y, para el
-- juez, las acciones de la batalla elegida (camara, llamar a la salida, salida, ganador, OMT).
local core = import('core')
local comp = import('features/competition')
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

-- Con estas medidas el Top 8 (3 columnas) cabe sin scroll horizontal en la ventana del juez.
local CARD_W, ROW_H, COL_GAP, ROW_GAP = 168, 28, 50, 13
local CARD_H = ROW_H * 2 + 1
local UNIT = CARD_H + ROW_GAP
local HEAD_H = 28
local THIRD_GAP = 52
local SCROLLBAR = 16
local WIRE = T.hex('565b69')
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

-- ------------------------------------------------------------------ cuadro
local function columnX(round) return round * (CARD_W + COL_GAP) end
local function centerY(round, slot) return HEAD_H - ROW_GAP / 2 + (slot + 0.5) * 2 ^ round * UNIT end

local function drawDriver(battle, id, x, y)
  local cy = y + ROW_H / 2
  if id == 0 then
    K.text(battle.bye and I18N.get('comp.bye') or I18N.get('comp.to_be_decided'), x + 32, cy, 15, C.dim)
    return
  end
  local e = comp.entrant(id)
  local decided, won = battle.winner ~= 0, battle.winner == id
  -- Marca de quien lidera la primera pasada (solo mientras no hay ganador).
  if not decided and battle.leader == id and battle.a ~= 0 and battle.b ~= 0 then
    K.rect(x + 3, cy - 8, 3, 16, C.accentHi, 1)
  end
  if e and e.seed > 0 then K.text(tostring(e.seed), x + 11, cy, 13, C.dim) end
  if won then K.icon('check', x + CARD_W - 16, cy, 14, T.hex('6fe09b')) end
  K.text(comp.name(id), x + 32, cy, 15, decided and not won and C.faint or C.text, won and K.SEMIBOLD or nil,
      CARD_W - 42 - (won and 20 or (battle.omt > 0 and not decided and 56 or 0)))
end

local function drawCard(battle, x, y)
  local called = data.state.calledBattle == battle.id
  local pressed, hovered = K.hit('battle_' .. battle.id, x, y, CARD_W, CARD_H)
  if pressed then data.selectedBattle = battle.id end
  K.rect(x, y, CARD_W, CARD_H, hovered and C.buttonHi or T.hex('22252f'), 8)
  if called then K.rect(x, y, CARD_W, CARD_H, C.accentStrong, 8) end
  K.line(x + 1, y + ROW_H + 0.5, x + CARD_W - 1, y + ROW_H + 0.5)
  drawDriver(battle, battle.a, x, y)
  drawDriver(battle, battle.b, x, y + ROW_H + 1)
  if battle.omt > 0 and battle.winner == 0 then
    K.pill(I18N.get('comp.omt_badge', battle.omt), x + CARD_W - 6, y + CARD_H / 2, 'amber')
  end
  if called then
    K.outline(x - 1, y - 1, CARD_W + 2, CARD_H + 2, C.accentHi, 9, 2)
  elseif data.selectedBattle == battle.id then
    K.outline(x - 1, y - 1, CARD_W + 2, CARD_H + 2, C.dim, 9, 2)
  end
end

-- Dibuja el cuadro en (x, y) con un alto maximo. Devuelve la y inferior.
function M.drawBracket(x, y, w, maxHeight)
  local b = data.state and data.state.bracket
  if not b then return y end
  local rounds, size = b.rounds, b.size
  local third
  for _, battle in ipairs(b.battles) do
    if battle.third then third = battle end
  end
  local thirdTop = centerY(rounds - 1, 0) + CARD_H / 2 + THIRD_GAP
  local contentW = columnX(rounds) - COL_GAP
  local contentH = HEAD_H + size / 2 * UNIT - ROW_GAP + 4
  if third then contentH = math.max(contentH, thirdTop + CARD_H + 4) end

  -- 2 px de margen alrededor para que quepa el contorno de la batalla elegida.
  local scrollsX = contentW > w
  local height = math.min(contentH + (scrollsX and SCROLLBAR or 0), maxHeight)
  local scrolls = scrollsX or contentH > height
  K.child('cp_comp_bracket', x - 2, y, w + 4, height, scrolls and SCROLL_FLAGS or K.FIXED_FLAGS, function()
    for r = 0, rounds - 1 do
      K.text(M.roundName(size, r), 2 + columnX(r), 10, 13, C.dim, K.SEMIBOLD)
    end
    -- Lineas primero, para que queden debajo de las tarjetas.
    for _, battle in ipairs(b.battles) do
      if not battle.third and battle.round < rounds - 1 then
        local fromX, fromY = 2 + columnX(battle.round) + CARD_W, centerY(battle.round, battle.slot)
        local toX, toY = 2 + columnX(battle.round + 1), centerY(battle.round + 1, math.floor(battle.slot / 2))
        local middle = fromX + COL_GAP / 2
        K.line(fromX, fromY, middle, fromY, WIRE, 2)
        K.line(middle, fromY, middle, toY, WIRE, 2)
        K.line(middle, toY, toX, toY, WIRE, 2)
      end
    end
    for _, battle in ipairs(b.battles) do
      if not battle.third then
        drawCard(battle, 2 + columnX(battle.round), centerY(battle.round, battle.slot) - CARD_H / 2)
      end
    end
    if third then
      local left = 2 + columnX(rounds - 1)
      K.text(M.roundName(size, 0, true), left, thirdTop - 15, 13, C.dim, K.SEMIBOLD)
      drawCard(third, left, thirdTop)
    end
    if scrolls then
      ui.setCursor(vec2(contentW + 3, contentH - 1)) -- tamano del contenido para el scroll
      ui.dummy(vec2(1, 1))
    end
  end)
  return y + height
end

-- ------------------------------------------------------------------ batalla elegida
local function drawJudgeActions(battle, chaser, x, y, w)
  local a, b = battle.a, battle.b
  local locked = battle.blocked or comp.busy()
  local called = data.state.calledBattle == battle.id
  local counting = data.lights and os.clock() < data.lights.goAt + 1

  if battle.blocked then
    K.text(I18N.get('comp.third_first'), x, y + 9, 13, C.amberText, nil, w)
    y = y + 26
  end

  local label = I18N.get('comp.watch_battle')
  local width = K.buttonWidth(label, 36, 'eye')
  if K.button('battle_watch', label, x, y, width, 36, { icon = 'eye' }) then M.watch(battle.leader, chaser) end
  local left = x + width + 10
  if called then
    local text = I18N.get('comp.both_on_start')
    K.pill(text, left + K.pillWidth(text), y + 18, 'red')
  else
    label = I18N.get('comp.call_battle')
    if K.button('battle_call', label, left, y, K.buttonWidth(label, 36), 36, { kind = 'primary', disabled = locked }) then
      comp.callBattle(battle.id)
    end
  end
  if K.buttonRight('battle_go', I18N.get('comp.go'), x + w, y, 36,
      { kind = called and 'primary' or 'default', disabled = not called or counting or comp.busy() }) then
    comp.go()
  end
  y = y + 48

  K.text(I18N.get('comp.who_wins'), x, y + 9, 13, C.dim)
  y = y + 28
  local omtLabel = I18N.get('comp.omt')
  local omtW = K.buttonWidth(omtLabel, 46)
  local side = (w - omtW - 20) / 2
  if K.button('win_a', comp.name(a), x, y, side, 46, { disabled = locked }) then comp.winner(battle.id, 0) end
  if K.button('battle_omt', omtLabel, x + side + 10, y, omtW, 46, { disabled = comp.busy() }) then comp.omt(battle.id) end
  if K.button('win_b', comp.name(b), x + side + omtW + 20, y, side, 46, { disabled = locked }) then comp.winner(battle.id, 1) end
  return y + 46
end

-- Panel bajo el cuadro con la batalla elegida. Devuelve la y inferior.
function M.drawBattlePanel(x, y, w, judgeMode)
  local battle = comp.battle(data.selectedBattle)
  if not battle then
    K.text(I18N.get('comp.select_battle'), x, y + 12, 15, C.dim)
    return y + 24
  end
  local a, b = battle.a, battle.b
  local title, note = M.roundName(data.state.bracket.size, battle.round, battle.third), nil
  local chaser = battle.leader == a and b or a
  local open = battle.winner == 0 and a ~= 0 and b ~= 0
  if a ~= 0 and b ~= 0 then title = I18N.get('comp.versus', comp.name(a), comp.name(b)) end
  if battle.winner ~= 0 then
    note = I18N.get(battle.bye and 'comp.bye_pass' or 'comp.battle_won', comp.name(battle.winner))
  elseif open then
    note = I18N.get('comp.battle_order', comp.name(battle.leader), comp.name(chaser))
  else
    note = I18N.get('comp.battle_waiting')
  end
  local right = x + w
  if battle.omt > 0 and open then right = K.pill(I18N.get('comp.omt_count', battle.omt), right, y + 22, 'amber') - 10 end
  y = K.heading(title, note, x, y, right - x)
  if not judgeMode or not open then return y end
  return drawJudgeActions(battle, chaser, x, y + 12, w)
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
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

local WIDTH, HEADER_H, PAD = 640, 52, 18
local ROW_H, NOTE_H = 40, 28
local PHASES = { registration = 1, qualifying = 2, bracket = 3, finished = 4 }

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones.
local stored = ac.storage({ posX = 24, posY = 90 }, 'clippingPoint.compJudge.')
local window = { x = K.validNumber(stored.posX, 24), y = K.validNumber(stored.posY, 90), dragging = false }
local height = 600 -- el del contenido del ultimo fotograma

local function header(judgeMode)
  K.text(I18N.get(judgeMode and 'comp.judge_title' or 'comp.heading'), PAD, HEADER_H / 2, 19, C.text, K.SEMIBOLD, WIDTH - 130)
  if K.buttonRight('comp_close', '', WIDTH - 12, 11, 30, { icon = 'close' }) then
    if judgeMode then data.judgeOpen = false else data.viewerOpen = false end
  end
  if K.button('comp_min', '', WIDTH - 78, 11, 30, 30, { icon = data.judgeMin and 'plus' or 'minus' }) then
    data.judgeMin = not data.judgeMin
  end
  if not data.judgeMin then K.line(0, HEADER_H, WIDTH, HEADER_H) end
end

-- Barra de accion al pie de la ventana. draw(x, y, w) devuelve su alto.
local function footer(y, draw)
  K.line(0, y, WIDTH, y)
  return y + draw(PAD, y, WIDTH - PAD * 2)
end

-- Piloto llamado a la salida en la clasificacion, con el boton para dar la salida (semaforo).
local function calledCard(x, y, w)
  local id = data.state.calledEntrant
  if id == 0 then return y end
  K.card(x, y, w, 70, C.accentStrong)
  local counting = data.lights and os.clock() < data.lights.goAt + 1
  local go, left = K.buttonRight('called_go', I18N.get('comp.go'), x + w - 14, y + 12, 46,
      { kind = 'primary', disabled = counting or comp.busy() })
  local watch, watchLeft = K.buttonRight('called_watch', I18N.get('comp.watch_short'), left - 10, y + 20, 30, { icon = 'eye' })
  K.text(I18N.get('comp.on_start'), x + 14, y + 22, 13, C.dim)
  K.text(comp.name(id), x + 14, y + 44, 19, C.text, K.SEMIBOLD, watchLeft - x - 26)
  if go then comp.go() elseif watch then bracket.watch(id) end
  return y + 82
end

-- Quien ha rechazado la invitacion (solo los que siguen conectados).
local function declinedNames()
  local names = {}
  for _, sid in ipairs(data.state.declined or {}) do
    for i = 1, ac.getSim().carsCount - 1 do
      local car = ac.getCar(i)
      if car and car.isConnected and car.sessionID == sid then names[#names + 1] = ac.getDriverName(i) end
    end
  end
  return names
end

local function registration(x, y, w, room, judgeMode)
  local list = data.state.entrants or {}
  K.text(I18N.get(#list == 1 and 'comp.registered_one' or 'comp.registered', #list), x, y + 10, 15, C.text, K.SEMIBOLD)
  y = y + 32
  if #list == 0 then
    y = K.notice('reg_empty', I18N.get('comp.no_entrants'), nil, x, y, w)
  else
    local contentH = #list * (ROW_H + 4) - 4
    local listH = math.min(contentH, room - 170)
    K.list('cp_comp_reg', x, y, w, listH, contentH, function(width)
      for n, e in ipairs(list) do
        local rowY = (n - 1) * (ROW_H + 4)
        K.rect(0, rowY, width, ROW_H, C.card, 8)
        local right = width - 8
        if judgeMode then
          local pressed
          pressed, right = K.buttonRight('reg_remove_' .. e.id, I18N.get('comp.remove'), right, rowY + 6, 28, { disabled = comp.busy() })
          if pressed then comp.remove(e.id) end
        end
        local offline = e.sessionId < 0
        K.text(offline and e.name .. ' ' .. I18N.get('comp.offline') or e.name, 12, rowY + ROW_H / 2, 15,
            offline and C.dim or C.text, K.SEMIBOLD, right - 24)
      end
    end)
    y = y + listH
  end
  if not judgeMode then return y + 16 end

  local declined = declinedNames()
  if #declined > 0 then
    K.text(I18N.get('comp.declined_list', table.concat(declined, ', ')), x, y + 20, 13, C.dim, nil, w)
    y = y + 22
  end
  return footer(y + 16, function(fx, fy, fw)
    local pressed, left = K.buttonRight('start_qualifying', I18N.get('comp.start_qualifying'), fx + fw, fy + 14, 36,
        { kind = 'primary', disabled = #list < 2 or comp.busy() })
    K.pair(I18N.get('comp.registration_ready'), I18N.get('comp.registration_hint'), fx, fy + 32, left - fx - 12)
    if pressed then comp.startQualifying() end
    return 64
  end)
end

local MEDALS = { T.hex('ffcc33'), T.hex('ccd0d8'), T.hex('cc8040') }

local function finished(x, y, w, room, judgeMode)
  local podium = data.state.bracket and data.state.bracket.podium or {}
  local width = (w - 20) / 3
  for n = 1, 3 do
    if podium[n] and podium[n] ~= 0 then
      local left = x + (n - 1) * (width + 10)
      K.card(left, y, width, 44)
      ui.drawCircleFilled(vec2(left + 24, y + 22), 12, MEDALS[n], 24)
      K.textCenter(tostring(n), left + 24, y + 22, 14, C.capText, K.BOLD)
      K.text(comp.name(podium[n]), left + 46, y + 22, 15, C.text, K.SEMIBOLD, width - 56)
    end
  end
  y = bracket.drawBracket(x, y + 60, w, room - 60 - (judgeMode and 80 or 16)) + 16
  if not judgeMode then return y end
  return footer(y, function(fx, fy, fw)
    local pressed, left = K.buttonRight('close_competition', I18N.get('comp.close_competition'), fx + fw, fy + 14, 36,
        { kind = 'primary', disabled = comp.busy() })
    K.pair(I18N.get('comp.finished'), I18N.get('comp.finished_note'), fx, fy + 32, left - fx - 12)
    if pressed then comp.close() end
    return 64
  end)
end

-- Dibuja el contenido segun la fase. bottom = limite inferior de la ventana. Devuelve la y inferior.
local function body(judgeMode, bottom)
  local x, w, y = PAD, WIDTH - PAD * 2, HEADER_H + 14
  local phase = comp.phase()
  K.steps(comp.phaseNames(), PHASES[phase] or 0, x, y, w)
  y = y + 41
  if judgeMode and not admin.data.isAdmin then
    y = K.notice('judge_admin', I18N.get('comp.judge_need_admin'), nil, x, y, w) + 12
  end

  if phase == 'registration' then
    return registration(x, y, w, bottom - y, judgeMode)
  elseif phase == 'qualifying' then
    if judgeMode then y = calledCard(x, y, w) end
    y = qualifying.drawTable(x, y, w, math.max(150, bottom - y - (judgeMode and 124 or 16)), judgeMode) + 16
    return judgeMode and footer(y, qualifying.drawBar) or y
  elseif phase == 'bracket' then
    y = bracket.drawBracket(x, y, w, math.max(150, bottom - y - (judgeMode and 260 or 90))) + 16
    K.line(0, y, WIDTH, y)
    return bracket.drawBattlePanel(x, y + 16, w, judgeMode) + 18
  elseif phase == 'finished' then
    return finished(x, y, w, bottom - y, judgeMode)
  end
  return y
end

function M.draw()
  local judgeMode = comp.isJudge()
  local show = (judgeMode and data.judgeOpen) or (not judgeMode and data.viewerOpen)
  if not show or not comp.exists() then
    window.dragging = false
    return
  end

  -- Los errores y avisos del menu no se verian con el menu cerrado: van en una linea al pie.
  local state = core.state
  local note = not state.open and not data.judgeMin and state.message ~= '' and os.clock() - state.messageTime < 6
      and state.message or nil

  local _, sh = K.screenSize()
  local maxH = math.min(sh - 40, 940)
  local h = data.judgeMin and HEADER_H or math.min(height, maxH) + (note and NOTE_H or 0)
  if K.drag(window, WIDTH, h, HEADER_H, 90) then stored.posX, stored.posY = window.x, window.y end
  K.window('clippingpoint/comp_judge', window.x, window.y, WIDTH, h, nil, function()
    header(judgeMode)
    if data.judgeMin then return end
    height = body(judgeMode, maxH)
    if note then K.text(note, PAD, h - NOTE_H / 2, 13, C.dim, nil, WIDTH - PAD * 2) end
  end)
end

return M
end

-- ===== modulo: ui/comp_overlay (src/ui/comp_overlay.lua) =====
__modules['ui/comp_overlay'] = function()
-- Ventanas de la competicion que ve cualquier jugador aunque el menu este cerrado:
-- invitacion (participar / ahora no), avisos de las decisiones del juez, semaforo de salida y podio.
local comp = import('features/competition')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

-- ------------------------------------------------------------------ invitacion
local INVITE_W = 440

local function drawInvite()
  if not comp.showInvite() then return end
  local text = I18N.get('comp.invite_text', comp.judgeName())
  local textH = K.wrapHeight(text, INVITE_W - 40, 15)
  local height = 108 + textH
  local x, y = K.placeRight(INVITE_W, height)
  K.window('clippingpoint/comp_invite', x, y, INVITE_W, height, nil, function()
    K.edge(height, C.accent)
    K.text(I18N.get('comp.invite_title'), 22, 27, 19, C.text, K.SEMIBOLD, INVITE_W - 40)
    K.wrap(text, 22, 44, INVITE_W - 40, 15, C.dim)
    local half, top = (INVITE_W - 50) / 2, 58 + textH
    if K.button('invite_join', I18N.get('comp.join'), 22, top, half, 36, { kind = 'primary', disabled = comp.busy() }) then comp.join() end
    if K.button('invite_decline', I18N.get('comp.decline'), 32 + half, top, half, 36, { disabled = comp.busy() }) then comp.decline() end
  end)
end

-- ------------------------------------------------------------------ avisos
local NOTICE_W, NOTICE_H, NOTICE_GAP = 480, 40, 6

local function drawNotices()
  local list = data.notices
  if #list == 0 then return end
  local height = #list * (NOTICE_H + NOTICE_GAP) - NOTICE_GAP
  local x, y = K.placeCenter(NOTICE_W, height)
  local clear = rgbm(0, 0, 0, 0)
  K.window('clippingpoint/comp_notices', x, y, NOTICE_W, height, { bg = clear, border = clear, passive = true }, function()
    local now = os.clock()
    for n, item in ipairs(list) do
      local top = (n - 1) * (NOTICE_H + NOTICE_GAP)
      -- Entra y sale con un fundido corto.
      local left = item.time - (now - item.at)
      K.setFade(math.max(0, math.min(1, (now - item.at) / 0.2, left / 0.5)))
      K.rect(0, top, NOTICE_W, NOTICE_H, rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.85)), 10)
      if item.mine then K.rect(0, top, NOTICE_W, NOTICE_H, C.accentStrong, 10) end
      K.outline(0, top, NOTICE_W, NOTICE_H, item.mine and C.accentHi or C.border, 10, item.mine and 2 or 1)
      K.text(item.text, 18, top + NOTICE_H / 2, 15, C.text, item.mine and K.SEMIBOLD or nil, NOTICE_W - 36)
    end
    K.setFade(1)
  end)
end

-- ------------------------------------------------------------------ semaforo
-- 1 s de "preparados" con las luces apagadas, una luz roja por segundo y salida en verde.
local LIGHTS_W, LIGHTS_H = 440, 192
local LIGHT_OFF, LIGHT_RED, LIGHT_GO = T.hex('33191b'), T.hex('ff2b2b'), T.hex('40f266')

-- "Lidera X" o "Persigue X" a partir de left. Devuelve la x final.
local function drawRole(role, name, left)
  left = left + K.text(role, left, 163, 17, C.dim) + 6
  return left + K.text(name, left, 163, 17, C.text, K.SEMIBOLD, 130)
end

local function drawLights(sw, sh)
  local l = data.lights
  if not l then return end
  local t = os.clock() - l.goAt -- negativo antes de la salida
  if t < -4 then return end
  local go = t >= 0
  K.window('clippingpoint/comp_lights', (sw - LIGHTS_W) / 2, sh * 0.185, LIGHTS_W, LIGHTS_H,
      { border = go and LIGHT_GO or C.border, passive = true }, function()
    local center = LIGHTS_W / 2
    for n = 1, 3 do
      local on = t >= -3 + (n - 1)
      ui.drawCircleFilled(vec2(center + (n - 2) * 90, 52), 32, go and LIGHT_GO or (on and LIGHT_RED or LIGHT_OFF), 48)
    end
    local title = tostring(math.ceil(-t))
    if go then title = I18N.get('comp.lights_go') elseif t < -3 then title = I18N.get('comp.lights_ready') end
    K.textCenter(title, center, 119, 44, go and LIGHT_GO or C.text, K.BOLD, LIGHTS_W - 40)

    local first = K.fit(comp.name(l.a), 130, 17, K.SEMIBOLD)
    if l.b == 0 then
      K.textCenter(first, center, 163, 17, C.text, K.SEMIBOLD)
      return
    end
    local second = K.fit(comp.name(l.b), 130, 17, K.SEMIBOLD)
    local leads, chases = I18N.get('comp.leads'), I18N.get('comp.chases')
    local total = K.measure(leads, 17) + K.measure(first, 17, K.SEMIBOLD) + K.measure(chases, 17)
        + K.measure(second, 17, K.SEMIBOLD) + 12 + 18
    drawRole(chases, second, drawRole(leads, first, center - total / 2) + 18)
  end)
end

-- ------------------------------------------------------------------ podio
local PODIUM_W, PODIUM_H = 520, 226
-- De izquierda a derecha: segundo, primero y tercero.
local STEPS = {
  { place = 2, height = 84, color = T.hex('ccd0d8') },
  { place = 1, height = 120, color = T.hex('ffcc33') },
  { place = 3, height = 60, color = T.hex('cc8040') },
}

local function drawPodium(sw, sh)
  if not comp.podiumVisible() then return end
  local podium = data.state and data.state.bracket and data.state.bracket.podium or {}
  if #podium == 0 then return end
  K.window('clippingpoint/comp_podium', (sw - PODIUM_W) / 2, sh * 0.15, PODIUM_W, PODIUM_H, { passive = true }, function()
    K.textCenter(I18N.get('comp.podium_title'), PODIUM_W / 2, 32, 24, C.text, K.SEMIBOLD)
    local width = (PODIUM_W - 68) / 3
    for n, step in ipairs(STEPS) do
      local id = podium[step.place]
      if id and id ~= 0 then
        local x, top = 24 + (n - 1) * (width + 10), PODIUM_H - step.height
        K.textCenter(comp.name(id), x + width / 2, top - 18, 17, comp.isMe(id) and C.accentHi or C.text, K.SEMIBOLD, width)
        ui.drawRectFilled(vec2(x, top), vec2(x + width, PODIUM_H), step.color, 8, ui.CornerFlags and ui.CornerFlags.Top or nil)
        K.textCenter(tostring(step.place), x + width / 2, top + 26, 32, C.capText, K.BOLD)
      end
    end
  end)
end

function M.draw()
  local sw, sh = K.screenSize()
  drawInvite()
  drawLights(sw, sh)
  drawPodium(sw, sh)
  drawNotices()
end

return M
end

-- ===== modulo: ui/comp_qualifying (src/ui/comp_qualifying.lua) =====
__modules['ui/comp_qualifying'] = function()
-- Tabla de la clasificacion: posicion, piloto, las dos pasadas y la mejor. El juez ademas escribe los
-- puntos, llama a los pilotos a la salida, desempata con la flecha y, en el menu de cada fila, pone
-- al piloto en camara o lo quita. Debajo, la barra para generar el cuadro.
local core = import('core')
local comp = import('features/competition')
local bracket = import('ui/comp_bracket')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

local ROW_H, HEAD_H, MENU_H = 38, 28, 40
local INPUT_W, INPUT_H = 64, 30
local DECIMAL = (ui.InputTextFlags and ui.InputTextFlags.CharsDecimal) or 0

local menuFor = nil -- id del piloto con el menu de la fila abierto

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

local function scoreInput(e, run, x, y)
  local key = e.id .. '_' .. run
  local current = run == 1 and e.q1 or e.q2
  -- El campo se rellena con lo que dice el servidor solo cuando ese valor cambia (y no se esta
  -- editando): asi se puede escribir aunque CSP no diga si el campo esta activo.
  if data.synced[key] ~= current and data.activeInput ~= key then
    data.inputs[key] = current >= 0 and string.format('%.1f', current / 10) or ''
    data.synced[key] = current
  end
  local text, enter, active = K.input('score_' .. key, data.inputs[key], x, y, INPUT_W, INPUT_H, { flags = DECIMAL })
  data.inputs[key] = text
  if active then
    if enter then commit(e, run, text) end
    data.activeInput = key
  elseif data.activeInput == key then
    -- Al salir del campo (clic fuera o Tab) se envia lo escrito.
    data.activeInput = nil
    commit(e, run, text)
  end
end

-- Columnas (x) segun haya o no controles del juez.
local function columns(controls, w)
  if controls then return { rank = 8, name = 36, run1 = w - 404, run2 = w - 326, best = w - 226 } end
  return { rank = 8, name = 36, run1 = w - 240, run2 = w - 150, best = w - 50 }
end

local function drawHeader(c, controls, x, y)
  local cy = y + HEAD_H / 2
  local shift = controls and INPUT_W / 2 or 0
  K.text('#', x + c.rank, cy, 13, C.dim, K.SEMIBOLD)
  K.text(I18N.get('comp.col_driver'), x + c.name, cy, 13, C.dim, K.SEMIBOLD)
  K.textCenter(I18N.get('comp.col_run', 1), x + c.run1 + shift, cy, 13, C.dim, K.SEMIBOLD)
  K.textCenter(I18N.get('comp.col_run', 2), x + c.run2 + shift, cy, 13, C.dim, K.SEMIBOLD)
  K.textCenter(I18N.get('comp.col_best'), x + c.best, cy, 13, C.dim, K.SEMIBOLD)
end

-- Controles del juez en una fila: menu, desempate y llamar a la salida.
local function drawControls(e, y, w, called)
  local by = y + (ROW_H - 30) / 2
  if K.button('row_menu_' .. e.id, '', w - 34, by, 30, 30, { kind = 'ghost', icon = 'dots', tooltip = I18N.get('comp.more') }) then
    menuFor = menuFor ~= e.id and e.id or nil
  end
  local right = w - 40
  if called then
    right = K.pill(I18N.get('comp.on_start'), right, y + ROW_H / 2, 'red') - 6
  else
    local pressed, left = K.buttonRight('row_call_' .. e.id, I18N.get('comp.call'), right, by, 30, { disabled = comp.busy() })
    if pressed then comp.call(e.id) end
    right = left - 6
  end
  if e.canMoveUp and K.button('row_up_' .. e.id, '', right - 30, by, 30, 30,
      { kind = 'amber', icon = 'arrowUp', disabled = comp.busy(), tooltip = I18N.get('comp.tie_up') }) then
    comp.tieUp(e.id)
  end
end

local function drawMenu(e, y)
  local label = I18N.get('comp.watch')
  local width = K.buttonWidth(label, 30, 'eye')
  if K.button('row_watch_' .. e.id, label, 36, y + 2, width, 30, { icon = 'eye' }) then
    bracket.watch(e.id)
    menuFor = nil
  end
  label = I18N.get('comp.remove')
  if K.button('row_remove_' .. e.id, label, 46 + width, y + 2, K.buttonWidth(label, 30), 30, { kind = 'danger', disabled = comp.busy() }) then
    comp.remove(e.id)
    menuFor = nil
  end
end

local function drawRow(e, c, y, w, controls)
  local called = data.state.calledEntrant == e.id
  local menuOpen = controls and menuFor == e.id
  local h = ROW_H + (menuOpen and MENU_H or 0)
  local cy = y + ROW_H / 2
  if called then
    K.rect(0, y, w, h, C.accentStrong, 6)
  elseif menuOpen or comp.isMe(e.id) then
    K.rect(0, y, w, h, C.card, 6)
  end
  K.line(0, y, w, y)
  K.text(tostring(e.rank), c.rank, cy, 15, C.dim)

  local offline = e.sessionId < 0
  local name = offline and e.name .. ' ' .. I18N.get('comp.offline') or e.name
  local color = e.tied and C.amberText or (offline and C.dim or C.text)
  K.text(name, c.name, cy, 15, color, K.SEMIBOLD, c.run1 - c.name - (controls and 10 or 36))

  if controls then
    scoreInput(e, 1, c.run1, y + (ROW_H - INPUT_H) / 2)
    scoreInput(e, 2, c.run2, y + (ROW_H - INPUT_H) / 2)
  else
    K.textCenter(comp.formatScore(e.q1), c.run1, cy, 15, C.dim)
    K.textCenter(comp.formatScore(e.q2), c.run2, cy, 15, C.dim)
  end
  K.textCenter(comp.formatScore(e.best), c.best, cy, 15, C.text, K.BOLD)
  if controls then drawControls(e, y, w, called) end
  if menuOpen then drawMenu(e, y + ROW_H) end
  return h
end

-- Tabla en (x, y) con un alto maximo. Devuelve la y inferior.
function M.drawTable(x, y, w, maxHeight, judgeMode)
  local s = data.state
  local list = s and s.entrants or {}
  if #list == 0 then return (K.notice('qualy_empty', I18N.get('comp.no_entrants'), nil, x, y, w)) end
  local controls = judgeMode and s.phase == 'qualifying'

  local present = false
  for _, e in ipairs(list) do present = present or e.id == menuFor end
  if not present then menuFor = nil end

  local contentH = #list * ROW_H + (controls and menuFor and MENU_H or 0)
  local listH = math.min(contentH, maxHeight - HEAD_H)
  drawHeader(columns(controls, contentH > listH + 0.5 and w - 12 or w), controls, x, y)
  K.list('cp_comp_qualy', x, y + HEAD_H, w, listH, contentH, function(width)
    local c, rowY = columns(controls, width), 0
    for _, e in ipairs(list) do rowY = rowY + drawRow(e, c, rowY, width, controls) end
  end)
  return y + HEAD_H + listH
end

-- ------------------------------------------------------------------ generar el cuadro
local function nextPow2(n)
  local p = 1
  while p < n do p = p * 2 end
  return p
end

-- Cuadros posibles: { valor, etiqueta, tamano, byes }.
local function bracketOptions(count)
  local out = {}
  for _, size in ipairs({ 2, 4, 8, 16, 32 }) do
    if size <= count then out[#out + 1] = { 'top' .. size, I18N.get('comp.round_top', size), nil, size = size, byes = false } end
  end
  local full = nextPow2(count)
  if count >= 2 and full <= 32 then out[#out + 1] = { 'byes', I18N.get('comp.mode_byes'), nil, size = full, byes = true } end
  return out
end

local function barText(count, missing, tied, chosen)
  if missing > 0 then
    return I18N.get(missing == 1 and 'comp.missing_one' or 'comp.missing', missing), I18N.get('comp.missing_note')
  elseif tied then
    return I18N.get('comp.tied'), I18N.get('comp.tied_note')
  elseif chosen and chosen.byes then
    local byes = chosen.size - count
    return I18N.get('comp.ready'), byes > 0 and I18N.get('comp.byes_hint', byes) or I18N.get('comp.byes_none')
  elseif chosen and chosen.size < count then
    return I18N.get('comp.ready'), I18N.get('comp.top_hint', count - chosen.size)
  end
  return I18N.get('comp.ready'), I18N.get('comp.ready_note')
end

-- Barra de abajo del panel del juez. Devuelve su alto.
function M.drawBar(x, y, w)
  local list = data.state.entrants or {}
  local missing, tied = 0, false
  for _, e in ipairs(list) do
    if e.q1 < 0 then missing = missing + 1 end
    if e.q2 < 0 then missing = missing + 1 end
    if e.tied then tied = true end
  end

  -- Por defecto, el mayor Top posible.
  local options = bracketOptions(#list)
  local chosen, default
  for _, o in ipairs(options) do
    if not o.byes then default = o end
    if o.byes == data.bracketByes and (o.byes or o.size == data.bracketSize) then chosen = o end
  end
  chosen = chosen or default
  if chosen then data.bracketByes, data.bracketSize = chosen.byes, chosen.size end

  local label = I18N.get('comp.close_qualifying')
  local buttonW = K.buttonWidth(label, 36)
  local segmentW = #options > 0 and K.segmentWidth(options, 32) or 0
  local title, note = barText(#list, missing, tied, chosen)
  -- Si el texto no cabe al lado de los botones, va encima.
  local textW = w - buttonW - segmentW - 32
  local stacked = textW < math.max(K.measure(title, 15, K.SEMIBOLD), K.measure(note, 13))
  local height = stacked and 108 or 64
  local cy = y + height - 32
  K.pair(title, note, x, stacked and y + 28 or cy, stacked and w or textW)

  if #options > 0 then
    local picked = K.segment('bracket_size', options, chosen and chosen[1], stacked and x or x + w - buttonW - 12 - segmentW, cy - 16, nil, 32)
    for _, o in ipairs(options) do
      if o[1] == picked then data.bracketByes, data.bracketSize = o.byes, o.size end
    end
  end
  if K.button('close_qualifying', label, x + w - buttonW, cy - 18, buttonW, 36,
      { kind = 'primary', disabled = missing > 0 or not chosen or comp.busy() }) then
    comp.closeQualifying(data.bracketSize, data.bracketByes)
  end
  return height
end

return M
end

-- ===== modulo: ui/ghost_confirm (src/ui/ghost_confirm.lua) =====
__modules['ui/ghost_confirm'] = function()
-- Ventana para confirmar una grabacion recien terminada: guardarla en el servidor o descartarla.
-- Se ve aunque el menu este cerrado (la grabacion se puede parar con la tecla).
local ghost = import('features/ghost')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, HEIGHT = 420, 122

function M.draw()
  local pending = ghost.data.pending
  if not pending then return end
  local x, y = K.placeCenter(WIDTH, HEIGHT)
  K.window('clippingpoint/ghost_confirm', x, y, WIDTH, HEIGHT, nil, function()
    K.edge(HEIGHT, C.accent)
    K.text(I18N.get('ghost.confirm_title'), 22, 28, 19, C.text, K.SEMIBOLD, WIDTH - 120)
    K.textRight(ghost.formatTime(pending.seconds), WIDTH - 18, 28, 26, C.text, K.BOLD)
    K.text(I18N.get('ghost.confirm_text'), 22, 54, 13, C.dim, nil, WIDTH - 40)
    local half = (WIDTH - 50) / 2
    if K.button('ghost_confirm_save', I18N.get('ghost.confirm_save'), 22, 72, half, 36, { kind = 'primary' }) then
      ghost.savePending()
    end
    if K.button('ghost_confirm_discard', I18N.get('ghost.confirm_discard'), 32 + half, 72, half, 36) then
      ghost.discardPending()
    end
  end)
end

return M
end

-- ===== modulo: ui/ghost_hud (src/ui/ghost_hud.lua) =====
__modules['ui/ghost_hud'] = function()
-- Indicador de grabacion mientras se graba una vuelta (se ve aunque el menu este cerrado).
local ghost = import('features/ghost')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local HEIGHT = 44

function M.draw()
  if not ghost.data.recording then return end
  local label, time = I18N.get('ghost.hud_rec'), ghost.formatTime(ghost.recSeconds())
  local labelW = K.measure(label, 15)
  local width = math.ceil(labelW) + 120
  local x, y = K.placeCenter(width, HEIGHT)
  K.window('clippingpoint/ghost_rec', x, y, width, HEIGHT, { passive = true }, function()
    -- El punto late una vez por segundo.
    if os.clock() % 1 < 0.65 then K.icon('dot', 24, HEIGHT / 2, 18, T.hex('ff4a4f')) end
    K.text(label, 42, HEIGHT / 2, 15, C.dim)
    K.textRight(time, width - 18, HEIGHT / 2, 17, C.text, K.BOLD)
  end)
end

return M
end

-- ===== modulo: ui/kit (src/ui/kit.lua) =====
__modules['ui/kit'] = function()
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
end

-- ===== modulo: ui/menu (src/ui/menu.lua) =====
__modules['ui/menu'] = function()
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
end

-- ===== modulo: ui/spectate_hud (src/ui/spectate_hud.lua) =====
__modules['ui/spectate_hud'] = function()
-- Ventana de telemetria del espectador (se ve aunque el menu este cerrado).
-- Una columna por coche en el plano (objetivo y acompanante). Cada columna: nombre, angulo,
-- velocidad y marcha, volante (opcion "volante") y barras de pedales (opcion "pedales").
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local COL_W, PAD = 266, 16
local HEADER_H = 106
local BAR_ROW = 20
local MARGIN_X, MARGIN_BOTTOM = 32, 84

-- Contacto entre los dos coches del plano: el fondo parpadea en rojo FLASH_PULSES veces.
local FLASH_TIME = 0.7
local FLASH_PULSES = 2
local FLASH_BG = rgbm(0.75, 0.06, 0.06, 0.92)

local PEDALS = {
  { key = 'gas',       label = 'spectate.hud_gas',       color = T.hex('35c76b') },
  { key = 'brake',     label = 'spectate.hud_brake',     color = T.hex('ff5558') },
  { key = 'clutch',    label = 'spectate.hud_clutch',    color = T.hex('4c93ff') },
  { key = 'handbrake', label = 'spectate.hud_handbrake', color = T.hex('ffb02e') },
}

local function gearText(g)
  if g == nil then return '-' end
  if g < 0 then return 'R' end
  if g == 0 then return 'N' end
  return tostring(g)
end

-- Punto sobre la circunferencia: angulo 0 arriba, positivo en sentido horario.
local function onCircle(cx, cy, r, a) return cx + math.sin(a) * r, cy - math.cos(a) * r end

local function drawWheel(steer, cx, cy)
  local r, a = 25, math.rad(steer or 0)
  local ring = T.hex('e6e9ec')
  ui.drawCircle(vec2(cx, cy), r, ring, 48, 5)
  -- Radios: izquierda, derecha y abajo (como un volante de 3 brazos).
  for _, offset in ipairs({ -math.pi / 2, math.pi / 2, math.pi }) do
    local x, y = onCircle(cx, cy, r - 2, a + offset)
    K.line(cx, cy, x, y, ring, 5)
  end
  -- Marca de centro arriba, en el color de acento.
  local x1, y1 = onCircle(cx, cy, r - 5, a)
  local x2, y2 = onCircle(cx, cy, r + 4, a)
  K.line(x1, y1, x2, y2, C.accentHi, 7)
end

-- Cifra con su unidad debajo. Devuelve la x donde empieza la siguiente.
local function figure(value, unit, x, y, size, weight)
  local width = K.text(value, x, y + 17, size, C.text, weight)
  local unitWidth = K.text(unit, x, y + 42, 13, C.dim)
  return x + math.max(width, unitWidth, size * 1.3) + 16
end

local function drawPedals(t, x, y)
  local w = COL_W - PAD * 2
  for n, p in ipairs(PEDALS) do
    local cy = y + (n - 0.5) * BAR_ROW
    K.text(I18N.get(p.label), x, cy, 13, C.dim, nil, 62)
    local value = t[p.key]
    if value ~= nil then
      value = math.max(0, math.min(1, value))
      K.rect(x + 68, cy - 4, w - 102, 8, C.track, 4)
      if value > 0.005 then K.rect(x + 68, cy - 4, math.max(6, (w - 102) * value), 8, p.color, 4) end
      K.textRight(string.format('%d', math.floor(value * 100 + 0.5)), x + w, cy, 13, C.text)
    else
      K.rect(x + 68, cy - 4, w - 102, 8, C.card, 4)
      K.textRight('—', x + w, cy, 13, C.dim)
    end
  end
end

local function drawColumn(index, left, settings)
  local t = spectate.telemetryFor(index)
  if not t then return end
  local x, right = left + PAD, left + COL_W - PAD
  local nameRight
  if index == spectate.data.target then
    nameRight = K.pill(I18N.get('spectate.on_camera'), right, 24, 'red')
  else
    local pressed
    pressed, nameRight = K.buttonRight('spect_eye_' .. index, I18N.get('spectate.hud_focus'), right, 12, 24, { icon = 'eye' })
    if pressed then spectate.focus(index) end
  end
  K.text(ac.getDriverName(index) or '', x, 24, 15, C.text, K.SEMIBOLD, nameRight - x - 8)

  if spectate.isHiddenGhost(index) then
    K.wrap(I18N.get('spectate.ghost_waiting'), x, 46, COL_W - PAD * 2, 13, C.dim)
    return
  end
  local next = figure(string.format('%d°', math.floor(math.abs(t.drift or 0) + 0.5)), I18N.get('spectate.hud_angle'), x, 42, 32, K.BOLD)
  next = figure(tostring(math.floor((t.speed or 0) + 0.5)), 'km/h', next, 42, 22, K.SEMIBOLD)
  figure(gearText(t.gear), I18N.get('spectate.hud_gear'), next, 42, 22, K.SEMIBOLD)
  if settings.showWheel then drawWheel(t.steer, right - 29, 70) end
  if settings.showPedals then drawPedals(t, x, HEADER_H) end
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

function M.draw()
  local data = spectate.data
  if not data.active or not data.target then return end
  -- Sin pedales ni volante se siguen viendo el nombre, las cifras y el boton para cambiar de coche.
  local columns = { data.target }
  if data.companion then columns[2] = data.companion end

  local width = #columns * COL_W
  local height = HEADER_H + (data.settings.showPedals and #PEDALS * BAR_ROW + 12 or 0)
  local sw, sh = K.screenSize()
  local flash = flashAmount()
  K.window('clippingpoint/spectate_hud', math.max(0, sw - width - MARGIN_X), math.max(0, sh - height - MARGIN_BOTTOM), width, height,
      { bg = flash > 0 and mix(C.bg, FLASH_BG, flash) or C.bg }, function()
    for n, index in ipairs(columns) do
      if n > 1 then K.line((n - 1) * COL_W, 0, (n - 1) * COL_W, height) end
      drawColumn(index, (n - 1) * COL_W, data.settings)
    end
  end)
end

return M
end

-- ===== modulo: ui/tabs/admin (src/ui/tabs/admin.lua) =====
__modules['ui/tabs/admin'] = function()
-- Pestana: administracion (jugadores, votacion y preset del servidor). El servidor vuelve a
-- comprobar que quien pide cada accion es administrador.
local core = import('core')
local admin = import('features/admin')
local mapvote = import('features/mapvote')
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local data = admin.data
local ROW_H, GAP, CARD_H = 40, 4, 64

local function sendChat(command)
  if not pcall(ac.sendChatMessage, command) then core.notify(I18N.get('admin.send_error', command)) end
end

local function failed() return data.pluginConnection == 'unavailable' or data.presetsState == 'error' end

-- Tarjeta con icono, titulo y explicacion; right = donde empiezan sus botones.
local function cardText(icon, title, note, x, y, right)
  K.icon(icon, x + 22, y + CARD_H / 2, 16)
  K.pair(title, note, x + 40, y + CARD_H / 2, right - x - 52)
end

local function drawPlayers(x, y, w)
  local count = #spectate.players() + 1
  K.card(x, y, w, CARD_H)
  local label = data.playersOpen and I18N.get('players.close') or I18N.get(count == 1 and 'players.manage_one' or 'players.manage', count)
  local pressed, left = K.buttonRight('admin_players', label, x + w - 14, y + 17, 30)
  cardText('people', I18N.get('players.title'), I18N.get('admin.players_note'), x, y, left)
  if pressed then data.playersOpen = not data.playersOpen end
end

local function drawTracks(x, y, w)
  local status = mapvote.data.status
  local busy = status ~= nil and (status.active or status.changing)
  local note = I18N.get('admin.no_vote')
  if status and status.changing then
    note = I18N.get('track.changing')
  elseif status and status.active and status.proposal then
    note = I18N.get('admin.vote_active', mapvote.cleanName(status.proposal.name))
  end
  K.card(x, y, w, CARD_H)
  local reload, left = K.buttonRight('admin_reload', '', x + w - 14, y + 17, 30, { icon = 'refresh', tooltip = I18N.get('admin.reload') })
  local cancel, cancelLeft = K.buttonRight('admin_cancel', I18N.get('admin.cancel'), left - 10, y + 17, 30, { disabled = not busy })
  cardText('track', I18N.get('admin.tracks'), note, x, y, cancelLeft)
  if reload then sendChat('/mapreload') elseif cancel then sendChat('/mapcancel') end
end

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  y = K.heading(I18N.get('admin.title'), nil, x, y, w) + 12
  -- Antes del aviso de conexion: un fallo al cargar los presets no debe ocultar los jugadores.
  if data.isAdmin then
    drawPlayers(x, y, w)
    y = y + CARD_H + 12
  end
  if failed() then
    local lower, retry = K.notice('admin_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then admin.retry() end
    return lower
  end
  drawTracks(x, y, w)
  y = y + CARD_H + 12

  K.pair(I18N.get('admin.presets'), I18N.get('admin.presets_note'), x, y + 19, w)
  y = y + 50
  if #data.presets == 0 then
    return (K.notice('presets_empty', I18N.get(data.presetsState == 'ok' and 'admin.presets_empty' or 'common.loading'), nil, x, y, w))
  end
  local listHeight = math.max(ROW_H * 3, bottom - y)
  K.list('cp_admin_presets', x, y, w, listHeight, #data.presets * (ROW_H + GAP) - GAP, function(width)
    for n, preset in ipairs(data.presets) do
      local rowY = (n - 1) * (ROW_H + GAP)
      local selected = not preset.current and data.selectedPreset == preset.id
      if K.row('preset_' .. preset.id, 0, rowY, width, ROW_H, selected) and not preset.current then
        data.selectedPreset = preset.id
      end
      local right = width - 12
      if preset.current then
        right = K.pill(I18N.get('admin.preset_current'), right, rowY + ROW_H / 2, 'green')
      elseif selected then
        K.icon('check', right - 8, rowY + ROW_H / 2, 16)
        right = right - 26
      end
      K.text(preset.name, 12, rowY + ROW_H / 2, 15, C.text, K.SEMIBOLD, right - 22)
    end
  end)
  return y + listHeight
end

function M.hasBar() return data.isAdmin and not failed() and #data.presets > 0 end

function M.bar(x, cy, w)
  local selected
  for _, preset in ipairs(data.presets) do
    if preset.id == data.selectedPreset and not preset.current then selected = preset end
  end
  local pressed, left = K.buttonRight('preset_apply', I18N.get('admin.preset_apply'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected })
  if selected then
    local count = #spectate.players() + 1
    K.pair(I18N.get('admin.preset_change', selected.name), I18N.get(count == 1 and 'admin.preset_kicks_one' or 'admin.preset_kicks', count),
        x, cy, left - x - 12)
  else
    K.pair(I18N.get('admin.preset_pick'), I18N.get('admin.preset_pick_note'), x, cy, left - x - 12)
  end
  if pressed then admin.changePreset(selected.id) end
end

return M
end

-- ===== modulo: ui/tabs/car (src/ui/tabs/car.lua) =====
__modules['ui/tabs/car'] = function()
-- Pestana: coche y skin. Dos vistas (core.state.carView): elegir otro coche del servidor, que
-- reconecta, o cambiar la skin del coche actual, que solo se ve en este equipo (ui/tabs/skin).
local core = import('core')
local carFeat = import('features/car')
local skinView = import('ui/tabs/skin')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local cars = carFeat.data
local ROW_H, GAP = 58, 4
local NO_PREVIEW = 'color::30303A'

-- Coche elegido, si sigue en la lista (puede desaparecer al cambiar de preset).
local function selectedCar()
  for _, c in ipairs(cars.list) do
    if c.id == core.state.carID then return c end
  end
end

local function drawRow(c, y, w, selected, mine)
  local pressed = K.row('car_' .. c.id, 0, y, w, ROW_H, selected)
  local cy = y + ROW_H / 2
  local preview, isBadge = carFeat.preview(c.id)
  local from, to = vec2(6, y + 6), vec2(88, y + 52)
  if isBadge then
    -- El badge es un logo: entero y con margen.
    ui.drawImage(preview, from + vec2(18, 2), to - vec2(18, 2), C.white, vec2(0, 0), vec2(1, 1), ui.ImageFit.Fit)
  else
    ui.drawImage(preview or NO_PREVIEW, from, to, C.white, vec2(0, 0), vec2(1, 1), ui.ImageFit.Fill or ui.ImageFit.Fit)
  end
  local right = w - 12
  if c.free > 0 then
    right = K.pill(I18N.get('car.free', c.free, c.total), right, cy, 'green')
  else
    right = K.pill(I18N.get('car.full'), right, cy, 'red')
  end
  if mine then right = K.pill(I18N.get('car.yours'), right - 8, cy) end
  K.text(c.name, 100, cy, 15, c.free > 0 and C.text or C.dim, K.SEMIBOLD, right - 110)
  return pressed
end

local function drawCars(x, y, w, h)
  local bottom = y + h
  local subtitle = #cars.list > 0 and I18N.get(#cars.list == 1 and 'car.count_one' or 'car.count', #cars.list) or nil
  local top = y
  y = K.heading(I18N.get('car.title'), subtitle or I18N.get('car.reconnect_note'), x, y, w - 44) + 12
  if K.buttonRight('car_reload', '', x + w, top + 7, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    carFeat.refresh()
  end

  if cars.status == 'error' then
    local lower, retry = K.notice('car_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then carFeat.refresh() end
    return lower
  elseif #cars.list == 0 then
    return (K.notice('car_empty', I18N.get(cars.status == 'ok' and 'car.empty' or 'car.loading'), nil, x, y, w))
  end

  local current = ac.getCarID(0)
  K.list('cp_car_list', x, y, w, bottom - y, #cars.list * (ROW_H + GAP) - GAP, function(width)
    for n, c in ipairs(cars.list) do
      if drawRow(c, (n - 1) * (ROW_H + GAP), width, core.state.carID == c.id, c.id == current) then
        core.state.carID = c.id
      end
    end
  end)
  return bottom
end

local M = {}

function M.draw(x, y, w, h)
  local view = K.segment('car_view', {
    { 'car', I18N.get('car.view_car'), 'car' },
    { 'skin', I18N.get('car.view_skin'), 'palette' },
  }, core.state.carView, x, y, w, 38)
  if view then core.state.carView = view end
  local draw = core.state.carView == 'skin' and skinView.draw or drawCars
  return draw(x, y + 50, w, h - 50)
end

function M.hasBar()
  if core.state.carView == 'skin' then return skinView.hasBar() end
  return cars.status ~= 'error' and #cars.list > 0
end

function M.bar(x, cy, w)
  if core.state.carView == 'skin' then return skinView.bar(x, cy, w) end
  local selected = selectedCar()
  local title, note = I18N.get('car.pick'), I18N.get('car.reconnect_note')
  if selected then
    title = selected.name
    if selected.free <= 0 then note = I18N.get('car.no_slots') end
  end
  local pressed, left = K.buttonRight('car_apply', I18N.get('car.apply'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected or selected.free <= 0 })
  K.pair(title, note, x, cy, left - x - 12)
  if pressed then carFeat.changeCar(selected.id) end
end

return M
end

-- ===== modulo: ui/tabs/competition (src/ui/tabs/competition.lua) =====
__modules['ui/tabs/competition'] = function()
-- Pestana: competicion de drift. Los administradores la crean (y pasan a ser el juez); el resto se
-- une o la rechaza y sigue la clasificacion y el cuadro. El control del juez esta en la ventana
-- flotante (ui/comp_judge), que se ve tambien con el menu cerrado y sobre la camara de espectador.
local comp = import('features/competition')
local admin = import('features/admin')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local data = comp.data
local ROW_H = 34

local PHASES = { registration = 1, qualifying = 2, bracket = 3, finished = 4 }

local function drawKey(x, y, w)
  local controlW = 150
  K.text(I18N.get('comp.key_title'), x, y + 15, 13, C.dim, nil, w - controlW - 12)
  K.control(data.judgeButton, x + w - controlW, y, controlW, 30)
end

-- Tarjeta con titulo, explicacion y un boton principal. Devuelve la y inferior y si se ha pulsado.
local function actionCard(id, title, note, label, x, y, w, options, extraHeight)
  K.card(x, y, w, 64 + (extraHeight or 0))
  local pressed, left = false, x + w - 2
  if label then pressed, left = K.buttonRight(id, label, x + w - 14, y + 14, 36, options) end
  K.pair(title, note, x + 14, y + 32, left - x - 26)
  return y + 64 + (extraHeight or 0) + 12, pressed
end

local function judgeControls(x, y, w)
  if not admin.data.isAdmin then
    y = K.notice('judge_admin', I18N.get('comp.judge_need_admin'), nil, x, y, w) + 12
  end
  local open = data.judgeOpen and not data.judgeMin
  local lower, pressed = actionCard('judge_panel', I18N.get('comp.you_judge'), I18N.get('comp.you_judge_note'),
      I18N.get(open and 'comp.hide_panel' or 'comp.open_panel'), x, y, w, { kind = open and 'default' or 'primary' }, 40)
  drawKey(x + 14, y + 62, w - 28)
  if pressed then data.judgeOpen, data.judgeMin = not open, false end
  return lower
end

local function playerControls(x, y, w)
  local phase, me = comp.phase(), comp.myEntrant()
  local pressed
  if phase == 'registration' and me then
    y, pressed = actionCard('comp_leave', I18N.get('comp.you_joined'), I18N.get('comp.you_joined_note'),
        I18N.get('comp.leave'), x, y, w, { kind = 'danger', disabled = comp.busy() })
    if pressed then comp.decline() end
  elseif phase == 'registration' then
    y, pressed = actionCard('comp_join', I18N.get('comp.invite_title'), I18N.get(comp.declinedByMe() and 'comp.you_declined' or 'comp.registration_open'),
        I18N.get('comp.join'), x, y, w, { kind = 'primary', disabled = comp.busy() })
    if pressed then comp.join() end
  else
    local title, note = I18N.get('comp.spectator'), I18N.get('comp.spectator_note')
    if me then
      title, note = I18N.get('comp.your_rank', me.rank), I18N.get('comp.your_best', comp.formatScore(me.best))
    end
    y, pressed = actionCard('comp_view', title, note, I18N.get(data.viewerOpen and 'comp.hide_view' or 'comp.open_view'), x, y, w,
        { kind = data.viewerOpen and 'default' or 'primary' })
    if pressed then data.viewerOpen = not data.viewerOpen end
  end
  -- Admin sin juez conectado: puede quedarse con la competicion para que no se pierda.
  if admin.data.isAdmin and not comp.judgeOnline() and not me and phase ~= 'finished' then
    y, pressed = actionCard('comp_take', I18N.get('comp.judge_offline'), nil, I18N.get('comp.take_over'), x, y, w,
        { kind = 'primary', disabled = comp.busy() })
    if pressed then comp.takeOver() end
  end
  return y
end

-- Inscritos o clasificacion, con la mejor pasada destacada.
local function standings(x, y, w, bottom)
  local s = data.state
  local list = s.entrants or {}
  if #list == 0 then return (K.notice('comp_empty', I18N.get('comp.no_entrants'), nil, x, y, w)) end
  local registration = s.phase == 'registration'
  local function columns(width) return width - 210, width - 125, width - 40 end
  local run1, run2, best = columns(#list * ROW_H > bottom - y - 28 and w - 12 or w)
  K.text('#', x + 8, y + 14, 13, C.dim, K.SEMIBOLD)
  K.text(I18N.get('comp.col_driver'), x + 40, y + 14, 13, C.dim, K.SEMIBOLD)
  if not registration then
    K.textCenter(I18N.get('comp.col_run', 1), x + run1, y + 14, 13, C.dim, K.SEMIBOLD)
    K.textCenter(I18N.get('comp.col_run', 2), x + run2, y + 14, 13, C.dim, K.SEMIBOLD)
    K.textCenter(I18N.get('comp.col_best'), x + best, y + 14, 13, C.dim, K.SEMIBOLD)
  end
  y = y + 28
  local listHeight = math.max(ROW_H * 3, bottom - y)
  K.list('cp_comp_tab_list', x, y, w, listHeight, #list * ROW_H, function(width)
    for n, e in ipairs(list) do
      local rowY = (n - 1) * ROW_H
      local cy = rowY + ROW_H / 2
      if comp.isMe(e.id) then K.rect(0, rowY, width, ROW_H, C.accentSoft, 6) end
      K.line(0, rowY, width, rowY)
      K.text(tostring(registration and n or e.rank), 8, cy, 15, C.dim)
      K.text(e.name, 40, cy, 15, e.sessionId < 0 and C.dim or C.text, nil, (registration and width or run1 - 40) - 50)
      if not registration then
        K.textCenter(comp.formatScore(e.q1), run1, cy, 15, C.dim)
        K.textCenter(comp.formatScore(e.q2), run2, cy, 15, C.dim)
        K.textCenter(comp.formatScore(e.best), best, cy, 15, C.text, K.BOLD)
      end
    end
  end)
  return y + listHeight
end

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  local subtitle = comp.exists() and I18N.get('comp.judge', comp.judgeName()) or nil
  y = K.heading(I18N.get('comp.heading'), subtitle, x, y, w) + 12

  if not data.state then
    if not data.stateError then return (K.notice('comp_loading', I18N.get('common.loading'), nil, x, y, w)) end
    local lower, retry = K.notice('comp_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then comp.retry() end
    return lower
  end

  if not comp.exists() then
    if not admin.data.isAdmin then return (K.notice('comp_none', I18N.get('comp.none'), nil, x, y, w)) end
    local noteHeight = K.wrapHeight(I18N.get('comp.create_hint'), w - 28, 15)
    K.card(x, y, w, noteHeight + 130)
    K.text(I18N.get('comp.none'), x + 14, y + 24, 15, C.text, K.SEMIBOLD, w - 28)
    K.wrap(I18N.get('comp.create_hint'), x + 14, y + 42, w - 28, 15, C.dim)
    if K.button('comp_create', I18N.get('comp.create'), x + 14, y + noteHeight + 60, w - 28, 46, { kind = 'primary', disabled = comp.busy() }) then
      comp.create()
    end
    y = y + noteHeight + 142
    K.card(x, y, w, 58)
    drawKey(x + 14, y + 14, w - 28)
    return y + 58
  end

  K.steps(comp.phaseNames(), PHASES[comp.phase()] or 0, x, y, w)
  y = y + 39
  y = (comp.isJudge() and judgeControls or playerControls)(x, y, w)
  return standings(x, y, w, bottom)
end

function M.hasBar()
  return comp.exists() and comp.isJudge() and comp.phase() ~= 'finished'
end

function M.bar(x, cy, w)
  local count = #(data.state.entrants or {})
  local left = x + w
  local pressed
  pressed, left = K.buttonRight('comp_cancel', I18N.get(data.confirmCancel and 'comp.confirm_cancel' or 'comp.cancel'), x + w, cy - 18, 36,
      { kind = data.confirmCancel and 'primary' or 'danger', disabled = comp.busy() })
  if data.confirmCancel then
    local keep
    keep, left = K.buttonRight('comp_keep', I18N.get('comp.keep'), left - 10, cy - 18, 36)
    if keep then data.confirmCancel = false end
  end
  K.text(I18N.get(count == 1 and 'comp.registered_one' or 'comp.registered', count), x, cy, 13, C.dim, nil, left - x - 12)
  if pressed then comp.cancel() end
end

return M
end

-- ===== modulo: ui/tabs/ghost (src/ui/tabs/ghost.lua) =====
__modules['ui/tabs/ghost'] = function()
-- Pestana: fantasma (grabar una vuelta, ponerla en pista y gestionar las guardadas).
local ghost = import('features/ghost')
local car = import('features/car')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local data = ghost.data
local ROW_H, GAP = 40, 4

local function failed() return data.statusError ~= nil or data.listState == 'error' end
local function activeGhost() return data.status and data.status.ghost or nil end

local function selectedLap()
  for _, g in ipairs(data.list) do
    if g.id == data.selected then return g end
  end
end

local function describe(g) return car.displayName(g.car) .. ', ' .. ghost.durationText(g.durationMs) end

-- Grabar, parar o decidir que hacer con la vuelta recien grabada.
local function drawRecorder(x, y, w)
  local controlW = 150
  local inner, right = x + 14, x + w - 14
  if data.pending then
    -- Misma decision que la ventana de confirmacion (por si la cierra otro admin o se perdio el aviso)
    K.card(x, y, w, 60, C.accentSoft)
    local discard, left = K.buttonRight('ghost_discard', I18N.get('ghost.confirm_discard'), right, y + 12, 36)
    local save, saveLeft = K.buttonRight('ghost_save', I18N.get('ghost.confirm_save'), left - 8, y + 12, 36, { kind = 'primary' })
    K.pair(I18N.get('ghost.pending', ghost.formatTime(data.pending.seconds)), nil, inner, y + 30, saveLeft - inner - 12)
    if save then ghost.savePending() elseif discard then ghost.discardPending() end
    return 60
  elseif data.recording then
    K.card(x, y, w, 60, C.accentSoft)
    local cancel, left = K.buttonRight('ghost_cancel', I18N.get('common.cancel'), right, y + 12, 36)
    local stop, stopLeft = K.buttonRight('ghost_stop', I18N.get('ghost.stop'), left - 8, y + 12, 36, { kind = 'primary' })
    K.icon('dot', inner + 8, y + 30, 16, C.accentHi)
    K.text(I18N.get('ghost.recording', ghost.formatTime(ghost.recSeconds())), inner + 26, y + 30, 15, C.text, K.SEMIBOLD, stopLeft - inner - 38)
    if stop then ghost.stopRecording() elseif cancel then ghost.cancelRecording() end
    return 60
  end
  K.card(x, y, w, 60)
  local label = I18N.get('ghost.start')
  local width = K.buttonWidth(label, 36, 'dot')
  if K.button('ghost_start', label, inner, y + 12, width, 36, { kind = 'primary', icon = 'dot' }) then ghost.startRecording() end
  K.control(data.recButton, right - controlW, y + 15, controlW, 30)
  K.textRight(I18N.get('ghost.also_key'), right - controlW - 10, y + 30, 13, C.dim)
  return 60
end

local function drawActive(x, y, w)
  local active = activeGhost()
  if not active then
    K.card(x, y, w, 44)
    K.text(I18N.get('ghost.none'), x + 14, y + 22, 13, C.dim, nil, w - 28)
    return 44
  end
  K.card(x, y, w, 64, C.greenSoft)
  K.icon('ghost', x + 22, y + 32, 16)
  local pressed, left = K.buttonRight('ghost_unload', I18N.get('ghost.unload'), x + w - 14, y + 17, 30)
  K.pair(I18N.get('ghost.active', describe(active)), I18N.get('ghost.recorded_by', active.author), x + 40, y + 32, left - x - 52)
  if pressed then ghost.unload() end
  return 64
end

local function drawRow(g, y, w, loaded)
  local cy = y + ROW_H / 2
  if K.row('ghost_' .. g.id, 0, y, w, ROW_H, data.selected == g.id) then
    data.selected = g.id
    data.confirmDelete = nil
  end
  local right = w - 12
  if loaded then right = K.pill(I18N.get('ghost.loaded'), right, cy, 'green') - 12 end
  right = right - K.textRight(ghost.durationText(g.durationMs), right, cy, 15, C.text, K.BOLD) - 14
  right = right - K.textRight(g.author, right, cy, 15, C.dim, nil, 130) - 14
  K.text(car.displayName(g.car), 12, cy, 15, C.text, K.SEMIBOLD, right - 12)
end

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  y = K.heading(I18N.get('tab.ghost'), I18N.get('ghost.hint'), x, y, w) + 12
  if failed() then
    local lower, retry = K.notice('ghost_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then ghost.retry() end
    return lower
  end
  if car.data.status == 'idle' then car.refresh() end -- para poner nombre a los coches de las vueltas
  y = y + drawRecorder(x, y, w) + 12
  y = y + drawActive(x, y, w) + 12

  K.text(I18N.get('ghost.saved_title'), x, y + 15, 15, C.text, K.SEMIBOLD, w - 44)
  if K.buttonRight('ghost_reload', '', x + w, y, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    ghost.refreshList()
  end
  y = y + 42

  if #data.list == 0 then
    return (K.notice('ghost_empty', I18N.get(data.listState == 'loading' and 'common.loading' or 'ghost.empty'), nil, x, y, w))
  end
  local active = activeGhost()
  local listHeight = math.max(ROW_H * 3, bottom - y)
  K.list('cp_ghost_list', x, y, w, listHeight, #data.list * (ROW_H + GAP) - GAP, function(width)
    for n, g in ipairs(data.list) do
      drawRow(g, (n - 1) * (ROW_H + GAP), width, active ~= nil and active.id == g.id)
    end
  end)
  return y + listHeight
end

function M.hasBar() return not failed() and #data.list > 0 end

function M.bar(x, cy, w)
  local selected = selectedLap()
  local active = activeGhost()
  local loaded = selected ~= nil and active ~= nil and selected.id == active.id
  local race, left = K.buttonRight('ghost_load', I18N.get('ghost.load'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected or loaded })
  -- Borrar pide un segundo clic.
  local confirming = selected ~= nil and data.confirmDelete == selected.id
  local delete, deleteLeft = K.buttonRight('ghost_delete', I18N.get(confirming and 'ghost.confirm_delete' or 'ghost.delete'), left - 10, cy - 18, 36,
      { kind = confirming and 'primary' or 'danger', icon = 'trash', disabled = not selected })
  if selected then
    K.pair(describe(selected), I18N.get(loaded and 'ghost.is_active' or (active and 'ghost.replaces' or 'ghost.appears')), x, cy, deleteLeft - x - 12)
  else
    K.pair(I18N.get('ghost.pick'), nil, x, cy, deleteLeft - x - 12)
  end
  if race then ghost.load(selected.id) elseif delete then ghost.delete(selected.id) end
end

return M
end

-- ===== modulo: ui/tabs/layouts (src/ui/tabs/layouts.lua) =====
__modules['ui/tabs/layouts'] = function()
-- Pestana: layouts de DriftZonesEditor publicados por el servidor para el circuito actual.
local layoutsFeature = import('features/layouts')
local mapvote = import('features/mapvote')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local state = layoutsFeature.data
local ROW_H, GAP, HELP_H = 40, 4, 150

local function currentTrack()
  return mapvote.data.status and mapvote.data.status.current
end

-- Nombre legible de cada archivo: sin extension, sin el principio que comparten todos (suele ser el
-- circuito) y con espacios en vez de guiones bajos.
local names, namesSource = {}, nil
local function displayName(fileName)
  if namesSource ~= state.layouts then
    names, namesSource = {}, state.layouts
    local prefix
    for _, layout in ipairs(state.layouts) do
      local base = layout.name:gsub('%.[lL][uU][aA]$', '')
      if not prefix then
        prefix = base
      else
        local n = 0
        while n < #prefix and prefix:byte(n + 1) == base:byte(n + 1) do n = n + 1 end
        prefix = prefix:sub(1, n)
      end
    end
    prefix = #state.layouts > 1 and prefix:match('^(.*[_%-%s])') or ''
    for _, layout in ipairs(state.layouts) do
      local base = layout.name:gsub('%.[lL][uU][aA]$', '')
      local short = base:sub(#prefix + 1):gsub('_', ' ')
      if short == '' then short = base end
      names[layout.name] = short:sub(1, 1):upper() .. short:sub(2)
    end
  end
  return names[fileName] or fileName
end

local function drawHelp(x, y, w)
  K.card(x, y, w, HELP_H)
  K.text(I18N.get('layouts.how'), x + 14, y + 22, 15, C.text, K.SEMIBOLD)
  for n = 1, 2 do
    local cy = y + 22 + n * 34
    K.key(tostring(n), x + 14, cy, 26)
    K.text(I18N.get('layouts.step_' .. n), x + 50, cy, 15, C.text, nil, w - 64)
  end
  K.rect(x + 14, y + 110, w - 28, 28, C.field, 8)
  K.text(layoutsFeature.suggestedDownloadDirectory(), x + 24, y + 124, 13, C.text, nil, w - 48)
end

local M = {}

function M.draw(x, y, w, h)
  local current = currentTrack()
  local bottom, top = y + h, y
  if not current then
    y = K.heading(I18N.get('tab.layouts'), nil, x, y, w) + 12
    local lower, retry = K.notice('layouts_retry', I18N.get('layouts.track_unavailable'), I18N.get('common.retry'), x, y, w)
    if retry then mapvote.retry() end
    return lower
  end

  y = K.heading(I18N.get('layouts.title', mapvote.cleanName(current.name or current.track)), I18N.get('layouts.hint'), x, y, w - 44) + 12
  if K.buttonRight('layouts_reload', '', x + w, top + 7, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    layoutsFeature.refresh(current.track)
  end

  if state.status == 'error' then
    local lower, retry = K.notice('layouts_error', I18N.get('layouts.load_error_short'), I18N.get('common.retry'), x, y, w)
    if retry then layoutsFeature.refresh(current.track) end
    return lower
  elseif #state.layouts == 0 then
    return (K.notice('layouts_empty', I18N.get(state.status == 'ok' and 'layouts.empty' or 'layouts.loading'), nil, x, y, w))
  end

  local contentHeight = #state.layouts * (ROW_H + GAP) - GAP
  local listHeight = math.max(120, math.min(contentHeight, bottom - y - HELP_H - 12))
  listHeight = math.min(listHeight, contentHeight)
  K.list('cp_layout_list', x, y, w, listHeight, contentHeight, function(width)
    for n, layout in ipairs(state.layouts) do
      local rowY = (n - 1) * (ROW_H + GAP)
      local selected = state.selected == layout.name
      if K.row('layout_' .. layout.name, 0, rowY, width, ROW_H, selected) then state.selected = layout.name end
      K.icon('file', 20, rowY + ROW_H / 2, 16)
      if selected then K.icon('check', width - 20, rowY + ROW_H / 2, 16) end
      K.text(displayName(layout.name), 40, rowY + ROW_H / 2, 15, C.text, K.SEMIBOLD, width - 80)
    end
  end)
  y = y + listHeight + 12
  drawHelp(x, y, w)
  return y + HELP_H
end

function M.hasBar() return currentTrack() ~= nil and #state.layouts > 0 end

function M.bar(x, cy, w)
  local selected = state.selected
  local pressed, left = K.buttonRight('layouts_download', I18N.get('layouts.download'), x + w, cy - 18, 36,
      { kind = 'primary', icon = 'download', disabled = not selected })
  K.pair(selected and displayName(selected) or I18N.get('layouts.pick'), selected or I18N.get('layouts.pick_note'), x, cy, left - x - 12)
  if pressed then layoutsFeature.download(selected) end
end

return M
end

-- ===== modulo: ui/tabs/settings (src/ui/tabs/settings.lua) =====
__modules['ui/tabs/settings'] = function()
-- Pestana: ajustes del propio menu (idioma, tecla, acento, opacidad y posicion).
local core = import('core')
local CONFIG = import('config')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local LANGUAGES = { { 'es', 'Español' }, { 'en', 'English' } }
local PLACES = { 0, 0.5, 1 }

local savePending = false -- la opacidad se guarda al soltar el deslizador, no en cada fotograma

local function general(x, y, w)
  local s = core.state.settings
  local waiting = core.state.awaitingToggleKey
  local height = 45 * 2 + 44 + 8 + (waiting and 26 or 0)
  K.card(x, y, w, height)
  local inner, right = x + 14, x + w - 14
  y = y + 4

  local cy = K.setting(I18N.get('settings.language'), inner, y, w - 28, 44)
  local language = K.segment('language', LANGUAGES, s.language, right - K.segmentWidth(LANGUAGES, 32), cy - 16, nil, 32)
  if language then
    s.language = language
    core.persistSettings()
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.toggle_key'), inner, y, w - 28, 44, waiting)
  local pressed, left = K.buttonRight('toggle_key', I18N.get(waiting and 'common.cancel' or 'common.change'), right, cy - 15, 30)
  if pressed then core.state.awaitingToggleKey = not waiting end
  K.key(s.toggleKeyName, left - 10 - K.keyWidth(s.toggleKeyName, 26), cy)
  if waiting then
    K.text(I18N.get('settings.toggle_key_prompt'), inner, y + 50, 13, C.accentHi, nil, w - 28)
    y = y + 26
    K.line(inner, y + 44, inner + w - 28, y + 44)
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.close_gas'), inner, y, w - 28, 44, true)
  if K.toggle('close_gas', s.closeOnGas, right, cy) then
    s.closeOnGas = not s.closeOnGas
    core.persistSettings()
  end
  return height
end

local function appearance(x, y, w)
  local s = core.state.settings
  local height = 45 * 2 + 108 + 8
  K.card(x, y, w, height)
  local inner, right = x + 14, x + w - 14
  y = y + 4

  local cy = K.setting(I18N.get('settings.accent'), inner, y, w - 28, 44)
  for i, a in ipairs(T.ACCENTS) do
    local cx = right - 15 - (#T.ACCENTS - i) * 38
    if K.hit('accent_' .. i, cx - 17, cy - 17, 34, 34) then
      s.accentIndex = i
      T.applyAccent(i)
      core.persistSettings()
    end
    if ui.itemHovered() then ui.setTooltip(I18N.get(a.name)) end
    ui.drawCircleFilled(vec2(cx, cy), 13, a.c, 32)
    if s.accentIndex == i then ui.drawCircle(vec2(cx, cy), 16, C.white, 32, 2) end
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.opacity'), inner, y, w - 28, 44)
  local alpha, moving = K.slider('bg_alpha', s.bgAlpha, T.MIN_BG_ALPHA, 1, right - 244, cy, 190)
  K.textRight(string.format('%.0f %%', alpha * 100), right, cy, 15, C.text)
  if moving then
    s.bgAlpha, savePending = alpha, true
    T.applyBgAlpha(alpha)
  elseif savePending then
    savePending = false
    core.persistSettings()
  end
  y = y + 45

  -- Posicion: esquinas, bordes y centro. Al arrastrar el menu puede no coincidir con ninguna.
  local cellW, cellH, gap = 38, 24, 4
  local gridX, gridY = right - cellW * 3 - gap * 2, y + 14
  K.text(I18N.get('settings.position'), inner, y + 44, 15, C.text, nil, gridX - inner - 12)
  K.text(I18N.get('settings.position_hint'), inner, y + 64, 13, C.dim, nil, gridX - inner - 12)
  for row, py in ipairs(PLACES) do
    for column, px in ipairs(PLACES) do
      local cellX, cellY = gridX + (column - 1) * (cellW + gap), gridY + (row - 1) * (cellH + gap)
      local pressed, hovered = K.hit('place_' .. row .. column, cellX, cellY, cellW, cellH)
      local here = math.abs(s.posX - px) < 0.02 and math.abs(s.posY - py) < 0.02
      K.rect(cellX, cellY, cellW, cellH, here and C.accent or (hovered and C.buttonHi or C.segment), 5)
      if pressed then
        s.posX, s.posY = px, py
        core.persistSettings()
      end
    end
  end
  return height
end

local M = {}

function M.draw(x, y, w)
  y = K.heading(I18N.get('tab.settings'), nil, x, y, w) + 12
  y = y + general(x, y, w) + 12
  K.text(I18N.get('settings.appearance'), x, y + 10, 15, C.text, K.SEMIBOLD)
  y = y + 32
  return y + appearance(x, y, w)
end

function M.bar(x, cy, w)
  if K.buttonRight('settings_reset', I18N.get('settings.reset'), x + w, cy - 15, 30, { tooltip = I18N.get('settings.reset_hint') }) then
    core.resetAppearance()
    T.applyAccent(core.state.settings.accentIndex)
    T.applyBgAlpha(core.state.settings.bgAlpha)
  end
  K.text(I18N.get('settings.saved', CONFIG.version), x, cy, 13, C.dim)
end

return M
end

-- ===== modulo: ui/tabs/skin (src/ui/tabs/skin.lua) =====
__modules['ui/tabs/skin'] = function()
-- Vista de skins locales, dentro de la pestana de coche (ui/tabs/car).
local skin = import('features/skin')
local car = import('features/car')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local state = skin.state
local ROW_H, GAP = 50, 4

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  local carID = ac.getCarID(0)
  if state.carID ~= carID then skin.refresh() end -- la lista es la del coche actual

  local top = y
  y = K.heading(I18N.get('skin.title', car.displayName(carID)), I18N.get('skin.local_only'), x, y, w - 44) + 12
  if K.buttonRight('skin_reload', '', x + w, top + 7, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    skin.refresh()
  end

  if #state.skins == 0 then
    local lower, retry = K.notice('skin_retry', I18N.get('skin.not_found'), I18N.get('common.retry'), x, y, w)
    if retry then skin.refresh() end
    return lower
  end

  state.filter = K.input('skin_filter', state.filter, x, y, w, 36,
      { icon = 'search', hint = I18N.get('skin.filter', #state.skins) })
  y = y + 48

  local needle = state.filter:lower()
  local shown = {}
  for i, s in ipairs(state.skins) do
    if needle == '' or s.label:lower():find(needle, 1, true) then shown[#shown + 1] = i end
  end
  if #shown == 0 then
    K.text(I18N.get('common.no_results'), x + 2, y + 14, 15, C.dim)
    return bottom
  end

  K.list('cp_skin_list', x, y, w, bottom - y, #shown * (ROW_H + GAP) - GAP, function(width)
    for n, i in ipairs(shown) do
      local s = state.skins[i]
      local rowY = (n - 1) * (ROW_H + GAP)
      if K.row('skin_' .. s.id, 0, rowY, width, ROW_H, state.selected == i) then state.selected = i end
      ui.drawImage(s.preview or 'color::30303A', vec2(5, rowY + 5), vec2(75, rowY + 45), C.white,
          vec2(0, 0), vec2(1, 1), ui.ImageFit.Fill or ui.ImageFit.Fit)
      local right = width - 12
      if s.id == state.applied then right = K.pill(I18N.get('skin.applied'), right, rowY + ROW_H / 2) end
      K.text(s.label, 87, rowY + ROW_H / 2, 15, C.text, K.SEMIBOLD, right - 97)
    end
  end)
  return bottom
end

function M.hasBar() return #state.skins > 0 end

function M.bar(x, cy, w)
  local selected = state.skins[state.selected]
  local pressed, left = K.buttonRight('skin_apply', I18N.get('skin.apply'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected })
  K.pair(selected and selected.label or '', I18N.get('skin.apply_note'), x, cy, left - x - 12)
  if pressed then skin.apply(selected) end
end

return M
end

-- ===== modulo: ui/tabs/spectate (src/ui/tabs/spectate.lua) =====
__modules['ui/tabs/spectate'] = function()
-- Pestana: espectador (elegir piloto, segundo coche del plano, camara y telemetria).
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local data = spectate.data
local ROW_H, GAP, SET_H = 40, 4, 44
local OPTIONS_H = 5 * (SET_H + 1) + 7

local choosing = false    -- "Elegir" activo: las filas ofrecen fijar el segundo coche
local savePending = false -- los deslizadores se guardan al soltarlos

local function driverName(index) return ac.getDriverName(index) or ('#' .. tostring(index)) end

local function selectedDriver(players)
  for _, i in ipairs(players) do
    if i == data.selected then return i end
  end
  data.selected = nil
end

-- A quien se esta viendo, con quien y el boton para dejarlo. Devuelve la y inferior.
local function drawActive(x, y, w)
  local note
  -- Fantasma sin pedales (pasada antigua): avisar de por que salen sin datos.
  for _, i in ipairs({ data.target, data.companion }) do
    if spectate.isGhost(i) and not spectate.ghostHasPedals(i) then note = I18N.get('spectate.ghost_note') end
  end
  local noteHeight = note and K.wrapHeight(note, w - 28, 13) + 10 or 0
  K.card(x, y, w, 60 + noteHeight, C.greenSoft)
  local pressed, left = K.buttonRight('spect_stop', I18N.get('spectate.stop'), x + w - 14, y + 15, 30)
  K.pair(I18N.get('spectate.watching', driverName(data.target)),
      data.companion and I18N.get('spectate.with', driverName(data.companion)) or nil, x + 14, y + 30, left - x - 26)
  if note then K.wrap(note, x + 14, y + 58, w - 28, 13, C.dim) end
  if pressed then spectate.stop() end
  return y + 60 + noteHeight + 12
end

local function drawRow(i, y, w, manual)
  local id = 'spect_' .. i
  local selected = data.selected == i
  local cy = y + ROW_H / 2
  K.rowBackground(id, 0, y, w, ROW_H, selected)
  local right = w - 12
  if i == data.target then
    right = K.pill(I18N.get('spectate.live'), right, cy, 'red') - 10
  elseif manual then
    if data.manualCompanion == i then
      right = K.pill(I18N.get('spectate.second_car'), right, cy, 'green') - 10
    else
      local pressed, left = K.buttonRight('spect_pin_' .. i, I18N.get('spectate.pin'), right + 6, cy - 14, 28)
      if pressed then data.manualCompanion = i end
      right = left - 10
    end
  elseif selected then
    K.icon('check', right - 8, cy, 16)
    right = right - 26
  end
  local name = K.text(driverName(i), 12, cy, 15, C.text, K.SEMIBOLD, w * 0.45)
  K.text(ac.getCarName(i) or '', 24 + name, cy, 15, C.dim, nil, right - name - 24)
  if K.rowHit(id, 0, y, w, ROW_H) then data.selected = i end
end

local function drawOptions(x, y, w)
  local s = data.settings
  K.card(x, y, w, OPTIONS_H)
  local inner, right = x + 14, x + w - 14
  y = y + 3

  local manual = choosing or data.manualCompanion ~= nil
  local options = { { 'auto', I18N.get('spectate.companion_auto') }, { 'manual', I18N.get('spectate.companion_manual') } }
  local cy = K.setting(I18N.get('spectate.second_car_label'), inner, y, w - 28, SET_H)
  local mode = K.segment('spect_companion', options, manual and 'manual' or 'auto', right - K.segmentWidth(options, 30), cy - 15, nil, 30)
  if mode == 'auto' then
    choosing, data.manualCompanion = false, nil
  elseif mode == 'manual' then
    choosing = true
  end
  y = y + SET_H + 1

  local moving = false
  local function slider(key, label, min, max, format)
    local rowY = K.setting(I18N.get(label), inner, y, w - 28, SET_H)
    local value, active = K.slider('spect_' .. key, s[key], min, max, right - 244, rowY, 190)
    s[key], moving = value, moving or active
    K.textRight((string.format(format, value):gsub('%.', I18N.get('common.decimal'))), right, rowY, 15, C.text)
    y = y + SET_H + 1
  end
  slider('height', 'spectate.height', 0.5, 2.5, '%.1fx')
  slider('pitch', 'spectate.pitch', 45, 88, '%.0f°')
  if moving then
    savePending = true
  elseif savePending then
    savePending = false
    spectate.persist()
  end

  for n, key in ipairs({ 'showPedals', 'showWheel' }) do
    cy = K.setting(I18N.get(key == 'showPedals' and 'spectate.show_pedals' or 'spectate.show_wheel'), inner, y, w - 28, SET_H, n == 2)
    if K.toggle('spect_' .. key, s[key], right, cy) then
      s[key] = not s[key]
      spectate.persist()
    end
    y = y + SET_H + 1
  end
end

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  y = K.heading(I18N.get('spectate.title'), I18N.get('spectate.hint'), x, y, w) + 12
  if data.active then y = drawActive(x, y, w) end

  local players = spectate.players()
  local contentHeight = math.max(ROW_H, #players * (ROW_H + GAP) - GAP)
  local listHeight = math.min(contentHeight, math.max(ROW_H * 3, bottom - y - OPTIONS_H - 12))
  if #players == 0 then
    K.card(x, y, w, ROW_H)
    K.text(I18N.get('spectate.empty'), x + 12, y + ROW_H / 2, 15, C.dim, nil, w - 24)
  else
    K.list('cp_spectate_list', x, y, w, listHeight, contentHeight, function(width)
      for n, i in ipairs(players) do
        drawRow(i, (n - 1) * (ROW_H + GAP), width, choosing or data.manualCompanion ~= nil)
      end
    end)
  end
  y = y + listHeight + 12
  drawOptions(x, y, w)
  return y + OPTIONS_H
end

function M.hasBar() return #spectate.players() > 0 end

function M.bar(x, cy, w)
  local selected = selectedDriver(spectate.players())
  local watching = selected ~= nil and data.active and selected == data.target
  local label = selected and I18N.get('spectate.start', K.fit(driverName(selected), 150, 15, K.SEMIBOLD)) or I18N.get('spectate.start_none')
  local pressed, left = K.buttonRight('spect_start', label, x + w, cy - 18, 36,
      { kind = 'primary', icon = 'eye', disabled = not selected or watching })
  if selected then
    K.pair(driverName(selected), ac.getCarName(selected) or '', x, cy, left - x - 12)
  else
    K.pair(I18N.get('spectate.pick'), I18N.get('spectate.pits_note'), x, cy, left - x - 12)
  end
  if pressed then spectate.start(selected) end
end

return M
end

-- ===== modulo: ui/tabs/teleport (src/ui/tabs/teleport.lua) =====
__modules['ui/tabs/teleport'] = function()
-- Pestana: punto de reaparicion, tecla para volver a el y boxes.
local core = import('core')
local teleport = import('features/teleport')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

function M.draw(x, y, w)
  y = K.heading(I18N.get('tab.teleport'), nil, x, y, w) + 12
  local inner, innerW = x + 14, w - 28
  local saved = core.state.savedPoint ~= nil

  -- Punto guardado. Sin punto, la accion principal es guardarlo.
  K.card(x, y, w, 146)
  local titleX = inner
  if K.icon('location', inner + 8, y + 24, 16) then titleX = inner + 26 end
  local pillX = K.pill(I18N.get(saved and 'teleport.has_point' or 'teleport.no_point_pill'), inner + innerW, y + 24, saved and 'green' or nil)
  K.text(I18N.get('teleport.point'), titleX, y + 24, 15, C.text, K.SEMIBOLD, pillX - titleX - 10)
  if K.button('tp_return', I18N.get('teleport.return'), inner, y + 44, innerW, 46,
      { kind = saved and 'primary' or 'default', disabled = not saved }) then
    teleport.teleportToPoint()
  end
  if K.button('tp_save', I18N.get(saved and 'teleport.save_new' or 'teleport.save'), inner, y + 98, innerW, 36,
      { kind = saved and 'default' or 'primary' }) then
    teleport.savePoint()
  end
  y = y + 158

  -- Tecla para volver
  local controlW = 170
  K.card(x, y, w, 64)
  K.pair(I18N.get('teleport.key'), I18N.get('common.works_closed'), inner, y + 32, innerW - controlW - 12)
  K.control(teleport.returnButton, inner + innerW - controlW, y + 17, controlW, 30)
  y = y + 76

  -- Boxes
  K.card(x, y, w, 64)
  local pressed, left = K.buttonRight('tp_pits', I18N.get('teleport.pits'), inner + innerW, y + 17, 30)
  K.pair(I18N.get('teleport.pits_title'), I18N.get('teleport.pits_note'), inner, y + 32, left - inner - 12)
  if pressed then teleport.teleportToPits() end
  return y + 64
end

return M
end

-- ===== modulo: ui/tabs/track (src/ui/tabs/track.lua) =====
__modules['ui/tabs/track'] = function()
-- Pestana: circuito. Elegir uno y proponerlo, o votar la propuesta que haya en marcha.
local mv = import('features/mapvote')
local voteCard = import('ui/vote_card')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local mapvote = mv.data
mapvote.expanded = mapvote.expanded or {}   -- [carpeta del circuito] = true si esta desplegado

local ROW_H, SUB_H, GAP, INDENT = 40, 36, 4, 26
local MAX_GROUPS = 150

local function failed() return mapvote.tracksState == 'error' or mapvote.statusError ~= nil end
local function changing() return mapvote.status and mapvote.status.changing end
local function voting() return mapvote.status and mapvote.status.active and mapvote.status.proposal end

local function currentName()
  local current = mapvote.status and mapvote.status.current
  return current and mv.cleanName(current.name) or nil
end

local function isCurrent(entry)
  local current = mapvote.status and mapvote.status.current
  return current ~= nil and entry.track == current.track and entry.layout == current.layout
end

local function layoutName(entry) return entry.label or I18N.get('track.default_layout') end

local function selectedEntry()
  for _, e in ipairs(mapvote.tracks) do
    if e.id == mapvote.selected then return e end
  end
end

-- Filas a mostrar segun el filtro y los circuitos desplegados: { group, open, forced } o { entry }.
-- Con filtro, si coincide el circuito se ven todos sus trazados; si no, solo los que coinciden.
local function visibleRows()
  local rows, groups = {}, 0
  local needle = string.lower(mapvote.filter or '')
  for _, g in ipairs(mv.groups()) do
    local groupMatch = needle == '' or g.lname:find(needle, 1, true) ~= nil
    local entries = {}
    for _, e in ipairs(g.entries) do
      if groupMatch or e.lname:find(needle, 1, true) then entries[#entries + 1] = e end
    end
    if #entries > 0 then
      groups = groups + 1
      if groups > MAX_GROUPS then return rows, true end
      local forced = #g.entries > 1 and needle ~= '' and not groupMatch
      local open = #g.entries > 1 and (forced or mapvote.expanded[g.key] == true)
      rows[#rows + 1] = { group = g, open = open, forced = forced }
      if open then
        for _, e in ipairs(entries) do rows[#rows + 1] = { entry = e } end
      end
    end
  end
  return rows, false
end

local function drawGroup(row, y, w)
  local g = row.group
  local single = #g.entries == 1 and g.entries[1] or nil
  local containsSelected = false
  for _, e in ipairs(g.entries) do
    if e.id == mapvote.selected then containsSelected = true end
  end
  local selected = containsSelected and not row.open
  local cy = y + ROW_H / 2
  if K.row('group_' .. tostring(g.key), 0, y, w, ROW_H, selected) then
    if single then
      mapvote.selected = single.id
    elseif not row.forced then
      mapvote.expanded[g.key] = not row.open
    end
  end
  local right = w - 12
  if single then
    if selected then K.icon('check', right - 8, cy, 16) right = right - 26 end
  else
    K.icon(row.open and 'down' or 'right', right - 8, cy, 14)
    right = right - 28
  end
  if single and isCurrent(single) then
    right = K.pill(I18N.get('track.here'), right, cy) - 10
  else
    right = right - K.textRight(I18N.get(single and 'track.layout_count_one' or 'track.layout_count', #g.entries), right, cy, 13, C.dim) - 10
  end
  K.text(g.name, 12, cy, 15, C.text, K.SEMIBOLD, right - 12)
end

local function drawEntry(entry, y, w)
  local selected = entry.id == mapvote.selected
  local cy = y + SUB_H / 2
  if K.row('entry_' .. entry.id, INDENT, y, w - INDENT, SUB_H, selected) then mapvote.selected = entry.id end
  local right = w - 12
  if selected then K.icon('check', right - 8, cy, 16) right = right - 26 end
  if isCurrent(entry) then right = K.pill(I18N.get('track.here'), right, cy) - 10 end
  K.text(layoutName(entry), INDENT + 12, cy, 15, C.text, nil, right - INDENT - 12)
end

local function drawPicker(x, y, w, bottom)
  y = K.heading(I18N.get('track.propose_title'), I18N.get('track.propose_hint'), x, y, w) + 12
  mapvote.filter = K.input('track_filter', mapvote.filter, x, y, w - 46, 36,
      { icon = 'search', hint = I18N.get('track.filter_hint') })
  if K.button('track_reload', '', x + w - 36, y, 36, 36, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    mv.loadTracks()
  end
  y = y + 48

  local rows, limited = visibleRows()
  if #rows == 0 then
    K.text(I18N.get(mapvote.tracksState == 'ok' and 'common.no_results' or 'track.loading_list'), x + 2, y + 14, 15, C.dim)
    return bottom
  end
  local contentHeight = limited and 24 or -GAP
  for _, row in ipairs(rows) do contentHeight = contentHeight + (row.group and ROW_H or SUB_H) + GAP end
  K.list('cp_track_list', x, y, w, bottom - y, contentHeight, function(width)
    local rowY = 0
    for _, row in ipairs(rows) do
      if row.group then
        drawGroup(row, rowY, width)
        rowY = rowY + ROW_H + GAP
      else
        drawEntry(row.entry, rowY, width)
        rowY = rowY + SUB_H + GAP
      end
    end
    if limited then K.text(I18N.get('track.more_results'), 2, rowY + 10, 13, C.dim) end
  end)
  return bottom
end

local M = {}

function M.draw(x, y, w, h)
  if failed() then
    y = K.heading(I18N.get('tab.track'), nil, x, y, w) + 12
    local lower, retry = K.notice('track_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then mv.retry() end
    return lower
  end

  local name = currentName()
  local here = name and I18N.get('track.you_are_at', name) or I18N.get('common.loading')
  if changing() then
    local preset = mapvote.status.changeKind == 'preset'
    y = K.heading(I18N.get(preset and 'track.changing_preset' or 'track.changing'), here, x, y, w) + 12
    return (K.notice('track_changing', I18N.get('track.restart', mapvote.status.changeInSeconds or 0), nil, x, y, w))
  elseif voting() then
    y = K.heading(I18N.get('track.vote_active'), here, x, y, w) + 12
    local height = voteCard.height(w - 32, true) + 32
    K.card(x, y, w, height)
    voteCard.draw('tab_vote', x + 16, y + 16, w - 32, true)
    y = y + height + 12
    return y + K.wrap(I18N.get('track.wait_vote'), x, y, w, 13, C.dim)
  end
  return drawPicker(x, y, w, y + h)
end

function M.hasBar() return not failed() and not changing() and not voting() end

function M.bar(x, cy, w)
  local entry = selectedEntry()
  local cooldown = mapvote.status and mapvote.status.cooldownLeft or 0
  local title, note = I18N.get('track.pick'), I18N.get('track.restart_note')
  if entry then
    local several = false
    for _, g in ipairs(mv.groups()) do
      if g.name == entry.groupName and #g.entries > 1 then several = true end
    end
    title = several and (entry.groupName .. ', ' .. layoutName(entry)) or mv.cleanName(entry.name)
  end
  if cooldown > 0 then
    note = I18N.get('track.cooldown', cooldown)
  elseif entry and isCurrent(entry) then
    note = I18N.get('track.already_current')
  end
  local pressed, left = K.buttonRight('track_propose', I18N.get('track.propose'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not entry or cooldown > 0 or isCurrent(entry) })
  K.pair(title, note, x, cy, left - x - 12)
  if pressed then mv.propose(entry) end
end

return M
end

-- ===== modulo: ui/theme (src/ui/theme.lua) =====
__modules['ui/theme'] = function()
-- Colores, acento, opacidad e iconos de CSP. Sin logica de negocio.
-- Los controles (botones, listas, textos...) estan en ui/kit.
local M = {}

-- Color a partir de su codigo hexadecimal ('d8232a') y su opacidad.
local function hex(code, alpha)
  local function channel(from) return tonumber(code:sub(from, from + 1), 16) / 255 end
  return rgbm(channel(1), channel(3), channel(5), alpha or 1)
end
M.hex = hex

M.C = {
  text       = hex('f1f3f5'),
  dim        = hex('a8afb9'), -- texto secundario
  faint      = hex('8b929c'), -- titulos de grupo y datos descartados
  line       = rgbm(1, 1, 1, 0.09),
  card       = rgbm(1, 1, 1, 0.045),
  cardHover  = rgbm(1, 1, 1, 0.085),
  shade      = rgbm(0, 0, 0, 0.22), -- navegacion y barra de accion
  field      = rgbm(1, 1, 1, 0.07),
  fieldLine  = rgbm(1, 1, 1, 0.13),
  button     = hex('272a35'),
  buttonHi   = hex('353947'),
  segment    = hex('3a3e4c'),
  track      = rgbm(1, 1, 1, 0.12), -- fondo de barras de progreso y deslizadores
  cap        = hex('e8eaee'), -- teclas
  capText    = hex('14151b'),
  green      = hex('35b868'),
  greenBtn   = hex('1f7a45'),
  greenBtnHi = hex('27935a'),
  greenBg    = hex('1d4c31'),
  greenText  = hex('9ff0bf'),
  greenSoft  = hex('35b868', 0.13),
  redBg      = hex('5b1d22'),
  redText    = hex('ffb3b5'),
  dangerLine = hex('8e3a40'),
  dangerText = hex('ff8b8e'),
  dangerSoft = hex('8e3a40', 0.35),
  amber      = hex('e8b021'),
  amberBg    = hex('54400f'),
  amberBgHi  = hex('6b5215'),
  amberText  = hex('ffdc85'),
  border     = rgbm(1, 1, 1, 0.08),
  white      = rgbm(1, 1, 1, 1),
}
local C = M.C

-- Fondo de las ventanas sin opacidad, para recalcularlo cuando cambia.
local BG = hex('0d0e14')

-- Colores de acento: c = seleccion y accion principal; hover = raton encima; hi = textos y detalles.
M.ACCENTS = {
  { name = 'color.green',  c = hex('2f9e5b'), hover = hex('38b56a'), hi = hex('5fd68f') },
  { name = 'color.purple', c = hex('7c4fd0'), hover = hex('9068e0'), hi = hex('b48cff') },
  { name = 'color.orange', c = hex('c2621c'), hover = hex('d9772b'), hi = hex('ffa45c') },
  { name = 'color.blue',   c = hex('1f7f95'), hover = hex('2797b0'), hi = hex('55cfe6') },
  { name = 'color.red',    c = hex('d8232a'), hover = hex('ea3b42'), hi = hex('ff4a4f') },
}

-- Indice del acento por defecto (rojo). Debe coincidir con accentIndex en core.lua.
M.DEFAULT_ACCENT = 5

function M.applyAccent(index)
  local a = M.ACCENTS[index] or M.ACCENTS[M.DEFAULT_ACCENT]
  C.accent, C.accentHover, C.accentHi = a.c, a.hover, a.hi
  C.accentSoft = rgbm(a.c.r, a.c.g, a.c.b, 0.17)    -- fila elegida
  C.accentStrong = rgbm(a.c.r, a.c.g, a.c.b, 0.24)  -- piloto o batalla en la salida
end
M.applyAccent(M.DEFAULT_ACCENT)

-- Opacidad minima del fondo (tambien es el minimo del deslizador de Ajustes).
M.MIN_BG_ALPHA = 0.15

function M.applyBgAlpha(alpha)
  C.bg = rgbm(BG.r, BG.g, BG.b, math.max(M.MIN_BG_ALPHA, math.min(1, alpha)))
end
M.applyBgAlpha(0.92)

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

return M
end

-- ===== modulo: ui/vote_card (src/ui/vote_card.lua) =====
__modules['ui/vote_card'] = function()
-- Votacion de circuito en marcha: propuesta, tiempo, recuento y botones. La comparten la pestana de
-- circuito y la ventana flotante (ui/vote_window).
local mv = import('features/mapvote')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local function question(status) return I18N.get('track.vote_question', mv.cleanName(status.proposal.name)) end

function M.height(w, large)
  local status = mv.data.status
  return K.wrapHeight(question(status), w - 70, 19, K.SEMIBOLD) + 76 + (large and 46 or 36)
end

-- large = botones grandes. Devuelve la y inferior.
function M.draw(id, x, y, w, large)
  local status = mv.data.status
  K.pill(I18N.get('track.seconds', status.secondsLeft or 0), x + w, y + 13, 'amber')
  y = y + K.wrap(question(status), x, y, w - 70, 19, C.text, K.SEMIBOLD) + 2
  K.text(I18N.get('track.proposer', tostring(status.proposer or '?')), x, y + 9, 13, C.dim, nil, w)
  y = y + 28

  K.progress(x, y, w, status.yes / math.max(1, status.needed))
  local width = K.text(tostring(status.yes), x, y + 22, 13, C.text, K.BOLD)
  K.text(I18N.get('track.votes_needed', status.needed), x + width + 4, y + 22, 13, C.text)
  K.textRight(I18N.get('track.votes_against', status.no), x + w, y + 22, 13, C.dim)
  y = y + 46

  local voted -- true, false o nil si aun no ha votado
  if mv.data.myVoteFor == status.proposal.id then voted = mv.data.myVote end
  local h, half = large and 46 or 36, (w - 10) / 2
  if K.button(id .. '_yes', I18N.get('track.yes'), x, y, half, h, { kind = 'ok', icon = 'check', selected = voted == true }) then
    mv.castVote(true)
  end
  if K.button(id .. '_no', I18N.get('track.no'), x + half + 10, y, half, h, { icon = 'close', selected = voted == false }) then
    mv.castVote(false)
  end
  return y + h
end

return M
end

-- ===== modulo: ui/vote_window (src/ui/vote_window.lua) =====
__modules['ui/vote_window'] = function()
-- Votacion de circuito en la esquina, para votar sin abrir el menu.
local core = import('core')
local mv = import('features/mapvote')
local voteCard = import('ui/vote_card')
local T = import('ui/theme')
local K = import('ui/kit')

local M = {}

local WIDTH = 440

function M.draw()
  local status = mv.data.status
  if not status or not status.active or not status.proposal then return end
  -- Con la pestana de circuito abierta la votacion ya se ve dentro del menu.
  if core.state.open and core.state.tab == 'track' then return end
  local height = voteCard.height(WIDTH - 40) + 28
  local x, y = K.placeRight(WIDTH, height)
  K.window('clippingpoint/track_vote', x, y, WIDTH, height, nil, function()
    K.edge(height, T.C.accent)
    voteCard.draw('vote', 22, 14, WIDTH - 40)
  end)
end

return M
end

-- ===== modulo: ui/welcome (src/ui/welcome.lua) =====
__modules['ui/welcome'] = function()
-- Mensaje de bienvenida en el centro de la pantalla al entrar al servidor (una vez por sesion).
-- Indica la tecla configurada para abrir el menu. Desaparece al abrir el menu o tras unos segundos.
local core = import('core')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, HEIGHT = 460, 176
local DURATION = 12 -- segundos visible (sin contar el fundido)
local FADE = 0.8    -- segundos de fundido de entrada/salida

local shownAt       -- os.clock() del primer frame en pista (nil = aun no)
local closingAt     -- os.clock() en que empezo el fundido de salida
local done = false

local function content()
  local center = WIDTH / 2
  K.textCenter(I18N.get('welcome.title'), center, 32, 15, C.dim)

  local widthA, widthB = K.measure('Clipping', 36), K.measure('Point', 36)
  local x = center - (widthA + widthB) / 2
  K.text('Clipping', x, 66, 36, C.text)
  K.text('Point', x + widthA, 66, 36, C.accentHi)

  -- "Pulsa [M] para abrir el menu": la tecla se dibuja como tal en medio de la frase.
  local key = core.state.settings.toggleKeyName
  local before, after = I18N.get('welcome.key'):match('^(.-)%s*%%s%s*(.*)$')
  local beforeW, keyW, afterW = K.measure(before, 17), K.keyWidth(key, 26), K.measure(after, 17)
  x = center - (beforeW + keyW + afterW + 16) / 2
  K.text(before, x, 115, 17, C.text)
  K.key(key, x + beforeW + 8, 115)
  K.text(after, x + beforeW + keyW + 16, 115, 17, C.text)

  K.textCenter(I18N.get('welcome.note'), center, 148, 13, C.dim, nil, WIDTH - 40)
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

  local sw, sh = K.screenSize()
  K.setFade(alpha)
  K.window('clippingpoint/welcome', math.max(0, (sw - WIDTH) / 2), math.max(0, (sh - HEIGHT) / 2), WIDTH, HEIGHT,
      { passive = true }, content)
  K.setFade(1)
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
local kit = import('ui/kit')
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
    local ownCar = ac.getCar(0)
    if ownCar and ownCar.gas > 0 then core.state.open = false end
  end
  teleport.update()
  mapvote.update(dt, core.state.open and core.state.tab == 'track')
  car.update(dt, core.state.open and core.state.tab == 'car' and core.state.carView == 'car')
  admin.update(dt, core.state.open and core.state.tab == 'admin')
  layouts.update(dt, core.state.open and core.state.tab == 'layouts')
  ghost.update(dt, core.state.open and core.state.tab == 'ghost')
  spectate.update(dt)
  competition.update(dt)
end

function script.drawUI()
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
  kit.beginFrame()
  core.state.typing = false -- lo vuelve a poner el campo que se este editando (ui/kit, input)
  if core.state.open then menu.drawWindow() end
  welcome.draw() -- bienvenida al entrar (una vez por sesion)
  -- Los avisos se apilan en este orden (ver kit.placeCenter y kit.placeRight).
  voteWindow.draw()
  ghostHud.draw()
  adminWarning.draw()
  changeNotice.draw()
  ghostConfirm.draw()
  spectateHud.draw()
  compJudge.draw()
  compOverlay.draw()
  adminPlayers.draw()
  adminConfirm.draw() -- lo ultimo: ventana modal por encima de todo
end
end
import('__main')

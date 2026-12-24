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

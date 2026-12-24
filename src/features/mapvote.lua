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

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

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

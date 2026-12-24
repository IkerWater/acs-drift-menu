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

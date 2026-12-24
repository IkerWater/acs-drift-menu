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

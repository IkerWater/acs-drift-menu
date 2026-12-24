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

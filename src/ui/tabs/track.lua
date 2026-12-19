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

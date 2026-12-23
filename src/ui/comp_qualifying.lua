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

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

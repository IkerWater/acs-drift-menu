-- Ventana flotante de la competicion. Para el juez es el panel de control (se ve aunque el menu
-- este cerrado, encima de la camara de espectador; por defecto a la izquierda y se puede arrastrar
-- por la cabecera); para el resto es una vista de solo lectura de la clasificacion o el cuadro.
-- Se abre desde la pestana Competicion o con la tecla configurable (features/competition).
local core = import('core')
local comp = import('features/competition')
local admin = import('features/admin')
local qualifying = import('ui/comp_qualifying')
local bracket = import('ui/comp_bracket')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

local WIDTH, HEADER_H, PAD = 640, 52, 18
local ROW_H, NOTE_H = 40, 28
local PHASES = { registration = 1, qualifying = 2, bracket = 3, finished = 4 }

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones.
local stored = ac.storage({ posX = 24, posY = 90 }, 'clippingPoint.compJudge.')
local window = { x = K.validNumber(stored.posX, 24), y = K.validNumber(stored.posY, 90), dragging = false }
local height = 600 -- el del contenido del ultimo fotograma

local function header(judgeMode)
  K.text(I18N.get(judgeMode and 'comp.judge_title' or 'comp.heading'), PAD, HEADER_H / 2, 19, C.text, K.SEMIBOLD, WIDTH - 130)
  if K.buttonRight('comp_close', '', WIDTH - 12, 11, 30, { icon = 'close' }) then
    if judgeMode then data.judgeOpen = false else data.viewerOpen = false end
  end
  if K.button('comp_min', '', WIDTH - 78, 11, 30, 30, { icon = data.judgeMin and 'plus' or 'minus' }) then
    data.judgeMin = not data.judgeMin
  end
  if not data.judgeMin then K.line(0, HEADER_H, WIDTH, HEADER_H) end
end

-- Barra de accion al pie de la ventana. draw(x, y, w) devuelve su alto.
local function footer(y, draw)
  K.line(0, y, WIDTH, y)
  return y + draw(PAD, y, WIDTH - PAD * 2)
end

-- Piloto llamado a la salida en la clasificacion, con el boton para dar la salida (semaforo).
local function calledCard(x, y, w)
  local id = data.state.calledEntrant
  if id == 0 then return y end
  K.card(x, y, w, 70, C.accentStrong)
  local counting = data.lights and os.clock() < data.lights.goAt + 1
  local go, left = K.buttonRight('called_go', I18N.get('comp.go'), x + w - 14, y + 12, 46,
      { kind = 'primary', disabled = counting or comp.busy() })
  local watch, watchLeft = K.buttonRight('called_watch', I18N.get('comp.watch_short'), left - 10, y + 20, 30, { icon = 'eye' })
  K.text(I18N.get('comp.on_start'), x + 14, y + 22, 13, C.dim)
  K.text(comp.name(id), x + 14, y + 44, 19, C.text, K.SEMIBOLD, watchLeft - x - 26)
  if go then comp.go() elseif watch then bracket.watch(id) end
  return y + 82
end

-- Quien ha rechazado la invitacion (solo los que siguen conectados).
local function declinedNames()
  local names = {}
  for _, sid in ipairs(data.state.declined or {}) do
    for i = 1, ac.getSim().carsCount - 1 do
      local car = ac.getCar(i)
      if car and car.isConnected and car.sessionID == sid then names[#names + 1] = ac.getDriverName(i) end
    end
  end
  return names
end

local function registration(x, y, w, room, judgeMode)
  local list = data.state.entrants or {}
  K.text(I18N.get(#list == 1 and 'comp.registered_one' or 'comp.registered', #list), x, y + 10, 15, C.text, K.SEMIBOLD)
  y = y + 32
  if #list == 0 then
    y = K.notice('reg_empty', I18N.get('comp.no_entrants'), nil, x, y, w)
  else
    local contentH = #list * (ROW_H + 4) - 4
    local listH = math.min(contentH, room - 170)
    K.list('cp_comp_reg', x, y, w, listH, contentH, function(width)
      for n, e in ipairs(list) do
        local rowY = (n - 1) * (ROW_H + 4)
        K.rect(0, rowY, width, ROW_H, C.card, 8)
        local right = width - 8
        if judgeMode then
          local pressed
          pressed, right = K.buttonRight('reg_remove_' .. e.id, I18N.get('comp.remove'), right, rowY + 6, 28, { disabled = comp.busy() })
          if pressed then comp.remove(e.id) end
        end
        local offline = e.sessionId < 0
        K.text(offline and e.name .. ' ' .. I18N.get('comp.offline') or e.name, 12, rowY + ROW_H / 2, 15,
            offline and C.dim or C.text, K.SEMIBOLD, right - 24)
      end
    end)
    y = y + listH
  end
  if not judgeMode then return y + 16 end

  local declined = declinedNames()
  if #declined > 0 then
    K.text(I18N.get('comp.declined_list', table.concat(declined, ', ')), x, y + 20, 13, C.dim, nil, w)
    y = y + 22
  end
  return footer(y + 16, function(fx, fy, fw)
    local pressed, left = K.buttonRight('start_qualifying', I18N.get('comp.start_qualifying'), fx + fw, fy + 14, 36,
        { kind = 'primary', disabled = #list < 2 or comp.busy() })
    K.pair(I18N.get('comp.registration_ready'), I18N.get('comp.registration_hint'), fx, fy + 32, left - fx - 12)
    if pressed then comp.startQualifying() end
    return 64
  end)
end

local MEDALS = { T.hex('ffcc33'), T.hex('ccd0d8'), T.hex('cc8040') }

local function finished(x, y, w, room, judgeMode)
  local podium = data.state.bracket and data.state.bracket.podium or {}
  local width = (w - 20) / 3
  for n = 1, 3 do
    if podium[n] and podium[n] ~= 0 then
      local left = x + (n - 1) * (width + 10)
      K.card(left, y, width, 44)
      ui.drawCircleFilled(vec2(left + 24, y + 22), 12, MEDALS[n], 24)
      K.textCenter(tostring(n), left + 24, y + 22, 14, C.capText, K.BOLD)
      K.text(comp.name(podium[n]), left + 46, y + 22, 15, C.text, K.SEMIBOLD, width - 56)
    end
  end
  y = bracket.drawBracket(x, y + 60, w, room - 60 - (judgeMode and 80 or 16)) + 16
  if not judgeMode then return y end
  return footer(y, function(fx, fy, fw)
    local pressed, left = K.buttonRight('close_competition', I18N.get('comp.close_competition'), fx + fw, fy + 14, 36,
        { kind = 'primary', disabled = comp.busy() })
    K.pair(I18N.get('comp.finished'), I18N.get('comp.finished_note'), fx, fy + 32, left - fx - 12)
    if pressed then comp.close() end
    return 64
  end)
end

-- Dibuja el contenido segun la fase. bottom = limite inferior de la ventana. Devuelve la y inferior.
local function body(judgeMode, bottom)
  local x, w, y = PAD, WIDTH - PAD * 2, HEADER_H + 14
  local phase = comp.phase()
  K.steps(comp.phaseNames(), PHASES[phase] or 0, x, y, w)
  y = y + 41
  if judgeMode and not admin.data.isAdmin then
    y = K.notice('judge_admin', I18N.get('comp.judge_need_admin'), nil, x, y, w) + 12
  end

  if phase == 'registration' then
    return registration(x, y, w, bottom - y, judgeMode)
  elseif phase == 'qualifying' then
    if judgeMode then y = calledCard(x, y, w) end
    y = qualifying.drawTable(x, y, w, math.max(150, bottom - y - (judgeMode and 124 or 16)), judgeMode) + 16
    return judgeMode and footer(y, qualifying.drawBar) or y
  elseif phase == 'bracket' then
    y = bracket.drawBracket(x, y, w, math.max(150, bottom - y - (judgeMode and 260 or 90))) + 16
    K.line(0, y, WIDTH, y)
    return bracket.drawBattlePanel(x, y + 16, w, judgeMode) + 18
  elseif phase == 'finished' then
    return finished(x, y, w, bottom - y, judgeMode)
  end
  return y
end

function M.draw()
  local judgeMode = comp.isJudge()
  local show = (judgeMode and data.judgeOpen) or (not judgeMode and data.viewerOpen)
  if not show or not comp.exists() then
    window.dragging = false
    return
  end

  -- Los errores y avisos del menu no se verian con el menu cerrado: van en una linea al pie.
  local state = core.state
  local note = not state.open and not data.judgeMin and state.message ~= '' and os.clock() - state.messageTime < 6
      and state.message or nil

  local _, sh = K.screenSize()
  local maxH = math.min(sh - 40, 940)
  local h = data.judgeMin and HEADER_H or math.min(height, maxH) + (note and NOTE_H or 0)
  if K.drag(window, WIDTH, h, HEADER_H, 90) then stored.posX, stored.posY = window.x, window.y end
  K.window('clippingpoint/comp_judge', window.x, window.y, WIDTH, h, nil, function()
    header(judgeMode)
    if data.judgeMin then return end
    height = body(judgeMode, maxH)
    if note then K.text(note, PAD, h - NOTE_H / 2, 13, C.dim, nil, WIDTH - PAD * 2) end
  end)
end

return M

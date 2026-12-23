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
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

local WIDTH = 620
local MIN_H = 54
local PAD = vec2(14, 10)
local HEADER_H = 40      -- zona de arrastre (la cabecera, sin los botones de la derecha)
local BUTTONS_W = 2 * 30 + 6 + PAD.x

-- Posicion en pixeles (esquina superior izquierda), guardada en CSP entre sesiones.
local stored = ac.storage({ posX = 24, posY = 90 }, 'clippingPoint.compJudge.')
local function validNumber(v, default)
  if type(v) ~= 'number' or v ~= v or v == math.huge or v == -math.huge then return default end
  return v
end
local pos = vec2(validNumber(stored.posX, 24), validNumber(stored.posY, 90))
local dragging = false

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

-- Arrastre por la cabecera (mismo patron que el menu principal, ver ui/menu.lua). La ventana
-- nunca se sale de la pantalla; se guarda la posicion al soltar.
local function updatePosition(height)
  local sw, sh = screenSize()
  local maxX, maxY = math.max(0, sw - WIDTH), math.max(0, sh - height)
  local mouse = ui.mousePos()
  local overHeader = mouse.x >= pos.x and mouse.x <= pos.x + WIDTH - BUTTONS_W
      and mouse.y >= pos.y and mouse.y <= pos.y + HEADER_H
  if not dragging and overHeader and ui.mouseClicked(ui.MouseButton.Left) then
    dragging = true
  end
  if dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ui.mouseDelta()
      pos.x, pos.y = pos.x + delta.x, pos.y + delta.y
    else
      dragging = false
      stored.posX, stored.posY = pos.x, pos.y
    end
  end
  pos.x = math.max(0, math.min(maxX, pos.x))
  pos.y = math.max(0, math.min(maxY, pos.y))
end

local PHASE_KEYS = {
  registration = 'comp.phase_registration',
  qualifying = 'comp.phase_qualifying',
  bracket = 'comp.phase_bracket',
  finished = 'comp.phase_finished',
}

local function header(judgeMode)
  local title = (judgeMode and I18N.get('comp.judge_title') or I18N.get('tab.competition'))
      .. '  ·  ' .. I18N.get(PHASE_KEYS[comp.phase()] or 'comp.phase_none')
  local y = ui.getCursor().y
  ui.setCursor(vec2(PAD.x, y + 6))
  ui.textColored(string.upper(title), C.accentHi)
  -- Minimizar y cerrar, arriba a la derecha.
  ui.setCursor(vec2(WIDTH - PAD.x - 2 * 30 - 6, y))
  if styledButton((data.judgeMin and '+' or '-') .. '##comp_min', vec2(30, 28), false) then
    data.judgeMin = not data.judgeMin
  end
  ui.sameLine(0, 6)
  if styledButton('x##comp_close', vec2(30, 28), false) then
    if judgeMode then data.judgeOpen = false else data.viewerOpen = false end
  end
  ui.setCursor(vec2(PAD.x, y + 34))
end

-- Barra fija del juez: quien esta llamado a la salida y el boton de SALIDA (semaforo para todos).
local function calledBar()
  local s = data.state
  local text
  if s.phase == 'qualifying' and s.calledEntrant ~= 0 then
    text = comp.name(s.calledEntrant)
  elseif s.phase == 'bracket' and s.calledBattle ~= 0 then
    local b = comp.battle(s.calledBattle)
    if b then
      local chaser = b.leader == b.a and b.b or b.a
      text = comp.name(b.leader) .. '  vs  ' .. comp.name(chaser)
    end
  end
  if not text then return end
  local w = ui.availableSpaceX()
  ui.pushStyleColor(ui.StyleColor.ChildBg, C.surface)
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_called', vec2(w, 46), false, function()
    ui.setCursor(vec2(10, 6))
    ui.pushFont(ui.Font.Small)
    ui.textColored(I18N.get('comp.on_start'), C.dim)
    ui.popFont()
    ui.setCursor(vec2(10, 22))
    ui.textColored(text, C.accentHi)
    local counting = data.lights and os.clock() < data.lights.goAt + 1
    ui.setCursor(vec2(w - 150, 7))
    if styledButton(I18N.get('comp.go') .. '##bar_go', vec2(140, 32), true, counting or comp.busy()) then comp.go() end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  ui.dummy(vec2(0, 4))
end

local function registration(judgeMode)
  local s = data.state
  local list = s.entrants or {}
  sectionTitle(I18N.get('comp.registered', #list), C.accentHi)
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_reg', vec2(-0.1, math.max(80, ui.availableSpaceY() - (judgeMode and 120 or 10))), false, function()
    if #list == 0 then
      ui.dummy(vec2(0, 6))
      ui.indent(8)
      smallText(I18N.get('comp.no_entrants'))
      ui.unindent(8)
    end
    for n, e in ipairs(list) do
      local y = (n - 1) * 32 + 4
      ui.setCursor(vec2(10, y + 7))
      ui.textColored(e.name, e.sessionId < 0 and C.dim or C.text)
      if judgeMode then
        ui.setCursor(vec2(ui.windowSize().x - 46, y + 2))
        if styledButton('x##reg_rm_' .. e.id, vec2(28, 26), false, comp.busy()) then comp.remove(e.id) end
        if ui.itemHovered() then ui.setTooltip(I18N.get('comp.remove')) end
      end
    end
    ui.setCursor(vec2(0, #list * 32 + 8))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
  if not judgeMode then return end

  -- Quien ha rechazado (solo los que siguen conectados).
  local names = {}
  for _, sid in ipairs(s.declined or {}) do
    for i = 1, ac.getSim().carsCount - 1 do
      local car = ac.getCar(i)
      if car and car.isConnected and car.sessionID == sid then names[#names + 1] = ac.getDriverName(i) end
    end
  end
  if #names > 0 then smallText(I18N.get('comp.declined_list', table.concat(names, ', '))) end
  smallText(I18N.get('comp.registration_hint'))
  ui.dummy(vec2(0, 4))
  if styledButton(I18N.get('comp.start_qualifying') .. '##start_q', vec2(-0.1, 36), true, #list < 2 or comp.busy()) then
    comp.startQualifying()
  end
end

local function finished(judgeMode)
  local podium = data.state.bracket and data.state.bracket.podium or {}
  sectionTitle(I18N.get('comp.podium_title'), C.accentHi)
  for n = 1, 3 do
    if podium[n] and podium[n] ~= 0 then
      smallText(string.format('%d.  %s', n, comp.name(podium[n])), n == 1 and C.accentHi or C.text)
    end
  end
  ui.dummy(vec2(0, 4))
  bracket.drawBracket(math.max(120, ui.availableSpaceY() - (judgeMode and 50 or 6)), false)
  if judgeMode then
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('comp.close_competition') .. '##close_comp', vec2(-0.1, 34), true, comp.busy()) then comp.close() end
  end
end

local function body(judgeMode)
  local phase = comp.phase()
  if judgeMode and not admin.data.isAdmin then
    smallText(I18N.get('comp.judge_need_admin'), C.accentHi)
    ui.dummy(vec2(0, 4))
  end
  if judgeMode then calledBar() end
  if phase == 'registration' then
    registration(judgeMode)
  elseif phase == 'qualifying' then
    local reserve = judgeMode and 210 or 6
    qualifying.drawTable(math.max(120, ui.availableSpaceY() - reserve), judgeMode)
    if judgeMode then qualifying.drawClose() end
  elseif phase == 'bracket' then
    bracket.drawBracket(math.max(140, ui.availableSpaceY() - (judgeMode and 170 or 80)), judgeMode)
    ui.dummy(vec2(0, 4))
    bracket.drawBattlePanel(judgeMode)
  elseif phase == 'finished' then
    finished(judgeMode)
  end
end

function M.draw()
  core.state.typing = false -- lo vuelve a poner un campo de puntos activo (ui/comp_qualifying)
  local judgeMode = comp.isJudge()
  local show = (judgeMode and data.judgeOpen) or (not judgeMode and data.viewerOpen)
  if not show or not comp.exists() then
    dragging = false
    return
  end

  local _, sh = screenSize()
  local height = data.judgeMin and MIN_H or math.min(math.max(420, sh - 180), 780)
  updatePosition(height)
  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, PAD)
  ui.toolWindow('clippingpoint/comp_judge', pos, vec2(WIDTH, height), false, true, function()
    header(judgeMode)
    if not data.judgeMin then body(judgeMode) end
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

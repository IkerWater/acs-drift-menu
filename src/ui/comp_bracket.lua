-- Cuadro de eliminacion de la competicion: rondas en columnas (con scroll) y, para el juez,
-- las acciones de la batalla seleccionada (camara, llamar a la salida, salida, ganador, OMT).
-- Las posiciones se calculan en coordenadas del contenido de la ventana hija, que son las mismas
-- para ui.setCursor y para ui.draw* (asi el scroll mueve las tarjetas y las lineas a la vez).
local core = import('core')
local comp = import('features/competition')
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

-- Con estas medidas el Top 8 (3 columnas) cabe sin scroll horizontal en la ventana del juez.
local CARD_W, CARD_H = 160, 50
local COL_GAP, ROW_GAP = 26, 10
local HEAD_H = 24
local THIRD_GAP = 40
local LINE = rgbm(1, 1, 1, 0.18)
local SCROLL_FLAGS = (ui.WindowFlags and ui.WindowFlags.HorizontalScrollbar) or 0

function M.roundName(size, round, third)
  if third then return I18N.get('comp.round_third') end
  local left = math.floor(size / 2 ^ round)
  if left == 2 then return I18N.get('comp.round_final') end
  if left == 4 then return I18N.get('comp.round_semi') end
  if left == 8 then return I18N.get('comp.round_quarter') end
  return I18N.get('comp.round_top', left)
end

-- Pone en camara al primer piloto y fija al segundo como acompanante (si esta en pista).
function M.watch(a, b)
  local ia = comp.carIndex(a)
  if not ia then return core.notify(I18N.get('comp.not_on_track', comp.name(a))) end
  spectate.data.selected = ia
  spectate.data.manualCompanion = b and comp.carIndex(b) or nil
  spectate.start(ia)
end

-- Boton con el icono del ojo (como el HUD del espectador).
function M.eyeButton(id, size, disabled)
  local p = ui.getCursor()
  local pressed = styledButton('##eye_' .. id, size, false, disabled)
  if ui.itemHovered() then ui.setTooltip(I18N.get('comp.watch')) end
  local center = p + size / 2
  if not T.icon({ 'Eye' }, center, 16, disabled and C.dim or C.text) then
    ui.setCursor(center - vec2(4, 8))
    ui.textColored('o', C.text)
  end
  return pressed
end

local function cardCenter(round, slot)
  local unit = CARD_H + ROW_GAP
  return vec2(round * (CARD_W + COL_GAP), HEAD_H + (slot + 0.5) * 2 ^ round * unit)
end

local function drawRow(battle, id, y, x)
  local e = comp.entrant(id)
  local color = C.text
  if battle.winner ~= 0 then color = battle.winner == id and C.accentHi or C.dim end
  local seed, name
  if id == 0 then
    seed, name, color = '', battle.bye and I18N.get('comp.bye') or '—', C.dim
  else
    seed = e and e.seed > 0 and tostring(e.seed) or ''
    name = comp.name(id)
  end
  -- Marca de quien lidera la primera pasada (solo mientras no hay ganador).
  if battle.winner == 0 and id ~= 0 and battle.leader == id and battle.a ~= 0 and battle.b ~= 0 then
    ui.drawRectFilled(vec2(x + 2, y + 3), vec2(x + 5, y + 19), C.accentHi, 2)
  end
  ui.setCursor(vec2(x + 9, y + 3))
  ui.textColored(seed, C.dim)
  ui.pushClipRect(vec2(x + 32, y), vec2(x + CARD_W - 8, y + 22), true)
  ui.setCursor(vec2(x + 32, y + 3))
  ui.textColored(name, color)
  ui.popClipRect()
end

local function drawCard(battle, topLeft, judgeMode)
  local x, y = topLeft.x, topLeft.y
  ui.setCursor(topLeft)
  if styledButton('##battle_' .. battle.id, vec2(CARD_W, CARD_H), data.selectedBattle == battle.id) then
    data.selectedBattle = battle.id
  end
  local called = data.state.calledBattle == battle.id
  if called then
    ui.drawRect(topLeft, topLeft + vec2(CARD_W, CARD_H), C.accentHi, 9, nil, 2)
  end
  ui.drawLine(vec2(x + 6, y + CARD_H / 2), vec2(x + CARD_W - 6, y + CARD_H / 2), LINE, 1)
  drawRow(battle, battle.a, y + 2, x)
  drawRow(battle, battle.b, y + CARD_H / 2 + 1, x)
  if battle.omt > 0 then
    local label = I18N.get('comp.omt_badge', battle.omt)
    ui.setCursor(vec2(x + CARD_W - T.textWidth(label) - 8, y + CARD_H / 2 - 9))
    ui.textColored(label, C.accentHi)
  end
end

-- Cuadro completo en una ventana hija de alto 'height'.
function M.drawBracket(height, judgeMode)
  local b = data.state and data.state.bracket
  if not b then return end
  local rounds, size = b.rounds, b.size
  local unit = CARD_H + ROW_GAP
  local contentW = rounds * (CARD_W + COL_GAP) - COL_GAP + 4
  local contentH = HEAD_H + size / 2 * unit
  local finalCenter = cardCenter(rounds - 1, 0)
  local thirdTop = finalCenter.y + CARD_H / 2 + THIRD_GAP
  local third
  for _, battle in ipairs(b.battles) do
    if battle.third then third = battle end
  end
  if third then contentH = math.max(contentH, thirdTop + CARD_H + 6) end

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_bracket', vec2(-0.1, height), false, SCROLL_FLAGS, function()
    local origin = vec2(8, 6)
    for r = 0, rounds - 1 do
      ui.setCursor(origin + vec2(r * (CARD_W + COL_GAP), 0))
      ui.textColored(string.upper(M.roundName(size, r)), C.accentHi)
    end
    -- Lineas primero, para que queden debajo de las tarjetas.
    for _, battle in ipairs(b.battles) do
      if not battle.third and battle.round < rounds - 1 then
        local from = origin + cardCenter(battle.round, battle.slot) + vec2(CARD_W, 0)
        local to = origin + cardCenter(battle.round + 1, math.floor(battle.slot / 2))
        local midX = from.x + COL_GAP / 2
        local color = battle.winner ~= 0 and C.accent or LINE
        ui.drawLine(from, vec2(midX, from.y), color, 2)
        ui.drawLine(vec2(midX, from.y), vec2(midX, to.y), color, 2)
        ui.drawLine(vec2(midX, to.y), to, color, 2)
      end
    end
    for _, battle in ipairs(b.battles) do
      if not battle.third then
        drawCard(battle, origin + cardCenter(battle.round, battle.slot) - vec2(0, CARD_H / 2), judgeMode)
      end
    end
    if third then
      local x = origin.x + (rounds - 1) * (CARD_W + COL_GAP)
      ui.setCursor(vec2(x, origin.y + thirdTop - 20))
      ui.textColored(string.upper(M.roundName(size, 0, true)), C.accentHi)
      drawCard(third, vec2(x, origin.y + thirdTop), judgeMode)
    end
    -- Tamano del contenido para el scroll.
    ui.setCursor(origin + vec2(contentW, contentH))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

-- Panel bajo el cuadro con la batalla seleccionada.
function M.drawBattlePanel(judgeMode)
  local battle = comp.battle(data.selectedBattle)
  if not battle then
    smallText(I18N.get('comp.select_battle'))
    return
  end
  local size = data.state.bracket.size
  local a, b = battle.a, battle.b
  sectionTitle(M.roundName(size, battle.round, battle.third) .. '  ·  ' .. comp.name(a) .. '  vs  ' .. comp.name(b), C.accentHi)

  if battle.winner ~= 0 then
    smallText(battle.bye and I18N.get('comp.bye_pass', comp.name(battle.winner))
        or I18N.get('comp.battle_won', comp.name(battle.winner)), C.text)
    return
  end
  if a == 0 or b == 0 then
    smallText(I18N.get('comp.battle_waiting'))
    return
  end
  local chaser = battle.leader == a and b or a
  smallText(I18N.get('comp.battle_order', comp.name(battle.leader), comp.name(chaser)), C.text)
  if battle.omt > 0 then smallText(I18N.get('comp.omt_count', battle.omt), C.accentHi) end
  if not judgeMode then return end
  if battle.blocked then smallText(I18N.get('comp.third_first'), C.accentHi) end

  local called = data.state.calledBattle == battle.id
  local gap = 6
  ui.dummy(vec2(0, 2))
  local w = (ui.availableSpaceX() - 34 - gap * 2) / 2
  if M.eyeButton('battle_' .. battle.id, vec2(34, 32)) then M.watch(battle.leader, chaser) end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.call') .. '##battle_call', vec2(w, 32), called, battle.blocked or comp.busy()) then
    comp.callBattle(battle.id)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.go') .. '##battle_go', vec2(w, 32), true, not called or comp.busy()) then comp.go() end

  local w3 = (ui.availableSpaceX() - gap * 2) / 3
  if styledButton(I18N.get('comp.wins', comp.name(a)) .. '##win_a', vec2(w3, 34), false, battle.blocked or comp.busy()) then
    comp.winner(battle.id, 0)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.wins', comp.name(b)) .. '##win_b', vec2(w3, 34), false, battle.blocked or comp.busy()) then
    comp.winner(battle.id, 1)
  end
  ui.sameLine(0, gap)
  if styledButton(I18N.get('comp.omt') .. '##omt', vec2(w3, 34), true, comp.busy()) then comp.omt(battle.id) end
end

return M

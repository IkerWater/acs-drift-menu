-- Cuadro de eliminacion de la competicion: rondas en columnas (con scroll si no caben) y, para el
-- juez, las acciones de la batalla elegida (camara, llamar a la salida, salida, ganador, OMT).
local core = import('core')
local comp = import('features/competition')
local spectate = import('features/spectate')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

-- Con estas medidas el Top 8 (3 columnas) cabe sin scroll horizontal en la ventana del juez.
local CARD_W, ROW_H, COL_GAP, ROW_GAP = 168, 28, 50, 13
local CARD_H = ROW_H * 2 + 1
local UNIT = CARD_H + ROW_GAP
local HEAD_H = 28
local THIRD_GAP = 52
local SCROLLBAR = 16
local WIRE = T.hex('565b69')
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

-- ------------------------------------------------------------------ cuadro
local function columnX(round) return round * (CARD_W + COL_GAP) end
local function centerY(round, slot) return HEAD_H - ROW_GAP / 2 + (slot + 0.5) * 2 ^ round * UNIT end

local function drawDriver(battle, id, x, y)
  local cy = y + ROW_H / 2
  if id == 0 then
    K.text(battle.bye and I18N.get('comp.bye') or I18N.get('comp.to_be_decided'), x + 32, cy, 15, C.dim)
    return
  end
  local e = comp.entrant(id)
  local decided, won = battle.winner ~= 0, battle.winner == id
  -- Marca de quien lidera la primera pasada (solo mientras no hay ganador).
  if not decided and battle.leader == id and battle.a ~= 0 and battle.b ~= 0 then
    K.rect(x + 3, cy - 8, 3, 16, C.accentHi, 1)
  end
  if e and e.seed > 0 then K.text(tostring(e.seed), x + 11, cy, 13, C.dim) end
  if won then K.icon('check', x + CARD_W - 16, cy, 14, T.hex('6fe09b')) end
  K.text(comp.name(id), x + 32, cy, 15, decided and not won and C.faint or C.text, won and K.SEMIBOLD or nil,
      CARD_W - 42 - (won and 20 or (battle.omt > 0 and not decided and 56 or 0)))
end

local function drawCard(battle, x, y)
  local called = data.state.calledBattle == battle.id
  local pressed, hovered = K.hit('battle_' .. battle.id, x, y, CARD_W, CARD_H)
  if pressed then data.selectedBattle = battle.id end
  K.rect(x, y, CARD_W, CARD_H, hovered and C.buttonHi or T.hex('22252f'), 8)
  if called then K.rect(x, y, CARD_W, CARD_H, C.accentStrong, 8) end
  K.line(x + 1, y + ROW_H + 0.5, x + CARD_W - 1, y + ROW_H + 0.5)
  drawDriver(battle, battle.a, x, y)
  drawDriver(battle, battle.b, x, y + ROW_H + 1)
  if battle.omt > 0 and battle.winner == 0 then
    K.pill(I18N.get('comp.omt_badge', battle.omt), x + CARD_W - 6, y + CARD_H / 2, 'amber')
  end
  if called then
    K.outline(x - 1, y - 1, CARD_W + 2, CARD_H + 2, C.accentHi, 9, 2)
  elseif data.selectedBattle == battle.id then
    K.outline(x - 1, y - 1, CARD_W + 2, CARD_H + 2, C.dim, 9, 2)
  end
end

-- Dibuja el cuadro en (x, y) con un alto maximo. Devuelve la y inferior.
function M.drawBracket(x, y, w, maxHeight)
  local b = data.state and data.state.bracket
  if not b then return y end
  local rounds, size = b.rounds, b.size
  local third
  for _, battle in ipairs(b.battles) do
    if battle.third then third = battle end
  end
  local thirdTop = centerY(rounds - 1, 0) + CARD_H / 2 + THIRD_GAP
  local contentW = columnX(rounds) - COL_GAP
  local contentH = HEAD_H + size / 2 * UNIT - ROW_GAP + 4
  if third then contentH = math.max(contentH, thirdTop + CARD_H + 4) end

  -- 2 px de margen alrededor para que quepa el contorno de la batalla elegida.
  local scrollsX = contentW > w
  local height = math.min(contentH + (scrollsX and SCROLLBAR or 0), maxHeight)
  local scrolls = scrollsX or contentH > height
  K.child('cp_comp_bracket', x - 2, y, w + 4, height, scrolls and SCROLL_FLAGS or K.FIXED_FLAGS, function()
    for r = 0, rounds - 1 do
      K.text(M.roundName(size, r), 2 + columnX(r), 10, 13, C.dim, K.SEMIBOLD)
    end
    -- Lineas primero, para que queden debajo de las tarjetas.
    for _, battle in ipairs(b.battles) do
      if not battle.third and battle.round < rounds - 1 then
        local fromX, fromY = 2 + columnX(battle.round) + CARD_W, centerY(battle.round, battle.slot)
        local toX, toY = 2 + columnX(battle.round + 1), centerY(battle.round + 1, math.floor(battle.slot / 2))
        local middle = fromX + COL_GAP / 2
        K.line(fromX, fromY, middle, fromY, WIRE, 2)
        K.line(middle, fromY, middle, toY, WIRE, 2)
        K.line(middle, toY, toX, toY, WIRE, 2)
      end
    end
    for _, battle in ipairs(b.battles) do
      if not battle.third then
        drawCard(battle, 2 + columnX(battle.round), centerY(battle.round, battle.slot) - CARD_H / 2)
      end
    end
    if third then
      local left = 2 + columnX(rounds - 1)
      K.text(M.roundName(size, 0, true), left, thirdTop - 15, 13, C.dim, K.SEMIBOLD)
      drawCard(third, left, thirdTop)
    end
    if scrolls then
      ui.setCursor(vec2(contentW + 3, contentH - 1)) -- tamano del contenido para el scroll
      ui.dummy(vec2(1, 1))
    end
  end)
  return y + height
end

-- ------------------------------------------------------------------ batalla elegida
local function drawJudgeActions(battle, chaser, x, y, w)
  local a, b = battle.a, battle.b
  local locked = battle.blocked or comp.busy()
  local called = data.state.calledBattle == battle.id
  local counting = data.lights and os.clock() < data.lights.goAt + 1

  if battle.blocked then
    K.text(I18N.get('comp.third_first'), x, y + 9, 13, C.amberText, nil, w)
    y = y + 26
  end

  local label = I18N.get('comp.watch_battle')
  local width = K.buttonWidth(label, 36, 'eye')
  if K.button('battle_watch', label, x, y, width, 36, { icon = 'eye' }) then M.watch(battle.leader, chaser) end
  local left = x + width + 10
  if called then
    local text = I18N.get('comp.both_on_start')
    K.pill(text, left + K.pillWidth(text), y + 18, 'red')
  else
    label = I18N.get('comp.call_battle')
    if K.button('battle_call', label, left, y, K.buttonWidth(label, 36), 36, { kind = 'primary', disabled = locked }) then
      comp.callBattle(battle.id)
    end
  end
  if K.buttonRight('battle_go', I18N.get('comp.go'), x + w, y, 36,
      { kind = called and 'primary' or 'default', disabled = not called or counting or comp.busy() }) then
    comp.go()
  end
  y = y + 48

  K.text(I18N.get('comp.who_wins'), x, y + 9, 13, C.dim)
  y = y + 28
  local omtLabel = I18N.get('comp.omt')
  local omtW = K.buttonWidth(omtLabel, 46)
  local side = (w - omtW - 20) / 2
  if K.button('win_a', comp.name(a), x, y, side, 46, { disabled = locked }) then comp.winner(battle.id, 0) end
  if K.button('battle_omt', omtLabel, x + side + 10, y, omtW, 46, { disabled = comp.busy() }) then comp.omt(battle.id) end
  if K.button('win_b', comp.name(b), x + side + omtW + 20, y, side, 46, { disabled = locked }) then comp.winner(battle.id, 1) end
  return y + 46
end

-- Panel bajo el cuadro con la batalla elegida. Devuelve la y inferior.
function M.drawBattlePanel(x, y, w, judgeMode)
  local battle = comp.battle(data.selectedBattle)
  if not battle then
    K.text(I18N.get('comp.select_battle'), x, y + 12, 15, C.dim)
    return y + 24
  end
  local a, b = battle.a, battle.b
  local title, note = M.roundName(data.state.bracket.size, battle.round, battle.third), nil
  local chaser = battle.leader == a and b or a
  local open = battle.winner == 0 and a ~= 0 and b ~= 0
  if a ~= 0 and b ~= 0 then title = I18N.get('comp.versus', comp.name(a), comp.name(b)) end
  if battle.winner ~= 0 then
    note = I18N.get(battle.bye and 'comp.bye_pass' or 'comp.battle_won', comp.name(battle.winner))
  elseif open then
    note = I18N.get('comp.battle_order', comp.name(battle.leader), comp.name(chaser))
  else
    note = I18N.get('comp.battle_waiting')
  end
  local right = x + w
  if battle.omt > 0 and open then right = K.pill(I18N.get('comp.omt_count', battle.omt), right, y + 22, 'amber') - 10 end
  y = K.heading(title, note, x, y, right - x)
  if not judgeMode or not open then return y end
  return drawJudgeActions(battle, chaser, x, y + 12, w)
end

return M

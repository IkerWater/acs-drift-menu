-- Pestana: competicion de drift. Los administradores la crean (y pasan a ser el juez); el resto se
-- une o la rechaza y sigue la clasificacion y el cuadro. El control del juez esta en la ventana
-- flotante (ui/comp_judge), que se ve tambien con el menu cerrado y sobre la camara de espectador.
local comp = import('features/competition')
local admin = import('features/admin')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local data = comp.data
local ROW_H = 34

local PHASES = { registration = 1, qualifying = 2, bracket = 3, finished = 4 }

local function drawKey(x, y, w)
  local controlW = 150
  K.text(I18N.get('comp.key_title'), x, y + 15, 13, C.dim, nil, w - controlW - 12)
  K.control(data.judgeButton, x + w - controlW, y, controlW, 30)
end

-- Tarjeta con titulo, explicacion y un boton principal. Devuelve la y inferior y si se ha pulsado.
local function actionCard(id, title, note, label, x, y, w, options, extraHeight)
  K.card(x, y, w, 64 + (extraHeight or 0))
  local pressed, left = false, x + w - 2
  if label then pressed, left = K.buttonRight(id, label, x + w - 14, y + 14, 36, options) end
  K.pair(title, note, x + 14, y + 32, left - x - 26)
  return y + 64 + (extraHeight or 0) + 12, pressed
end

local function judgeControls(x, y, w)
  if not admin.data.isAdmin then
    y = K.notice('judge_admin', I18N.get('comp.judge_need_admin'), nil, x, y, w) + 12
  end
  local open = data.judgeOpen and not data.judgeMin
  local lower, pressed = actionCard('judge_panel', I18N.get('comp.you_judge'), I18N.get('comp.you_judge_note'),
      I18N.get(open and 'comp.hide_panel' or 'comp.open_panel'), x, y, w, { kind = open and 'default' or 'primary' }, 40)
  drawKey(x + 14, y + 62, w - 28)
  if pressed then data.judgeOpen, data.judgeMin = not open, false end
  return lower
end

local function playerControls(x, y, w)
  local phase, me = comp.phase(), comp.myEntrant()
  local pressed
  if phase == 'registration' and me then
    y, pressed = actionCard('comp_leave', I18N.get('comp.you_joined'), I18N.get('comp.you_joined_note'),
        I18N.get('comp.leave'), x, y, w, { kind = 'danger', disabled = comp.busy() })
    if pressed then comp.decline() end
  elseif phase == 'registration' then
    y, pressed = actionCard('comp_join', I18N.get('comp.invite_title'), I18N.get(comp.declinedByMe() and 'comp.you_declined' or 'comp.registration_open'),
        I18N.get('comp.join'), x, y, w, { kind = 'primary', disabled = comp.busy() })
    if pressed then comp.join() end
  else
    local title, note = I18N.get('comp.spectator'), I18N.get('comp.spectator_note')
    if me then
      title, note = I18N.get('comp.your_rank', me.rank), I18N.get('comp.your_best', comp.formatScore(me.best))
    end
    y, pressed = actionCard('comp_view', title, note, I18N.get(data.viewerOpen and 'comp.hide_view' or 'comp.open_view'), x, y, w,
        { kind = data.viewerOpen and 'default' or 'primary' })
    if pressed then data.viewerOpen = not data.viewerOpen end
  end
  -- Admin sin juez conectado: puede quedarse con la competicion para que no se pierda.
  if admin.data.isAdmin and not comp.judgeOnline() and not me and phase ~= 'finished' then
    y, pressed = actionCard('comp_take', I18N.get('comp.judge_offline'), nil, I18N.get('comp.take_over'), x, y, w,
        { kind = 'primary', disabled = comp.busy() })
    if pressed then comp.takeOver() end
  end
  return y
end

-- Inscritos o clasificacion, con la mejor pasada destacada.
local function standings(x, y, w, bottom)
  local s = data.state
  local list = s.entrants or {}
  if #list == 0 then return (K.notice('comp_empty', I18N.get('comp.no_entrants'), nil, x, y, w)) end
  local registration = s.phase == 'registration'
  local function columns(width) return width - 210, width - 125, width - 40 end
  local run1, run2, best = columns(#list * ROW_H > bottom - y - 28 and w - 12 or w)
  K.text('#', x + 8, y + 14, 13, C.dim, K.SEMIBOLD)
  K.text(I18N.get('comp.col_driver'), x + 40, y + 14, 13, C.dim, K.SEMIBOLD)
  if not registration then
    K.textCenter(I18N.get('comp.col_run', 1), x + run1, y + 14, 13, C.dim, K.SEMIBOLD)
    K.textCenter(I18N.get('comp.col_run', 2), x + run2, y + 14, 13, C.dim, K.SEMIBOLD)
    K.textCenter(I18N.get('comp.col_best'), x + best, y + 14, 13, C.dim, K.SEMIBOLD)
  end
  y = y + 28
  local listHeight = math.max(ROW_H * 3, bottom - y)
  K.list('cp_comp_tab_list', x, y, w, listHeight, #list * ROW_H, function(width)
    for n, e in ipairs(list) do
      local rowY = (n - 1) * ROW_H
      local cy = rowY + ROW_H / 2
      if comp.isMe(e.id) then K.rect(0, rowY, width, ROW_H, C.accentSoft, 6) end
      K.line(0, rowY, width, rowY)
      K.text(tostring(registration and n or e.rank), 8, cy, 15, C.dim)
      K.text(e.name, 40, cy, 15, e.sessionId < 0 and C.dim or C.text, nil, (registration and width or run1 - 40) - 50)
      if not registration then
        K.textCenter(comp.formatScore(e.q1), run1, cy, 15, C.dim)
        K.textCenter(comp.formatScore(e.q2), run2, cy, 15, C.dim)
        K.textCenter(comp.formatScore(e.best), best, cy, 15, C.text, K.BOLD)
      end
    end
  end)
  return y + listHeight
end

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  local subtitle = comp.exists() and I18N.get('comp.judge', comp.judgeName()) or nil
  y = K.heading(I18N.get('comp.heading'), subtitle, x, y, w) + 12

  if not data.state then
    if not data.stateError then return (K.notice('comp_loading', I18N.get('common.loading'), nil, x, y, w)) end
    local lower, retry = K.notice('comp_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then comp.retry() end
    return lower
  end

  if not comp.exists() then
    if not admin.data.isAdmin then return (K.notice('comp_none', I18N.get('comp.none'), nil, x, y, w)) end
    local noteHeight = K.wrapHeight(I18N.get('comp.create_hint'), w - 28, 15)
    K.card(x, y, w, noteHeight + 130)
    K.text(I18N.get('comp.none'), x + 14, y + 24, 15, C.text, K.SEMIBOLD, w - 28)
    K.wrap(I18N.get('comp.create_hint'), x + 14, y + 42, w - 28, 15, C.dim)
    if K.button('comp_create', I18N.get('comp.create'), x + 14, y + noteHeight + 60, w - 28, 46, { kind = 'primary', disabled = comp.busy() }) then
      comp.create()
    end
    y = y + noteHeight + 142
    K.card(x, y, w, 58)
    drawKey(x + 14, y + 14, w - 28)
    return y + 58
  end

  K.steps(comp.phaseNames(), PHASES[comp.phase()] or 0, x, y, w)
  y = y + 39
  y = (comp.isJudge() and judgeControls or playerControls)(x, y, w)
  return standings(x, y, w, bottom)
end

function M.hasBar()
  return comp.exists() and comp.isJudge() and comp.phase() ~= 'finished'
end

function M.bar(x, cy, w)
  local count = #(data.state.entrants or {})
  local left = x + w
  local pressed
  pressed, left = K.buttonRight('comp_cancel', I18N.get(data.confirmCancel and 'comp.confirm_cancel' or 'comp.cancel'), x + w, cy - 18, 36,
      { kind = data.confirmCancel and 'primary' or 'danger', disabled = comp.busy() })
  if data.confirmCancel then
    local keep
    keep, left = K.buttonRight('comp_keep', I18N.get('comp.keep'), left - 10, cy - 18, 36)
    if keep then data.confirmCancel = false end
  end
  K.text(I18N.get(count == 1 and 'comp.registered_one' or 'comp.registered', count), x, cy, 13, C.dim, nil, left - x - 12)
  if pressed then comp.cancel() end
end

return M

-- Pestana: competicion de drift. Los administradores la crean (y pasan a ser el juez); el resto se
-- une o la rechaza y sigue la clasificacion y el cuadro. El control del juez esta en la ventana
-- flotante (ui/comp_judge), que se ve tambien con el menu cerrado y sobre la camara de espectador.
local comp = import('features/competition')
local admin = import('features/admin')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local data = comp.data

local PHASE_KEYS = {
  registration = 'comp.phase_registration',
  qualifying = 'comp.phase_qualifying',
  bracket = 'comp.phase_bracket',
  finished = 'comp.phase_finished',
}

local function keySection()
  sectionTitle(I18N.get('comp.key_title'), C.accentHi)
  smallText(I18N.get('comp.key_hint'))
  ui.dummy(vec2(0, 4))
  data.judgeButton:control(vec2(ui.availableSpaceX(), 30))
  ui.dummy(vec2(0, 2))
  if data.judgeButton:configured() then
    smallText(I18N.get('teleport.assigned', tostring(data.judgeButton:boundTo())), C.accentHi)
  else
    smallText(I18N.get('teleport.unassigned'))
  end
end

local function judgeControls()
  if not admin.data.isAdmin then
    smallText(I18N.get('comp.judge_need_admin'), C.accentHi)
    ui.dummy(vec2(0, 4))
  end
  local open = data.judgeOpen and not data.judgeMin
  if styledButton((open and I18N.get('comp.hide_panel') or I18N.get('comp.open_panel')) .. '##judge_panel',
      vec2(-0.1, 36), true) then
    data.judgeOpen, data.judgeMin = not open, false
  end
  ui.dummy(vec2(0, 2))
  if comp.phase() ~= 'finished' then
    local label = data.confirmCancel and I18N.get('comp.confirm_cancel') or I18N.get('comp.cancel')
    if styledButton(label .. '##comp_cancel', vec2(-0.1, 30), data.confirmCancel, comp.busy()) then comp.cancel() end
  end
end

local function playerControls()
  local phase = comp.phase()
  local me = comp.myEntrant()
  if phase == 'registration' then
    if me then
      smallText(I18N.get('comp.you_joined'), C.accentHi)
      ui.dummy(vec2(0, 2))
      if styledButton(I18N.get('comp.leave') .. '##comp_leave', vec2(-0.1, 32), false, comp.busy()) then comp.decline() end
    else
      if comp.declinedByMe() then smallText(I18N.get('comp.you_declined')) end
      ui.dummy(vec2(0, 2))
      if styledButton(I18N.get('comp.join') .. '##comp_join', vec2(-0.1, 36), true, comp.busy()) then comp.join() end
    end
  elseif me then
    smallText(I18N.get('comp.your_rank', me.rank, comp.formatScore(me.best)), C.accentHi)
  elseif phase ~= 'finished' then
    smallText(I18N.get('comp.spectator'))
  end

  -- Admin sin juez conectado: puede quedarse con la competicion para que no se pierda.
  if admin.data.isAdmin and not comp.judgeOnline() and not me and phase ~= 'finished' then
    ui.dummy(vec2(0, 4))
    smallText(I18N.get('comp.judge_offline'), C.accentHi)
    if styledButton(I18N.get('comp.take_over') .. '##comp_take', vec2(-0.1, 32), true, comp.busy()) then comp.takeOver() end
  end

  if phase ~= 'registration' then
    ui.dummy(vec2(0, 4))
    local label = data.viewerOpen and I18N.get('comp.hide_view') or I18N.get('comp.open_view')
    if styledButton(label .. '##comp_view', vec2(-0.1, 32), false) then data.viewerOpen = not data.viewerOpen end
  end
end

-- Lista compacta de la clasificacion (o de los inscritos) dentro de la pestana.
local function standings()
  local s = data.state
  local list = s.entrants or {}
  sectionTitle(s.phase == 'registration' and I18N.get('comp.registered', #list) or I18N.get('comp.standings'), C.accentHi)
  if #list == 0 then
    smallText(I18N.get('comp.no_entrants'))
    return
  end
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  ui.childWindow('cp_comp_tab_list', vec2(-0.1, math.max(64, ui.availableSpaceY() - 8)), false, function()
    local width = ui.availableSpaceX()
    for n, e in ipairs(list) do
      local y = (n - 1) * 26 + 4
      if comp.isMe(e.id) then ui.drawRectFilled(vec2(0, y), vec2(width, y + 24), C.surface, 6) end
      ui.setCursor(vec2(8, y + 4))
      if s.phase == 'registration' then
        ui.textColored(e.name, C.text)
      else
        ui.textColored(string.format('%2d.  %s', e.rank, e.name), C.text)
        local scores = string.format('%s  /  %s', comp.formatScore(e.q1), comp.formatScore(e.q2))
        ui.setCursor(vec2(width - T.textWidth(scores) - 10, y + 4))
        ui.textColored(scores, C.dim)
      end
    end
    ui.setCursor(vec2(0, #list * 26 + 8))
    ui.dummy(vec2(1, 1))
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)
end

return function()
  sectionTitle(I18N.get('tab.competition'), C.accentHi)

  if data.stateError and not data.state then
    smallText(I18N.get('plugin.connection_warning'))
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('plugin.retry'), vec2(-0.1, 32), true) then comp.retry() end
    return
  end
  if not data.state then
    smallText(I18N.get('common.loading'))
    return
  end

  if not comp.exists() then
    smallText(I18N.get('comp.none'))
    if admin.data.isAdmin then
      ui.dummy(vec2(0, 4))
      smallText(I18N.get('comp.create_hint'))
      ui.dummy(vec2(0, 4))
      if styledButton(I18N.get('comp.create') .. '##comp_create', vec2(-0.1, 38), true, comp.busy()) then comp.create() end
      keySection()
    end
    return
  end

  smallText(I18N.get('comp.status', I18N.get(PHASE_KEYS[comp.phase()] or 'comp.phase_none'), comp.judgeName()), C.text)
  ui.dummy(vec2(0, 4))
  if comp.isJudge() then
    judgeControls()
    keySection()
  else
    playerControls()
  end
  standings()
end

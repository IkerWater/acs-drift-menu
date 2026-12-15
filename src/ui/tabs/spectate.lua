-- Pestana: espectador (elegir piloto, camara dron y que telemetria mostrar).
local spectate = import('features/spectate')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local data = spectate.data

local function styledCheckbox(label, value)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surface)
  ui.pushStyleColor(ui.StyleColor.CheckMark, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 5)
  local clicked = ui.checkbox(label, value)
  ui.popStyleVar(1)
  ui.popStyleColor(2)
  return clicked
end

local function styledSlider(id, value, min, max, fmt)
  ui.pushStyleColor(ui.StyleColor.FrameBg, C.surface)
  ui.pushStyleColor(ui.StyleColor.SliderGrab, C.accent)
  ui.pushStyleColor(ui.StyleColor.SliderGrabActive, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.FrameRounding, 9)
  ui.setNextItemWidth(ui.availableSpaceX())
  local v, changed = ui.slider(id, value, min, max, fmt)
  ui.popStyleVar(1)
  ui.popStyleColor(3)
  return v, changed
end

return function()
  local s = data.settings
  sectionTitle(I18N.get('tab.spectate'), C.accentHi)

  -- Estado actual
  if data.active then
    smallText(I18N.get('spectate.watching', spectate.label(data.target)), C.accentHi)
    if data.companion then
      smallText(I18N.get('spectate.with', spectate.label(data.companion)))
    end
    -- Fantasma sin pedales (pasada antigua): avisar de por que salen sin datos.
    for _, i in ipairs({ data.target, data.companion }) do
      if spectate.isGhost(i) and not spectate.ghostHasPedals(i) then
        smallText(I18N.get('spectate.ghost_note'))
        break
      end
    end
    ui.dummy(vec2(0, 4))
    if styledButton(I18N.get('spectate.stop'), vec2(-0.1, 34), true) then spectate.stop() end
  else
    smallText(I18N.get('spectate.hint'))
  end

  -- Telemetria a mostrar (cada casilla por separado)
  sectionTitle(I18N.get('spectate.show_title'), C.accentHi)
  if styledCheckbox(I18N.get('spectate.show_pedals'), s.showPedals) then
    s.showPedals = not s.showPedals
    spectate.persist()
  end
  if styledCheckbox(I18N.get('spectate.show_wheel'), s.showWheel) then
    s.showWheel = not s.showWheel
    spectate.persist()
  end

  -- Camara
  sectionTitle(I18N.get('spectate.camera_title'), C.accentHi)
  smallText(I18N.get('spectate.height'))
  local h, hChanged = styledSlider('##spect_height', s.height, 0.5, 2.5, '%.1fx')
  if hChanged then s.height = h spectate.persist() end
  smallText(I18N.get('spectate.pitch'))
  local p, pChanged = styledSlider('##spect_pitch', s.pitch, 45, 88, '%.0f°')
  if pChanged then s.pitch = p spectate.persist() end

  -- Lista de pilotos
  sectionTitle(I18N.get('spectate.players_title'), C.accentHi)
  local players = spectate.players()
  if #players == 0 then
    smallText(I18N.get('spectate.empty'))
    return
  end

  local selectedValid = false
  for _, i in ipairs(players) do
    if i == data.selected then selectedValid = true end
  end
  if not selectedValid then data.selected = nil end

  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0.18))
  ui.pushStyleVar(ui.StyleVar.ChildRounding, 9)
  local listHeight = math.max(64, ui.availableSpaceY() - 130)
  ui.childWindow('cp_spectate_list', vec2(-0.1, listHeight), false, function()
    for _, i in ipairs(players) do
      local label = spectate.label(i)
      if i == data.target then label = label .. '  (' .. I18N.get('spectate.live') .. ')' end
      if styledButton(label .. '##spect_' .. i, vec2(-0.1, 30), data.selected == i) then
        data.selected = i
      end
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(1)

  ui.dummy(vec2(0, 6))
  local w = (ui.availableSpaceX() - 6) / 2
  if styledButton(I18N.get('spectate.start'), vec2(w, 34), true,
      data.selected == nil or data.selected == data.target) then
    spectate.start(data.selected)
  end
  ui.sameLine(0, 6)
  -- Segundo coche del plano: automatico (el mas cercano) o fijado a mano.
  local manual = data.manualCompanion ~= nil
  local companionLabel = manual and I18N.get('spectate.companion_manual') or I18N.get('spectate.companion_auto')
  local canPin = data.selected ~= nil and data.selected ~= data.target
  if styledButton(companionLabel .. '##spect_companion', vec2(w, 34), manual, not (manual or canPin)) then
    data.manualCompanion = (not manual) and data.selected or nil
  end
  ui.dummy(vec2(0, 2))
  smallText(I18N.get('spectate.pits_note'))
end

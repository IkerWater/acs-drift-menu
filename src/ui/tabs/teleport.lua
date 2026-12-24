-- Pestana: punto de reaparicion, tecla para volver a el y boxes.
local core = import('core')
local teleport = import('features/teleport')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

function M.draw(x, y, w)
  y = K.heading(I18N.get('tab.teleport'), nil, x, y, w) + 12
  local inner, innerW = x + 14, w - 28
  local saved = core.state.savedPoint ~= nil

  -- Punto guardado. Sin punto, la accion principal es guardarlo.
  K.card(x, y, w, 146)
  local titleX = inner
  if K.icon('location', inner + 8, y + 24, 16) then titleX = inner + 26 end
  local pillX = K.pill(I18N.get(saved and 'teleport.has_point' or 'teleport.no_point_pill'), inner + innerW, y + 24, saved and 'green' or nil)
  K.text(I18N.get('teleport.point'), titleX, y + 24, 15, C.text, K.SEMIBOLD, pillX - titleX - 10)
  if K.button('tp_return', I18N.get('teleport.return'), inner, y + 44, innerW, 46,
      { kind = saved and 'primary' or 'default', disabled = not saved }) then
    teleport.teleportToPoint()
  end
  if K.button('tp_save', I18N.get(saved and 'teleport.save_new' or 'teleport.save'), inner, y + 98, innerW, 36,
      { kind = saved and 'default' or 'primary' }) then
    teleport.savePoint()
  end
  y = y + 158

  -- Tecla para volver
  local controlW = 170
  K.card(x, y, w, 64)
  K.pair(I18N.get('teleport.key'), I18N.get('common.works_closed'), inner, y + 32, innerW - controlW - 12)
  K.control(teleport.returnButton, inner + innerW - controlW, y + 17, controlW, 30)
  y = y + 76

  -- Boxes
  K.card(x, y, w, 64)
  local pressed, left = K.buttonRight('tp_pits', I18N.get('teleport.pits'), inner + innerW, y + 17, 30)
  K.pair(I18N.get('teleport.pits_title'), I18N.get('teleport.pits_note'), inner, y + 32, left - inner - 12)
  if pressed then teleport.teleportToPits() end
  return y + 64
end

return M

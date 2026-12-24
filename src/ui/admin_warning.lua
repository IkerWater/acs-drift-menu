-- Cuadro con la advertencia de un administrador. El servidor solo se la manda al piloto advertido,
-- asi que nadie mas la ve. Sale aunque el menu este cerrado.
local players = import('features/players')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 460

function M.draw()
  local text = players.warningText()
  if not text then return end
  local textW = WIDTH - 82
  local textH = K.wrapHeight(text, textW, 19, K.SEMIBOLD)
  local height = textH + 50
  local x, y = K.placeCenter(WIDTH, height)
  K.window('clippingpoint/admin_warning', x, y, WIDTH, height, { passive = true }, function()
    K.edge(height, C.amber)
    if not K.icon('warning', 38, height / 2, 30, T.hex('ffcf4d')) then
      K.textCenter('!', 38, height / 2, 34, T.hex('ffcf4d'), K.BOLD)
    end
    K.text(I18N.get('players.warning_title'), 64, 24, 13, C.dim, nil, textW)
    K.wrap(text, 64, 35, textW, 19, C.text, K.SEMIBOLD)
  end)
end

return M

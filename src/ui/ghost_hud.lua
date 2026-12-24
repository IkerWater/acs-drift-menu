-- Indicador de grabacion mientras se graba una vuelta (se ve aunque el menu este cerrado).
local ghost = import('features/ghost')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local HEIGHT = 44

function M.draw()
  if not ghost.data.recording then return end
  local label, time = I18N.get('ghost.hud_rec'), ghost.formatTime(ghost.recSeconds())
  local labelW = K.measure(label, 15)
  local width = math.ceil(labelW) + 120
  local x, y = K.placeCenter(width, HEIGHT)
  K.window('clippingpoint/ghost_rec', x, y, width, HEIGHT, { passive = true }, function()
    -- El punto late una vez por segundo.
    if os.clock() % 1 < 0.65 then K.icon('dot', 24, HEIGHT / 2, 18, T.hex('ff4a4f')) end
    K.text(label, 42, HEIGHT / 2, 15, C.dim)
    K.textRight(time, width - 18, HEIGHT / 2, 17, C.text, K.BOLD)
  end)
end

return M

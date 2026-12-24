-- Ventana para confirmar una grabacion recien terminada: guardarla en el servidor o descartarla.
-- Se ve aunque el menu este cerrado (la grabacion se puede parar con la tecla).
local ghost = import('features/ghost')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, HEIGHT = 420, 122

function M.draw()
  local pending = ghost.data.pending
  if not pending then return end
  local x, y = K.placeCenter(WIDTH, HEIGHT)
  K.window('clippingpoint/ghost_confirm', x, y, WIDTH, HEIGHT, nil, function()
    K.edge(HEIGHT, C.accent)
    K.text(I18N.get('ghost.confirm_title'), 22, 28, 19, C.text, K.SEMIBOLD, WIDTH - 120)
    K.textRight(ghost.formatTime(pending.seconds), WIDTH - 18, 28, 26, C.text, K.BOLD)
    K.text(I18N.get('ghost.confirm_text'), 22, 54, 13, C.dim, nil, WIDTH - 40)
    local half = (WIDTH - 50) / 2
    if K.button('ghost_confirm_save', I18N.get('ghost.confirm_save'), 22, 72, half, 36, { kind = 'primary' }) then
      ghost.savePending()
    end
    if K.button('ghost_confirm_discard', I18N.get('ghost.confirm_discard'), 32 + half, 72, half, 36) then
      ghost.discardPending()
    end
  end)
end

return M

-- Ventana modal para confirmar una expulsion o un baneo. Cubre toda la pantalla, asi que mientras
-- esta abierta no se puede pulsar nada de lo que hay detras.
local players = import('features/players')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, PAD = 460, 22
local DIM = rgbm(0, 0, 0, 0.6)

-- Llamar lo ultimo, despues de adminPlayers.draw(): tiene que quedar por encima de todo.
function M.draw()
  local c = players.pending()
  if not c then return end
  local sw, sh = K.screenSize()
  local w = WIDTH - PAD * 2
  local title = I18N.get('players.confirm_' .. c.action, c.player.name)
  local note = I18N.get('players.confirm_' .. c.action .. '_note')
  local titleH, noteH = K.wrapHeight(title, w, 19, K.SEMIBOLD), K.wrapHeight(note, w, 15)
  local height = 20 + titleH + 10 + noteH + 18 + 36 + 20
  local x, y = math.floor((sw - WIDTH) / 2), math.floor((sh - height) / 2)

  K.window('clippingpoint/admin_confirm', 0, 0, sw, sh, { bg = DIM, border = rgbm(0, 0, 0, 0), rounding = 0 }, function()
    -- Fondo casi opaco aunque el menu sea transparente: es una decision importante.
    K.rect(x, y, WIDTH, height, rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.96)), 14)
    K.outline(x, y, WIDTH, height, C.border, 14)
    local left, top = x + PAD, y + 20
    top = top + K.wrap(title, left, top, w, 19, C.text, K.SEMIBOLD) + 10
    top = top + K.wrap(note, left, top, w, 15, C.dim) + 18
    local half = (w - 10) / 2
    if K.button('confirm_cancel', I18N.get('common.cancel'), left, top, half, 36) then players.cancel() end
    if K.button('confirm_ok', I18N.get('players.do_' .. c.action, c.player.name), left + half + 10, top, half, 36,
        { kind = 'primary', disabled = not players.canConfirm() }) then
      players.confirm()
    end
  end)
end

return M

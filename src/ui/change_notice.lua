-- Aviso para todos de que el servidor cambia de circuito o de preset (se ve aunque el menu este cerrado).
local mv = import('features/mapvote')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH = 460
local GRACE = 10 -- segundos que se mantiene tras la cuenta atras si el servidor ya no responde

function M.draw()
  local change = mv.data.change
  if not change then return end
  local left = change.endsAt - os.clock()
  if left < -GRACE then return end

  local kind = (change.kind == 'track' or change.kind == 'preset') and change.kind or 'generic'
  local name = kind == 'preset' and change.name or mv.cleanName(change.name)
  local hint = left <= 0 and I18N.get('change.now') or I18N.get('change.' .. kind .. '_hint')
  local textW = WIDTH - 40
  local nameH = K.wrapHeight(name, textW - 90, 19, K.SEMIBOLD)
  local height = 14 + 20 + nameH + 10 + 8 + 10 + K.wrapHeight(hint, textW, 13) + 14

  local x, y = K.placeCenter(WIDTH, height)
  K.window('clippingpoint/change_notice', x, y, WIDTH, height, { passive = true }, function()
    K.edge(height, C.amber)
    K.text(I18N.get('change.' .. kind), 22, 24, 13, C.dim)
    K.wrap(name, 22, 34, textW - 90, 19, C.text, K.SEMIBOLD)
    if left > 0 then
      K.textRight(I18N.get('track.seconds', math.ceil(left)), WIDTH - 18, 34, 34, C.text, K.BOLD)
    end
    K.progress(22, 44 + nameH, textW, left / math.max(1, change.total or left), C.amber)
    K.wrap(hint, 22, 62 + nameH, textW, 13, C.dim)
  end)
end

return M

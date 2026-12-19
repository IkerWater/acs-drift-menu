-- Aviso para todos de que el servidor cambia de circuito o de preset (se ve aunque el menu este cerrado).
local mv = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle = T.C, T.smallText, T.sectionTitle

local M = {
  bottom = 0, -- borde inferior del cuadro en pantalla (0 = no se muestra)
}

local WIDTH = 460
local GRACE = 10 -- segundos que se mantiene tras la cuenta atras si el servidor ya no responde

local height = 150 -- se ajusta al contenido (los nombres largos ocupan varias lineas)

local function screenWidth()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then return info.windowSize.x end
  return 1920
end

function M.draw()
  M.bottom = 0
  local change = mv.data.change
  if not change then return end
  local left = change.endsAt - os.clock()
  if left < -GRACE then return end

  local kind = (change.kind == 'track' or change.kind == 'preset') and change.kind or nil
  -- centrado arriba, por debajo del indicador REC del fantasma
  local position = vec2(math.max(0, (screenWidth() - WIDTH) / 2), 80)

  M.bottom = position.y + height
  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/change_notice', position, vec2(WIDTH, height), false, false, function()
    sectionTitle(I18N.get('change.' .. (kind or 'generic')), C.accentHi)
    ui.pushFont(ui.Font.Title)
    ui.textWrapped(change.name)
    ui.popFont()
    smallText(left > 0 and I18N.get('change.countdown', math.ceil(left)) or I18N.get('change.now'), C.text)
    if kind then smallText(I18N.get('change.' .. kind .. '_hint')) end
    height = math.max(100, math.min(300, ui.getCursor().y + 10))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

-- Cuadro con la advertencia de un administrador. El servidor solo se la manda al piloto advertido,
-- asi que nadie mas la ve. Sale aunque el menu este cerrado.
local players = import('features/players')
local comp = import('features/competition')
local changeNotice = import('ui/change_notice')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle = T.C, T.smallText, T.sectionTitle

local M = {}

local WIDTH = 460
local TOP = 80
local height = 120 -- se ajusta al contenido (el texto libre puede ocupar varias lineas)

local function screenWidth()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then return info.windowSize.x end
  return 1920
end

-- Llamar despues de changeNotice.draw(): se coloca debajo de los avisos que ya haya arriba.
function M.draw()
  local text = players.warningText()
  if not text then return end

  local y = math.max(TOP, changeNotice.bottom + 10)
  if #comp.data.notices > 0 then
    y = math.max(y, 24 + #comp.data.notices * 46 + 10) -- avisos de la competicion (ui/comp_overlay)
  end
  local position = vec2(math.max(0, (screenWidth() - WIDTH) / 2), y)

  ui.pushStyleColor(ui.StyleColor.WindowBg, C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, C.accentHi)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow('clippingpoint/admin_warning', position, vec2(WIDTH, height), false, false, function()
    sectionTitle(I18N.get('players.warning_title'), C.accentHi)
    ui.pushFont(ui.Font.Title)
    ui.textWrapped(text)
    ui.popFont()
    smallText(I18N.get('players.warning_hint'))
    height = math.max(100, math.min(300, ui.getCursor().y + 10))
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

return M

-- Ventana modal para confirmar una expulsion o un baneo. Cubre toda la pantalla, asi que mientras
-- esta abierta no se puede pulsar nada de lo que hay detras.
local players = import('features/players')
local T = import('ui/theme')
local I18N = import('i18n')
local C, sectionTitle, styledButton = T.C, T.sectionTitle, T.styledButton

local M = {}

local WIDTH, HEIGHT = 420, 170
local PAD = vec2(18, 12)
local BTN_H, GAP = 38, 10
local DIM = rgbm(0, 0, 0, 0.6)

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function dialog(c)
  local w, h = WIDTH - PAD.x * 2, HEIGHT - PAD.y * 2
  sectionTitle(I18N.get('players.confirm_title'), C.accentHi)
  ui.pushFont(ui.Font.Title)
  ui.textWrapped(I18N.get('players.confirm_' .. c.action, c.player.name))
  ui.popFont()

  local half = (w - GAP) / 2
  ui.setCursor(vec2(0, h - BTN_H))
  if styledButton(I18N.get('players.cancel') .. '##confirm_cancel', vec2(half, BTN_H), false) then
    players.cancel()
  end
  ui.setCursor(vec2(half + GAP, h - BTN_H))
  if styledButton(I18N.get('players.confirm') .. '##confirm_ok', vec2(half, BTN_H), true,
      not players.canConfirm()) then
    players.confirm()
  end
end

-- Llamar lo ultimo, despues de adminPlayers.draw(): tiene que quedar por encima de todo.
function M.draw()
  local c = players.pending()
  if not c then return end
  local sw, sh = screenSize()
  local box = vec2(math.floor((sw - WIDTH) / 2), math.floor((sh - HEIGHT) / 2))

  ui.pushStyleColor(ui.StyleColor.WindowBg, DIM)
  ui.pushStyleColor(ui.StyleColor.Border, rgbm(0, 0, 0, 0))
  ui.pushStyleColor(ui.StyleColor.ChildBg, rgbm(0, 0, 0, 0))
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 0)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/admin_confirm', vec2(0, 0), vec2(sw, sh), false, true, function()
    -- Fondo casi opaco aunque el menu sea transparente: es una decision importante.
    local bg = rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.95))
    ui.drawRectFilled(box, box + vec2(WIDTH, HEIGHT), bg, 12)
    ui.drawRect(box, box + vec2(WIDTH, HEIGHT), C.accentHi, 12)
    ui.setCursor(box + PAD)
    ui.childWindow('cp_admin_confirm', vec2(WIDTH - PAD.x * 2, HEIGHT - PAD.y * 2), false, function() dialog(c) end)
  end)
  ui.popStyleVar(2)
  ui.popStyleColor(3)
end

return M

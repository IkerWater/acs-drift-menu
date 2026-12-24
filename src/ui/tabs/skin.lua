-- Vista de skins locales, dentro de la pestana de coche (ui/tabs/car).
local skin = import('features/skin')
local car = import('features/car')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local state = skin.state
local ROW_H, GAP = 50, 4

local M = {}

function M.draw(x, y, w, h)
  local bottom = y + h
  local carID = ac.getCarID(0)
  if state.carID ~= carID then skin.refresh() end -- la lista es la del coche actual

  local top = y
  y = K.heading(I18N.get('skin.title', car.displayName(carID)), I18N.get('skin.local_only'), x, y, w - 44) + 12
  if K.buttonRight('skin_reload', '', x + w, top + 7, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    skin.refresh()
  end

  if #state.skins == 0 then
    local lower, retry = K.notice('skin_retry', I18N.get('skin.not_found'), I18N.get('common.retry'), x, y, w)
    if retry then skin.refresh() end
    return lower
  end

  state.filter = K.input('skin_filter', state.filter, x, y, w, 36,
      { icon = 'search', hint = I18N.get('skin.filter', #state.skins) })
  y = y + 48

  local needle = state.filter:lower()
  local shown = {}
  for i, s in ipairs(state.skins) do
    if needle == '' or s.label:lower():find(needle, 1, true) then shown[#shown + 1] = i end
  end
  if #shown == 0 then
    K.text(I18N.get('common.no_results'), x + 2, y + 14, 15, C.dim)
    return bottom
  end

  K.list('cp_skin_list', x, y, w, bottom - y, #shown * (ROW_H + GAP) - GAP, function(width)
    for n, i in ipairs(shown) do
      local s = state.skins[i]
      local rowY = (n - 1) * (ROW_H + GAP)
      if K.row('skin_' .. s.id, 0, rowY, width, ROW_H, state.selected == i) then state.selected = i end
      ui.drawImage(s.preview or 'color::30303A', vec2(5, rowY + 5), vec2(75, rowY + 45), C.white,
          vec2(0, 0), vec2(1, 1), ui.ImageFit.Fill or ui.ImageFit.Fit)
      local right = width - 12
      if s.id == state.applied then right = K.pill(I18N.get('skin.applied'), right, rowY + ROW_H / 2) end
      K.text(s.label, 87, rowY + ROW_H / 2, 15, C.text, K.SEMIBOLD, right - 97)
    end
  end)
  return bottom
end

function M.hasBar() return #state.skins > 0 end

function M.bar(x, cy, w)
  local selected = state.skins[state.selected]
  local pressed, left = K.buttonRight('skin_apply', I18N.get('skin.apply'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected })
  K.pair(selected and selected.label or '', I18N.get('skin.apply_note'), x, cy, left - x - 12)
  if pressed then skin.apply(selected) end
end

return M

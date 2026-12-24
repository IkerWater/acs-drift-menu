-- Pestana: coche y skin. Dos vistas (core.state.carView): elegir otro coche del servidor, que
-- reconecta, o cambiar la skin del coche actual, que solo se ve en este equipo (ui/tabs/skin).
local core = import('core')
local carFeat = import('features/car')
local skinView = import('ui/tabs/skin')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local cars = carFeat.data
local ROW_H, GAP = 58, 4
local NO_PREVIEW = 'color::30303A'

-- Coche elegido, si sigue en la lista (puede desaparecer al cambiar de preset).
local function selectedCar()
  for _, c in ipairs(cars.list) do
    if c.id == core.state.carID then return c end
  end
end

local function drawRow(c, y, w, selected, mine)
  local pressed = K.row('car_' .. c.id, 0, y, w, ROW_H, selected)
  local cy = y + ROW_H / 2
  local preview, isBadge = carFeat.preview(c.id)
  local from, to = vec2(6, y + 6), vec2(88, y + 52)
  if isBadge then
    -- El badge es un logo: entero y con margen.
    ui.drawImage(preview, from + vec2(18, 2), to - vec2(18, 2), C.white, vec2(0, 0), vec2(1, 1), ui.ImageFit.Fit)
  else
    ui.drawImage(preview or NO_PREVIEW, from, to, C.white, vec2(0, 0), vec2(1, 1), ui.ImageFit.Fill or ui.ImageFit.Fit)
  end
  local right = w - 12
  if c.free > 0 then
    right = K.pill(I18N.get('car.free', c.free, c.total), right, cy, 'green')
  else
    right = K.pill(I18N.get('car.full'), right, cy, 'red')
  end
  if mine then right = K.pill(I18N.get('car.yours'), right - 8, cy) end
  K.text(c.name, 100, cy, 15, c.free > 0 and C.text or C.dim, K.SEMIBOLD, right - 110)
  return pressed
end

local function drawCars(x, y, w, h)
  local bottom = y + h
  local subtitle = #cars.list > 0 and I18N.get(#cars.list == 1 and 'car.count_one' or 'car.count', #cars.list) or nil
  local top = y
  y = K.heading(I18N.get('car.title'), subtitle or I18N.get('car.reconnect_note'), x, y, w - 44) + 12
  if K.buttonRight('car_reload', '', x + w, top + 7, 30, { icon = 'refresh', tooltip = I18N.get('common.reload') }) then
    carFeat.refresh()
  end

  if cars.status == 'error' then
    local lower, retry = K.notice('car_retry', I18N.get('plugin.connection_warning'), I18N.get('common.retry'), x, y, w)
    if retry then carFeat.refresh() end
    return lower
  elseif #cars.list == 0 then
    return (K.notice('car_empty', I18N.get(cars.status == 'ok' and 'car.empty' or 'car.loading'), nil, x, y, w))
  end

  local current = ac.getCarID(0)
  K.list('cp_car_list', x, y, w, bottom - y, #cars.list * (ROW_H + GAP) - GAP, function(width)
    for n, c in ipairs(cars.list) do
      if drawRow(c, (n - 1) * (ROW_H + GAP), width, core.state.carID == c.id, c.id == current) then
        core.state.carID = c.id
      end
    end
  end)
  return bottom
end

local M = {}

function M.draw(x, y, w, h)
  local view = K.segment('car_view', {
    { 'car', I18N.get('car.view_car'), 'car' },
    { 'skin', I18N.get('car.view_skin'), 'palette' },
  }, core.state.carView, x, y, w, 38)
  if view then core.state.carView = view end
  local draw = core.state.carView == 'skin' and skinView.draw or drawCars
  return draw(x, y + 50, w, h - 50)
end

function M.hasBar()
  if core.state.carView == 'skin' then return skinView.hasBar() end
  return cars.status ~= 'error' and #cars.list > 0
end

function M.bar(x, cy, w)
  if core.state.carView == 'skin' then return skinView.bar(x, cy, w) end
  local selected = selectedCar()
  local title, note = I18N.get('car.pick'), I18N.get('car.reconnect_note')
  if selected then
    title = selected.name
    if selected.free <= 0 then note = I18N.get('car.no_slots') end
  end
  local pressed, left = K.buttonRight('car_apply', I18N.get('car.apply'), x + w, cy - 18, 36,
      { kind = 'primary', disabled = not selected or selected.free <= 0 })
  K.pair(title, note, x, cy, left - x - 12)
  if pressed then carFeat.changeCar(selected.id) end
end

return M

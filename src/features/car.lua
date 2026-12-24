-- Cambio de coche: la lista ya no se edita a mano (CONFIG.cars); se lee del
-- entry list real del servidor via AcsDriftServerPlugin (/cars/list), con cuantas
-- plazas de cada coche estan libres ahora mismo. El cambio sigue siendo una
-- reconexion (ac.reconnectTo): el servidor asigna la plaza libre que toque.
local CONFIG = import('config')
local core = import('core')
local net = import('net')
local I18N = import('i18n')

local M = {}

local state = {
  list = {}, status = 'idle',   -- idle | loading | ok | error
  pollTimer = 0,
}
M.data = state

function M.refresh()
  state.status = 'loading'
  net.getJson('/cars/list', function(data, err)
    if data then
      state.list, state.status = data, 'ok'
    else
      state.status = 'error'
      core.notify(I18N.get('car.list_error', tostring(err)))
    end
  end)
end

-- active = true cuando la pestana de coche esta visible (decide la UI, no este modulo).
function M.update(dt, active)
  if not active then return end
  if state.status == 'idle' then M.refresh() end
  state.pollTimer = state.pollTimer - dt
  if state.pollTimer <= 0 then
    state.pollTimer = 4 -- las plazas libres cambian poco: no hace falta sondear tan rapido como el mapa
    M.refresh()
  end
end

-- Imagen para la lista: preview de la primera skin local del coche o, si no hay,
-- su badge (logo). Devuelve nil si el coche no esta instalado. Se cachea por coche.
-- El segundo valor indica si es un badge (se dibuja entero, sin recortar).
local previewCache = {}
function M.preview(carID)
  local cached = previewCache[carID]
  if cached == nil then
    cached = false
    pcall(function()
      local carPath = ac.getFolder(ac.FolderID.ContentCars) .. '/' .. carID
      local skinsPath = carPath .. '/skins'
      if io.dirExists(skinsPath) then
        local dirs = io.scanDir(skinsPath, '*') or {}
        table.sort(dirs)
        for _, name in ipairs(dirs) do
          for _, file in ipairs({ 'preview.jpg', 'preview.png' }) do
            local p = skinsPath .. '/' .. name .. '/' .. file
            if io.fileExists(p) then
              cached = { path = p, badge = false }
              return
            end
          end
        end
      end
      local badge = carPath .. '/ui/badge.png'
      if io.fileExists(badge) then cached = { path = badge, badge = true } end
    end)
    previewCache[carID] = cached
  end
  if not cached then return nil, false end
  return cached.path, cached.badge
end

-- Nombre visible de un coche a partir de su carpeta: el de la lista del servidor, el que da AC si
-- alguien lo lleva en pista o, si no se conoce, la propia carpeta.
local nameCache = {}
function M.displayName(carID)
  if type(carID) ~= 'string' then return '' end
  if nameCache[carID] then return nameCache[carID] end
  local name
  for _, car in ipairs(state.list) do
    if car.id == carID then name = car.name end
  end
  if not name then
    pcall(function()
      for i = 0, ac.getSim().carsCount - 1 do
        if ac.getCarID(i) == carID then name = ac.getCarName(i) break end
      end
    end)
  end
  if name and name ~= '' then nameCache[carID] = name return name end
  return carID
end

function M.changeCar(carID)
  if not carID or carID == '' then
    core.notify(I18N.get('car.invalid'))
    return false
  end

  local params = { carID = carID }
  if CONFIG.server.host ~= '' then
    params.serverIP = CONFIG.server.host
    params.serverPort = CONFIG.server.port
    params.serverHttpPort = CONFIG.server.httpPort
    params.serverPassword = CONFIG.server.password
  end

  return core.safe(I18N.get('car.change_error'), function()
    ac.reconnectTo(params)
  end, I18N.get('common.unavailable'))
end

return M

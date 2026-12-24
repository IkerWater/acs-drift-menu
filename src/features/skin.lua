-- Skins locales: descubrimiento y aplicacion (solo cliente).
local core = import('core')
local I18N = import('i18n')
local M = {}

local TEXTURE_EXTENSIONS = {
  dds = true,
  jpg = true,
  jpeg = true,
  png = true,
  tga = true,
}

M.state = {
  carID = nil,
  skins = {},
  selected = 1,
  applied = nil, -- id de la skin que lleva puesta el coche en este cliente
  filter = '',
}

local function loadLocalSkins(carID)
  local carsPath = ac.getFolder(ac.FolderID.ContentCars)
  local skinsPath = carsPath .. '/' .. carID .. '/skins'
  local skins = {}

  if not io.dirExists(skinsPath) then
    return skins
  end

  local dirs = io.scanDir(skinsPath, '*') or {}

  for _, name in ipairs(dirs) do
    local skinPath = skinsPath .. '/' .. name

    if io.dirExists(skinPath) then
      local label = name
      local preview = skinPath .. '/preview.jpg'
      local skinJson = skinPath .. '/ui_skin.json'

      if not io.fileExists(preview) then
        preview = skinPath .. '/preview.png'
        if not io.fileExists(preview) then
          preview = nil
        end
      end

      -- El nombre visible es opcional:
      -- si no existe ui_skin.json, usamos el nombre de carpeta.
      if io.fileExists(skinJson) then
        local ok, data = pcall(function()
          return JSON.parse(io.load(skinJson, ''))
        end)

        if ok and type(data) == 'table'
            and type(data.skinname) == 'string'
            and data.skinname ~= '' then
          label = data.skinname
        end
      end

      skins[#skins + 1] = { id = name, label = label, preview = preview }
    end
  end

  table.sort(skins, function(a, b)
    return a.label:lower() < b.label:lower()
  end)

  return skins
end

function M.refresh()
  local st = M.state
  local carID = ac.getCarID(0)

  -- Coche nuevo: lleva la skin oficial hasta que se aplique otra. Al recargar se conserva la aplicada.
  if st.carID ~= carID then
    st.applied = ac.getCarSkinID(0)
    st.filter = ''
  end
  st.carID = carID
  st.skins = loadLocalSkins(carID)
  st.selected = 1

  -- Seleccionar inicialmente la que lleva puesta.

  for i, skin in ipairs(st.skins) do
    if skin.id == st.applied then
      st.selected = i
      break
    end
  end
end

function M.apply(skin)
  if type(skin) ~= 'table' or type(skin.id) ~= 'string'
      or type(skin.label) ~= 'string' then
    core.notify(I18N.get('skin.invalid'))
    return false
  end

  local carID = ac.getCarID(0)
  local skinPath = ac.getFolder(ac.FolderID.ContentCars)
      .. '/' .. carID .. '/skins/' .. skin.id

  local ok, err = pcall(function()
    if not io.dirExists(skinPath) then
      error(I18N.get('skin.folder_missing'))
    end

    local replacements = {}
    for _, name in ipairs(io.scanDir(skinPath, '*') or {}) do
      local extension = name:match('%.([^%.]+)$')
      local texturePath = skinPath .. '/' .. name
      if extension and TEXTURE_EXTENSIONS[extension:lower()]
          and io.fileExists(texturePath) then
        replacements[name] = texturePath
      end
    end
    if next(replacements) == nil then
      error(I18N.get('skin.textures_missing'))
    end

    local carRoot = ac.findNodes('carRoot:0')
    if not carRoot then
      error(I18N.get('skin.car_missing'))
    end
    if type(carRoot.applySkin) ~= 'function' then
      error(I18N.get('skin.unsupported'))
    end
    if type(carRoot.resetSkin) ~= 'function' then
      error(I18N.get('skin.reset_unsupported'))
    end

    carRoot:resetSkin()
    carRoot:applySkin(replacements)
  end)

  if ok then
    M.state.applied = skin.id
    core.notify(I18N.get('skin.local_applied', skin.label))
  else
    core.notify(I18N.get('skin.apply_error', tostring(err)))
  end
  return ok
end

return M

-- Punto de entrada: engancha los callbacks de CSP. Aqui no hay logica propia.
local core = import('core')
local I18N = import('i18n')
local teleport = import('features/teleport')
local mapvote = import('features/mapvote')
local car = import('features/car')
local admin = import('features/admin')
local layouts = import('features/layouts')
local ghost = import('features/ghost')
local spectate = import('features/spectate')
local competition = import('features/competition')
local kit = import('ui/kit')
local menu = import('ui/menu')
local voteWindow = import('ui/vote_window')
local changeNotice = import('ui/change_notice')
local ghostHud = import('ui/ghost_hud')
local ghostConfirm = import('ui/ghost_confirm')
local spectateHud = import('ui/spectate_hud')
local compJudge = import('ui/comp_judge')
local compOverlay = import('ui/comp_overlay')
local adminPlayers = import('ui/admin_players')
local adminWarning = import('ui/admin_warning')
local adminConfirm = import('ui/admin_confirm')
local welcome = import('ui/welcome')

function script.update(dt)
  local sim = ac.getSim()
  if sim.isReplayActive or sim.isPaused or sim.isInMainMenu then
    spectate.stop() -- devolver la camara a AC
    return
  end
  -- Cierre automatico al acelerar (se activa/desactiva en la pestana Ajustes).
  -- Mientras se espectea no aplica: el coche propio esta en pits.
  if core.state.open and core.state.settings.closeOnGas and not spectate.data.active then
    local ownCar = ac.getCar(0)
    if ownCar and ownCar.gas > 0 then core.state.open = false end
  end
  teleport.update()
  mapvote.update(dt, core.state.open and core.state.tab == 'track')
  car.update(dt, core.state.open and core.state.tab == 'car' and core.state.carView == 'car')
  admin.update(dt, core.state.open and core.state.tab == 'admin')
  layouts.update(dt, core.state.open and core.state.tab == 'layouts')
  ghost.update(dt, core.state.open and core.state.tab == 'ghost')
  spectate.update(dt)
  competition.update(dt)
end

function script.drawUI()
  local waitingForToggleKey = core.state.awaitingToggleKey
  if waitingForToggleKey and core.state.open then
    local keyName = core.pressedToggleKeyName()
    if keyName then
      core.state.settings.toggleKeyName = keyName
      core.state.awaitingToggleKey = false
      core.persistSettings()
      core.notify(I18N.get('settings.toggle_key_saved', keyName))
    end
  elseif waitingForToggleKey then
    core.state.awaitingToggleKey = false
  elseif not core.keyboardCaptured() and ui.keyboardButtonPressed(core.toggleKeyIndex(), false) then
    -- Escribiendo en el menu o en el chat la tecla no abre ni cierra el menu.
    core.state.open = not core.state.open
  end
  kit.beginFrame()
  core.state.typing = false -- lo vuelve a poner el campo que se este editando (ui/kit, input)
  if core.state.open then menu.drawWindow() end
  welcome.draw() -- bienvenida al entrar (una vez por sesion)
  -- Los avisos se apilan en este orden (ver kit.placeCenter y kit.placeRight).
  voteWindow.draw()
  ghostHud.draw()
  adminWarning.draw()
  changeNotice.draw()
  ghostConfirm.draw()
  spectateHud.draw()
  compJudge.draw()
  compOverlay.draw()
  adminPlayers.draw()
  adminConfirm.draw() -- lo ultimo: ventana modal por encima de todo
end
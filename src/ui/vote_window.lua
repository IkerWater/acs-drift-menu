-- Votacion de circuito en la esquina, para votar sin abrir el menu.
local core = import('core')
local mv = import('features/mapvote')
local voteCard = import('ui/vote_card')
local T = import('ui/theme')
local K = import('ui/kit')

local M = {}

local WIDTH = 440

function M.draw()
  local status = mv.data.status
  if not status or not status.active or not status.proposal then return end
  -- Con la pestana de circuito abierta la votacion ya se ve dentro del menu.
  if core.state.open and core.state.tab == 'track' then return end
  local height = voteCard.height(WIDTH - 40) + 28
  local x, y = K.placeRight(WIDTH, height)
  K.window('clippingpoint/track_vote', x, y, WIDTH, height, nil, function()
    K.edge(height, T.C.accent)
    voteCard.draw('vote', 22, 14, WIDTH - 40)
  end)
end

return M

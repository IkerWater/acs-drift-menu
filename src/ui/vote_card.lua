-- Votacion de circuito en marcha: propuesta, tiempo, recuento y botones. La comparten la pestana de
-- circuito y la ventana flotante (ui/vote_window).
local mv = import('features/mapvote')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local function question(status) return I18N.get('track.vote_question', mv.cleanName(status.proposal.name)) end

function M.height(w, large)
  local status = mv.data.status
  return K.wrapHeight(question(status), w - 70, 19, K.SEMIBOLD) + 76 + (large and 46 or 36)
end

-- large = botones grandes. Devuelve la y inferior.
function M.draw(id, x, y, w, large)
  local status = mv.data.status
  K.pill(I18N.get('track.seconds', status.secondsLeft or 0), x + w, y + 13, 'amber')
  y = y + K.wrap(question(status), x, y, w - 70, 19, C.text, K.SEMIBOLD) + 2
  K.text(I18N.get('track.proposer', tostring(status.proposer or '?')), x, y + 9, 13, C.dim, nil, w)
  y = y + 28

  K.progress(x, y, w, status.yes / math.max(1, status.needed))
  local width = K.text(tostring(status.yes), x, y + 22, 13, C.text, K.BOLD)
  K.text(I18N.get('track.votes_needed', status.needed), x + width + 4, y + 22, 13, C.text)
  K.textRight(I18N.get('track.votes_against', status.no), x + w, y + 22, 13, C.dim)
  y = y + 46

  local voted -- true, false o nil si aun no ha votado
  if mv.data.myVoteFor == status.proposal.id then voted = mv.data.myVote end
  local h, half = large and 46 or 36, (w - 10) / 2
  if K.button(id .. '_yes', I18N.get('track.yes'), x, y, half, h, { kind = 'ok', icon = 'check', selected = voted == true }) then
    mv.castVote(true)
  end
  if K.button(id .. '_no', I18N.get('track.no'), x + half + 10, y, half, h, { icon = 'close', selected = voted == false }) then
    mv.castVote(false)
  end
  return y + h
end

return M

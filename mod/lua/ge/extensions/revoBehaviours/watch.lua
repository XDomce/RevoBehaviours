-- RevoBehaviours: police that watches the player. Pure.
--   st = watch.new()
--   watch.update(st, cfg, inp, now) -> { offence = 'red' | 'speed' | 'race' | 'known', cop = id } | nil
--     cfg = settings.police; inp = { kmh, where = director.whereIs(player) | nil, racing, chased, known = got away a moment ago,
--       cops = { { id, d = m to the player } ... } }   -- only those that are free and can see the player
local M = {}
M.SEES = 100        -- m
M.SPEED_S = 1.5     -- s over the limit before it counts
M.INTO = 5          -- m into the junction: over the line for sure
M.SEEN_S = 3        -- s an offence stays fresh: a police car that comes into view right after still saw it
M.AGAIN_S = 12      -- s after a chase before the next one

function M.new() return { over = 0 } end

local function nearest(cops)
  local best
  for _, c in ipairs(cops) do if c.d <= M.SEES and (not best or c.d < best.d) then best = c end end
  return best and best.id
end

function M.update(st, cfg, inp, now)
  local dt = now - (st.at or now)
  st.at = now
  local w = inp.where
  -- red light: which ways out of the lane were red the last time the player was still in front of the line
  if w and w.laneId then st.rules, st.entered = w.rules, nil
  elseif w and w.connId then
    if st.entered ~= w.connId then st.entered = w.connId end
    if st.rules and st.rules[w.connId] == 'red' and (w.s or 0) >= M.INTO then st.red, st.rules = now, nil end
  else st.rules = nil end
  local limit = w and w.limit
  st.over = limit and inp.kmh > limit + cfg.over and st.over + dt or 0
  if inp.chased then st.last, st.red = now, nil; return nil end
  if not cfg.watch or not inp.known and st.last and now - st.last < M.AGAIN_S then st.red = nil; return nil end
  if inp.known then -- they still look for this car: seeing it is enough
    local cop = cfg.watch and nearest(inp.cops)
    if not cop then return nil end
    st.last = now
    return { offence = 'known', cop = cop }
  end
  local offence = st.red and now - st.red <= M.SEEN_S and 'red' or inp.racing and 'race' or st.over >= M.SPEED_S and 'speed' or nil
  local cop = offence and nearest(inp.cops)
  if not cop then return nil end
  st.red, st.over, st.last = nil, 0, now
  return { offence = offence, cop = cop }
end

return M

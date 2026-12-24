-- RevoBehaviours: personalities for the game's own traffic, on roads without RevoTraffic lanes. Pure.
-- The game's AI drives these cars; it only takes a speed, how hard it drives, and how long it waits at junctions.
--   stock.settings(traits, directive, limit (m/s, nil = unknown), base) ->
--     { speed = m/s, or nil = the signs, aggression, wait = s }
--   stock.usable(entry of getTrafficData(), id, playerId)
local M = {}
M.BASE = 0.3        -- the game's aggression for ordinary traffic
M.OVER = 50 / 3.6   -- m/s over the limit at most, except in a race
M.WAIT = 2          -- s at a junction, the game's own value
M.HABITS = { brakeCheck = true, block = true, rage = true, slide = true, flee = true, phone = true, honk = true } -- need no lanes or rules

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.usable(t, id, player)
  local r = t and t.role or {}
  return t ~= nil and id ~= player and t.isAi ~= false and r.name ~= 'police' and r.state ~= 'flee'
    and not (t.pursuit and (t.pursuit.mode or 0) ~= 0)
end

function M.limitOf(t)
  local v = t and t.tracking and tonumber(t.tracking.speedLimit)
  return v and v > 2 and v < 70 and v or nil
end

function M.settings(t, d, limit, base)
  local out = { aggression = clamp((base or M.BASE) * math.sqrt(t.accel * t.brake * t.curve), 0.2, 0.8), wait = clamp(M.WAIT * t.stopHold, 0.3, 6) }
  -- close to the limit the signs are better: they are known for the road ahead too
  if limit and math.abs(t.speed - 1) > 0.05 then out.speed = math.min(limit * t.speed, limit + M.OVER) end
  if d then
    if d.race then out.aggression = 0.95 end
    if d.top then out.speed = d.top / 3.6 end
    if d.cap then out.speed = math.min(out.speed or limit or math.huge, d.cap / 3.6) end
    if d.hold then out.speed = 0 end
  end
  if out.speed then out.speed = math.floor(out.speed * 2 + 0.5) / 2 end -- not a new command for every bit
  return out
end

return M

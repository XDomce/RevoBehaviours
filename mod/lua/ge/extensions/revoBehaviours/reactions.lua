-- RevoBehaviours: how a driver answers the player's horn and high beams. Pure.
--   r = reactions.new()
--   reactions.update(r, { player, cars, events = { honk = n, flash = n }, cfg, now }, rng) -> { {kind='honk', id} }
--   reactions.directive(r, id), reactions.traits(r, id): what the car does because of it (nil = nothing)
--   car / player = { id, pos, dir, speed (m/s), laneId, temper (0..100: how easily the horn makes it angry),
--     duel (horn and high beams are a challenge to it, see racing.lua: it does not flinch or move over) }
local M = {}
M.HONK_AHEAD, M.HONK_NEAR, M.FLASH_AHEAD = 35, 9, 70 -- m
M.IN_LANE = 2.0       -- m to the side
M.AGAIN_S = 3         -- s before the same car reacts to the horn again
M.SCARED_S, M.ANGRY_S = 6, 5
M.SLOW_DECEL = 2.5    -- m/s^2: slowing down on purpose, no emergency stop
M.SLOW_TO = 0.5       -- x its speed
M.MOVE_S, M.STAY_S = 12, 10 -- s: tries to move over this long; then stays there this long
M.SWERVE = { 0.3, 0.6 } -- m

function M.new() return { cars = {}, n = 0 } end

-- where o is, seen from p: metres ahead, metres to the left, and whether it goes the same way
function M.relative(p, o)
  local n = math.sqrt(p.dir.x ^ 2 + p.dir.y ^ 2)
  if n < 1e-6 then return 0, math.huge, false end
  local dx, dy = p.dir.x / n, p.dir.y / n
  local x, y = o.pos.x - p.pos.x, o.pos.y - p.pos.y
  return x * dx + y * dy, y * dx - x * dy, (o.dir and o.dir.x * dx + o.dir.y * dy or 1) > 0.5
end

local function nearestAhead(p, cars, dist, near)
  local best, bestD
  for _, c in ipairs(cars) do
    local long, lat, same = M.relative(p, c)
    local ahead = same and long > 0 and long <= dist and math.abs(lat) <= M.IN_LANE
    local close = near and long > -2 and math.sqrt(long ^ 2 + lat ^ 2) <= near
    local d = ahead and long or close and near + 1000 + long -- whoever is right in front first
    if d and (not best or d < bestD) then best, bestD = c, d end
  end
  return best
end

local function slot(r, id)
  r.cars[id] = r.cars[id] or {}
  return r.cars[id]
end

-- lat: how far the car is to the left of the player, m: next to it, it jumps away from it
function M.scare(r, c, now, rng, lat)
  local s = slot(r, c.id)
  r.n = r.n + 1
  local amp = (M.SWERVE[1] + (M.SWERVE[2] - M.SWERVE[1]) * rng()) * (rng() < 0.5 and -1 or 1)
  if lat and math.abs(lat) > 0.8 then amp = math.abs(amp) * (lat > 0 and 1 or -1) end
  s.swerve, s.scaredTill = { n = r.n, amp = amp }, now + M.SCARED_S
end

-- how = 'slow' | 'honk'
function M.anger(r, c, now, how)
  local s = slot(r, c.id)
  if how == 'slow' then s.slow = { from = c.speed, at = now }
  else s.honkAt = { now + 0.5, now + 1.1 } end
end

function M.moveOver(r, c, now) slot(r, c.id).move = { from = c.laneId, till = now + M.MOVE_S } end

function M.update(r, inp, rng)
  local now, cfg, acts = inp.now, inp.cfg, {}
  local byId = {}
  for _, c in ipairs(inp.cars) do byId[c.id] = c end
  if inp.player and cfg.honk and (inp.events.honk or 0) > 0 then
    local c = nearestAhead(inp.player, inp.cars, M.HONK_AHEAD, M.HONK_NEAR)
    local s = c and slot(r, c.id)
    if c and not c.duel and now >= (s.again or -math.huge) then
      s.again = now + M.AGAIN_S
      if rng() * 100 < (c.temper or 0) then
        M.anger(r, c, now, c.speed > 6 and rng() < 0.55 and 'slow' or 'honk')
      elseif rng() * 100 < cfg.scare then M.scare(r, c, now, rng, (select(2, M.relative(inp.player, c)))) end
    end
  end
  if inp.player and cfg.flash and (inp.events.flash or 0) > 0 then
    local c = nearestAhead(inp.player, inp.cars, M.FLASH_AHEAD)
    local s = c and slot(r, c.id)
    -- one decision per encounter: flashing on and on does not turn 75 % into 100 %
    if c and not c.duel and now >= (s.flashAgain or -math.huge) then
      s.flashAgain = now + M.MOVE_S
      if rng() * 100 < cfg.flashChance then M.moveOver(r, c, now) end
    end
  end
  for id, s in pairs(r.cars) do
    local c = byId[id]
    if not c then r.cars[id] = nil
    else
      if s.scaredTill and now >= s.scaredTill then s.scaredTill, s.swerve = nil, nil end
      if s.slow and now - s.slow.at >= M.ANGRY_S then s.slow = nil end
      if s.slow then s.slow.cap = math.max(s.slow.from * M.SLOW_TO, s.slow.from - M.SLOW_DECEL * (now - s.slow.at)) * 3.6 end
      if s.honkAt and now >= s.honkAt[1] then
        acts[#acts + 1] = { kind = 'honk', id = id }
        table.remove(s.honkAt, 1)
        if #s.honkAt == 0 then s.honkAt = nil end
      end
      local m = s.move
      if m and not m.done and c.laneId ~= m.from then m.done, m.till = true, now + M.STAY_S end
      if m and now >= m.till then s.move = nil end
    end
  end
  return acts
end

function M.directive(r, id)
  local s = r.cars[id]
  if not s or not (s.swerve or s.slow or s.move) then return nil end
  return { swerve = s.swerve, awake = s.swerve and true or nil, cap = s.slow and s.slow.cap,
    move = s.move and (s.move.done and 'stay' or 'slow') or nil }
end

function M.angry(r)
  local out = {}
  for id, s in pairs(r.cars) do if s.slow or s.honkAt then out[id] = true end end
  return out
end

-- factors on the driver's own traits
function M.traits(r, id)
  local s = r.cars[id]
  if s and s.scaredTill then return { speed = 1.18, accel = 1.4, startDelay = 0 } end
end

return M

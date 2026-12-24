-- RevoBehaviours: street races against one driver at a time. Pure.
--   r = racing.new()
--   racing.update(r, { player, cars, events = { honk, flash, rev, downshift = n }, cfg, now, dt }, rng) -> actions
--     action = { kind = 'rev' | 'honk' | 'flash' | 'downshift' (answers the player's) | 'stop' (hands off the engine), id } or { kind = 'say', text }
--   racing.directive(r, id), racing.traits(r, id)
--   he honks and goes only when he is right beside the player
--   car = { id, pos, dir, speed, name, races, raceOnHonk, racer (of the Racing group), rule (of the junction ahead) }
-- phases: idle -> line (he accepted: lines up and revs) -> honks (three) -> race -> idle
local relative = require('revoBehaviours/reactions').relative
local M = {}
M.NOTICE = 30          -- m
M.HEAR = 25            -- m: a racer hears a downshift from here
M.DOWN_S = 3           -- s: downshifts closer together than this are one sign (slowing down for a corner)
M.BESIDE_LONG, M.BESIDE_LAT = 7, 8 -- m: side by side
M.MEMORY_S = 10        -- s a challenge is remembered
M.STANDING = 1.5       -- m/s
M.LOST = 90            -- m apart: no start any more
M.SIDE_LONG, M.SIDE_LAT = 5, { 1.8, 6.5 } -- m: lined up, door to door: only then he honks and goes
M.LINE_S = 45          -- s of driving he tries to get there; then the race is off
M.CLOSE = 12           -- m: a honk or a rev from here is meant for him
M.FLASH_FAR = 60       -- m: high beams from behind reach this far
-- what a racer makes of it (cfg.need is 3 at first): one sign is never enough
M.WORTH = { downshift = 1, downAngry = 0.75, revClose = 1.5, revNear = 0.75, revAngry = 1, closeHonk = 1, flashBehind = 1 }
M.WAIT_S = 120         -- s at a light at most
M.HONK_EVERY = 0.4
M.LEAD = 200           -- m: a lead this big ends it
M.PAUSE_S = 90         -- s until the next race
local WAIT = { red = true, amber = true, redAmber = true, flashGreen = true }

function M.new() return { phase = 'idle', points = {}, quietTill = -math.huge } end

local function standing(a) return a.speed < M.STANDING end
local function beside(p, o)
  local long, lat = relative(p, o)
  return math.abs(long) <= M.BESIDE_LONG and math.abs(lat) <= M.BESIDE_LAT, long
end

local function linedUp(p, o)
  local long, lat = relative(p, o)
  lat = math.abs(lat)
  return math.abs(long) <= M.SIDE_LONG and lat >= M.SIDE_LAT[1] and lat <= M.SIDE_LAT[2]
end

-- how much of a challenge the player's signals are for car c, and how far away it is
local function challenge(p, c, ev)
  if not c.races then return 0 end
  local long, lat, same = relative(p, c)
  local d = math.sqrt(long ^ 2 + lat ^ 2)
  local rev, down, honk, flash = ev.rev or 0, ev.downshift or 0, ev.honk or 0, ev.flash or 0
  local behind = long > 0 and math.abs(lat) <= 3
  local far = c.raceOnHonk and (behind and flash > 0 and d <= M.FLASH_FAR or down > 0 and d <= M.HEAR)
  if not same or d > M.NOTICE and not far then return 0, d end
  local racerRev = rev * (d <= M.CLOSE and M.WORTH.revClose or M.WORTH.revNear)
  if not c.raceOnHonk then
    if c.racer then return racerRev + down * M.WORTH.downshift, d end
    return rev * (beside(p, c) and M.WORTH.revAngry or 1) + down * M.WORTH.downAngry * (beside(p, c) and standing(p) and standing(c) and 1.5 or 1), d
  end
  if d > M.NOTICE then racerRev, honk = 0, 0 end
  if d > M.HEAR then down = 0 end
  return racerRev + down * M.WORTH.downshift
    + honk * (d <= M.CLOSE and M.WORTH.closeHonk or 1) + flash * (behind and M.WORTH.flashBehind or 1), d
end

local function finish(r, now, acts, text, result)
  acts[#acts + 1] = { kind = 'stop', id = r.id }
  if text then acts[#acts + 1] = { kind = 'say', text = text } end
  r.phase, r.id, r.points, r.quietTill, r.result, r.dir = 'idle', nil, {}, now + M.PAUSE_S, result, nil
end

-- he answers in kind: a downshift with a downshift (only while rolling), high beams with high beams
M.ANSWER_S = 1.2
local function answer(r, c, inp, acts)
  local ev, now = inp.events, inp.now
  if now < (r.answerAt or -math.huge) then return end
  local kind = (ev.downshift or 0) > 0 and c.speed >= M.ROLLING and 'downshift' or (ev.flash or 0) > 0 and c.raceOnHonk and 'flash'
  if kind then r.answerAt = now + M.ANSWER_S; acts[#acts + 1] = { kind = kind, id = c.id } end
end
M.ROLLING = 4 -- m/s

local function listen(r, inp, acts)
  local p, now, ev = inp.player, inp.now, inp.events
  if not next(ev) then return end
  local best, bestD, worth
  local counts = ev
  if (ev.downshift or 0) > 0 then
    counts = {}
    for k, v in pairs(ev) do counts[k] = v end
    counts.downshift = now - (r.downAt or -math.huge) >= M.DOWN_S and 1 or 0
    if counts.downshift > 0 then r.downAt = now end
  end
  for _, c in ipairs(inp.cars) do
    local n, d = challenge(p, c, ev)
    if n > 0 and (not best or d < bestD) then best, bestD, worth = c, d, (challenge(p, c, counts)) end
  end
  if not best then return end
  answer(r, best, inp, acts)
  if now < r.quietTill or worth <= 0 then return end
  local q = r.points[best.id]
  if not q or now - q.at > M.MEMORY_S then q = { n = 0 }; r.points[best.id] = q end
  q.n = q.n + worth
  q.at = now
  if q.n >= inp.cfg.need then
    r.phase, r.id, r.at, r.revAt, r.revs, r.result = 'line', best.id, now, now + 0.5, 0, nil
    r.points, r.stood, r.tryT, r.sideT = {}, nil, 0, 0
    acts[#acts + 1] = { kind = 'say', text = (best.name or 'He') .. ' wants to race you!' }
  end
end

local function startRace(r, now, acts, cfg)
  r.phase, r.at, r.mine, r.his, r.stillT = 'race', now, 0, 0, 0
  r.dir = { race = true, awake = true, top = cfg.top }
  acts[#acts + 1] = { kind = 'stop', id = r.id }
  acts[#acts + 1] = { kind = 'say', text = 'GO!' }
end

function M.update(r, inp, rng)
  local acts, now, p, cfg = {}, inp.now, inp.player, inp.cfg
  if not cfg.on or not p then
    if r.phase ~= 'idle' then finish(r, now, acts) end
    return acts
  end
  if r.phase == 'idle' then listen(r, inp, acts); if r.phase == 'idle' then return acts end end
  local o
  for _, c in ipairs(inp.cars) do if c.id == r.id then o = c end end
  if not o then finish(r, now, acts, 'The race is off: he is gone.'); return acts end
  local _, long = beside(p, o)
  local apart = math.sqrt((o.pos.x - p.pos.x) ^ 2 + (o.pos.y - p.pos.y) ^ 2)

  if r.phase ~= 'race' then answer(r, o, inp, acts) end

  if r.phase == 'line' or r.phase == 'honks' then
    if apart > M.LOST or now - r.at > M.WAIT_S then finish(r, now, acts, 'The race is off.'); return acts end
    local lined = linedUp(p, o)
    local wait = standing(p) and (lined or long > 0 and math.abs(select(2, relative(p, o))) >= M.SIDE_LAT[1])
    if r.stood and p.speed > 5 and standing(o) then r.stood = nil; startRace(r, now, acts, cfg); return acts end -- we jumped the start
    r.stood = standing(o) and (lined and standing(p) or r.stood and long > -M.BESIDE_LONG and long < M.BESIDE_LONG) or nil
    if wait or r.stood then r.dir = { hold = true, cap = 0 } -- beside us, or ahead in the next lane: we come to him
    else
      -- roll up beside him: a bit faster while behind, a bit slower while ahead
      local v = p.speed + math.max(-8, math.min(8, -0.5 * long))
      -- in our own lane he must not slow down in front of us, nor push from behind: first the lane change
      if math.abs(select(2, relative(p, o))) < M.SIDE_LAT[1] then v = long > 0 and math.max(v, p.speed + 1) or math.min(v, p.speed) end
      v = math.max(3, v) * 3.6
      r.dir = { cap = v, top = v, beside = p.id, awake = true } -- as fast as we go, whatever the limit
      if not lined and not standing(p) then r.tryT = r.tryT + inp.dt end
      if r.tryT > M.LINE_S then finish(r, now, acts, 'The race is off: he could not get beside you.'); return acts end
    end
    r.sideT = lined and r.sideT + inp.dt or 0
    -- no longer side by side: lines up again before he honks
    if r.phase == 'honks' and not lined and not r.stood and math.abs(long) > M.BESIDE_LONG then r.phase = 'line' end
  end

  if r.phase == 'line' then
    if r.stood then
      if now >= r.revAt and o.speed < 0.3 then -- really stands
        r.revs = r.revs + 1
        r.revAt = now + 0.8 + 0.9 * rng() + (r.revs % 3 == 0 and 1.5 or 0)
        acts[#acts + 1] = { kind = 'rev', id = r.id }
      end
      if r.revs >= 2 and not (cfg.waitGreen ~= false and WAIT[o.rule]) then r.phase, r.honks, r.honkAt = 'honks', 0, now + 0.6 end
    elseif r.sideT >= 0.8 and not standing(p) then r.phase, r.honks, r.honkAt = 'honks', 0, now end
  end
  if r.phase == 'honks' and now >= r.honkAt then
    if r.honks == 3 then startRace(r, now, acts, cfg)
    else
      r.honks, r.honkAt = r.honks + 1, now + M.HONK_EVERY
      acts[#acts + 1] = { kind = 'honk', id = r.id }
    end
  elseif r.phase == 'race' then
    r.mine, r.his = r.mine + p.speed * inp.dt, r.his + o.speed * inp.dt
    r.stillT = p.speed < 2 and r.stillT + inp.dt or 0
    local lead = r.mine - r.his
    if r.mine >= cfg.length or r.his >= cfg.length or math.abs(lead) > M.LEAD then
      local won = lead > 0
      if not won then acts[#acts + 1] = { kind = 'honk', id = r.id } end
      finish(r, now, acts, won and 'You won the race!' or 'You lost the race.', won and 'won' or 'lost')
    elseif r.stillT > 6 then finish(r, now, acts, 'You lost the race.', 'lost')
    elseif now - r.at > 120 then finish(r, now, acts, 'The race is over: nobody won.', 'draw') end
  end
  return acts
end

function M.directive(r, id) if r.phase ~= 'idle' and id == r.id then return r.dir end end

-- traits he drives with instead of his own
function M.traits(r, id)
  if r.phase == 'idle' or id ~= r.id then return nil end
  if r.phase ~= 'race' then return { speed = 2, accel = 2, startDelay = 0, honkAfter = 0, weave = 0 } end
  return { speed = 4, accel = 5, brake = 1.6, curve = 2.2, headway = -0.2, followGap = 0.92, laneGap = 0.8, mergeGap = 0.7,
    passDeltaKmh = 3, laneChange = 0, undertake = 1, startDelay = 0, stopHold = 0.1, honkAfter = 0, weave = 0, side = 0 }
end

return M

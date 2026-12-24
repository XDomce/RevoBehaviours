-- RevoBehaviours: what some personalities do besides their traits. Pure.
--   h = habits.new()
--   habits.update(h, { player = body (+ red = waits at a red light), cars, cops = { {id, pos} }, angry = { [id] = true },
--       night, now, dt, free = the engine of nobody is busy }, rng) -> actions
--     car = { id, pos, dir, speed, laneId, habit, rule, dist = m to the junction ahead, onConn }
--     action = { kind = 'honk' | 'flash' | 'rev' | 'slide' | 'signal' (dir = -1 | 0 | 1), id }
--   habits.directive(h, id), habits.traits(h, id) (factors), habits.own(h, id) (values), habits.text(h, id): nil = nothing
-- Only cars near the player are looked at; a car that leaves that circle drives on normally.
local relative = require('revoBehaviours/reactions').relative
local M = {}
-- habit -> what the window says about it
M.KINDS = {
  polite = 'Stops to let waiting cars out, with a flash of his lights.',
  rage = 'Honk at him and he follows you for a while.',
  brakeCheck = 'Brakes when you drive too close behind him.',
  block = 'Speeds up when you try to overtake.',
  slide = 'Pulls the handbrake in bends when nobody is near.',
  lost = 'Slows down at junctions, signals both ways, changes his mind.',
  phone = 'His speed goes up and down.',
  flee = 'Races off when a police car is near.',
  gamble = 'Speeds up when the light turns yellow.',
  honk = 'Honks at every car in front of him.',
  rev = 'Revs his engine beside you at a red light.',
}
M.LET_S, M.LET_AGAIN = 5, 45                 -- polite: s he waits, s until the next time
M.RAGE_S, M.RAGE_TOP = 45, 160               -- s, km/h
M.CHECK_GAP, M.CHECK_S, M.CHECK_AGAIN = 0.8, 1.5, 10 -- brake check: s behind him, for s, again after s
M.BLOCK_S, M.BLOCK_AGAIN, M.BLOCK_TOP = 10, 15, 160
M.COP_NEAR, M.FLEE_S, M.FLEE_TOP = 70, 15, 190
M.LOST_KMH = 22
local LIGHT = { red = true, redAmber = true, amber = true, flashGreen = true }
local PLAIN = { yield = true, stop = true, equal = true } -- waits for gaps

function M.new() return { cars = {}, n = 0 } end

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
local function kmh(v) return v * 3.6 end
-- the speed from which a gentle stop in d metres is possible
local function stopIn(d, a) return math.sqrt(2 * a * math.max(0, d)) end

local H = {}

-- somebody stands at the side of our road and looks across it: metres ahead, or nil
local function waitsFor(c, o)
  if o.speed > 1 or o.red or o.rule and LIGHT[o.rule] then return nil end
  local long, lat = relative(c, o)
  if long < 10 or long > 45 or math.abs(lat) < 3 or math.abs(lat) > 14 then return nil end
  local n = math.sqrt(c.dir.x ^ 2 + c.dir.y ^ 2)
  local across = (o.dir.y * c.dir.x - o.dir.x * c.dir.y) / math.max(n, 1e-6) -- + = to our left
  return (lat > 0 and -across or across) > 0.6 and long or nil
end
function H.polite(s, c, w)
  local now = w.now
  if s.let then
    local o
    for _, x in ipairs(w.all) do if x.id == s.let.id then o = x end end
    local long = o and relative(c, o)
    if c.speed < 1.5 and not s.let.at then s.let.at = now; w.act('flash', c.id) end
    if o and o.speed > 2 and not s.let.went then s.let.went = now end
    -- it drives: wait until it is out of the way; or it does not want to
    local over = not o or long < 3 or c.onConn or s.let.went and now - s.let.went > 2.5
      or not s.let.went and s.let.at and now - s.let.at > M.LET_S or now - s.let.from > 18
    if not over then
      s.dir = { cap = kmh(stopIn(long - 9, 2)), hold = c.speed < 1.5 or nil, waive = true }
      s.text = 'after you'
      return
    end
    s.let, s.again = nil, now + M.LET_AGAIN
  elseif now >= (s.again or 0) and c.speed > 3 and c.speed < 20 and not c.onConn and not PLAIN[c.rule] and c.rule ~= 'red' then
    for _, o in ipairs(w.all) do
      local long = o.id ~= c.id and waitsFor(c, o)
      if long and stopIn(long - 9, 3) >= c.speed then s.let = { id = o.id, from = now }; return end
    end
  end
end

function H.rage(s, c, w)
  local p, now = w.player, w.now
  if not p then s.till = nil; return end
  if w.angry[c.id] and not s.till then s.till, s.from = now + M.RAGE_S, now end
  if not s.till then return end
  if now >= s.till then s.till, s.goal = nil, nil; return end
  s.text = 'is after you'
  local long = relative(p, c)
  if long > 3 and long < 60 and now - s.from < 12 then -- still ahead: lets you by first
    s.dir = { cap = math.max(15, kmh(p.speed) * 0.6), awake = true }
    return
  end
  -- a new way costs time: only when you are somewhere else
  if not s.goal or dist(s.goal, p.pos) > 40 then s.goal = { x = p.pos.x, y = p.pos.y, z = p.pos.z } end
  local gap = dist(p.pos, c.pos)
  s.dir = { goal = s.goal, chase = true, awake = true, top = math.min(M.RAGE_TOP, math.max(40, kmh(p.speed) + math.min(40, gap))) }
  s.own = { headway = 0, followGap = 0.9, accel = 1.8, brake = 1.5, laneGap = 0.6, honkAfter = 4 }
  if gap < 30 and now >= (s.honkAt or 0) then
    s.honkAt = now + 4 + 4 * w.rng()
    w.act(w.rng() < 0.5 and 'honk' or 'flash', c.id)
  end
end

function H.brakeCheck(s, c, w)
  local p, now = w.player, w.now
  if s.brake then
    if now - s.brake.at < 1.3 then
      s.dir = { cap = kmh(math.max(s.brake.v * 0.55, s.brake.v - 6 * (now - s.brake.at))) }
      s.text = 'brakes for fun'
      return
    end
    s.brake, s.again = nil, now + M.CHECK_AGAIN
  end
  local long, lat, same = 0, 99, false
  if p then long, lat, same = relative(c, p) end
  local close = same and c.speed > 8 and long < 0 and math.abs(lat) < 1.6 and (-long - 4.6) < M.CHECK_GAP * p.speed
  s.close = close and (s.close or 0) + w.dt or 0
  if s.close >= M.CHECK_S and now >= (s.again or 0) and not c.onConn then s.brake, s.close = { at = now, v = c.speed }, 0 end
end

function H.block(s, c, w)
  local p, now = w.player, w.now
  if not p then s.since = nil; return end
  local long, lat, same = relative(c, p)
  lat = math.abs(lat)
  if s.since then
    if now - s.since > M.BLOCK_S or long > 8 or long < -30 or p.speed < 6 or c.onConn then s.since, s.again = nil, now + M.BLOCK_AGAIN; return end
    s.dir, s.text = { top = math.min(M.BLOCK_TOP, kmh(p.speed) + 6), move = 'stay', awake = true }, 'does not let you by'
    s.own = { accel = 2 }
  elseif same and now >= (s.again or 0) and c.speed > 7 and p.speed > c.speed + 1 and long < 3 and long > -20 and lat > 2 and lat < 6.5 then
    s.since = now
  end
end

function H.slide(s, c, w)
  local a = math.atan2(c.dir.y, c.dir.x)
  local turn = s.heading and math.abs((a - s.heading + math.pi) % (2 * math.pi) - math.pi) / math.max(w.dt, 0.01) or 0
  s.heading = a
  if turn < 0.35 or c.speed < 8 or c.speed > 22 or w.now < (s.again or 0) then return end
  for _, o in ipairs(w.all) do if o.id ~= c.id and dist(o.pos, c.pos) < 25 then return end end
  s.again = w.now + 5
  w.act('slide', c.id)
end

function H.lost(s, c, w)
  local now = w.now
  if not c.rule or c.onConn or not c.dist then
    if s.blink then s.blink = nil; w.act('signal', c.id, 0) end
    s.junction, s.rest = nil, nil
    if s.n then s.dir = { rethink = s.n } end
    return
  end
  if not s.junction then
    s.junction, s.blink = now, w.rng() < 0.5 and -1 or 1
    s.stops = w.rng() < 0.4
    w.act('signal', c.id, s.blink)
  elseif not s.turned and now - s.junction > 2.5 then
    s.turned, s.blink = true, -s.blink
    w.act('signal', c.id, s.blink)
    if c.dist > 25 then w.count(); s.n = w.h.n end -- picks a way again
  end
  if s.stops and c.dist < 40 and c.dist > 14 and not s.rest then s.rest = now + 6 end
  local rests = s.rest and now < s.rest and c.dist > 10
  s.dir = { cap = rests and 0 or M.LOST_KMH, hold = rests and c.speed < 1.5 or nil, rethink = s.n }
  s.text = 'where am I?'
end

function H.phone(s, c, w)
  if not s.phase then s.phase, s.len = w.rng() * 6.28, 12 + 10 * w.rng() end
  s.f = { speed = 0.95 + 0.23 * math.sin(s.phase + w.now * 6.28 / s.len) }
end

function H.flee(s, c, w)
  for _, o in ipairs(w.cops) do if o.id ~= c.id and dist(o.pos, c.pos) <= M.COP_NEAR then s.till = w.now + M.FLEE_S end end
  if not s.till or w.now >= s.till then s.till = nil; return end
  s.dir, s.text = { race = true, awake = true, top = M.FLEE_TOP }, 'runs from the police'
  s.own = { speed = 3, accel = 3, brake = 1.6, curve = 1.9, headway = 0, followGap = 0.95, laneGap = 0.8, mergeGap = 0.8,
    passDeltaKmh = 3, laneChange = 0, undertake = 1, startDelay = 0, stopHold = 0.1, honkAfter = 0, weave = 0 }
end

function H.gamble(s, c)
  s.own = { gambles = true }
  if (c.rule == 'amber' or c.rule == 'flashGreen') and c.speed > 5 then
    s.f, s.dir, s.text = { speed = 1.35, accel = 1.6 }, { awake = true }, 'I can make it!'
  end
end

function H.honk(s, c, w)
  if w.now < (s.again or 0) or c.rule == 'red' then return end
  for _, o in ipairs(w.all) do
    if o.id ~= c.id then
      local long, lat, same = relative(c, o)
      if same and long > 4 and long < 22 and math.abs(lat) < 2 then
        if s.again then w.act('honk', c.id) end
        s.again = w.now + 6 + 10 * w.rng()
        return
      end
    end
  end
end

function H.rev(s, c, w)
  local p = w.player
  if not (p and w.free and c.rule == 'red' and c.speed < 0.3 and p.speed < 1 and dist(p.pos, c.pos) < 18) then s.stood = nil; return end
  s.stood = s.stood or w.now
  if w.now - s.stood < 1.5 or w.now < (s.again or 0) then return end
  s.revs = (s.revs or 0) + 1
  s.again = w.now + (s.revs % 3 == 0 and 5 or 1.1)
  w.act('rev', c.id)
end

function M.update(h, inp, rng)
  local acts, seen, all = {}, {}, {}
  for i, c in ipairs(inp.cars) do all[i] = c end
  all[#all + 1] = inp.player
  local w = { h = h, player = inp.player, all = all, cops = inp.cops or {}, angry = inp.angry or {}, now = inp.now, dt = inp.dt,
    free = inp.free, rng = rng, count = function() h.n = h.n + 1 end,
    act = function(kind, id, dir) acts[#acts + 1] = { kind = kind, id = id, dir = dir } end }
  for _, c in ipairs(inp.cars) do
    if c.habit and H[c.habit] then
      local s = h.cars[c.id]
      if not s or s.habit ~= c.habit then s = { habit = c.habit }; h.cars[c.id] = s end
      s.dir, s.f, s.own, s.text = nil, nil, nil, nil
      seen[c.id] = true
      H[c.habit](s, c, w)
    end
  end
  for id, s in pairs(h.cars) do
    if not seen[id] then
      if s.blink then w.act('signal', id, 0) end
      h.cars[id] = nil
    end
  end
  return acts
end

function M.directive(h, id) return h.cars[id] and h.cars[id].dir end
function M.traits(h, id) return h.cars[id] and h.cars[id].f end
function M.own(h, id) return h.cars[id] and h.cars[id].own end
function M.text(h, id) return h.cars[id] and h.cars[id].text end

return M

-- RevoBehaviours: what happens after a crash. Pure.
--   st = crashes.new()
--   crashes.update(st, { bodies, now, dt, cfg }, rng) -> actions
--     body = { id, pos, dir, vel, npc (we may command it), damage, touch = { [id] = true } } (the last two when known)
--     cfg = { on, run (% hit and run), waitMin, waitMax (minutes) }; now, dt: seconds of real time
--     action = { kind = 'stop' | 'run' (from = who it hit) | 'wake' | 'tow', id }, { kind = 'call', scene } (send a
--       police car, then crashes.sent), { kind = 'arrived' | 'leave', id = police car }
--   crashes.directive(st, id), crashes.traits(st, id): for RevoTraffic, as in directorCore
-- a scene: wait -> call -> coming -> there -> clear -> gone
local relative = require('revoBehaviours/reactions').relative
local M = {}
M.HIT_DV, M.HIT_ACC = 2, 20     -- m/s and m/s^2: a speed change no brakes can make (they reach about 11)
M.HIT_DAMAGE, M.ALONE_DAMAGE = 150, 1000 -- damage in one step: with somebody near / against a wall
M.LONG, M.LAT = 5.6, 2.6        -- m between two cars that touch
M.PUSH_S = 2                    -- s of touching: they are pushing each other
M.JOIN = 25                     -- m: a crash this near to a scene belongs to it
M.RUN_S, M.RUN_AWAY, M.FAST_S = 15, 40, 60 -- s / m until the runner is ordinary traffic again; s it stays fast
M.CALL_AGAIN, M.CALLS = 20, 3   -- s between tries, tries
M.NEAR, M.STILL_S, M.STILL_NEAR = 25, 8, 150 -- there; or standing this long this near (it is in the queue)
M.JAM_S, M.JAM_NEAR = 25, 500   -- the same for a long queue
M.TRAVEL_S = 300                -- s it may take
M.STAY_S = { 15, 25 }
M.AWAY_S, M.AWAY = 20, 12       -- a car still this near after that long can't drive: towed
M.WRECK = 15000                 -- damage: does not even try
M.IMMUNE_S = 25                 -- s after it was freed

function M.new() return { scenes = {}, cars = {}, last = {}, push = {}, immune = {} } end

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
local function speed(b) return math.sqrt(b.vel.x ^ 2 + b.vel.y ^ 2) end
local function touches(a, b)
  if a.touch and a.touch[b.id] or b.touch and b.touch[a.id] then return true end
  local long, lat = relative(a, b)
  return math.abs(long) <= M.LONG and math.abs(lat) <= M.LAT and math.abs(a.pos.z - b.pos.z) < 3
end

local function drop(st, scene, id) scene.cars[id] = nil; st.cars[id] = nil end

local function crash(st, a, b, inp, rng, acts)
  local now, cfg = inp.now, inp.cfg
  local new = {}
  for _, x in ipairs({ a, b or nil }) do
    if x.npc and not st.cars[x.id] and now >= (st.immune[x.id] or -math.huge) then new[#new + 1] = x end
  end
  if #new == 0 then return end
  local scene = st.cars[a.id] and st.cars[a.id].scene or b and st.cars[b.id] and st.cars[b.id].scene
  if not scene then
    for _, s in ipairs(st.scenes) do if s.phase ~= 'clear' and dist(s.pos, a.pos) <= M.JOIN then scene = s end end
  end
  if scene and scene.phase == 'clear' then scene = nil end
  local runner
  if not scene then
    if b and rng() * 100 < cfg.run then -- whoever has a free road ahead gets away
      runner = new[1]
      if new[2] and relative(new[1], new[2]) > 0 then runner = new[2] end
    end
    local wait = cfg.waitMin + math.max(0, cfg.waitMax - cfg.waitMin) * rng()
    scene = { pos = { x = a.pos.x, y = a.pos.y, z = a.pos.z }, phase = 'wait', at = now, callAt = now + wait * 60, cars = {}, calls = 0 }
    st.scenes[#st.scenes + 1] = scene
  end
  for _, x in ipairs(new) do
    if x == runner then
      st.cars[x.id] = { run = true, at = now, from = scene.pos }
      acts[#acts + 1] = { kind = 'run', id = x.id, from = (x == a and b or a).id }
    else
      st.cars[x.id] = { scene = scene }
      scene.cars[x.id] = true
      acts[#acts + 1] = { kind = 'stop', id = x.id }
    end
  end
end

local function detect(st, inp, rng, acts)
  local last, push = {}, {}
  for i, a in ipairs(inp.bodies) do
    local p = st.last[a.id]
    last[a.id] = { pos = { x = a.pos.x, y = a.pos.y }, vel = { x = a.vel.x, y = a.vel.y }, damage = a.damage or 0 }
    -- a car that was moved by the game (respawn) did not crash
    local moved = p and dist(p.pos, a.pos) > (math.max(speed(a), math.sqrt(p.vel.x ^ 2 + p.vel.y ^ 2)) + 5) * inp.dt + 1
    if p and not moved then
      local hurt = (a.damage or 0) - p.damage
      if dist(p.vel, a.vel) >= math.max(M.HIT_DV, M.HIT_ACC * inp.dt) or hurt >= M.HIT_DAMAGE then
        local best
        for _, b in ipairs(inp.bodies) do
          if b ~= a and touches(a, b) and (not best or dist(a.pos, b.pos) < dist(a.pos, best.pos)) then best = b end
        end
        if best or hurt >= M.ALONE_DAMAGE then crash(st, a, best, inp, rng, acts) end
      end
    end
    for j = i + 1, #inp.bodies do
      local b = inp.bodies[j]
      if a.touch and a.touch[b.id] or b.touch and b.touch[a.id] then
        local k = tostring(a.id) .. '|' .. tostring(b.id)
        push[k] = (st.push[k] or 0) + inp.dt
        if push[k] >= M.PUSH_S then crash(st, a, b, inp, rng, acts) end
      end
    end
  end
  st.last, st.push = last, push
end

local function free(st, scene, now, byId, acts)
  scene.phase, scene.at = 'clear', now
  for id in pairs(scene.cars) do
    st.immune[id] = now + M.IMMUNE_S
    if (byId[id].damage or 0) >= M.WRECK then acts[#acts + 1] = { kind = 'tow', id = id }; drop(st, scene, id)
    else st.cars[id].free = true; acts[#acts + 1] = { kind = 'wake', id = id } end
  end
  if scene.cop then acts[#acts + 1] = { kind = 'leave', id = scene.cop }; scene.cop = nil end
end

local function step(st, s, inp, byId, rng, acts)
  local now = inp.now
  for id in pairs(s.cars) do
    local b = byId[id]
    if not b then drop(st, s, id)
    elseif s.phase ~= 'clear' and dist(b.pos, s.pos) > 60 then -- the game put it somewhere else
      acts[#acts + 1] = { kind = 'wake', id = id }
      drop(st, s, id)
    end
  end
  if not inp.cfg.on or not next(s.cars) then
    if s.phase ~= 'clear' then free(st, s, now, byId, acts) end
    for id in pairs(s.cars) do drop(st, s, id) end
    return false
  end
  if s.phase == 'wait' and now >= s.callAt then s.phase = 'call' end
  if s.phase == 'call' and now >= (s.again or 0) then
    if s.calls >= M.CALLS then free(st, s, now, byId, acts)
    else
      s.calls, s.again = s.calls + 1, now + M.CALL_AGAIN
      acts[#acts + 1] = { kind = 'call', scene = s }
    end
  elseif s.phase == 'coming' then
    local c = byId[s.cop]
    if not c then
      if now - s.at > 5 then s.phase, s.cop = 'call', nil end
    else
      local d, v = dist(c.pos, s.pos), speed(c)
      s.still = v < 1 and (s.still or 0) + inp.dt or 0
      if v < 1.5 and d <= M.NEAR or s.still >= M.STILL_S and d <= M.STILL_NEAR
          or s.still >= M.JAM_S and d <= M.JAM_NEAR then
        s.phase, s.at, s.leaveAt = 'there', now, now + M.STAY_S[1] + (M.STAY_S[2] - M.STAY_S[1]) * rng()
        acts[#acts + 1] = { kind = 'arrived', id = s.cop }
      elseif now - s.at > M.TRAVEL_S then free(st, s, now, byId, acts) end
    end
  elseif s.phase == 'there' then
    if now >= s.leaveAt then free(st, s, now, byId, acts) end
  elseif s.phase == 'clear' then
    for id in pairs(s.cars) do
      local away = dist(byId[id].pos, s.pos) > M.AWAY
      if away or now - s.at >= M.AWAY_S then
        if not away then acts[#acts + 1] = { kind = 'tow', id = id } end
        drop(st, s, id)
      end
    end
  end
  return next(s.cars) ~= nil
end

function M.update(st, inp, rng)
  local acts, byId, now = {}, {}, inp.now
  for _, b in ipairs(inp.bodies) do byId[b.id] = b end
  if inp.cfg.on then detect(st, inp, rng, acts) else st.last, st.push = {}, {} end
  for id, c in pairs(st.cars) do
    if c.run then
      local b = byId[id]
      if not b or now - c.at > M.FAST_S then st.cars[id] = nil
      elseif not c.gone and (now - c.at > M.RUN_S or dist(b.pos, c.from) > M.RUN_AWAY) then c.gone = true end
    end
  end
  for id, t in pairs(st.immune) do if now > t then st.immune[id] = nil end end
  for i = #st.scenes, 1, -1 do
    if not step(st, st.scenes[i], inp, byId, rng, acts) then table.remove(st.scenes, i) end
  end
  return acts
end

-- the police car for a scene is on its way
function M.sent(st, scene, copId, now) scene.phase, scene.cop, scene.at, scene.still = 'coming', copId, now, 0 end

-- no more waiting: every scene gets its police now

local function sceneOfCop(st, id) for _, s in ipairs(st.scenes) do if s.cop == id then return s end end end

function M.directive(st, id)
  local c = st.cars[id]
  if c then
    if c.run then return not c.gone and { off = true } or nil end
    return not c.free and { off = true } or nil
  end
  local s = sceneOfCop(st, id)
  if s then return { goal = s.pos, emergency = true, awake = true, hold = s.phase == 'there' or nil } end
end

function M.traits(st, id)
  local c = st.cars[id]
  if c and c.run and c.gone then return { speed = 1.5, accel = 1.6, startDelay = 0 } end
  if sceneOfCop(st, id) then return { speed = 1.5, accel = 1.5, startDelay = 0, honkAfter = 0 } end
end

-- 'wait' | 'call' | 'coming' | 'there', 'run', or nil; for the text above the car
function M.phase(st, id)
  local c = st.cars[id]
  if c then return c.run and 'run' or c.scene.phase end
  local s = sceneOfCop(st, id)
  return s and 'police' or nil
end

return M

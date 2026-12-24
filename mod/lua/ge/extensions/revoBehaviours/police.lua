-- RevoBehaviours: police in a chase drive better and talk through the loudspeaker. Pure.
--   st = police.new()
--   police.update(st, cfg, units, now, rng) -> actions { kind = 'buff' (+ level = anger 1..3, mode = 'chase' | 'follow' | 'stop') | 'unbuff', id } or
--     { kind = 'say', id, group, n, s (length), lang, voice }
--   The longer the chase (and the more they get rammed), the angrier the lines, the shorter the pauses; from
--   police.LEVELS[2] on they shout. Every police car keeps its own voice.
--   unit = { id, chasing, d = m to the listener, gap = m to the chased car, speed = of the chased car (m/s),
--     soft = true: they only ask it to stop, stars = 1..5: the wanted level sets the anger then (see wanted.lua); neither: the clock does,
--     offence = 'red' | 'speed' | 'race' | nil: what it began with, mode = pursuit level, hits = police cars rammed so far, result = 'arrest' | 'evade' | nil }
local lines = require('revoBehaviours/voiceLines')
local M = {}
M.RENEW_S = 2         -- the game sets its own values again and again during a chase
M.FAST = 33           -- m/s
M.LEVELS = { 20, 50 } -- s of chase until they get angry / shout
M.HIT_S = 15          -- s one crash into them is worth
M.PAUSE = { [0] = 1.8, 1, 0.65, 0.4 } -- x the pause between two lines, by anger
M.VOICES = 4
M.KEEP_QUIET = { 0.7, 1.4 } -- x cfg.gap between two lines

function M.new() return { voices = {}, nVoice = 0, on = {}, last = {}, nextAt = 0 } end

-- The game's 'chase' aims at 36 km/h more than its target once it is near: it rams. 'follow' does not, so near the target
-- it follows. The angrier, the later it changes over (m) and the closer it sits: m + s behind the target.
-- [0] = only asks to pull over
M.CHASE_BEYOND = { [0] = 90, 60, 45, 30 }
M.KEEP = { [0] = { 12, 0.7 }, { 9, 0.5 }, { 6, 0.3 }, { 3.5, 0.15 } }
M.PUSH = { [0] = -0.3, 0, 0.05, 0.1 }      -- on top of the aggression, by anger
M.POWER = { [0] = 0.8, 1, 1.08, 1.15 }    -- x cfg.power, by anger
M.BRAKE, M.HARD = 5, 9         -- m/s2: brakes when it needs more than the first, the second is all it has
M.REACT = 0.12                 -- s until a brake command works
M.PARK, M.STOOD = 4.5, 1       -- m it leaves to a car that stopped (slower than the second, m/s)
M.CAR, M.WIDE = 4.8, 2.1       -- m: length of a car; two cars closer than this to the side would touch

-- what the car gets: aggression 1 = uses all the grip it thinks it has. More than that slides, so skill goes into
-- steering round the others earlier (aware; the game's own value is 0.25) and quicker reactions instead
function M.tuning(cfg, level)
  local k = (cfg.skill or 80) / 100
  return { aggression = math.min(1, 0.78 + 0.14 * k + M.PUSH[level or 1]), grip = 0.94 + 0.05 * k, rate = 10 + 15 * k,
    throttle = 0.5 + 0.5 * k, aware = 0.25 + 0.35 * k }
end

-- The target stands: should this police car stop here (true), or not (false)? It stops behind it or in front of it,
-- never beside it, whatever lane it is in; one that is already beside it rolls on to the front.
function M.park(me, target, parked)
  if target.speed > (parked and 2 or M.STOOD) then return false end
  local n = math.max(1e-6, math.sqrt(target.dir.x ^ 2 + target.dir.y ^ 2))
  local dx, dy = target.dir.x / n, target.dir.y / n
  local rx, ry = me.pos.x - target.pos.x, me.pos.y - target.pos.y
  local along, side = rx * dx + ry * dy, math.abs(ry * dx - rx * dy)
  local d = math.sqrt(rx * rx + ry * ry)
  if side > 12 or d > 110 then return false end
  local towards = -(me.dir.x * rx + me.dir.y * ry) > 0
  local gap = math.abs(along) - M.CAR
  if gap < 0 then
    if side < 6 then return parked or false end -- beside it
    gap = side - M.CAR -- comes from a side road
  end
  if parked then return me.speed > 0.5 or gap < M.PARK * 3 end -- stopped much too early: comes closer
  if not towards then return gap > 2 end
  return gap <= M.PARK + me.speed ^ 2 / (2 * M.BRAKE)
end

-- A chasing car that stands while its target is far or drives off: true after STUCK_S, then again every STUCK_S
M.STUCK_S = 4
function M.stuck(c, me, target, now)
  if me.speed > 1 or not target or c.parked or (target.speed < 3 and (target.pos.x - me.pos.x) ^ 2 + (target.pos.y - me.pos.y) ^ 2 < 625) then c.still = nil; return false end
  c.still = c.still or now
  if now - c.still < M.STUCK_S then return false end
  c.still = now
  return true
end

-- How hard this police car has to brake now so that it touches nobody: 0 = not at all, 1 = fully.
--   me, others = bodies { id, pos, dir, speed }; target = id of the chased car
function M.guard(me, others, target, level)
  local need = 0
  if me.speed < 2.5 then return 0 end -- a held brake at a stand is reverse gas; standing it hurts nobody
  local n = math.max(1e-6, math.sqrt(me.dir.x ^ 2 + me.dir.y ^ 2))
  local dx, dy = me.dir.x / n, me.dir.y / n
  for _, o in ipairs(others) do
    local rx, ry = o.pos.x - me.pos.x, o.pos.y - me.pos.y
    local long, lat = rx * dx + ry * dy, ry * dx - rx * dy
    if o.id ~= me.id and long > 0 and long < 90 and math.abs((o.pos.z or 0) - (me.pos.z or 0)) < 4 then
      local vx, vy = o.dir.x * o.speed, o.dir.y * o.speed
      local closing = me.speed - (vx * dx + vy * dy)
      local gap = long - M.CAR
      local t = math.max(0, gap) / math.max(closing, 0.1)
      -- where it is to the side by then; somebody who comes towards us in a bend is in our line only for a moment
      local then_ = lat + (vy * dx - vx * dy) * math.min(t, 1.5)
      local meets = math.abs(lat) < M.WIDE and (closing <= me.speed + 1 or t < 1.2) or math.abs(then_) < M.WIDE * 0.8 and t < 1.2
      if meets then
        local mine = o.id == target
        local k = M.KEEP[level or 1]
        local keep = mine and (o.speed < M.STOOD and M.PARK or k[1] + k[2] * me.speed) or 2
        if closing > 0.5 then
          local a = closing ^ 2 / (2 * math.max(0.3, gap - (mine and o.speed >= M.STOOD and keep * 0.5 or keep)))
          if a > M.BRAKE then need = math.max(need, math.min(1, a / M.HARD)) end
        end
        -- and if it brakes fully right now?
        local along = math.max(0, vx * dx + vy * dy)
        local a = me.speed ^ 2 / (2 * math.max(0.3, gap - 1.5 - M.REACT * me.speed + along ^ 2 / (2 * M.HARD)))
        if a > M.HARD * 0.97 then need = math.max(need, math.min(1, a / M.HARD)) end
        if mine and gap < keep and closing > -1 then need = math.max(need, 0.15) end -- too close: falls back a little
      end
    end
  end
  return math.floor(need * 10 + 0.99) / 10
end

function M.file(lang, group, n, voice) return string.format('art/sound/revoBehaviours/%s/%s_%d_%d.ogg', lang, group, n, voice or 1) end

-- 1 = firm, 2 = angry, 3 = shouting
function M.anger(c, u, now)
  if u.soft then return 0 end
  if u.stars then return u.stars >= 4 and 3 or u.stars == 3 and 2 or 1 end
  local mode = u.mode
  local t = now - c.since + M.HIT_S * (c.hits - (c.hits0 or 0)) + ((mode or 0) >= 3 and M.LEVELS[1] or 0)
  return t >= M.LEVELS[2] and 3 or t >= M.LEVELS[1] and 2 or 1
end

local function pick(st, group, rng)
  local n = #lines[group]
  local i = math.min(n, math.floor(rng() * n) + 1)
  if i == st.last[group] then i = i % n + 1 end
  st.last[group] = i
  return i
end

local function choose(u, c, now, rng, level)
  local loud = level == 3 and '3' or ''
  if level == 0 then
    c.asked = true
    if not c.said then return lines['pull_' .. (u.offence or '')] and rng() < 0.75 and 'pull_' .. u.offence or 'pull' end
    return u.speed < 2 and u.gap < 30 and 'halt' or 'follow'
  end
  if c.asked then c.asked = nil; c.hits = math.max(c.hits, u.hits); return 'flee' end
  if u.hits > c.hits then c.hits = u.hits; return 'hit' .. loud end
  if not c.said then return lines['start_' .. (u.offence or '')] and rng() < 0.75 and 'start_' .. u.offence or 'start' end
  local main = ({ 'chase', 'angry', 'shout' })[level]
  if u.speed < 2 then return u.gap < 30 and 'slow' .. loud or main end
  local g = { main, main, main }
  if u.speed > M.FAST then g[#g + 1] = 'fast' .. loud; g[#g + 1] = 'fast' .. loud end
  if u.gap < 18 then g[#g + 1] = 'near' .. loud end
  if level >= 2 then g[#g + 1] = 'last' end
  g[#g + 1] = 'clear' .. loud
  return g[math.min(#g, math.floor(rng() * #g) + 1)]
end

function M.update(st, cfg, units, now, rng)
  local out, seen, speaker = {}, {}, nil
  local function say(u, group, level)
    local lang = cfg.lang == 'en' and 'en' or 'lt'
    local n = pick(st, group, rng)
    local s = lines[group][n].s[lang]
    out[#out + 1] = { kind = 'say', id = u.id, group = group, n = n, s = s, lang = lang, voice = st.voices[u.id] }
    local q = M.KEEP_QUIET
    st.nextAt = now + s + 0.5 + cfg.gap * M.PAUSE[level or 1] * (q[1] + (q[2] - q[1]) * rng())
    st.busyTill = now + s
  end
  for _, u in ipairs(units) do
    seen[u.id] = true
    local c = st.on[u.id]
    if u.chasing then
      if not c then
        c = { since = now, renew = 0, hits = u.hits, hits0 = u.hits }
        st.on[u.id] = c
        if not st.voices[u.id] then -- two cars in a row never sound the same
          st.nVoice = (st.nVoice + 1 + math.floor(rng() * (M.VOICES - 1))) % M.VOICES
          st.voices[u.id] = st.nVoice + 1
        end
      end
      local level = M.anger(c, u, now)
      local far = M.CHASE_BEYOND[level] + (c.drive == 'chase' and -8 or 0)
      local drive = c.parked and 'stop' or u.gap > far and 'chase' or 'follow'
      c.level = level
      if cfg.on and (now >= c.renew or drive ~= c.drive) then
        c.renew, c.buffed, c.drive = now + M.RENEW_S, true, drive
        out[#out + 1] = { kind = 'buff', id = u.id, level = level, mode = drive }
      elseif not cfg.on and c.buffed then
        c.buffed, c.parked, c.drive = nil, nil, nil
        out[#out + 1] = { kind = 'unbuff', id = u.id }
      end
      if u.d <= cfg.range and (not speaker or u.d < speaker.d) then speaker = u end
    elseif c then
      st.on[u.id] = nil
      if c.buffed then out[#out + 1] = { kind = 'unbuff', id = u.id } end
      local g = u.result == 'arrest' and (c.level == 0 and 'ticket' or 'arrest') or u.result == 'evade' and c.level ~= 0 and 'lost'
      if g then st.final = { id = u.id, group = g, till = now + 8 } end
    end
  end
  -- the last word (arrested / got away) waits until the sentence before it is over
  local f = st.final
  if f and (next(st.on) or now > f.till) then st.final = nil
  elseif f and now >= (st.busyTill or 0) then
    for _, u in ipairs(units) do
      if u.id == f.id and cfg.voice and u.d <= cfg.range then say(u, f.group) end
    end
    st.final = nil
  end
  for id in pairs(st.on) do if not seen[id] then st.on[id] = nil end end
  -- one car talks at a time: the nearest one
  if speaker and cfg.voice then
    local c = st.on[speaker.id]
    local rammed = speaker.hits > c.hits and now >= (st.busyTill or 0)
    if c.asked and not speaker.soft then st.nextAt = math.min(st.nextAt, (st.busyTill or 0) + 0.3) end -- you run: they say so at once
    if now >= st.nextAt or rammed or (not st.talked and now >= (st.busyTill or 0)) then
      c.said = c.said or st.talked
      local level = M.anger(c, speaker, now)
      say(speaker, choose(speaker, c, now, rng, level), level)
      c.said, st.talked = true, true
    end
  end
  if not next(st.on) then st.talked = nil end
  return out
end

return M

-- RevoBehaviours: who drives how. Pure: no BeamNG globals.
--
-- cfg = behaviour.default()      all settings, plain data (JSON)
-- pop = behaviour.newPopulation(cfg, rng)
--   pop.provider                 { traits, mistake, broke, directive } for revoTraffic_director.setBehaviour
--   behaviour.typeOf(pop, carId) -> personality, isDumb
--   behaviour.changed(pop)       call after editing cfg: every car on the road follows at once
--   behaviour.setNight(pop, on)   some personalities are more common at night (type.night)
--   behaviour.prune(pop, isAlive)   forget cars that are gone
--
-- Every car draws its own fixed random numbers once. Moving a slider only shifts the borders between the
-- personalities, so a few cars change type and the rest stay who they were.
local habits = require('revoBehaviours/habits')
local M = {}

-- traits are factors on RevoTraffic's own values (1 = normal), except those with a unit
M.TRAITS = {
  { 'speed', 'Speed (x limit)', 0.5, 1.8, '%.2f' },
  { 'accel', 'Acceleration', 0.4, 2, '%.2f' },
  { 'brake', 'Braking (late and hard)', 0.5, 1.7, '%.2f' },
  { 'curve', 'Speed in curves', 0.4, 2, '%.2f' },
  { 'followGap', 'Gap when stopped behind a car', 0.88, 2, '%.2f' },
  { 'headway', 'Gap while driving', -0.4, 5, '%.2f' },
  { 'mergeGap', 'Gap needed to pull out', 0.4, 2.5, '%.2f' },
  { 'laneGap', 'Gap needed to change lane', 0.3, 2.5, '%.2f' },
  { 'stopHold', 'Time stopped at a stop sign', 0.1, 4, '%.2f' },
  { 'passDeltaKmh', 'Overtakes a car slower by (km/h)', 3, 100, '%.0f' },
  { 'laneChange', 'Changes lanes just because (x, 0 = never)', 0, 5, '%.2f' },
  { 'undertake', 'Passes on the slow side (0 = never, 1 = always)', 0, 1, '%.2f' },
  { 'startDelay', 'Slow to set off (s)', 0, 5, '%.1f' },
  { 'side', 'Place in the lane (m, + left)', -0.5, 0.5, '%.2f' },
  { 'weave', 'Weaving in the lane (m)', 0, 0.6, '%.2f' },
  { 'honkAfter', 'Honks after waiting (s, 0 = never)', 0, 60, '%.0f' },
}
local NORMAL = { speed = 1, accel = 1, brake = 1, curve = 1, followGap = 1, headway = 1, mergeGap = 1, laneGap = 1,
  stopHold = 1, passDeltaKmh = 6, laneChange = 1, undertake = 0, startDelay = 0.3, side = 0, weave = 0, honkAfter = 25 }

local function T(over)
  local t = {}
  for k, v in pairs(NORMAL) do t[k] = v end
  for k, v in pairs(over or {}) do t[k] = v end
  return t
end

-- id, name, hint, colour, weight, traits, extras (the rest of the type's fields):
--   night = x as common at night; temper = % of honks that make it angry; races / raceOnHonk = takes a street race;
--   fastCar = may get a fast car; group; habit = see habits.lua; nightAs = drives like that personality at night
local EXTRAS = { night = 1, temper = 0, races = false, raceOnHonk = false, fastCar = false, group = 'own' }
M.GROUPS = {
  { 'everyday', 'Everyday drivers' }, { 'careful', 'Careful and slow' }, { 'work', 'On the job' }, { 'impatient', 'Impatient and angry' },
  { 'dreamy', 'Not paying attention' }, { 'racing', 'Racing' }, { 'own', 'Your own' },
}
M.RACING_NIGHT = 4 -- the racing group is this many times as common at night
local BUILTIN = {
  { 'normal', 'Normal', 'Drives like everybody else.', { 0.85, 0.85, 0.85 }, 50, T(), { group = 'everyday' } },
  { 'calm', 'Calm', 'Keeps a distance, brakes early, never honks.', { 0.45, 0.85, 0.55 }, 20,
    T { speed = 0.95, accel = 0.75, brake = 0.7, curve = 0.75, followGap = 1.2, headway = 2.5, mergeGap = 1.4, laneGap = 1.3,
      stopHold = 1.5, passDeltaKmh = 15, laneChange = 0.5, startDelay = 0.6, honkAfter = 0 }, { group = 'careful' } },
  { 'slow', 'Slow', 'Well under the limit, waits for a huge gap.', { 0.5, 0.75, 1 }, 8,
    T { speed = 0.75, accel = 0.55, brake = 0.6, curve = 0.6, followGap = 1.35, headway = 3.5, mergeGap = 2, laneGap = 1.7,
      stopHold = 3, passDeltaKmh = 60, laneChange = 0.2, startDelay = 1.5, side = -0.2, honkAfter = 0 }, { group = 'careful' } },
  { 'hurried', 'Hurried', 'Over the limit, short gaps, honks.', { 1, 0.75, 0.25 }, 12,
    T { speed = 1.12, accel = 1.35, brake = 1.2, curve = 1.25, followGap = 0.94, headway = 0.5, mergeGap = 0.85, laneGap = 0.75,
      stopHold = 0.4, passDeltaKmh = 4, laneChange = 2, undertake = 0.1, startDelay = 0, honkAfter = 7 }, { group = 'impatient', temper = 20 } },
  { 'aggressive', 'Aggressive', 'Fast, tailgates, squeezes in, leans on the horn.', { 1, 0.35, 0.3 }, 5,
    T { speed = 1.3, accel = 1.7, brake = 1.45, curve = 1.6, followGap = 0.9, headway = 0, mergeGap = 0.7, laneGap = 0.55,
      stopHold = 0.15, passDeltaKmh = 3, laneChange = 4.5, undertake = 0.6, startDelay = 0, side = 0.2, honkAfter = 3 }, { group = 'impatient', temper = 75, races = true } },
  { 'distracted', 'Distracted', 'Weaves a little and sets off late.', { 0.8, 0.55, 1 }, 5,
    T { speed = 0.95, accel = 0.85, brake = 1.25, headway = 1.5, passDeltaKmh = 40, laneChange = 0.8, startDelay = 2.2, weave = 0.3, honkAfter = 0 }, { group = 'dreamy' } },
  { 'racer', 'Racer', 'Fast and skilled, swims through the lanes. Rev, honk or flash at him for a race.', { 0.2, 0.95, 1 }, 3,
    T { speed = 1.35, accel = 2, brake = 1.5, curve = 1.7, followGap = 0.92, headway = 0.1, mergeGap = 0.75, laneGap = 0.6,
      stopHold = 0.2, passDeltaKmh = 3, laneChange = 5, undertake = 0.8, startDelay = 0, honkAfter = 10 },
    { group = 'racing', temper = 10, races = true, raceOnHonk = true, fastCar = true } },
  -- careful and slow
  { 'learner', 'Learner', 'Slow, long stops, sets off late.', { 0.6, 0.95, 0.6 }, 4,
    T { speed = 0.8, accel = 0.6, brake = 0.7, curve = 0.65, followGap = 1.3, headway = 2.5, mergeGap = 2, laneGap = 1.8,
      stopHold = 4, passDeltaKmh = 80, laneChange = 0.2, startDelay = 2.2, weave = 0.08, honkAfter = 0 }, { group = 'careful' } },
  { 'grandpa', 'Grandpa', 'Far below the limit, huge gaps.', { 0.55, 0.8, 0.85 }, 4,
    T { speed = 0.65, accel = 0.5, brake = 0.6, curve = 0.55, followGap = 1.5, headway = 4, mergeGap = 2.3, laneGap = 2,
      stopHold = 3, passDeltaKmh = 100, laneChange = 0, startDelay = 1.8, side = -0.15, honkAfter = 0 }, { group = 'careful', night = 0.3 } },
  { 'sunday', 'Sunday driver', 'Relaxed, never overtakes.', { 0.7, 0.9, 0.5 }, 5,
    T { speed = 0.85, accel = 0.65, brake = 0.65, curve = 0.7, followGap = 1.2, headway = 2.5, mergeGap = 1.5, laneGap = 1.5,
      stopHold = 2, passDeltaKmh = 100, laneChange = 0, startDelay = 1, honkAfter = 0 }, { group = 'careful', night = 0.4 } },
  { 'nervous', 'Nervous', 'Brakes early, scared to pull out.', { 0.75, 0.8, 1 }, 4,
    T { speed = 0.88, accel = 0.7, brake = 0.5, curve = 0.6, followGap = 1.4, headway = 3.2, mergeGap = 2.5, laneGap = 2.5,
      stopHold = 2.5, passDeltaKmh = 60, laneChange = 0.1, startDelay = 1, honkAfter = 0 }, { group = 'careful' } },
  { 'polite', 'Over-polite', 'Lets everybody go first.', { 0.5, 1, 0.75 }, 4,
    T { speed = 0.93, accel = 0.75, brake = 0.7, curve = 0.8, followGap = 1.3, headway = 2.5, mergeGap = 1.8, laneGap = 1.6,
      stopHold = 2, passDeltaKmh = 30, laneChange = 0.3, startDelay = 0.8, honkAfter = 0 }, { group = 'careful', habit = 'polite' } },
  { 'lost', 'Lost tourist', 'Slow at junctions, changes his mind.', { 0.95, 0.9, 0.55 }, 3,
    T { speed = 0.8, accel = 0.7, brake = 0.8, curve = 0.75, headway = 1.8, mergeGap = 1.4, passDeltaKmh = 40, laneChange = 1,
      startDelay = 1.2, honkAfter = 0 }, { group = 'careful', habit = 'lost' } },
  -- on the job
  { 'taxi', 'Taxi driver', 'Quick, squeezes in, honks.', { 1, 0.9, 0.2 }, 5,
    T { speed = 1.12, accel = 1.35, brake = 1.3, curve = 1.3, followGap = 0.92, headway = 0.4, mergeGap = 0.65, laneGap = 0.55,
      stopHold = 0.4, passDeltaKmh = 4, laneChange = 3, undertake = 0.4, startDelay = 0, honkAfter = 4 }, { group = 'work', temper = 40, night = 1.5 } },
  { 'courier', 'Courier', 'Always late, short stops.', { 1, 0.65, 0.35 }, 4,
    T { speed = 1.18, accel = 1.4, brake = 1.35, curve = 1.35, followGap = 0.95, headway = 0.5, mergeGap = 0.75, laneGap = 0.7,
      stopHold = 0.1, passDeltaKmh = 4, laneChange = 2, undertake = 0.2, startDelay = 0, honkAfter = 8 }, { group = 'work', temper = 20, night = 0.5 } },
  { 'bus', 'Bus driver', 'Smooth and steady.', { 0.65, 0.75, 0.95 }, 4,
    T { speed = 0.95, accel = 0.6, brake = 0.6, curve = 0.65, followGap = 1.2, headway = 2, mergeGap = 1.4, laneGap = 1.5,
      stopHold = 1.5, passDeltaKmh = 40, laneChange = 0.1, startDelay = 0.6, honkAfter = 0 }, { group = 'work', night = 0.5 } },
  { 'commuter', 'Commuter', 'Short gaps, knows the road.', { 0.8, 0.8, 0.7 }, 12,
    T { speed = 1.06, accel = 1.1, brake = 1.1, curve = 1.15, followGap = 0.95, headway = 0.6, mergeGap = 0.9, laneGap = 0.85,
      stopHold = 0.7, passDeltaKmh = 7, laneChange = 1, startDelay = 0.2, honkAfter = 15 }, { group = 'everyday', temper = 8, night = 0.4 } },
  -- impatient and angry
  { 'tailgater', 'Tailgater', 'Glued to your bumper.', { 1, 0.5, 0.2 }, 4,
    T { speed = 1.18, accel = 1.4, brake = 1.6, curve = 1.25, followGap = 0.88, headway = -0.2, mergeGap = 0.85, laneGap = 0.8,
      stopHold = 0.4, passDeltaKmh = 15, laneChange = 0.5, startDelay = 0, honkAfter = 8 }, { group = 'impatient', temper = 50 } },
  { 'honker', 'Honker', 'Honks at everything.', { 1, 0.8, 0.45 }, 3,
    T { speed = 1.05, accel = 1.2, brake = 1.1, headway = 0.7, mergeGap = 0.9, laneGap = 0.9, stopHold = 0.6, passDeltaKmh = 6,
      startDelay = 0, honkAfter = 1 }, { group = 'impatient', temper = 60, habit = 'honk' } },
  { 'bully', 'Bully', 'Forces his way in.', { 0.9, 0.25, 0.35 }, 3,
    T { speed = 1.2, accel = 1.7, brake = 1.5, curve = 1.35, followGap = 0.9, headway = 0, mergeGap = 0.5, laneGap = 0.35,
      stopHold = 0.15, passDeltaKmh = 3, laneChange = 3, undertake = 0.4, startDelay = 0, side = 0.15, honkAfter = 3 },
    { group = 'impatient', temper = 70, races = true } },
  { 'rager', 'Road rager', 'Follows you after a honk.', { 1, 0.15, 0.15 }, 2,
    T { speed = 1.2, accel = 1.5, brake = 1.4, curve = 1.35, followGap = 0.92, headway = 0.3, mergeGap = 0.75, laneGap = 0.65,
      stopHold = 0.3, passDeltaKmh = 3, laneChange = 2, startDelay = 0, honkAfter = 4 }, { group = 'impatient', temper = 100, habit = 'rage' } },
  { 'brakeChecker', 'Brake checker', 'Brakes if you drive too close behind him.', { 1, 0.45, 0.45 }, 3,
    T { speed = 1.05, accel = 1.2, brake = 1.3, headway = 0.8, laneGap = 0.8, passDeltaKmh = 6, startDelay = 0.1, honkAfter = 8 },
    { group = 'impatient', temper = 50, habit = 'brakeCheck' } },
  { 'blocker', 'Blocker', 'Speeds up when you overtake.', { 0.85, 0.45, 0.2 }, 3,
    T { accel = 1.3, brake = 1.2, curve = 1.2, passDeltaKmh = 10, laneChange = 0.3, startDelay = 0.1, honkAfter = 12 },
    { group = 'impatient', temper = 30, habit = 'block' } },
  { 'gambler', 'Red light gambler', 'Speeds up when it turns yellow.', { 1, 0.7, 0 }, 4,
    T { speed = 1.12, accel = 1.4, brake = 1.4, curve = 1.2, headway = 0.6, mergeGap = 0.85, laneGap = 0.8, stopHold = 0.4,
      passDeltaKmh = 5, laneChange = 1.5, startDelay = 0, honkAfter = 7 }, { group = 'impatient', temper = 20, habit = 'gamble' } },
  { 'undertaker', 'Undertaker', 'Passes on the slow side.', { 0.7, 0.5, 0.5 }, 4,
    T { speed = 1.2, accel = 1.4, brake = 1.35, curve = 1.25, headway = 0.4, followGap = 0.94, mergeGap = 0.85, laneGap = 0.65,
      stopHold = 0.4, passDeltaKmh = 3, laneChange = 2, undertake = 1, startDelay = 0, honkAfter = 9 }, { group = 'impatient', temper = 20 } },
  -- not paying attention
  { 'drunk', 'Drunk', 'Weaves a lot, reacts late.', { 0.75, 0.4, 0.85 }, 2,
    T { speed = 0.95, accel = 1.1, brake = 1.6, curve = 0.9, headway = 1.6, mergeGap = 1, laneGap = 1.2, stopHold = 0.6,
      passDeltaKmh = 40, laneChange = 0.5, startDelay = 3, weave = 0.55, honkAfter = 0 }, { group = 'dreamy', night = 4 } },
  { 'sleepy', 'Sleepy', 'Drifts in the lane, mostly at night.', { 0.55, 0.55, 0.8 }, 1.5,
    T { speed = 0.88, accel = 0.7, brake = 1.2, curve = 0.85, headway = 2, passDeltaKmh = 60, laneChange = 0.1, startDelay = 4,
      weave = 0.4, honkAfter = 0 }, { group = 'dreamy', night = 6 } },
  { 'phone', 'Phone caller', 'His speed goes up and down.', { 0.85, 0.65, 0.95 }, 5,
    T { speed = 0.97, accel = 0.9, brake = 1.2, headway = 1.6, passDeltaKmh = 40, laneChange = 0.5, startDelay = 1.8, weave = 0.15,
      honkAfter = 0 }, { group = 'dreamy', habit = 'phone' } },
  -- racing
  { 'nightRacer', 'Night racer', 'Normal by day. At night he drives and races like the Racer.', { 0.45, 0.6, 1 }, 3,
    T { speed = 1.03, accel = 1.1, passDeltaKmh = 8 }, { group = 'racing', nightAs = 'racer', fastCar = true } },
  { 'wannabe', 'Wannabe racer', 'Revs a lot, drives badly.', { 0.4, 0.9, 0.8 }, 3,
    T { speed = 1.22, accel = 1.7, brake = 1.6, curve = 1.2, headway = 0.5, followGap = 0.94, mergeGap = 0.85, laneGap = 0.75,
      stopHold = 0.3, passDeltaKmh = 4, laneChange = 3.5, undertake = 0.3, startDelay = 0.7, weave = 0.2, honkAfter = 5 },
    { group = 'racing', temper = 30, races = true, raceOnHonk = true, habit = 'rev' } },
  { 'pro', 'Pro racer', 'Very fast and clean.', { 0.1, 0.8, 1 }, 1.5,
    T { speed = 1.45, accel = 2, brake = 1.6, curve = 1.9, followGap = 0.95, headway = 0.4, mergeGap = 0.9, laneGap = 0.8,
      stopHold = 0.3, passDeltaKmh = 3, laneChange = 1, undertake = 0.3, startDelay = 0, honkAfter = 0 },
    { group = 'racing', races = true, raceOnHonk = true, fastCar = true } },
  { 'drifter', 'Drifter', 'Slides through bends.', { 0.95, 0.4, 1 }, 2,
    T { speed = 1.2, accel = 2, brake = 1.3, curve = 1.9, headway = 0.6, mergeGap = 0.85, laneGap = 0.8, stopHold = 0.3,
      passDeltaKmh = 4, laneChange = 1.5, startDelay = 0, honkAfter = 10 }, { group = 'racing', temper = 10, races = true, habit = 'slide' } },
  { 'launcher', 'Launcher', 'Floors it at every green light.', { 0.6, 1, 0.3 }, 3,
    T { speed = 1.08, accel = 2, brake = 1.3, curve = 1.2, headway = 0.6, mergeGap = 0.9, stopHold = 0.5, passDeltaKmh = 5,
      laneChange = 1.5, startDelay = 0, honkAfter = 5 }, { group = 'racing', temper = 15, races = true } },
  { 'teenager', 'Teenager', 'Fast, bad judgement.', { 1, 0.6, 0.75 }, 4,
    T { speed = 1.25, accel = 1.6, brake = 1.55, curve = 1.5, headway = 0.2, followGap = 0.92, mergeGap = 0.6, laneGap = 0.5,
      stopHold = 0.2, passDeltaKmh = 4, laneChange = 3, undertake = 0.4, startDelay = 0.4, weave = 0.1, honkAfter = 6 },
    { group = 'racing', temper = 35, races = true } },
  { 'getaway', 'Getaway driver', 'Races off when he sees the police.', { 0.9, 0.9, 0.9 }, 2,
    T { speed = 1.05, accel = 1.4, brake = 1.3, curve = 1.3, passDeltaKmh = 6, startDelay = 0, honkAfter = 0 }, { group = 'racing', habit = 'flee' } },
}

M.MISTAKES = {
  { 'yield', 'Does not yield', 'did not yield' },
  { 'stop', 'Rolls through stop signs', 'ran the stop sign' },
  { 'red', 'Runs red lights', 'ran a red light' },
  { 'lane', 'Cuts across lanes at the last moment', 'cut across lanes' },
  { 'sleep', 'Sleeps when the way is free', 'fell asleep' },
}

-- ready-made mixes: how common each group is (x, 0 = off), dumb drivers { on, share, chance }
M.MIXES = {
  { 'Quiet town', { everyday = 1, careful = 2, work = 0.7, impatient = 0.15, dreamy = 0.4, racing = 0.15, own = 1 }, { false, 5, 20 } },
  { 'Everyday', { everyday = 1, careful = 1, work = 1, impatient = 1, dreamy = 1, racing = 1, own = 1 }, { false, 5, 20 } },
  { 'Rush hour', { everyday = 1, careful = 0.4, work = 2, impatient = 2, dreamy = 1, racing = 0.7, own = 1 }, { true, 8, 20 } },
  { 'Chaos', { everyday = 0.2, careful = 0.4, work = 1, impatient = 4, dreamy = 3, racing = 4, own = 1 }, { true, 40, 45 } },
}

local function copy(v)
  if type(v) ~= 'table' then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = copy(x) end
  return o
end

local function builtin(id) for _, b in ipairs(BUILTIN) do if b[1] == id then return b end end end

function M.default()
  local types = {}
  for i, b in ipairs(BUILTIN) do
    types[i] = { id = b[1], name = b[2], hint = b[3], color = copy(b[4]), on = true, weight = b[5], traits = copy(b[6]) }
    for k, v in pairs(EXTRAS) do types[i][k] = v end
    for k, v in pairs(b[7] or {}) do types[i][k] = v end
  end
  local groups = {} -- amount = x as common, night = and x that at night
  for _, g in ipairs(M.GROUPS) do groups[g[1]] = { on = true, amount = 1, night = g[1] == 'racing' and M.RACING_NIGHT or 1 } end
  return { version = 2, on = true, types = types, groups = groups, nextId = 1,
    merge = 50,     -- 0 = everybody waits for big gaps .. 100 = everybody squeezes in
    lanes = 50,     -- 0 = nobody changes lanes without a reason .. 100 = four times as often
    overtake = 50,  -- 0 = nobody overtakes .. 100 = at every chance
    dumb = { on = false, share = 10, chance = 25, kinds = { yield = true, stop = true, red = true, lane = true, sleep = true } },
    -- the player's horn and high beams: % of honks that startle, % of flashes that make a car move over
    reactions = { honk = true, scare = 55, flash = true, flashChance = 75 },
    -- street races: need = how much honking / revving it takes, length in m, top = their highest speed in km/h, cars = racers get
    -- fast cars, boost = engine power x during a race
    race = { on = true, need = 3, length = 800, top = 250, waitGreen = true, cars = true, boost = 1.3 },
    -- police in a chase: skill 0..100, power x engine; loudspeaker: lang, volume, s between lines, m heard,
    -- atCar = voices come from the car itself (the way that stayed silent for some)
    police = { on = true, skill = 80, power = 1.3, voice = true, lang = 'lt', volume = 2, gap = 8, range = 150, atCar = false,
      -- watch = chases the player for red lights, races and more than `over` km/h too much; radio you can listen to (chatter = also when nobody is chased); our sirens
      -- stars = the wanted level on the screen; cars = own choice of police cars, 'model/config' -> true / false (see garage.police)
      watch = true, stars = true, cars = {}, over = 20, radio = true, chatter = true, radioVolume = 0.8, sirens = true, sirenVolume = 1,
      siren_wail = true, siren_yelp = true, siren_hilo = true, siren_phaser = true, siren_wail_low = true, siren_hilo_fast = true },
    -- after a crash: run = % hit and run, minutes until the police comes
    crash = { on = true, run = 5, waitMin = 1, waitMax = 5 },
    showNames = true }
end

-- limits of the numbers in cfg.police that have a slider
M.LIMITS = { over = { 5, 80 }, radioVolume = { 0, 2 }, sirenVolume = { 0, 2 } }
-- no setting for these (nor for anything in cfg.reactions / race / crash): they always work
M.FIXED = { on = true, skill = true, power = true, volume = true, gap = true, range = true, atCar = true }

-- street races follow the Racing group
function M.sync(cfg) cfg.race.on = cfg.groups.racing.on end

local function num(v, lo, hi, d)
  v = tonumber(v)
  if not v or v ~= v then return d end
  return math.max(lo, math.min(hi, v))
end

-- settings read from a file: anything missing or broken falls back to the default
function M.fromData(data)
  local d = M.default()
  if type(data) ~= 'table' then return d end
  local out = d
  if data.on ~= nil then out.on = data.on and true or false end
  if data.showNames ~= nil then out.showNames = data.showNames and true or false end
  out.merge, out.overtake = num(data.merge, 0, 100, d.merge), num(data.overtake, 0, 100, d.overtake)
  out.lanes = num(data.lanes, 0, 100, d.lanes)
  out.nextId = num(data.nextId, 1, 1e6, 1)
  if type(data.dumb) == 'table' then
    out.dumb.on = data.dumb.on and true or false
    out.dumb.share, out.dumb.chance = num(data.dumb.share, 0, 100, 10), num(data.dumb.chance, 0, 100, 25)
    for _, k in ipairs(M.MISTAKES) do
      local v = type(data.dumb.kinds) == 'table' and data.dumb.kinds[k[1]]
      if type(v) == 'boolean' then out.dumb.kinds[k[1]] = v end
    end
  end
  local from, police = type(data.police) == 'table' and data.police or {}, out.police
  for k, v in pairs(police) do
    if M.FIXED[k] then -- always as in default(), whatever an older version saved
    elseif M.LIMITS[k] then police[k] = num(from[k], M.LIMITS[k][1], M.LIMITS[k][2], v)
    elseif type(v) == 'boolean' and type(from[k]) == 'boolean' then police[k] = from[k] end
  end
  for k, v in pairs(type(from.cars) == 'table' and from.cars or {}) do
    if type(k) == 'string' and type(v) == 'boolean' then police.cars[k] = v end
  end
  if from.lang == 'en' or from.lang == 'lt' then police.lang = from.lang end
  for id, g in pairs(out.groups) do
    local from = type(data.groups) == 'table' and type(data.groups[id]) == 'table' and data.groups[id] or {}
    if type(from.on) == 'boolean' then g.on = from.on end
    g.amount, g.night = num(from.amount, 0, 5, g.amount), num(from.night, 0, 10, g.night)
  end
  M.sync(out)
  local old = (tonumber(data.version) or 1) < 2 -- the racer had its own night factor, now its group has it
  local byId = {}
  for _, t in ipairs(out.types) do byId[t.id] = t end
  for _, s in ipairs(type(data.types) == 'table' and data.types or {}) do
    if type(s) == 'table' and type(s.id) == 'string' then
      local t = byId[s.id]
      if not t then
        t = { id = s.id, name = s.id, hint = 'Your own.', color = { 1, 1, 1 }, on = true, weight = 10, traits = T(), own = true }
        for k, v in pairs(EXTRAS) do t[k] = v end
        out.types[#out.types + 1], byId[s.id] = t, t
      end
      if type(s.name) == 'string' and s.name ~= '' then t.name = s.name end
      if s.on ~= nil then t.on = s.on and true or false end
      t.weight = num(s.weight, 0, 100, t.weight)
      t.night, t.temper = num(s.night, 0, 20, t.night), num(s.temper, 0, 100, t.temper)
      if type(s.races) == 'boolean' then t.races = s.races end
      if type(s.raceOnHonk) == 'boolean' then t.raceOnHonk = s.raceOnHonk end
      if old and t.id == 'racer' then t.night = t.night / M.RACING_NIGHT end
      if t.own then
        t.group = out.groups[s.group] and s.group or 'own'
        t.habit = habits.KINDS[s.habit] and s.habit or nil
        t.nightAs = builtin(s.nightAs) and s.nightAs or nil
        if s.fastCar == nil then t.fastCar = t.raceOnHonk end
      end
      if type(s.fastCar) == 'boolean' then t.fastCar = s.fastCar end
      if type(s.color) == 'table' then for i = 1, 3 do t.color[i] = num(s.color[i], 0, 1, t.color[i]) end end
      for _, tr in ipairs(M.TRAITS) do
        t.traits[tr[1]] = num(type(s.traits) == 'table' and s.traits[tr[1]], tr[3], tr[4], t.traits[tr[1]])
      end
    end
  end
  return out
end

-- ---------------------------------------------------------------- editing
local OWN_COLORS = { { 0.3, 1, 1 }, { 1, 0.6, 0.85 }, { 0.8, 1, 0.3 }, { 0.75, 0.6, 0.4 } }

-- new personality with the traits of an existing one
function M.addType(cfg, fromId)
  local src
  for _, t in ipairs(cfg.types) do if t.id == fromId then src = t end end
  local n = cfg.nextId
  cfg.nextId = n + 1
  local t = { id = 'own' .. n, name = 'My driver ' .. n, hint = 'Your own.', color = copy(OWN_COLORS[(n - 1) % #OWN_COLORS + 1]),
    on = true, weight = 10, traits = src and copy(src.traits) or T(), own = true }
  for k, v in pairs(EXTRAS) do t[k] = v; if src then t[k] = src[k] end end
  if src then t.habit, t.nightAs = src.habit, src.nightAs end
  cfg.types[#cfg.types + 1] = t
  return t
end

function M.removeType(cfg, id)
  for i, t in ipairs(cfg.types) do if t.id == id and t.own then table.remove(cfg.types, i); return true end end
  return false
end

function M.resetType(t)
  local b = builtin(t.id)
  t.traits = b and copy(b[6]) or T()
end

function M.applyMix(cfg, name)
  for _, m in ipairs(M.MIXES) do
    if m[1] == name then
      for id, g in pairs(cfg.groups) do g.amount, g.on = m[2][id], m[2][id] > 0 end
      cfg.dumb.on, cfg.dumb.share, cfg.dumb.chance = m[3][1], m[3][2], m[3][3]
      return true
    end
  end
  return false
end

-- share of the cars (0..1) each personality gets: { [id] = share }
function M.shares(cfg, night)
  local sum, out = 0, {}
  local function weight(t)
    local g = cfg.groups[t.group] or cfg.groups.own
    return not g.on and 0 or math.max(0, t.weight) * g.amount * (night and t.night * g.night or 1)
  end
  for _, t in ipairs(cfg.types) do if t.on then sum = sum + weight(t) end end
  for _, t in ipairs(cfg.types) do out[t.id] = (t.on and sum > 0) and weight(t) / sum or 0 end
  return out
end

-- traits t with the overrides over (a new table); t nil = a normal driver
function M.with(t, over)
  local out = copy(t or NORMAL)
  for k, v in pairs(over) do out[k] = v end
  return out
end

-- ---------------------------------------------------------------- cars
function M.newPopulation(cfg, rng)
  local pop = { cfg = cfg, rng = rng, cars = {}, events = {}, count = 0, rev = 1 }
  pop.provider = {
    traits = function(id) return M.traitsOf(pop, id) end,
    mistake = function(id, kind) return M.rollMistake(pop, id, kind) end,
    broke = function(id, kind)
      pop.count = pop.count + 1
      pop.events[id] = { kind = kind, n = pop.count }
    end,
  }
  return pop
end

function M.changed(pop) pop.rev = pop.rev + 1 end

-- time as the game counts it: 0 = noon, 0.5 = midnight. Night = 21:00 to 6:00
function M.isNight(time) return time ~= nil and time >= 0.375 and time <= 0.75 end
function M.setNight(pop, on)
  on = on and true or false
  if on ~= (pop.night or false) then pop.night = on; M.changed(pop) end
end

local function carOf(pop, id)
  local c = pop.cars[id]
  if not c then
    c = { u = pop.rng(), dumb = pop.rng(), vary = pop.rng() * 2 - 1 }
    pop.cars[id] = c
  end
  return c
end

local function pickType(cfg, u, night)
  local shares, sum, last = M.shares(cfg, night), 0, nil
  for _, t in ipairs(cfg.types) do
    if shares[t.id] > 0 then
      sum, last = sum + shares[t.id], t
      if u < sum then return t end
    end
  end
  return last -- nil when every personality is off
end

function M.typeOf(pop, id)
  local c = carOf(pop, id)
  if c.rev ~= pop.rev then
    c.rev, c.type, c.traits = pop.rev, pickType(pop.cfg, c.u, pop.night), nil
  end
  return c.type, pop.cfg.dumb.on and c.dumb * 100 < pop.cfg.dumb.share
end

-- the personality t drives as right now: a night racer is a racer at night
function M.nowAs(pop, t)
  if t and t.nightAs and pop.night then
    for _, x in ipairs(pop.cfg.types) do if x.id == t.nightAs then return x end end
  end
  return t
end

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function M.traitsOf(pop, id)
  if not pop.cfg.on then return nil end
  local t = M.nowAs(pop, (M.typeOf(pop, id)))
  local c = pop.cars[id]
  if c.traits then return c.traits end
  local out = copy(t and t.traits or NORMAL)
  -- two calm drivers are not the same driver
  out.speed = out.speed * (1 + 0.04 * c.vary)
  out.side = clamp(out.side + 0.08 * c.vary, -0.5, 0.5)
  -- nor do two look up from the wheel at the same moment
  out.startDelay = out.startDelay + (out.startDelay > 0 and 0.4 or 0.15) * (1 + c.vary)
  -- the two sliders for everybody; 50 = as the personality says
  local m = 2 ^ ((50 - pop.cfg.merge) / 50) -- 0 -> x2, 100 -> x0.5
  out.mergeGap, out.laneGap = clamp(out.mergeGap * m, 0.35, 5), clamp(out.laneGap * m, 0.25, 5)
  out.laneChange = pop.cfg.lanes <= 0 and 0 or out.laneChange * 4 ^ ((pop.cfg.lanes - 50) / 50)
  local o = pop.cfg.overtake
  if o <= 0 then out.passDeltaKmh = 1000 else out.passDeltaKmh = clamp(out.passDeltaKmh * 4 ^ ((50 - o) / 50), 2, 1000) end
  c.traits = out
  return out
end

function M.rollMistake(pop, id, kind)
  local cfg = pop.cfg
  if not (cfg.on and cfg.dumb.on and cfg.dumb.kinds[kind]) then return false end
  local _, dumb = M.typeOf(pop, id)
  return dumb and pop.rng() * 100 < cfg.dumb.chance or false
end

function M.prune(pop, isAlive)
  for id in pairs(pop.cars) do if not isAlive(id) then pop.cars[id], pop.events[id] = nil, nil end end
end

return M

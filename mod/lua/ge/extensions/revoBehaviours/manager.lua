-- RevoBehaviours: runtime part (extension "revoBehaviours_manager"). Needs RevoTraffic.
-- Gives RevoTraffic's director a personality for every car, keeps the settings in FILE and draws the names
-- above the cars. RevoTraffic loads it by itself; by hand: extensions.load('revoBehaviours_manager')
local M = {}
local behaviour = require('revoBehaviours/behaviour')
local signals = require('revoBehaviours/signals')
local reactions = require('revoBehaviours/reactions')
local racing = require('revoBehaviours/racing')
local habits = require('revoBehaviours/habits')
local police = require('revoBehaviours/police')
local watch = require('revoBehaviours/watch')
local radio = require('revoBehaviours/radio')
local wanted = require('revoBehaviours/wanted')
local vehicle = require('revoBehaviours/vehicle')
local crashes = require('revoBehaviours/crashes')
local garage = require('revoBehaviours/garage')
local stock = require('revoBehaviours/stock')
local makeway = require('revoBehaviours/makeway')

M.FILE = 'settings/revoBehaviours.json'
M.EVENT_S = 4     -- s a mistake is shown above the car
M.NAME_DIST = 50 -- m from the camera
local CHECK_S = 1
local BRAIN_S, ASK_S, POLICE_S = 0.1, 0.06, 0.25
M.NEAR = 130              -- m: cars that can notice the player

local cfg = behaviour.default()
local pop = behaviour.newPopulation(cfg, math.random)
local director            -- the director instance that has our provider
local acc, dirtyAt, clock = 0, nil, 0
local shown = {}          -- car id -> { n = event number, untilT }
M.status = nil

-- horn / high beams / engine of the player, races, police
local L = { react = reactions.new(), race = racing.new(), habits = habits.new(), police = police.new(), watch = watch.new(), radio = radio.new(), wanted = wanted.new(), hushed = {}, copCars = {}, sirens = {}, noRev = {}, brakes = {}, stock = {}, told = {}, tamed = {}, noSiren = {}, wrecked = {}, units = {}, offence = nil, ears = signals.new(), events = {}, timers = {},
  results = {}, near = false, now = 0, brain = 0, ask = 0, cops = 0,
  way = makeway.new(), crash = crashes.new(), wrecks = 0, awake = 0, leaving = {}, fitted = {}, born = {}, swaps = 0 } -- awake: real seconds without the pauses; leaving: police cars that are done
M.heard = nil             -- last thing the player did that cars can notice, for the window
M.soundTrouble = nil      -- why the voice had to use the plain way

local logged = {}
local function logOnce(msg)
  if logged[msg] then return end
  logged[msg] = true
  if log then log('W', 'revoBehaviours', msg) else print('[revoBehaviours] ' .. msg) end
end

-- what took longest, for the window and the console: the game freezes for as long as one of these runs
M.SLOW_MS = 25
M.slow, M.slowCount = nil, 0
local function try(what, fn, ...)
  local t0 = os.clock()
  local ok, res = pcall(fn, ...)
  local ms = (os.clock() - t0) * 1000
  if ms >= M.SLOW_MS and what ~= 'street' then
    M.slowCount = M.slowCount + 1
    if not M.slow or ms > M.slow.ms then M.slow = { what = what, ms = ms } end
    if M.slowCount <= 20 and log then log('I', 'revoBehaviours', string.format('slow step: %s took %.0f ms', what, ms)) end
  end
  if ok then return res end
  logOnce(what .. ': ' .. tostring(res))
end

-- the driver's own traits, changed by what is going on right now
M.provider = { mistake = pop.provider.mistake, broke = pop.provider.broke }
function M.provider.traits(id)
  local t = pop.provider.traits(id)
  local own = racing.traits(L.race, id)
  if own then return behaviour.with(t, own) end
  local f = crashes.traits(L.crash, id) or reactions.traits(L.react, id) or habits.traits(L.habits, id)
  own = not crashes.phase(L.crash, id) and habits.own(L.habits, id)
  if not (f or own) then return t end
  local out = behaviour.with(t, own or {})
  f = f or {}
  for k, v in pairs(f) do out[k] = out[k] * v end
  return out
end
function M.provider.directive(id)
  return crashes.directive(L.crash, id) or racing.directive(L.race, id) or makeway.directive(L.way, id) or habits.directive(L.habits, id) or reactions.directive(L.react, id)
end

local function findDirector()
  local d = rawget(_G, 'revoTraffic_director')
  if type(d) == 'table' then return d end
end

local function connect()
  local d = findDirector()
  if d == director then return end
  director = nil
  if not d then return end
  if type(d.setBehaviour) ~= 'function' then
    M.status = 'This RevoTraffic is too old: install the newest one.'
    logOnce(M.status)
    return
  end
  d.setBehaviour(M.provider)
  director, M.status = d, nil
end

local function write()
  if not jsonWriteFile then return end
  local ok, res = pcall(jsonWriteFile, M.FILE, cfg, true)
  if not ok or res == false then
    M.status = 'Could not save the settings: ' .. tostring(res)
    logOnce(M.status)
  end
end

local function read()
  local data
  if jsonReadFile then
    local ok, res = pcall(jsonReadFile, M.FILE)
    if ok then data = res end
  end
  cfg = behaviour.fromData(data)
  pop.cfg = cfg
  behaviour.changed(pop)
end

function M.getConfig() return cfg end
function M.isConnected() return director ~= nil end
function M.mistakeCount() return pop.count end

-- settings were edited: applies at once, saved a moment later (a dragged slider changes every frame)
function M.changed()
  behaviour.sync(cfg)
  behaviour.changed(pop)
  dirtyAt = clock + 1
end

function M.resetAll()
  cfg = behaviour.default()
  pop.cfg = cfg
  M.changed()
end

-- cars of each personality on the road: { [id] = n }, total, dumb drivers
function M.census()
  local out, total, dumb = {}, 0, 0
  local st = director and director.getState and director.getState()
  local own = st and st.cars or {}
  local ids = {}
  for id in pairs(own) do ids[id] = true end
  for id in pairs(L.stock) do ids[id] = true end
  for id in pairs(ids) do
    local t, isDumb = behaviour.typeOf(pop, id)
    isDumb = isDumb and own[id] ~= nil -- mistakes need the lanes and rules of RevoTraffic
    if t then out[t.id] = (out[t.id] or 0) + 1 end
    total = total + 1
    if isDumb then dumb = dumb + 1 end
  end
  return out, total, dumb
end

-- ---------------------------------------------------------------- the player and the cars around
local function send(id, cmd)
  local o = be and be:getObjectByID(id)
  if o then o:queueLuaCommand(cmd) end
end
local function after(s, id, cmd) L.timers[#L.timers + 1] = { at = clock + s, id = id, cmd = cmd } end
-- everything that was still to come for this car (nil = all cars), now
local function settle(id)
  local now, later = {}, {}
  for _, t in ipairs(L.timers) do local l = (id == nil or t.id == id) and now or later; l[#l + 1] = t end
  L.timers = later
  table.sort(now, function(a, b) return a.at < b.at end)
  for _, t in ipairs(now) do send(t.id, t.cmd) end
end
local function honk(id, s) send(id, vehicle.horn(true)); after(s, id, vehicle.horn(false)) end
local function tell(text)
  if ui_message then ui_message(text, 4, 'revoRace')
  elseif guihooks then guihooks.trigger('Message', { msg = text, ttl = 4, category = 'revoRace' }) end
end

local function flash(id)
  for i = 0, 1 do after(0.4 + i * 0.4, id, vehicle.beams(true)); after(0.6 + i * 0.4, id, vehicle.beams(false)) end
end

local function plain(p) return { x = p.x, y = p.y, z = p.z } end
local function bodyOf(id)
  local o = id and be and be:getObjectByID(id)
  if not o then return nil end
  local v, d = o:getVelocity(), o:getDirectionVector()
  return { id = id, pos = plain(o:getPosition()), dir = plain(d), speed = math.sqrt(v.x ^ 2 + v.y ^ 2 + v.z ^ 2) }
end
local function playerId()
  local p = be and be:getPlayerVehicle(0)
  return p and p:getID() or nil
end
local function trafficData()
  return gameplay_traffic and gameplay_traffic.getTrafficData and gameplay_traffic.getTrafficData() or {}
end

-- RevoTraffic's cars and those the game drives itself: { [id] = car }, the latter { lastPos, stock = true }
local function everyCar()
  local st, out = director and director.getState and director.getState(), {}
  for id, c in pairs(L.stock) do out[id] = c end
  for id, c in pairs(st and st.cars or {}) do out[id] = c end
  return out
end

M.STOCK_S, M.STOCK_AGAIN = 0.25, 3 -- s; the game puts its own values back when it moves a car
local function stockTraffic()
  local st, data, me = director and director.getState and director.getState(), trafficData(), playerId()
  local own, seen = st and st.cars or {}, {}
  local vars = gameplay_traffic and gameplay_traffic.getTrafficVars and gameplay_traffic.getTrafficVars()
  local base = type(vars) == 'table' and tonumber(vars.baseAggression) or stock.BASE
  for id, t in pairs(data) do
    local o = not own[id] and stock.usable(t, id, me) and not L.leaving[id] and bodyOf(id)
    if o then
      seen[id] = { lastPos = o.pos, stock = true }
      local traits = cfg.on and M.provider.traits(id)
      if traits then
        local cmd = vehicle.stock(stock.settings(traits, M.provider.directive(id), stock.limitOf(t), base))
        local last = L.told[id]
        if not last or last.cmd ~= cmd or clock >= last.again then
          send(id, cmd)
          L.told[id] = { cmd = cmd, again = clock + M.STOCK_AGAIN, base = base }
        end
      end
    end
  end
  for id, last in pairs(L.told) do
    if not (seen[id] and cfg.on) then send(id, vehicle.stock(nil, last.base)); L.told[id] = nil end
  end
  L.stock = seen
end
-- how many cars the game itself drives, for the window
function M.stockCount() local n = 0; for _ in pairs(L.stock) do n = n + 1 end; return n end

local function carsNear(me)
  local out, data = {}, trafficData()
  for id, c in pairs(me and everyCar() or {}) do
    local p = c.lastPos
    if p and id ~= me.id and (p.x - me.pos.x) ^ 2 + (p.y - me.pos.y) ^ 2 < M.NEAR ^ 2 then
      local o = bodyOf(id)
      local real = behaviour.typeOf(pop, id)
      local t = behaviour.nowAs(pop, real)
      local cop = data[id] and data[id].role and data[id].role.name == 'police'
      local info = not c.stock and director and director.getCarInfo and director.getCarInfo(id) or {}
      if o then
        o.laneId, o.rule, o.dist, o.onConn = info.laneId or c.laneId, info.rule, info.dist, info.onConn
        o.name = real and real.name or 'Driver'
        if cfg.on and t and not cop then
          o.races, o.raceOnHonk, o.racer, o.temper = t.races, t.raceOnHonk, t.group == 'racing', t.temper
          if id ~= L.race.id and not crashes.phase(L.crash, id) and not L.leaving[id] and not (c.stock and not stock.HABITS[t.habit]) then o.habit = t.habit end
          o.duel = cfg.race.on and t.races and t.raceOnHonk and (o.pos.x - me.pos.x) ^ 2 + (o.pos.y - me.pos.y) ^ 2 <= racing.FLASH_FAR ^ 2
        end
        out[#out + 1] = o
      end
    end
  end
  return out
end

-- answer of the player's car (vehicle.ask)
function M.onPlayer(id, horn, beam, rpm, maxRpm, gear, lightbar)
  local me = bodyOf(id)
  if not me or id ~= playerId() then return end
  L.mySiren = lightbar == 2 and clock or nil
  if L.earsOf ~= id then L.earsOf, L.ears = id, signals.new() end
  L.engine = { rpm = rpm, max = maxRpm > 1000 and maxRpm or 7000 }
  for _, e in ipairs(signals.feed(L.ears, { horn = horn > 0.5, beam = beam > 0.5, rpm = rpm,
    maxRpm = maxRpm > 1000 and maxRpm or 7000, gear = gear, speed = me.speed }, clock)) do
    L.events[e] = (L.events[e] or 0) + 1
    M.heard, L.heardAt = e, clock
  end
end

-- more engine power for the one who races, and back to normal afterwards
local function boost(id)
  if L.boosted == id then return end
  if L.boosted then send(L.boosted, vehicle.boost(1)) end
  -- a racer in an ordinary car gets more help
  if id then send(id, vehicle.boost(cfg.race.boost * (L.fitted[id] == 'fast' and 1 or 1.25))) end
  L.boosted = id
end

-- Racers get a fast car. Loading a car freezes the game for a moment, so this happens only to cars that have just
-- appeared (the game is loading traffic anyway), a few times per level, and never twice for the same car.
M.SWAP_S, M.SWAP_NEW, M.SWAP_MAX, M.SWAP_FAR = 1, 10, 3, 30 -- s between two, s since it appeared, cars per level, m from the camera
M.fastCars = nil              -- how many fast cars the game has, for the window
local function fastCars()
  if not L.garage then
    L.garage = {} -- asked once, whatever comes of it: the list is slow to build
    L.garage = garage.fast(core_vehicles.getConfigList().configs, core_vehicles.getModelList().models)
    M.fastCars = #L.garage
  end
  return L.garage
end
-- Which police cars drive around. The game picks its own by country (often Italian or American ones), so those that are not
-- ticked are changed for ticked ones while nobody looks, a few per level: loading a car stops the game for a moment.
M.COP_S, M.COP_MAX, M.COP_FAR = 4, 6, 60 -- s between two, cars per level, m from the camera
local function copList()
  if not L.copModels then
    L.copModels = {}
    local configs, list = core_vehicles.getConfigList().configs, core_vehicles.getModelList and core_vehicles.getModelList().models
    L.copModels = { configs = configs, models = list }
  end
  return garage.police(L.copModels.configs, L.copModels.models, cfg.police.cars)
end
function M.policeCars()
  if not (core_vehicles and core_vehicles.getConfigList) then return {} end
  if not L.copCache then L.copCache = try('police cars', copList) or {} end
  return L.copCache
end
function M.setPoliceCar(key, on) cfg.police.cars[key] = on; L.copCache, L.copTold, L.copCars = nil, nil, {}; M.changed() end
local function copCars()
  if not (core_vehicles and core_vehicles.getConfigList and core_vehicles.replaceVehicle) then return end
  local units = L.units
  if #units == 0 and L.copTold then return end
  local on, use = {}, {}
  for _, c in ipairs(M.policeCars()) do if c.on then on[c.config:lower()] = true; use[#use + 1] = c end end
  if not L.copTold then L.copTold = true; if director and director.setPoliceCars then director.setPoliceCars(use) end end
  if #use == 0 then return end
  for id, x in pairs(L.copCars) do -- changed a moment ago: still police?
    local t = trafficData()[id]
    if x.check and clock >= x.check then
      x.check = nil
      if t and t.setRole and not (t.role and t.role.name == 'police') then t:setRole('police') end
    end
  end
  local cam = getCameraPosition and getCameraPosition()
  if not cam or clock < (L.copAt or 0) or (L.copSwaps or 0) >= M.COP_MAX then return end
  for _, u in ipairs(units) do
    local o = not L.copCars[u.id] and not u.chasing and not u.disabled and u.id ~= playerId() and u.d > M.COP_FAR
      and not crashes.phase(L.crash, u.id) and be:getObjectByID(u.id)
    local file = o and type(o.partConfig) == 'string' and o.partConfig:gsub('^/', ''):lower()
    if o and file and file:find('%.pc$') then
      L.copCars[u.id] = {}
      if not on[file] then
        local car, st = use[math.random(#use)], director and director.getState and director.getState()
        L.copAt, L.copSwaps = clock + M.COP_S, (L.copSwaps or 0) + 1
        if st and st.cars[u.id] then director.swapCar(u.id, car.model, car.config)
        else core_vehicles.replaceVehicle(car.model, { config = car.config }, o) end
        L.copCars[u.id], L.tamed[u.id], L.hushed[u.id] = { check = clock + 2 }, nil, nil
        return
      end
    end
  end
end
local function giveCars()
  local st, cam = director and director.getState and director.getState(), getCameraPosition and getCameraPosition()
  if not st then return end
  for id in pairs(st.cars) do L.born[id] = L.born[id] or clock end
  if not (cam and cfg.on and cfg.race.on and cfg.race.cars and director.swapCar) then return end
  if L.swaps >= M.SWAP_MAX or clock < (L.swapAt or 0) then return end
  local data, me = trafficData(), playerId()
  for id, c in pairs(st.cars) do
    local t, p = behaviour.typeOf(pop, id), c.lastPos
    local role = data[id] and data[id].role
    if t and t.fastCar and p and not L.fitted[id] and clock - L.born[id] <= M.SWAP_NEW and id ~= me and id ~= L.race.id
        and not c.connId and not (role and role.name == 'police') and not L.leaving[id] and not crashes.phase(L.crash, id)
        and (p.x - cam.x) ^ 2 + (p.y - cam.y) ^ 2 > M.SWAP_FAR ^ 2 then
      local list = fastCars()
      if #list == 0 then return end
      local car = list[math.random(#list)]
      L.swapAt, L.swaps, L.fitted[id] = clock + M.SWAP_S, L.swaps + 1, 'tried'
      if director.swapCar(id, car.model, car.config) then L.fitted[id] = 'fast' end
      return
    end
  end
end
function M.onClientStartMission() L.wanted, L.hushed, L.copCars, L.later, L.copTold, L.copSwaps = wanted.new(), {}, {}, nil, nil, nil; L.watch, L.radio, L.sirens, L.callout, L.looks = watch.new(), radio.new(), {}, {}, nil; L.habits, L.wrecked, L.units, L.stock, L.told = habits.new(), {}, {}, {}, {}; L.way = makeway.new(); L.tamed, L.noSiren = {}, {}; L.born, L.fitted, L.swaps, L.leaving = {}, {}, 0, {} end

-- cars with a siren on: police in a chase or on the way to a crash, and the player's own
local function sirenCars(me)
  local out = {}
  for _, u in ipairs(L.units) do
    local b = (u.chasing and not u.soft or L.callout and L.callout[u.id]) and bodyOf(u.id)
    if b then out[#out + 1] = b end
  end
  if me and L.mySiren and clock - L.mySiren < 1 then out[#out + 1] = me end
  return out
end

M.REV_MOVES = 0.8 -- m/s
local function brain(dt)
  local me = bodyOf(playerId())
  local cars = carsNear(me)
  L.near, L.racerAt = #cars > 0, nil
  makeway.update(L.way, { sirens = cfg.on and sirenCars(me) or {}, cars = cars, now = L.now })
  for _, c in ipairs(cars) do
    local d = c.races and math.sqrt((c.pos.x - me.pos.x) ^ 2 + (c.pos.y - me.pos.y) ^ 2)
    if d and d < (L.racerAt or math.huge) then L.racerAt = d end
  end
  local events = L.events
  L.events = {}
  local inp = { player = me, cars = cars, events = events, cfg = cfg.race, now = L.now, dt = dt }
  local racer = L.race.id
  if L.revving and clock >= (L.revTill or 0) + 0.2 then L.revving = nil end
  -- he must stand while he revs; if he moves, everything is let go and he does not rev again in this race
  if L.revving and clock < (L.revTill or 0) then
    for _, c in ipairs(cars) do
      if c.id == L.revving and c.speed > M.REV_MOVES then
        pcall(log, 'W', 'revoBehaviours', string.format('car %s moved while revving (%.1f m/s): no more revs', tostring(c.id), c.speed))
        M.handsOff(c.id)
        L.noRev[c.id] = clock + M.NO_REV_S
        break
      end
    end
  end
  for _, a in ipairs(racing.update(L.race, inp, math.random)) do
    if a.kind == 'rev' then M.rev(a.id)
    elseif a.kind == 'honk' then honk(a.id, 0.18)
    elseif a.kind == 'downshift' then send(a.id, vehicle.downshift()); after(0.7, a.id, vehicle.blipEnd())
    elseif a.kind == 'flash' then flash(a.id)
    elseif a.kind == 'say' then try('message', tell, a.text)
    elseif a.kind == 'stop' then M.handsOff(a.id) end
  end
  boost(L.race.phase == 'race' and L.race.id or nil)
  if racer or L.race.id then events = {} end -- busy with the race: the horn means the race
  inp.events, inp.cfg = events, cfg.reactions
  for _, a in ipairs(reactions.update(L.react, inp, math.random)) do honk(a.id, 0.35) end

  if me then
    local w = director and director.whereIs and me.speed < 1 and director.whereIs(me.id)
    for _, r in pairs(w and w.rules or {}) do if r == 'red' then me.red = true end end
  end
  inp.cops, inp.angry, inp.free = L.units, reactions.angry(L.react), not L.revving and not L.race.id
  for _, a in ipairs(habits.update(L.habits, inp, math.random)) do
    if a.kind == 'honk' then honk(a.id, 0.35)
    elseif a.kind == 'flash' then flash(a.id)
    elseif a.kind == 'rev' then M.rev(a.id)
    elseif a.kind == 'signal' then send(a.id, vehicle.signal(a.dir))
    elseif a.kind == 'slide' then send(a.id, vehicle.handbrake(true)); after(M.SLIDE_S, a.id, vehicle.handbrake(false)) end
  end
end
M.SLIDE_S = 0.4
M.NO_REV_S = 120 -- s without revs for a car that moved while it did
function M.rev(id)
  if clock < (L.noRev[id] or 0) then return end
  send(id, vehicle.revOn()); after(0.45, id, vehicle.revOff()); after(0.75, id, vehicle.handsOff())
  L.revving, L.revTill = id, clock + 0.8
end

-- a revving car gets its engine and brakes back, whatever happens
function M.handsOff(id)
  if L.revving ~= id then return end
  L.revving = nil
  for i = #L.timers, 1, -1 do if L.timers[i].cmd == vehicle.revOff() or L.timers[i].cmd == vehicle.handsOff() then table.remove(L.timers, i) end end
  send(id, vehicle.handsOff())
end

-- ---------------------------------------------------------------- crashes
-- every car that can take part, with what the game knows about its damage and contacts
local function crashBodies()
  local st, data, out, seen = director.getState(), trafficData(), {}, {}
  local me = playerId()
  local function add(id)
    if not id or seen[id] then return end
    seen[id] = true
    local o = be:getObjectByID(id)
    if not o then return end
    local t, m = data[id], map and map.objects and map.objects[id]
    local role = t and t.role or {}
    local chase = role.name == 'police' or role.state == 'flee' or t and t.pursuit and (t.pursuit.mode or 0) ~= 0
    local b = { id = id, pos = plain(o:getPosition()), dir = plain(o:getDirectionVector()), vel = plain(o:getVelocity()),
      damage = m and tonumber(m.damage) or nil,
      npc = st.cars[id] ~= nil and id ~= me and not chase and not L.leaving[id] and crashes.phase(L.crash, id) ~= 'police' }
    for other in pairs(m and type(m.objectCollisions) == 'table' and m.objectCollisions or {}) do
      b.touch = b.touch or {}
      b.touch[other] = true
    end
    out[#out + 1] = b
  end
  add(me)
  for id in pairs(st.cars) do add(id) end
  for id in pairs(data) do add(id) end
  return out
end

M.crashNote = nil -- why no police could come, for the window
M.MAX_POLICE = 2 -- on their way or at a crash at the same time
local function sendPolice(scene)
  if type(director.sendPolice) ~= 'function' then M.crashNote = 'This RevoTraffic is too old to send police: install the newest one.'; return end
  local units, free = 0, nil
  for _, s in ipairs(L.crash.scenes) do if s.cop then units = units + 1 end end
  if units >= M.MAX_POLICE then return end -- asks again in a while
  for unit in pairs(L.leaving) do free = unit end -- one that is done takes the next crash: nothing to load
  local id, why = director.sendPolice(scene.pos, free)
  if id then L.leaving[id] = nil end
  M.crashNote = not id and ('No police car could be sent: ' .. tostring(why)) or nil
  if not id then logOnce(M.crashNote); return end
  crashes.sent(L.crash, scene, id, L.awake)
  after(0.5, id, vehicle.lightbar(2)) -- its Lua needs a moment after the spawn
  L.callout = L.callout or {}
  L.callout[id] = clock + 1.5
end

local function wrecks(dt)
  if not (director and director.getState and director.getState()) then return end
  local inp = { bodies = crashBodies(), now = L.awake, dt = dt, cfg = cfg.crash }
  for _, a in ipairs(crashes.update(L.crash, inp, math.random)) do
    if a.kind == 'stop' then
      M.handsOff(a.id)
      settle(a.id)
      -- again and again: a path on its way must not start it, and once it stands the handbrake comes on
      L.wrecked[a.id] = { at = L.awake, next = 0 }
    elseif a.kind == 'run' then M.handsOff(a.id); send(a.id, vehicle.flee(a.from))
    elseif a.kind == 'wake' then M.wake(a.id)
    elseif a.kind == 'call' then sendPolice(a.scene)
    elseif a.kind == 'arrived' then M.quiet(a.id); send(a.id, vehicle.lightbar(1))
    elseif a.kind == 'leave' then M.quiet(a.id); send(a.id, vehicle.lightbar(0)); L.leaving[a.id] = true
    elseif a.kind == 'tow' then
      M.wake(a.id)
      if director.moveAway then director.moveAway(a.id) end
    end
  end
  for id, w in pairs(L.wrecked) do
    if (crashes.directive(L.crash, id) or {}).off ~= true or not be:getObjectByID(id) then L.wrecked[id] = nil
    elseif L.awake >= w.next then
      w.next = L.awake + (L.awake - w.at < 10 and 0.3 or 3)
      send(id, vehicle.crashed())
    end
  end
end
function M.wake(id)
  L.wrecked[id] = nil
  send(id, vehicle.wake())
end

-- police cars that are done drive on; one stays for the next crash, the others disappear once nobody looks
local function sendHome()
  local cam = getCameraPosition and getCameraPosition()
  local kept = false
  for id in pairs(L.leaving) do
    local o = bodyOf(id)
    if not o then L.leaving[id] = nil
    elseif not kept then kept = true
    elseif not cam or (o.pos.x - cam.x) ^ 2 + (o.pos.y - cam.y) ^ 2 > M.GONE ^ 2 then
      if id ~= playerId() and director and director.removeCar then director.removeCar(id) end
      L.leaving[id] = nil
    end
  end
end
M.GONE = 200 -- m

function M.crashCount()
  local n, soon = 0, nil
  for _, s in ipairs(L.crash.scenes) do
    n = n + 1
    if s.phase == 'wait' then soon = math.min(soon or math.huge, s.callAt - L.awake) end
  end
  return n, soon
end

-- ---------------------------------------------------------------- police
local function camera() return getCameraPosition and getCameraPosition() end
local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end

function M.speak(id, file, d)
  if FS and FS.fileExists and not FS:fileExists(file) then M.soundTrouble = 'file missing: ' .. file .. '. Copy the "art" folder too.'; return end
  M.lastVoice = string.format('%s, %.0f m away', file:match('([^/]+)%.ogg$') or file, d or 0)
  if not cfg.police.atCar then
    -- not placed in the world, so nothing drowns it: quieter with the distance when it starts, never below 40 %
    local near = math.max(0, 1 - (d or 0) / cfg.police.range)
    Engine.Audio.playOnce('AudioGui', file, { volume = cfg.police.volume * (0.4 + 0.6 * near) })
  else send(id, vehicle.speak(file, cfg.police.volume)) end
end

-- a siren of our own for a car that wants one: another pattern every few seconds, each car for itself
M.SIREN_S = { 6, 14 }
M.sirenTrouble = nil -- why a car used its own siren
M.SIREN_AGAIN = 20
-- one of those ticked in the window, not the same twice in a row; none ticked = all of them
local function pickSiren(last)
  local list = {}
  for i, name in ipairs(vehicle.SIRENS) do if cfg.police['siren_' .. name] then list[#list + 1] = i end end
  if #list == 0 then for i = 1, #vehicle.SIRENS do list[i] = i end end
  if #list > 1 then for i = #list, 1, -1 do if list[i] == last then table.remove(list, i) end end end
  return list[math.random(#list)]
end
-- Lithuanian police cars of a mod come with their own siren: they keep it
local function ownSiren(id)
  local o = be:getObjectByID(id)
  local file = o and type(o.partConfig) == 'string' and o.partConfig:gsub('^/', ''):lower()
  if not file then return false end
  for _, c in ipairs(M.policeCars()) do if c.home and c.config:lower() == file then return true end end
  return false
end
-- every other police car, chasing or not: its own siren never sounds. Again now and then: a car can be loaded anew
M.TAME_S = 3
local function tameSirens(units)
  local seen, me = {}, playerId()
  local function tame(id)
    if seen[id] or id == me then return end
    seen[id] = true
    if clock < (L.noSiren[id] or 0) then return end
    if clock >= (L.tamed[id] or 0) then L.tamed[id] = clock + M.TAME_S; send(id, vehicle.tame(pickSiren(), cfg.police.sirenVolume)) end
  end
  for _, u in ipairs(units) do if cfg.police.sirens and not ownSiren(u.id) or L.hushed[u.id] then tame(u.id) end end
  if cfg.police.sirens then
    for id, at in pairs(L.callout or {}) do if clock >= at and not ownSiren(id) then tame(id) end end
  end
  for id in pairs(L.tamed) do if not seen[id] then L.tamed[id] = nil; send(id, vehicle.untame()) end end
end
-- lights without siren while they only ask you to pull over
local function hush(id)
  if clock < (L.noSiren[id] or 0) then return end
  L.sirens[id] = nil
  if clock >= (L.hushed[id] or 0) then L.hushed[id] = clock + M.TAME_S; send(id, vehicle.hush()) end
end
local function wail(id)
  if ownSiren(id) then
    L.sirens[id] = { own = true, seen = L.now }
    send(id, vehicle.ownSiren(true))
    return
  end
  if not cfg.police.sirens or clock < (L.noSiren[id] or 0) then M.quiet(id); return end
  local s = L.sirens[id]
  if not s then s = { at = 0 }; L.sirens[id] = s end
  if L.now >= s.at then
    s.n = pickSiren(s.n)
    s.at = L.now + M.SIREN_S[1] + (M.SIREN_S[2] - M.SIREN_S[1]) * math.random()
  end
  s.seen = L.now
  send(id, vehicle.siren(s.n, cfg.police.sirenVolume))
end
function M.quiet(id)
  if L.callout then L.callout[id] = nil end
  local s = L.sirens[id]
  if not s then return end
  L.sirens[id] = nil
  send(id, s.own and vehicle.ownSiren(false) or vehicle.sirenOff())
end

-- nothing solid in between
local function sees(a, b)
  if not castRayStatic then return true end
  local d = dist(a, b)
  if d < 5 then return true end
  local ok, t = pcall(castRayStatic, vec3(a.x, a.y, a.z + 1.2), vec3((b.x - a.x) / d, (b.y - a.y) / d, (b.z - a.z) / d), d)
  return not ok or type(t) ~= 'number' or t >= d - 2
end

-- the game's own chase: mode 1 = after you, 2 and 3 = with more cars and road blocks
local function pursue(mode, ids)
  local ok, err = pcall(gameplay_police.setPursuitMode, mode, playerId(), ids)
  M.watchTrouble = not ok and 'The game would not start a chase: ' .. tostring(err) or nil
  if not ok then logOnce(M.watchTrouble) end
end

M.copCount, M.lastOffence, M.watchTrouble = 0, nil, nil
local OFFENCE = { red = 'ran a red light', speed = 'speeding', race = 'street race', known = 'recognised you' }
local function patrol(units, me)
  local data = trafficData()
  local mine = data[me.id]
  local chased = L.chased
  if mine and mine.pursuit and (tonumber(mine.pursuit.mode) or 0) ~= 0 then chased = true end
  local free = {}
  for _, u in ipairs(units) do
    local d = dist(u.pos, me.pos)
    if not u.chasing and not u.disabled and d <= watch.SEES and not crashes.phase(L.crash, u.id) and sees(u.pos, me.pos) then free[#free + 1] = { id = u.id, d = d } end
  end
  local w = director and director.whereIs and director.whereIs(me.id)
  local known = wanted.known(L.wanted, L.now)
  local hit = watch.update(L.watch, cfg.police, { kmh = me.speed * 3.6, where = w, racing = L.race.phase == 'race', known = known, chased = chased, cops = free }, L.now)
  if not hit then return end
  M.lastOffence, L.offence = OFFENCE[hit.offence], { kind = hit.offence, at = L.now }
  if not known then try('siren', hush, hit.cop) end -- before the game switches it on
  if not (mine and gameplay_police and gameplay_police.setPursuitMode) then
    M.watchTrouble = 'The game would not start a chase: its own traffic has to be running.'
    return
  end
  pursue(1, { hit.cop })
end

-- the stars: what they want from you now, and how many of them come
M.CAP_S, M.BACKUP = 5, 600 -- s, m
local function stars(units, me)
  local W, data = L.wanted, trafficData()
  local c = { chased = false, kmh = me.speed * 3.6, gap = math.huge, hits = 0 }
  local res = L.results[me.id]
  if res and L.now - res.at < 8 then c.result = res.action end
  local mode, near = 0, nil
  for _, u in ipairs(units) do
    if u.chasing and u.target == me.id and not c.result then
      c.chased, c.hits, mode = true, math.max(c.hits, u.hits), math.max(mode, tonumber(u.mode) or 0)
      if u.gap < c.gap then c.gap, near = u.gap, u end
    end
  end
  local w = director and director.whereIs and director.whereIs(me.id)
  c.limit = w and w.limit
  local e = wanted.update(W, c, L.now)
  for _, u in ipairs(units) do
    if u.chasing and u.target == me.id then u.soft, u.stars = W.soft, math.max(1, W.stars) end
  end
  if not (gameplay_police and gameplay_police.setPursuitMode) then return end
  if e == 'pull' and near and not (cfg.police.voice and near.d <= cfg.police.range) then M.chirp(near.d) end
  if e == 'more' or e == 'run' and W.stars >= 3 then
    local ids, free = {}, {}
    for _, u in ipairs(units) do
      if u.chasing and u.target == me.id then ids[#ids + 1] = u.id
      elseif not u.chasing and not u.disabled and not crashes.phase(L.crash, u.id) then
        local d = dist(u.pos, me.pos)
        if d < M.BACKUP then free[#free + 1] = { id = u.id, d = d } end
      end
    end
    table.sort(free, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#free, W.stars - 2) do ids[#ids + 1] = free[i].id end
    pursue(W.stars >= 4 and 3 or 2, ids)
  elseif W.soft and mode > 1 and near and L.now >= (L.capAt or 0) then -- the game wants more, they only ask
    L.capAt = L.now + M.CAP_S
    pursue(1, { near.id })
  end
end
-- the level on the screen, in the game's own message box
M.STARS_S = 2
local function showStars()
  local text = cfg.police.stars and wanted.text(L.wanted, cfg.police.lang, L.now)
  if not text or not ui_message or text == L.starText and clock < (L.starsAt or 0) then return end
  L.starText, L.starsAt = text, clock + M.STARS_S
  ui_message(text, M.STARS_S + 1.5, 'revoWanted', 'local_police')
end
function M.wantedStars() return L.wanted.stars, L.wanted.soft end
-- two short whoops
function M.chirp(d)
  local near = math.max(0, 1 - (d or 0) / cfg.police.range)
  Engine.Audio.playOnce('AudioGui', 'art/sound/revoBehaviours/siren/chirp.ogg', { volume = cfg.police.sirenVolume * (0.35 + 0.5 * near) })
end
M.CHIRP_S = 1.2 -- s from the whoops to the words
local ASKS = { pull = true, follow = true }

-- colour and shape of the player's car, for the radio
local function looks(id)
  local o = be:getObjectByID(id)
  local c, jbeam = o.color, o.jbeam or o.getJBeamFilename and o:getJBeamFilename()
  if L.looksOf ~= jbeam or not L.looks then
    local body = radio.bodyName(jbeam)
    if body == 'car' then -- not one of the game's own cars: ask, once per model
      local ok, model = pcall(function() return core_vehicles.getModel(jbeam).model end)
      body = radio.bodyName(jbeam, ok and model and model['Body Style'] or nil)
    end
    L.looksOf, L.looks = jbeam, body
  end
  return { color = c and radio.colorName(c.x, c.y, c.z) or 'grey', body = L.looks }
end

local function plateOf(id) return core_vehicles and core_vehicles.getVehicleLicenseText(be:getObjectByID(id)) end

local function listen(units, me)
  local c = { chase = false, kmh = 0, cops = #units }
  if me then
    c.kmh, c.dir = me.speed * 3.6, me.dir
    for _, u in ipairs(units) do
      if u.chasing and u.target == me.id then c.chase, c.gap, c.hits = true, math.min(c.gap or math.huge, u.gap), math.max(c.hits or 0, u.hits) end
    end
    local res = L.results[me.id]
    if res and L.now - res.at < 8 then c.result = res.action; c.chase = false end
    c.soft = c.chase and L.wanted.soft or nil
    if c.chase or L.radio.on then
      local l = try('radio: the car', looks, me.id) or {}
      c.color, c.body = l.color, l.body
      if c.chase and not L.radio.plated then c.plate = try('radio: the number plate', plateOf, me.id) end
    end
    if L.offence and L.now - L.offence.at < 10 then c.offence = L.offence.kind end
  end
  L.chased = c.chase
  radio.update(L.radio, cfg.police, c, L.now, math.random)
end
local function talk()
  local a = radio.next(L.radio, cfg.police, clock, math.random)
  if a then Engine.Audio.playOnce('AudioGui', a.file, { volume = cfg.police.radioVolume }) end
end
function M.testRadio()
  local id = playerId()
  radio.demo(L.radio, id and try('radio: the number plate', plateOf, id), math.random)
end

local function cops()
  local cam, units = camera(), {}
  for id, t in pairs(trafficData()) do
    local r = t.role
    if r and r.name == 'police' then
      local o = bodyOf(id)
      if o then
        local u = { id = id, pos = o.pos, disabled = r.state == 'disabled', d = cam and dist(o.pos, cam) or math.huge, gap = math.huge, speed = 0, hits = 0 }
        u.block = r.state == 'stop' or r.flags and r.flags.roadblock -- a road block stands on purpose
        u.chasing = ((r.flags and r.flags.pursuit) or (r.targetPursuitMode or 0) > 0) and r.state ~= 'disabled' or false
        local target = r.targetId or (L.lastTarget and L.lastTarget[id])
        local b, tt = bodyOf(target), target and trafficData()[target]
        u.target = target
        if b then u.gap, u.speed = dist(b.pos, o.pos), b.speed end
        if L.offence and L.now - L.offence.at < 10 and target == playerId() then u.offence = L.offence.kind end
        if tt and tt.pursuit then
          u.mode = tt.pursuit.mode
          u.hits = (tonumber(tt.pursuit.hitCount) or 0) + (tonumber(tt.pursuit.policeWrecks) or 0)
        end
        if u.chasing then L.lastTarget = L.lastTarget or {}; L.lastTarget[id] = target end
        local res = target and L.results[target]
        if res and L.now - res.at < 8 then u.result = res.action; if res.action == 'arrest' then u.chasing = false end end
        units[#units + 1] = u
      end
    end
  end
  M.chasing, M.copCount, L.units = 0, #units, units
  local me = bodyOf(playerId())
  if me then try('wanted level', stars, units, me) end
  for _, u in ipairs(units) do
    if u.chasing then
      M.chasing = M.chasing + 1
      if u.soft then try('siren', hush, u.id)
      else
        if L.hushed[u.id] then L.hushed[u.id] = nil; send(u.id, vehicle.unhush()); if not cfg.police.sirens then L.tamed[u.id] = 0 end end
        try('siren', wail, u.id)
      end
    elseif L.hushed[u.id] and clock > L.hushed[u.id] + 1 then L.hushed[u.id] = nil; send(u.id, vehicle.unhush()) end
  end
  try('sirens', tameSirens, units)
  for id, at in pairs(L.callout or {}) do if clock >= at then try('siren', wail, id) end end -- on the way to a crash
  for id, s in pairs(L.sirens) do if s.seen ~= L.now then M.quiet(id) end end
  if me then try('police watches', patrol, units, me) end
  try('radio', listen, units, me)
  for _, a in ipairs(police.update(L.police, cfg.police, units, L.now, math.random)) do
    if a.kind == 'buff' then
      send(a.id, vehicle.buff(police.tuning(cfg.police, a.level), cfg.police.power * police.POWER[a.level], a.mode))
    elseif a.kind == 'unbuff' then
      send(a.id, vehicle.unbuff())
      if not cfg.police.on then send(a.id, vehicle.unpark()) end
    else
      local d
      for _, u in ipairs(units) do if u.id == a.id then d = u.d end end
      local file = police.file(a.lang, a.group, a.n, a.voice)
      if ASKS[a.group:match('^%a+')] then try('siren', M.chirp, d); L.later = { at = clock + M.CHIRP_S, id = a.id, file = file, d = d }
      else L.later = nil; M.speak(a.id, file, d) end
    end
  end
end
M.chasing = 0

-- every frame or so: chasing police brake before they hit somebody
local function guardPolice()
  local all, want = nil, {}
  if cfg.police.on then
    for _, u in ipairs(L.units) do
      local c = L.police.on[u.id]
      local me = c and u.chasing and u.gap < 400 and bodyOf(u.id)
      if me then
        if not all then
          all = { bodyOf(playerId()) }
          for id in pairs(trafficData()) do if id ~= playerId() then all[#all + 1] = bodyOf(id) end end
        end
        local target = u.target and bodyOf(u.target)
        local was = c.parked
        c.parked = target and police.park(me, target, was) or nil
        if was ~= c.parked then c.renew = 0 end
        if not u.block and police.stuck(c, me, target, clock) then send(u.id, vehicle.restart(u.target)); c.renew, M.restarts = 0, (M.restarts or 0) + 1 end
        local x = police.guard(me, all, u.target, c.level)
        if x > 0 then want[u.id] = x end
      elseif c then c.parked = nil end
    end
  end
  for id, b in pairs(L.brakes) do if not want[id] then send(id, vehicle.brake(0)); L.brakes[id] = nil end end
  for id, x in pairs(want) do
    local b = L.brakes[id]
    if not b or b.x ~= x or clock >= b.again then send(id, vehicle.brake(x)); L.brakes[id] = { x = x, again = clock + 0.5 } end
  end
end
M.GUARD_S = 0.05

-- the game tells how a chase goes: 'start', 'arrest', 'evade', ...
function M.onPursuitAction(id, action)
  if action == 'arrest' or action == 'evade' then L.results[id] = { action = action, at = L.now }
  elseif action == 'start' then L.results[id] = nil end
end

function M.testSiren(n)
  try('siren', function() Engine.Audio.playOnce('AudioGui', vehicle.sirenFile(n), { volume = cfg.police.sirenVolume }) end)
end
-- window: hear a line from the player's own car
function M.testVoice()
  local id = playerId()
  if id then try('voice', M.speak, id, police.file(cfg.police.lang, ({ 'start', 'angry', 'shout' })[math.random(3)], math.random(5), math.random(police.VOICES)), 0) end
end

function M.onVehicleError(what, msg, id)
  logOnce('vehicle command ' .. tostring(what) .. ': ' .. tostring(msg))
  if what == 'siren' then -- only this car, and it may try again
    M.sirenTrouble = tostring(msg)
    if id then L.noSiren[id], L.sirens[id], L.tamed[id] = clock + M.SIREN_AGAIN, nil, nil end
  end
  if what == 'voice' and cfg.police.atCar then
    cfg.police.atCar, M.soundTrouble = false, tostring(msg)
    M.changed()
  end
end

function M.isNight() return pop.night or false end
-- what the racers hear of the player, for the window
function M.engineText()
  if not (L.near and L.engine) then return 'No other car near you.' end
  return string.format('Your engine: %.0f of %.0f rpm. Last heard: %s. Nearest racer: %s.', L.engine.rpm, L.engine.max,
    M.heard and string.format('%s, %.0f s ago', M.heard, clock - (L.heardAt or clock)) or 'nothing', L.racerAt and string.format('%.0f m', L.racerAt) or 'none')
end
function M.raceText()
  local t = { line = 'lines up', honks = 'ready ...', race = 'racing' }
  return t[L.race.phase]
end

local MISTAKE_TEXT = {}
for _, k in ipairs(behaviour.MISTAKES) do MISTAKE_TEXT[k[1]] = k[3] end

local CRASH_TEXT = { wait = 'crashed', call = 'crashed', coming = 'crashed, police on the way', there = 'talks to the police', run = 'hit and run!',
  police = 'police on duty' }

local function drawNames()
  if not (cfg.on and cfg.showNames and debugDrawer) then return end
  local cam = getCameraPosition and getCameraPosition()
  local bg = ColorI(0, 0, 0, 160)
  for id, car in pairs(everyCar()) do
    local p = car.lastPos
    if p and (not cam or (p.x - cam.x) ^ 2 + (p.y - cam.y) ^ 2 + (p.z - cam.z) ^ 2 < M.NAME_DIST ^ 2) then
      local t, dumb = behaviour.typeOf(pop, id)
      dumb = dumb and not car.stock
      local c = t and t.color or { 1, 1, 1 }
      local txt = (t and t.name or 'Normal') .. (dumb and ' (dumb)' or '')
      local e = pop.events[id]
      if e then
        local s = shown[id]
        if not s or s.n ~= e.n then s = { n = e.n, untilT = clock + M.EVENT_S }; shown[id] = s end
        if clock < s.untilT then txt, c = txt .. ': ' .. MISTAKE_TEXT[e.kind] .. '!', { 1, 0.3, 0.2 } end
      end
      local ph = CRASH_TEXT[crashes.phase(L.crash, id)]
      if ph then txt = txt .. ' - ' .. ph end
      local doing = habits.text(L.habits, id)
      if doing and not ph then txt = txt .. ' - ' .. doing end
      if L.race.id == id then txt = txt .. ' - ' .. (M.raceText() or '') end
      debugDrawer:drawTextAdvanced(vec3(p.x, p.y, p.z + 2.1), String(txt), ColorF(c[1], c[2], c[3], 1), true, false, bg)
    end
  end
end

local function street(dt, dtSim)
  for i = #L.timers, 1, -1 do
    local t = L.timers[i]
    if clock >= t.at then table.remove(L.timers, i); send(t.id, t.cmd) end
  end
  if dtSim <= 0 or not be then return end
  L.now, L.brain, L.ask, L.cops = L.now + dtSim, L.brain + dtSim, L.ask + dt, L.cops + dtSim
  if L.near and L.ask >= ASK_S then
    L.ask = 0
    local id = playerId()
    if id then send(id, vehicle.ask(id)) end
  end
  L.stockT = (L.stockT or 1) + dtSim
  if L.stockT >= M.STOCK_S then L.stockT = 0; try('traffic of the game', stockTraffic) end
  if L.brain >= BRAIN_S then local d = L.brain; L.brain = 0; try('reactions and races', brain, d) end
  L.awake, L.wrecks = L.awake + dt, L.wrecks + dt
  if L.wrecks >= BRAIN_S then local d = L.wrecks; L.wrecks = 0; try('crash', wrecks, d) end
  if L.cops >= POLICE_S then L.cops = 0; try('police', cops) end
end

function M.onUpdate(dtReal, dtSim)
  local dt = tonumber(dtReal) or 0
  clock, acc = clock + dt, acc + dt
  try('street', street, dt, tonumber(dtSim) or 0)
  try('radio', talk)
  try('wanted level', showStars)
  local s = L.later
  if s and clock >= s.at then L.later = nil; try('voice', M.speak, s.id, s.file, s.d) end
  if clock >= (L.guardAt or 0) then L.guardAt = clock + M.GUARD_S; try('police brakes', guardPolice) end
  if acc >= CHECK_S then
    acc = 0
    connect()
    try('police leaves', sendHome)
    try('fast cars', giveCars)
    try('police cars', copCars)
    local tod = core_environment and core_environment.getTimeOfDay and try('time', core_environment.getTimeOfDay)
    behaviour.setNight(pop, type(tod) == 'table' and behaviour.isNight(tod.time))
    local all = everyCar()
    behaviour.prune(pop, function(id) return all[id] ~= nil end)
    for id in pairs(shown) do if not all[id] then shown[id] = nil end end
  end
  if dirtyAt and clock >= dirtyAt then dirtyAt = nil; write() end
  local ok, err = pcall(drawNames)
  if not ok then logOnce('names: ' .. tostring(err)) end
end

function M.onInit()
  if setExtensionUnloadMode then pcall(setExtensionUnloadMode, M, 'manual') end
end
function M.onExtensionLoaded() read(); connect() end
function M.onExtensionUnloaded()
  if dirtyAt then write() end
  if L.revving then try('rev', M.handsOff, L.revving) end
  for id, last in pairs(L.told) do try('traffic', send, id, vehicle.stock(nil, last.base)) end
  try('unload', settle) -- horns, lights and handbrakes still on
  try('race', boost, nil)
  for id in pairs(L.hushed) do try('siren', send, id, vehicle.unhush()) end
  for id in pairs(L.tamed) do try('siren', send, id, vehicle.untame()) end
  for id in pairs(L.brakes) do try('police', send, id, vehicle.brake(0)) end
  for id, c in pairs(L.police.on) do if c.buffed then try('police', send, id, vehicle.unbuff() .. ' ' .. vehicle.unpark()) end end
  for id, c in pairs(L.crash.cars) do if c.scene and not c.free then try('crash', M.wake, id) end end
  if director then director.setBehaviour(nil) end
end

return M

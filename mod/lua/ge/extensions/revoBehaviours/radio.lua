-- RevoBehaviours: what is said on the police radio while the player is chased. Pure.
--   st = radio.new()
--   radio.update(st, cfg, c, now, rng)   decides what is said, a few times a second
--     cfg = settings.police; c = { chase, offence, color, body, plate, dir = {x, y}, kmh, gap = m, hits, result = 'arrest' | 'evade', cops = how many }
--   radio.next(st, cfg, now, rng) -> { file, s, group, fx } to play now, or nil; every frame, or the plate stutters
--     adds what belongs to a radio: crackle when somebody starts and stops talking, a beep after the dispatcher
--   radio.demo(st, plate, rng)           something to listen to: a call, the plate, chatter in turn
--   radio.colorName(r, g, b), radio.bodyName(jbeam, bodyStyle)
local lines = require('revoBehaviours/radioLines')
local M = {}
M.EVERY = { 7, 15 }  -- s between two messages
M.BREAK = 0.12       -- s between two sentences of one message
M.TURN = { 0.3, 0.7 } -- s until the next one talks
M.CHAT = { 25, 70 }  -- s between two chats of other crews
M.SEE = 40           -- m from which a plate can be read
M.PLATE_MAX = 10     -- letters and digits read out

function M.new() return { queue = {}, last = {}, nextAt = 0, busyTill = 0, chats = {} } end

function M.file(lang, group, n) return string.format('art/sound/revoBehaviours/radio/%s/%s_%d.ogg', lang, group, n) end

-- the names there are recordings of
function M.colorName(r, g, b)
  local hi, lo = math.max(r, g, b), math.min(r, g, b)
  local d = hi - lo
  if hi < 0.12 then return 'black' end
  if d < 0.12 * math.max(hi, 0.5) or d / hi < 0.14 then
    return hi > 0.8 and 'white' or hi > 0.5 and 'silver' or hi > 0.17 and 'grey' or 'black'
  end
  local h
  if hi == r then h = 60 * (((g - b) / d) % 6) elseif hi == g then h = 60 * ((b - r) / d + 2) else h = 60 * ((r - g) / d + 4) end
  if h < 14 or h >= 345 then return hi > 0.7 and d / hi < 0.55 and 'pink' or 'red' end
  if h < 45 then return hi < 0.6 and 'brown' or 'orange' end
  if h < 70 then return hi < 0.35 and 'brown' or 'yellow' end
  if h < 170 then return 'green' end
  if h < 255 then return 'blue' end
  return h < 295 and 'purple' or 'pink'
end

local KNOWN = { sedan = 'fullsize midsize pessima sunburst burnside miramar legran bastion etki bluebuck', coupe = 'coupe etkc barstow moonhawk bolide scintilla sbr',
  hatchback = 'covet vivace autobello', wagon = 'etk800', suv = 'roamer hopper', pickup = 'pickup', van = 'van pigeon lansdale',
  truck = 'us_semi semi md_series racetruck', bus = 'citybus' }
local STYLE = { { 'pickup', 'pickup' }, { 'suv', 'suv' }, { 'crossover', 'suv' }, { 'wagon', 'wagon' }, { 'estate', 'wagon' }, { 'hatch', 'hatchback' }, { 'coup', 'coupe' },
  { 'convertible', 'coupe' }, { 'sedan', 'sedan' }, { 'saloon', 'sedan' }, { 'bus', 'bus' }, { 'van', 'van' }, { 'truck', 'truck' } }
function M.bodyName(jbeam, style)
  if type(style) == 'string' then
    for _, s in ipairs(STYLE) do if style:lower():find(s[1], 1, true) then return s[2] end end
  end
  for body, list in pairs(KNOWN) do
    for k in list:gmatch('%S+') do if k == jbeam then return body end end
  end
  return 'car'
end

local DIRS = { 'e', 'ne', 'n', 'nw', 'w', 'sw', 's', 'se' } -- +y is north
local function heading(d) return 'dir_' .. DIRS[math.floor(math.deg(math.atan2(d.y, d.x)) / 45 + 0.5) % 8 + 1] end
local KMH = { 250, 200, 180, 150, 120, 100, 80 }
local function speed(kmh) for _, k in ipairs(KMH) do if kmh >= k - 8 then return 'kmh_' .. k end end end

local function describe(c) return 'desc_' .. (c.color or 'grey') .. '_' .. (c.body or 'car') end

local function within(r, rng) return r[1] + (r[2] - r[1]) * rng() end
local function put(st, ...) for _, g in ipairs({ ... }) do if lines[g] then st.queue[#st.queue + 1] = g end end end

-- letters and digits one by one, a short pause where the plate has one (or after three)
local function spell(st, prefix, plate)
  local n, all = 0, plate:upper():gsub('[^A-Z0-9]', '')
  for ch in all:gmatch('.') do
    n = n + 1
    if n > M.PLATE_MAX then return end
    if n > 1 and n % 3 == 1 then st.queue[#st.queue + 1] = 0.18 end
    put(st, prefix .. ch)
  end
end
local function readable(plate) return type(plate) == 'string' and plate:find('%w') ~= nil end
-- '' = the game does not know, so nothing is said; only blanks = a car without a plate
local function sayPlate(st, plate)
  if readable(plate) then put(st, 'plate_say'); spell(st, 'c_', plate); put(st, 'plate_ok')
  elseif type(plate) == 'string' and plate:find('^%s+$') then put(st, 'plate_none') end
end

local ABC = 'ABCDEFGHJKLMNOPRSTUVZ' -- on Lithuanian plates: three letters, three digits
local function chat(st, rng)
  if #st.chats == 0 then for i = 1, #lines.chats do table.insert(st.chats, math.floor(rng() * i) + 1, i) end end
  local k = table.remove(st.chats)
  for j, plate in ipairs(lines.chats[k]) do
    put(st, 'chat' .. k .. '_' .. j)
    if plate then
      local p = ''
      for _ = 1, 3 do local i = math.min(#ABC, math.floor(rng() * #ABC) + 1); p = p .. ABC:sub(i, i) end
      for _ = 1, 3 do p = p .. math.min(9, math.floor(rng() * 10)) end
      spell(st, 'k_', p)
    end
  end
end

function M.demo(st, plate, rng)
  st.demo, st.queue = (st.demo or 0) % 3 + 1, {}
  if st.demo == 1 then put(st, 'call_speed', 'desc_red_sedan', 'copy')
  elseif st.demo == 2 then sayPlate(st, readable(plate) and plate or 'ABC123')
  else chat(st, rng) end
end

function M.update(st, cfg, c, now, rng)
  local function say(...) put(st, ...) end
  local function done() st.nextAt = now + within(M.EVERY, rng) end
  if not cfg.radio then st.queue, st.on = {}, c.chase or nil; return end
  if c.chase and c.soft then -- they only want it to stop: no call to everybody
    if not st.soft then
      st.soft, st.queue, st.chatAt, st.plated = true, {}, nil, nil
      say('stop_call')
      if readable(c.plate) then spell(st, 'c_', c.plate) end
      say('stop_ok')
    end
    return
  end
  if st.soft then
    st.soft = nil
    if not c.chase then st.queue = {}; if c.result == 'arrest' then say('ticket') end return end
  end
  local sees = c.chase and not st.plated and c.plate and (c.gap or 0) <= M.SEE
  if c.chase and not st.on then
    st.on, st.hits, st.queue, st.stood, st.plated, st.chatAt = true, c.hits or 0, {}, nil, nil, nil
    say(lines['call_' .. (c.offence or '')] and 'call_' .. c.offence or 'call_other', describe(c), 'copy')
    if c.plate and (c.gap or 0) <= M.SEE then st.plated = true; sayPlate(st, c.plate) end
    done()
  elseif st.on and not c.chase then
    st.on, st.queue = nil, {}
    if c.result == 'arrest' then say('arrest') elseif c.result == 'evade' then say('evade', describe(c), 'search') end
  elseif c.chase then
    if (c.hits or 0) > st.hits then st.hits = c.hits; st.queue = {}; say('ram', rng() < 0.5 and 'reply' or nil); done()
    elseif c.kmh < 4 then
      if not st.stood then st.stood = true; say('stopped'); done() end
    elseif #st.queue == 0 and now >= st.nextAt then
      if c.kmh > 20 then st.stood = nil end
      local r = rng()
      if sees then st.plated = true; sayPlate(st, c.plate)
      elseif r < 0.45 then say(heading(c.dir), speed(c.kmh))
      elseif r < 0.65 then say(describe(c), heading(c.dir))
      elseif r < 0.8 then say('backup', 'reply')
      else say((c.gap or 0) > 120 and 'far' or (c.gap or 0) < 25 and 'close' or 'backup', rng() < 0.5 and 'reply' or nil) end
      done()
    end
  elseif cfg.chatter and (c.cops or 0) > 0 then
    st.chatAt = st.chatAt or now + within(M.CHAT, rng) / 3
    if now >= st.chatAt and #st.queue == 0 then chat(st, rng); st.chatAt = now + within(M.CHAT, rng) end
  end
end

local function effect(st, now, name, pause)
  local s = lines.fx[name]
  st.busyTill = now + s + (pause or 0)
  return { file = 'art/sound/revoBehaviours/radio/fx/' .. name .. '.ogg', s = s, group = name, fx = true }
end

function M.next(st, cfg, now, rng)
  if now < st.busyTill then return nil end
  local g = st.queue[1]
  if type(g) == 'number' then st.busyTill = now + g; table.remove(st.queue, 1); return nil end
  local who, any = g and lines[g].who, math.min(3, math.floor(rng() * 3) + 1)
  if st.who and st.who ~= who then -- the one who talked lets go of the key
    local name = (st.who == 'd' and 'beep_' or 'close_') .. any
    st.who = nil
    return effect(st, now, name, within(M.TURN, rng))
  end
  if not g then return nil end
  if not st.who then st.who, st.alert = who, g:find('^call_') ~= nil; return effect(st, now, 'open_' .. any) end
  if st.alert then st.alert = nil; return effect(st, now, 'alert_1') end
  table.remove(st.queue, 1)
  local n = math.min(#lines[g], math.floor(rng() * #lines[g]) + 1)
  if n == st.last[g] then n = n % #lines[g] + 1 end
  st.last[g] = n
  local lang = cfg.lang == 'en' and 'en' or 'lt'
  local s = lines[g][n].s[lang]
  st.busyTill = now + s + (g:find('^[ck]_') and 0 or M.BREAK)
  return { file = M.file(lang, g, n), s = s, group = g }
end

return M

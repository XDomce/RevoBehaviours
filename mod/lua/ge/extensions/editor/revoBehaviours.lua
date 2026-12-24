-- RevoBehaviours: World Editor window (Window > RevoBehaviours). Only shows and edits the settings; the
-- work is done by revoBehaviours/manager.lua.
local M = {}
local imgui = ui_imgui
local behaviour = require('revoBehaviours/behaviour')
local habits = require('revoBehaviours/habits')

local WIN = 'revoBehaviours'
local openType = nil -- personality whose traits are unfolded
local lastError = nil
local logged = {}

local function logOnce(msg)
  if logged[msg] then return end
  logged[msg] = true
  if log then log('W', 'revoBehaviours', msg) else print('[revoBehaviours] ' .. msg) end
end

local function manager()
  local m = rawget(_G, 'revoBehaviours_manager')
  if type(m) == 'table' then return m end
end

local function text(s) (imgui.TextUnformatted or imgui.Text)(tostring(s)) end
local function same() imgui.SameLine() end
local function checkbox(label, v)
  local p = imgui.BoolPtr(v and true or false)
  if imgui.Checkbox(label, p) then return p[0] and true or false end
end
local function slider(label, v, lo, hi, fmt)
  local p = imgui.FloatPtr(v)
  if imgui.SliderFloat(label, p, lo, hi, fmt) then return math.max(lo, math.min(hi, p[0])) end
end
local function colored(c, fn)
  local pushed = pcall(function() imgui.PushStyleColor2(imgui.Col_Text, imgui.ImVec4(c[1], c[2], c[3], 1)) end)
  local ok, res = pcall(fn)
  if pushed then pcall(imgui.PopStyleColor, 1) end
  if not ok then error(res, 0) end
  return res
end

local function typeRow(m, cfg, t, share, onRoad)
  local v = checkbox('##on' .. t.id, t.on)
  if v ~= nil then t.on = v; m.changed() end
  same()
  colored(t.color, function() text(string.format('%s  %.0f%%%s', t.name, share * 100, onRoad and ('  (' .. onRoad .. ' on the road)') or '')) end)
  if t.on then
    local w = slider('How common##w' .. t.id, t.weight, 0, 100, '%.0f')
    if w then t.weight = w; m.changed() end
  end
end

-- Advanced tab: everything else about one personality
local function typeDetails(m, cfg, t)
  if imgui.Button((openType == t.id and 'Close' or 'Customise') .. '##c' .. t.id) then
    openType = openType ~= t.id and t.id or nil
  end
  same()
  colored(t.color, function() text(t.name .. (t.on and '' or '  (off)')) end)
  if openType ~= t.id then return end
  text(t.hint)
  if t.habit then text('Special: ' .. habits.KINDS[t.habit]) end
  local buf = imgui.ArrayChar(48, t.name)
  if imgui.InputText('Name##' .. t.id, buf, 48) then
    local ok, name = pcall(function() return require('ffi').string(buf) end)
    if ok and name ~= '' then t.name = name; m.changed() end
  end
  local w = slider('At night (x as common)##' .. t.id, t.night, 0, 20, '%.1f')
  if w then t.night = w; m.changed() end
  w = slider('Angered by the horn (%)##' .. t.id, t.temper, 0, 100, '%.0f')
  if w then t.temper = w; m.changed() end
  local r = checkbox('Takes street races##' .. t.id, t.races)
  if r ~= nil then t.races = r; m.changed() end
  if t.races then
    same()
    r = checkbox('also when honked at##' .. t.id, t.raceOnHonk)
    if r ~= nil then t.raceOnHonk = r; m.changed() end
    same()
    r = checkbox('gets a fast car##' .. t.id, t.fastCar)
    if r ~= nil then t.fastCar = r; m.changed() end
  end
  text('1.00 = as RevoTraffic drives normally')
  for _, tr in ipairs(behaviour.TRAITS) do
    local n = slider(tr[2] .. '##' .. t.id, t.traits[tr[1]], tr[3], tr[4], tr[5])
    if n then t.traits[tr[1]] = n; m.changed() end
  end
  if imgui.Button('Reset these##' .. t.id) then behaviour.resetType(t); m.changed() end
  same()
  if imgui.Button('Copy as a new personality##' .. t.id) then openType = behaviour.addType(cfg, t.id).id; m.changed() end
  if t.own then
    same()
    if imgui.Button('Delete##' .. t.id) then behaviour.removeType(cfg, t.id); openType = nil; m.changed() end
  end
end

-- one group: on/off, a heading that unfolds, how common it is by day and at night, its personalities
local function groupRow(m, cfg, id, name, shares, census, total)
  local g, share, n, list = cfg.groups[id], 0, 0, {}
  for _, t in ipairs(cfg.types) do
    if (cfg.groups[t.group] and t.group or 'own') == id then
      list[#list + 1], share, n = t, share + (shares[t.id] or 0), n + (census[t.id] or 0)
    end
  end
  if #list == 0 then return end
  local v = checkbox('##gon' .. id, g.on)
  if v ~= nil then g.on = v; m.changed() end
  same()
  local head = imgui.CollapsingHeader1 or imgui.CollapsingHeader
  -- the part after ### is the identity: the numbers may change without folding it up
  if not head(string.format('%s: %.0f%% of cars%s###group%s', name, share * 100, total > 0 and string.format(' (%d on the road)', n) or '', id)) then return end
  if g.on then
    v = slider('Whole group (x as common)##ga' .. id, g.amount, 0, 5, '%.1f')
    if v then g.amount = v; m.changed() end
    v = slider('Whole group at night (x)##gn' .. id, g.night, 0, 10, '%.1f')
    if v then g.night = v; m.changed() end
  else text('This group is off.' .. (id == 'racing' and ' Nobody races you.' or '')) end
  if g.on and id == 'racing' then text('To race: rev or downshift beside one. He honks three times and goes.'); if m.engineText then text(m.engineText()) end end
  for _, t in ipairs(list) do typeRow(m, cfg, t, shares[t.id] or 0, total > 0 and (census[t.id] or 0) or nil) end
  imgui.Separator()
end

local function advanced(m, cfg)
  text('Change how one personality drives, or make your own. How common they are is in the Drivers tab.')
  local head = imgui.CollapsingHeader1 or imgui.CollapsingHeader
  for _, g in ipairs(behaviour.GROUPS) do
    local list = {}
    for _, t in ipairs(cfg.types) do if (cfg.groups[t.group] and t.group or 'own') == g[1] then list[#list + 1] = t end end
    if #list > 0 and head(g[2] .. '###advanced' .. g[1]) then
      for _, t in ipairs(list) do typeDetails(m, cfg, t) end
      imgui.Separator()
    end
  end
end

-- checkbox / slider for field k of table t
local function check(m, label, t, k)
  local v = checkbox(label, t[k])
  if v ~= nil then t[k] = v; m.changed() end
end
local function slide(m, label, t, k, fmt)
  local lim = behaviour.LIMITS[k]
  local v = slider(label, t[k], lim[1], lim[2], fmt)
  if v then t[k] = v; m.changed() end
end

local function street(m, cfg)
  local p = cfg.police
  text('POLICE')
  check(m, 'Chases you for red lights, races and speeding', p, 'watch')
  if p.watch then
    slide(m, 'Speeding: this much over the limit (km/h)##pol', p, 'over', '%.0f')
    text(string.format('Police cars on the road: %d%s', m.copCount or 0, m.lastOffence and ('. Last seen: ' .. m.lastOffence) or ''))
    if (m.copCount or 0) == 0 then text('None: add police cars to the traffic, nobody can see you now.') end
    if m.watchTrouble then text(m.watchTrouble) end
  end
  check(m, 'Wanted stars on the screen', p, 'stars')
  if m.policeCars and imgui.CollapsingHeader1('Which police cars drive around') then
    local list = m.policeCars()
    if #list == 0 then text('The game named no police cars.') end
    text('A police car from a mod is in this list too. New ones appear while you are not looking.')
    for _, c in ipairs(list) do
      local v = checkbox(c.name .. '##cop' .. c.key, c.on)
      if v ~= nil then m.setPoliceCar(c.key, v) end
    end
  end
  check(m, 'Police radio (listen in while they chase you)', p, 'radio')
  if p.radio then
    same()
    if imgui.Button('Test the radio') then m.testRadio() end
    text('Press it again for more: a call, your number plate, chatter.')
    check(m, 'Chatter between crews when nobody chases you', p, 'chatter')
    slide(m, 'Radio volume##pol', p, 'radioVolume', '%.1f')
  end
  check(m, 'Our sirens in every police car (Lithuanian ones from a mod keep their own)', p, 'sirens')
  if p.sirens then
    slide(m, 'Siren volume##pol', p, 'sirenVolume', '%.1f')
    text('Which ones they use (Listen plays it once):')
    for i, k in ipairs({ { 'wail', 'Wail (slow up and down)' }, { 'yelp', 'Yelp (fast)' }, { 'hilo', 'Two-tone (slow)' }, { 'phaser', 'Phaser (very fast)' },
        { 'wail_low', 'Deep wail' }, { 'hilo_fast', 'Two-tone (fast)' } }) do
      if imgui.Button('Listen##siren' .. i) then m.testSiren(i) end
      same()
      check(m, k[2], p, 'siren_' .. k[1])
    end
    if m.sirenTrouble then text('A car had to use its own siren: ' .. m.sirenTrouble) end
  end
  check(m, 'Loudspeaker', p, 'voice')
  if p.voice then
    same()
    if imgui.Button((p.lang == 'lt' and 'Language: Lithuanian' or 'Language: English') .. '##lang') then
      p.lang = p.lang == 'lt' and 'en' or 'lt'; m.changed()
    end
    same()
    if imgui.Button('Test the voice') then m.testVoice() end
    if m.soundTrouble then text('Sound problem: ' .. m.soundTrouble) end
  end
  imgui.Separator()
end

local drivers
-- one tab; EndTabItem follows every BeginTabItem that returned true, also after an error
local function tab(label, fn, ...)
  if not imgui.BeginTabItem(label, nil, 0) then return end
  local ok, err = pcall(fn, ...)
  imgui.EndTabItem()
  if not ok then error(err, 0) end
end

local function body()
  if lastError then text('Error: ' .. lastError) end
  local m = manager()
  if not m then text('RevoBehaviours is not running.')
    if imgui.Button('Start it') then extensions.load('revoBehaviours_manager') end
    return
  end
  if m.status then text(m.status) end
  local d = rawget(_G, 'revoTraffic_director')
  for _, s in ipairs({ m.slow or false, type(d) == 'table' and d.slow or false }) do
    if s then text(string.format('Slowest step so far: %s, %.0f ms', s.what, s.ms)) end
  end
  if not m.isConnected() then text('RevoTraffic is not running.') end
  local n0 = m.stockCount()
  if n0 > 0 then
    text(n0 .. ' cars are not on your RevoTraffic roads: the game drives them.')
    text('They get speed, driving style, horn and most habits, but no dumb drivers and no crash scenes.')
  end
  if not imgui.BeginTabBar('##revoBehavioursTabs', 0) then return end
  local ok, err = pcall(function()
    tab('Drivers##revoBehaviours', drivers, m, m.getConfig())
    tab('Advanced##revoBehaviours', advanced, m, m.getConfig())
  end)
  imgui.EndTabBar()
  if not ok then error(err, 0) end
end

function drivers(m, cfg)
  local v = checkbox('Personalities on', cfg.on)
  if v ~= nil then cfg.on = v; m.changed() end
  same()
  v = checkbox('Show names above cars', cfg.showNames)
  if v ~= nil then cfg.showNames = v; m.changed() end

  text('Ready-made mix:')
  for _, mix in ipairs(behaviour.MIXES) do
    same()
    if imgui.Button(mix[1] .. '##mix') then behaviour.applyMix(cfg, mix[1]); m.changed() end
  end
  imgui.Separator()

  text('PERSONALITIES' .. (m.isNight() and '  (night)' or ''))
  local shares, census, total, dumb = behaviour.shares(cfg, m.isNight()), m.census()
  for _, g in ipairs(behaviour.GROUPS) do groupRow(m, cfg, g[1], g[2], shares, census, total) end
  imgui.Separator()

  text('EVERYBODY  (50 = as their personality says)')
  local n = slider('Squeezing in##merge', cfg.merge, 0, 100, '%.0f')
  if n then cfg.merge = n; m.changed() end
  n = slider('Changing lanes##lanes', cfg.lanes, 0, 100, '%.0f')
  if n then cfg.lanes = n; m.changed() end
  n = slider('Overtaking##pass', cfg.overtake, 0, 100, '%.0f')
  if n then cfg.overtake = n; m.changed() end
  imgui.Separator()

  street(m, cfg)

  text('DUMB DRIVERS')
  v = checkbox('Dumb drivers on the road', cfg.dumb.on)
  if v ~= nil then cfg.dumb.on = v; m.changed() end
  if cfg.dumb.on then
    n = slider('How many (% of cars)##dumb', cfg.dumb.share, 0, 100, '%.0f')
    if n then cfg.dumb.share = n; m.changed() end
    n = slider('How often they get it wrong (%)##dumb', cfg.dumb.chance, 0, 100, '%.0f')
    if n then cfg.dumb.chance = n; m.changed() end
    for _, k in ipairs(behaviour.MISTAKES) do
      v = checkbox(k[2] .. '##dumb', cfg.dumb.kinds[k[1]])
      if v ~= nil then cfg.dumb.kinds[k[1]] = v; m.changed() end
    end
    text(string.format('On the road now: %d of %d cars. Mistakes so far: %d', dumb, total, m.mistakeCount()))
  end
  imgui.Separator()
  if imgui.Button('Reset everything') then openType = nil; m.resetAll() end
end

function M.onEditorInitialized()
  local ok, err = pcall(function()
    editor.registerWindow(WIN, imgui.ImVec2(440, 620))
    editor.addWindowMenuItem('RevoBehaviours', function() editor.showWindow(WIN) end)
    if not manager() then extensions.load('revoBehaviours_manager') end
  end)
  if not ok then logOnce('window: ' .. tostring(err)) end
end

function M.onEditorGui()
  local okB, open = pcall(editor.beginWindow, WIN, 'RevoBehaviours')
  if not okB then logOnce('editor.beginWindow: ' .. tostring(open)); return end
  if open then
    local ok, err = pcall(body)
    lastError = not ok and tostring(err) or nil
    if not ok then logOnce(tostring(err)) end
  end
  pcall(editor.endWindow)
end

return M

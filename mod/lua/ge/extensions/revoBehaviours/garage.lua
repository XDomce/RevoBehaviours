-- RevoBehaviours: fast cars for racers, chosen from the game's own list. Pure.
--   garage.fast(configs, models) -> { { model, config, name, s }, ... }, quickest first
--   garage.police(configs, models, own) -> { { key = 'model/config', model, config, name, on } }: every police car of the game and of mods;
--     home = a Lithuanian one of a mod: it keeps its own siren;
--     on = used: own[key], else Lithuanian ones, else European ones that are not painted for Italy or America
--     configs = core_vehicles.getConfigList().configs, models = core_vehicles.getModelList().models
local M = {}
M.QUICK, M.TOO_QUICK = 5.5, 2.3 -- s from 0 to 100 km/h: at least this quick, but no dragster
M.KG_PER_HP = 5.5               -- when the list has no 0-100 time
M.NOT = { police = true, service = true, drag = true, derby = true, ['off-road'] = true, offroad = true, rally = true, race = true,
  loaner = true, prop = true, trailer = true }

local function secondsOf(c)
  local s = tonumber(c['0-100 km/h'])
  if s then return s end
  s = tonumber(c['0-60 mph'])
  if s then return s * 1.04 end
  local hp, kg = tonumber(c.Power), tonumber(c.Weight)
  if hp and kg and hp > 0 then return kg / hp * M.QUICK / M.KG_PER_HP end
end

function M.fast(configs, models)
  local all, official = {}, {}
  for _, c in pairs(type(configs) == 'table' and configs or {}) do
    if type(c) == 'table' and c.model_key and c.key then
      local m = type(models) == 'table' and models[c.model_key] or {}
      local s = secondsOf(c)
      local kind = tostring(c['Config Type'] or ''):lower()
      if (m.Type == nil or m.Type == 'Car') and not M.NOT[kind] and s and s <= M.QUICK and s >= M.TOO_QUICK then
        local e = { model = c.model_key, config = 'vehicles/' .. c.model_key .. '/' .. c.key .. '.pc', name = tostring(c.Name or c.key), s = s }
        all[#all + 1] = e
        if tostring(c.Source or ''):find('Official') then official[#official + 1] = e end
      end
    end
  end
  local out = #official >= 5 and official or all -- the game's own cars when there are enough
  table.sort(out, function(a, b) if a.s ~= b.s then return a.s < b.s end return a.config < b.config end)
  return out
end

M.EUROPE = { germany = true, france = true, sweden = true, ['czech republic'] = true, czechia = true, lithuania = true, latvia = true, poland = true }
local HOME = { 'policij', 'lietuv', 'lithuan' }
local ABROAD = { 'polizia', 'carabin', 'guardia', 'ital', 'sheriff', 'highway', 'trooper', 'county', 'gendarm', 'belasco', 'firwood', 'interceptor', 'usa', 'taxi' }
local function has(s, words) for _, w in ipairs(words) do if s:find(w, 1, true) then return true end end return false end
function M.police(configs, models, own)
  local out, home = {}, false
  for _, c in pairs(type(configs) == 'table' and configs or {}) do
    if type(c) == 'table' and c.model_key and c.key and tostring(c['Config Type'] or ''):lower() == 'police' then
      local m = type(models) == 'table' and models[c.model_key] or {}
      m = m.model or m
      if m.Type == nil or m.Type == 'Car' or m.Type == 'Truck' then
        local s = (c.key .. ' ' .. tostring(c.Name or '') .. ' ' .. tostring(c.Description or '') .. ' ' .. tostring(c.Region or '')):lower()
        local e = { key = c.model_key .. '/' .. c.key, model = c.model_key, config = 'vehicles/' .. c.model_key .. '/' .. c.key .. '.pc',
          name = (m.Brand and m.Brand .. ' ' or '') .. tostring(m.Name or c.model_key) .. ' ' .. tostring(c.Name or c.key), home = has(s .. ' ' .. tostring(m.Name or ''):lower(), HOME) }
        home = home or e.home
        e.euro = m.Type ~= 'Truck' and not has(s, ABROAD) and (has(s, { 'polizei' }) or M.EUROPE[tostring(m.Country or ''):lower()] or false)
        out[#out + 1] = e
      end
    end
  end
  for _, e in ipairs(out) do
    local mine = own and own[e.key]
    if mine ~= nil then e.on = mine elseif home then e.on = e.home else e.on = e.euro end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

return M

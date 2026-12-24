-- RevoBehaviours: drivers make way for a car that comes up behind them with its siren on: to the edge of the lane and
-- slower, until it is past. Pure.
--   w = makeway.new()
--   makeway.update(w, { sirens, cars, now }) ; sirens, cars = { { id, pos, dir, speed }, ... }
--   makeway.directive(w, id) -> { aside = true, cap = km/h } or nil
local relative = require('revoBehaviours/reactions').relative
local M = {}
M.HEARD, M.HEARD_S = 40, 2.5   -- m behind them, + s of the siren car's speed
M.WIDE = 7                     -- m to the side: the lanes beside it too
M.NOTICE = { 0.4, 1.8 }        -- s until a driver notices
M.STAY_S = 2.5                 -- s they stay aside after it has passed
M.SLOWER, M.LEAST = 0.55, 20   -- x own speed, km/h at least

function M.new() return { cars = {} } end

local function noticeS(id) local u = ((tonumber(id) or 1) * 7919 % 101) / 100; return M.NOTICE[1] + (M.NOTICE[2] - M.NOTICE[1]) * u end

function M.update(w, inp)
  local now, seen = inp.now, {}
  for _, c in ipairs(inp.cars) do
    local near = false
    for _, s in ipairs(inp.sirens) do
      if s.id == c.id then near = false; break end
      local long, lat, same = relative(s, c)
      if same and long > -4 and long < M.HEARD + M.HEARD_S * s.speed and math.abs(lat) < M.WIDE and s.speed > c.speed - 3 then near = true end
    end
    local x = w.cars[c.id]
    if near then
      if not x then x = { from = now + noticeS(c.id) }; w.cars[c.id] = x end
      x.at = now
      if now >= x.from and not x.dir then x.dir = { aside = true, cap = math.max(M.LEAST, c.speed * 3.6 * M.SLOWER) } end
    end
    seen[c.id] = true
  end
  for id, x in pairs(w.cars) do if not seen[id] or now - x.at > M.STAY_S then w.cars[id] = nil end end
end

function M.directive(w, id) local x = w.cars[id]; return x and x.dir or nil end

return M

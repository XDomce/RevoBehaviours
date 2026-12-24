-- RevoBehaviours: what the player does with horn, high beams and engine. Pure.
--   d = signals.new();  signals.feed(d, sample, now) -> list of 'honk' | 'flash' | 'rev' | 'downshift'
--   sample = { horn, beam (booleans), rpm, maxRpm, gear (number), speed (m/s) }
local M = {}
M.STANDING = 2.0      -- m/s
-- a rev: the engine speeds up and the car does not. Shares of the highest rpm
M.REV_S = 1.2         -- s it may take to come up
M.REV = { rise = 0.18, from = 0.3, sure = 0.5 } -- standing: this much up, to at least this; from `sure` on at once
M.ROLL = { rise = 0.2, from = 0.4, ratio = 1.3 } -- rolling: the revs also grow this much more than the speed
M.REV_FALL = 0.1      -- falls this much: the next one can come
M.HOLD_S, M.HOLD_V = 0.25, 0.25 -- a small rev counts after this long if the car gained less than this (m/s): else it pulls away
M.SHIFT_RPM = 0.3     -- revs a downshift must reach ...
M.SHIFT_S = 1.5       -- s ... within this
M.FLASH_MAX = 1.2     -- s: high beams on for longer are just high beams

function M.new() return {} end

local function rev(d, r, v, now)
  if d.peak then -- counted already: wait until it falls
    d.peak = math.max(d.peak, r)
    if r > d.peak - M.REV_FALL then return false end
    d.peak, d.past = nil, nil
  end
  local past, low = d.past or {}, nil
  d.past = past
  while past[1] and now - past[1].at > M.REV_S do table.remove(past, 1) end
  for _, q in ipairs(past) do if not low or q.r <= low.r then low = q end end
  past[#past + 1] = { at = now, r = r, v = v }
  local yes = false
  if v >= M.STANDING then
    d.small = nil
    yes = low and r >= M.ROLL.from and r - low.r >= M.ROLL.rise
      and r >= math.max(low.r, 0.05) * M.ROLL.ratio * math.max(1, v / math.max(low.v, 0.5))
  elseif d.small then
    if v - d.small.v > M.HOLD_V then d.small = nil
    else yes = now - d.small.at >= M.HOLD_S or r >= M.REV.sure or r < d.small.r - M.REV_FALL end
  elseif low and r >= M.REV.from and r - low.r >= M.REV.rise then
    if r >= M.REV.sure then yes = true else d.small = { at = now, r = r, v = v } end
  end
  if yes then -- the top of this rev, which may be over already
    local since = (d.small or low).at
    d.peak, d.small = r, nil
    for _, q in ipairs(past) do if q.at >= since then d.peak = math.max(d.peak, q.r) end end
    if r <= d.peak - M.REV_FALL then d.peak, d.past = nil, { { at = now, r = r, v = v } } end
  end
  return yes and true or false
end

function M.feed(d, s, now)
  local out = {}
  local horn, beam = s.horn and true or false, s.beam and true or false
  if horn and d.horn == false then out[#out + 1] = 'honk' end
  d.horn = horn
  -- a flash counts when the beam goes off again
  if beam and d.beam == false then d.beamAt = now end
  if not beam and d.beam and d.beamAt then
    if now - d.beamAt <= M.FLASH_MAX then out[#out + 1] = 'flash' end
    d.beamAt = nil
  end
  d.beam = beam
  local r = (s.rpm or 0) / math.max(1000, s.maxRpm or 7000)
  local g = tonumber(s.gear) or 0
  if g >= 1 then -- compared with the last forward gear: a manual gearbox passes through neutral on the way
    if d.gear and g < d.gear and (s.speed or 0) >= M.STANDING then d.shiftAt, d.shiftedAt = now, now elseif d.gear and g > d.gear then d.shiftAt = nil end
    d.gear = g
  elseif g < 0 then d.gear = nil end
  if d.shiftAt then
    if now - d.shiftAt > M.SHIFT_S then d.shiftAt = nil
    elseif r >= M.SHIFT_RPM then d.shiftAt = nil; out[#out + 1] = 'downshift' end
  end
  -- the revs of a downshift are the downshift
  if rev(d, r, s.speed or 0, now) and not (d.shiftedAt and now - d.shiftedAt <= M.SHIFT_S) then out[#out + 1] = 'rev' end
  return out
end

return M

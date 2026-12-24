-- RevoBehaviours: how badly the police wants the player, 0 to 5 stars. Pure.
--   st = wanted.new() -> st.stars, st.soft (one star: they only ask you to pull over: lights, no siren, no chase)
--   wanted.update(st, inp, now) -> event: 'pull' (they ask you to stop), 'run' (now it is a chase), 'more' (another star) or nil
--     inp = { chased, result = 'arrest' | 'evade' | nil, kmh, limit = km/h | false, gap = m to the nearest police car, hits = police cars rammed }
--   Looking for a place to stop is fine for WAIT_S. Speed, ramming them or leaving them behind is running.
local M = {}
M.OVER, M.LEAST = 40, 80        -- km/h over the limit, and at least this fast, is running ...
M.OVER_S = 2                    -- s of it
M.GRACE_S, M.FASTER = 6, 25     -- s to brake after they ask; unless you speed up by so many km/h
M.LOSE, M.LOSE_OVER, M.LOSE_S = 120, 20, 4 -- m between you, km/h over the limit, s
M.WAIT_S = 180                  -- s they follow you before they have had enough
M.TIMES = { 45, 120, 240 }      -- s of chase for 3, 4, 5 stars
M.HITS = { 2, 4, 7 }            -- or rammed police cars
M.KNOWN_S = 60                  -- s they still know your car after you got away

function M.new() return { stars = 0, soft = false } end
function M.known(st, now) return st.stars == 0 and st.lost ~= nil and now < st.lostTill end

local function chase(st, now) st.soft, st.since = false, now end

function M.update(st, inp, now)
  local dt = now - (st.at or now)
  st.at = now
  if not inp.chased then
    if st.stars > 0 then
      if not st.soft and inp.result ~= 'arrest' then st.lost, st.lostTill = st.stars, now + M.KNOWN_S else st.lost = nil end
      st.stars, st.soft = 0, false
    elseif inp.result == 'arrest' then st.lost = nil end
    return nil
  end
  if st.stars == 0 then
    st.from, st.kmh0, st.hits0, st.fast, st.away = now, inp.kmh, inp.hits, 0, 0
    if M.known(st, now) then st.stars = math.max(2, st.lost); st.base = st.stars; chase(st, now); return 'run' end
    st.lost, st.base = nil, 2
    if inp.hits > 0 then st.stars = 2; chase(st, now); return 'run' end
    st.stars, st.soft = 1, true
    return 'pull'
  end
  local limit = inp.limit or 50
  if st.soft then
    local over = inp.kmh > math.max(M.LEAST, limit + M.OVER) and (now - st.from > M.GRACE_S or inp.kmh > st.kmh0 + M.FASTER)
    st.fast = over and st.fast + dt or 0
    st.away = inp.gap > M.LOSE and inp.kmh > limit + M.LOSE_OVER and st.away + dt or 0
    if st.fast >= M.OVER_S or st.away >= M.LOSE_S or inp.hits > st.hits0 or now - st.from > M.WAIT_S then
      st.stars = 2
      chase(st, now)
      return 'run'
    end
    return nil
  end
  local stars = st.base
  for i = 1, 3 do if now - st.since >= M.TIMES[i] or inp.hits - st.hits0 >= M.HITS[i] then stars = math.max(stars, i + 2) end end
  if stars > st.stars then st.stars = stars; return 'more' end
end

local TEXT = { lt = { soft = 'Sustokite saugioje vietoje', chase = 'Policija jus vejasi', known = 'Policija jūsų ieško' },
  en = { soft = 'Pull over somewhere safe', chase = 'The police is after you', known = 'The police is looking for you' } }
function M.text(st, lang, now)
  local t = TEXT[lang] or TEXT.lt
  local n = st.stars
  local what = n > 0 and (st.soft and t.soft or t.chase) or nil
  if n == 0 and M.known(st, now) then n, what = st.lost, t.known end
  if not what then return nil end
  return ('★'):rep(n) .. ('☆'):rep(5 - n) .. '  ' .. what
end

return M

-- RevoBehaviours: the commands sent to vehicles, as strings of vehicle Lua. Pure.
-- Every command runs in a pcall inside the vehicle; a failure comes back to
-- revoBehaviours_manager.onVehicleError(what, message).
local M = {}

local function report(what)
  return 'obj:queueGameEngineLua("if revoBehaviours_manager then revoBehaviours_manager.onVehicleError(\'' .. what
    .. "', \" .. string.format(\"%q\", tostring(err)) .. \", \" .. tostring(obj:getID()) .. \") end\")"
end
local function guarded(what, body)
  return 'local ok, err = pcall(function() ' .. body .. ' end) if not ok then ' .. report(what) .. ' end'
end
M.guarded = guarded

-- horn, high beams and engine of the player's car -> manager.onPlayer(id, horn, beam, rpm, maxRpm, gear)
function M.ask(id)
  return guarded('ask', 'local e = electrics.values local function n(x) return x == true and 1 or tonumber(x) or 0 end '
    .. 'obj:queueGameEngineLua(string.format("if revoBehaviours_manager then revoBehaviours_manager.onPlayer(' .. id
    .. ',%.2f,%.2f,%.0f,%.0f,%.0f,%.0f) end", n(e.horn), n(e.highbeam), n(e.rpm), n(e.maxrpm), n(e.gearIndex), n(e.lightbar)))')
end

function M.horn(on) return guarded('horn', 'electrics.horn(' .. tostring(on) .. ')') end

-- the engine revs while the game holds the car (setFreeze, as at the start of a scenario). Without that no rev: the
-- forced pedal works in any gear, and a car that waits on its brake may be in reverse.
-- revOff ends a rev, handsOff lets the car go again; both follow every rev
function M.revOn()
  return guarded('rev', "if not (controller and controller.setFreeze) then return end controller.setFreeze(1) input.event('parkingbrake', 1, 1) electrics.values.brakeOverride = 1 electrics.values.throttleOverride = 0.75")
end
function M.revOff() return guarded('rev', 'electrics.values.throttleOverride = 0') end
function M.handsOff()
  return guarded('rev', "electrics.values.throttleOverride = nil electrics.values.brakeOverride = nil input.event('parkingbrake', 0, 1) "
    .. 'if controller and controller.setFreeze then controller.setFreeze(0) end')
end

-- one or two gears down and a stab at the throttle, if there is a lower gear that does not over-rev the engine
function M.downshift()
  return guarded('downshift', 'local e = electrics.values if (tonumber(e.brake) or 0) > 0.2 then return end '
    .. 'for _, d in pairs(powertrain.getDevices()) do if d.setGearIndex and d.gearRatios and type(d.gearIndex) == "number" and d.gearIndex >= 2 then '
    .. 'local g, r, max, to = d.gearIndex, d.gearRatios, (tonumber(e.maxrpm) or 0) > 1000 and e.maxrpm or 7000, nil '
    .. 'for k = g - 1, math.max(1, g - 2), -1 do if r[k] and r[g] and r[g] ~= 0 and (e.rpm or 0) * r[k] / r[g] <= max * 0.9 then to = k end end '
    .. 'if to then d:setGearIndex(to) e.throttleOverride = 0.6 e.revoBlip = 1 end return end end')
end
function M.blipEnd()
  return guarded('downshift', 'local e = electrics.values if e.revoBlip then e.revoBlip = nil if e.throttleOverride == 0.6 then e.throttleOverride = nil end end')
end
-- high beams on, and back to the lights it had
function M.beams(on)
  return guarded('beams', on and 'local e = electrics.values e.revoLights = e.revoLights or e.lights_state or 0 electrics.setLightsState(2)'
    or 'local e = electrics.values if e.revoLights then electrics.setLightsState(e.revoLights) e.revoLights = nil end')
end

-- After a crash: AI off, no throttle, engine off, hazard lights on (ignition 1 = only the electrics). Sent again and again.
-- With the automatic ("arcade") gearbox a held brake turns into reverse gas: so realistic mode and neutral first, and only
-- then the brake. It brakes moderately while it slides and pulls the handbrake only once it stands: at speed that spins it.
function M.crashed()
  return guarded('crash', "if playerInfo and playerInfo.anyPlayerSeated then return end if ai.mode ~= 'disabled' then ai.setMode('disabled') end "
    .. "input.event('throttle', 0, 1) electrics.values.throttleOverride = 0 "
    .. 'local m, safe = controller and controller.mainController, false '
    .. "if m and m.setGearboxMode then if not rawget(_G, 'revoGearbox') then rawset(_G, 'revoGearbox', m.gearboxBehavior or 'arcade') end "
    .. "if m.gearboxBehavior ~= 'realistic' then m.setGearboxMode('realistic') end "
    .. 'if m.shiftToGearIndex then pcall(m.shiftToGearIndex, 0) end safe = true end '
    .. 'if electrics.setIgnitionLevel then electrics.setIgnitionLevel(1) '
    .. "else for _, d in pairs(powertrain.getDevicesByCategory('engine') or {}) do if d.setIgnition then d:setIgnition(0) end end end "
    .. 'local still = obj:getVelocity():length() < 0.7 '
    .. 'electrics.values.brakeOverride = safe and (still and 1 or 0.4) or nil '
    .. "input.event('parkingbrake', still and 1 or 0, 1) "
    .. 'if electrics.set_warn_signal then electrics.set_warn_signal(1) end')
end
-- drives again: the engine starts (ignition 3 = starter, goes back to 2 by itself)
function M.wake()
  return guarded('wake', "electrics.values.throttleOverride = nil electrics.values.brakeOverride = nil input.event('parkingbrake', 0, 1) "
    .. "local m, g = controller and controller.mainController, rawget(_G, 'revoGearbox') "
    .. "if g and m and m.setGearboxMode then m.setGearboxMode(g) rawset(_G, 'revoGearbox', nil) end "
    .. 'if electrics.setIgnitionLevel then electrics.setIgnitionLevel(3) '
    .. "else for _, d in pairs(powertrain.getDevicesByCategory('engine') or {}) do if d.setIgnition then d:setIgnition(1) end end end "
    .. 'if electrics.set_warn_signal then electrics.set_warn_signal(0) end')
end
-- a drifter's handbrake, and the turn signals of a driver who is lost (dir -1 left, 1 right, 0 off)
function M.handbrake(on) return guarded('handbrake', string.format("input.event('parkingbrake', %d, 1)", on and 1 or 0)) end
function M.signal(dir)
  return guarded('signal', 'local t = tonumber(electrics.values.turnsignal) or 0 '
    .. (dir < 0 and 'if t >= 0 then electrics.toggle_left_signal() end' or dir > 0 and 'if t <= 0 then electrics.toggle_right_signal() end'
      or 'if t < 0 then electrics.toggle_left_signal() elseif t > 0 then electrics.toggle_right_signal() end'))
end
-- hit and run: the game's own AI flees from the car it hit; it can find its way out backwards too
function M.flee(from)
  return guarded('flee', string.format("ai.setTargetObjectID(%d) ai.setAggression(0.9) ai.setMode('flee')", from))
end
-- the game's own traffic (see stock.lua); s = nil: as the game had it. Only while it is ordinary traffic
function M.stock(s, base)
  local x = s or { aggression = base, wait = 2 }
  return guarded('traffic', "if ai.mode == 'traffic' then " .. (x.speed and string.format("ai.setSpeedMode('limit') ai.setSpeed(%.1f) ", x.speed) or "ai.setSpeedMode('legal') ")
    .. string.format('if math.abs((tonumber(ai.extAggression) or -1) - %.2f) > 0.005 then ai.setAggression(%.2f) end ai.setParameters({trafficWaitTime=%.1f}) end', x.aggression, x.aggression, x.wait))
end
-- 0 = off, 1 = lights, 2 = lights and siren
function M.lightbar(n) return guarded('lightbar', string.format('electrics.set_lightbar_signal(%d)', n)) end

-- engine torque x power. d.revoPower remembers our own factor; damage scales the same field, so the factor is
-- divided out again. A repaired car starts at exactly 1.
local function power(x)
  return string.format("for _, d in pairs(powertrain.getDevicesByCategory('engine') or {}) do if d.outputTorqueState then "
    .. 'if d.outputTorqueState == 1 then d.revoPower = nil end '
    .. 'd.outputTorqueState = d.outputTorqueState / (d.revoPower or 1) * %.3f d.revoPower = %.3f end end ', x, x)
end
function M.boost(x) return guarded('race', power(x)) end
-- mode: only between chase, follow and a stop of ours, never when the game wants something else (stop, dodge ...)
function M.buff(t, x, mode)
  -- once a car in 'stop' stands, the game turns its AI off: 'disabled'
  local ours = "(ai.mode == 'stop' or ai.mode == 'disabled') and rawget(_G, 'revoParked')"
  local m = mode == 'stop' and "if ai.mode == 'chase' or ai.mode == 'follow' then ai.setMode('stop') rawset(_G, 'revoParked', true) end "
    or mode and string.format("if (ai.mode == 'chase' or ai.mode == 'follow' or %s) and ai.mode ~= %q then ai.setMode(%q) end rawset(_G, 'revoParked', nil) ", ours, mode, mode) or ''
  return guarded('police', m .. string.format("ai.setAggressionMode('off') ai.setAggression(%.3f) ai.setSpeedMode('off') ai.driveInLane('on') "
    .. "ai.setAvoidCars('on') ai.setParameters({staticFrictionCoefMult=%.3f,targetSpeedSmootherRate=%.1f,throttleKp=%.2f,awarenessForceCoef=%.2f}) ",
    t.aggression, t.grip, t.rate, t.throttle, t.aware) .. power(x))
end
function M.unpark()
  return guarded('police', "if rawget(_G, 'revoParked') then rawset(_G, 'revoParked', nil) if ai.mode == 'stop' or ai.mode == 'disabled' then ai.setMode('chase') ai.driveInLane('on') end end")
end
-- a chasing car that stands for no reason: everything of ours off, and a new start
function M.restart(target)
  return guarded('police', "rawset(_G, 'revoParked', nil) electrics.values.brakeOverride = nil electrics.values.throttleOverride = nil "
    .. string.format("input.event('parkingbrake', 0, 1) ai.setTargetObjectID(%d) ai.setMode('chase') ai.driveInLane('on')", target))
end
-- mode, aggression and speed are put back by the game itself when it ends the chase
function M.unbuff()
  return guarded('police', 'ai.setParameters({staticFrictionCoefMult=0.95,targetSpeedSmootherRate=10,throttleKp=0.5,awarenessForceCoef=0.25}) ' .. power(1))
end
-- the police brake that keeps it from hitting somebody, 0..1; 0 = lets go
function M.brake(x)
  if x <= 0 then return guarded('police', 'electrics.values.brakeOverride = nil electrics.values.throttleOverride = nil') end
  return guarded('police', string.format('electrics.values.brakeOverride = %.1f electrics.values.throttleOverride = 0', x))
end

-- plays the file at the car, so it moves with it and fades with the distance
function M.speak(file, volume)
  return guarded('voice', string.format('local all = rawget(_G, "revoVoices") if not all then all = {} rawset(_G, "revoVoices", all) end '
    .. 'local s = all[%q] if not s then local r = v and v.data and v.data.refNodes and v.data.refNodes[0] '
    .. 's = obj:createSFXSource(%q, "AudioDefault3D", "revoVoice", r and r.ref or 0) all[%q] = s end '
    .. 'if not s then error("no sound source") end pcall(function() obj:setVolume(s, %.2f) end) obj:playSFX(s)', file, file, file, volume))
end

M.SIRENS = { 'wail', 'yelp', 'hilo', 'phaser', 'wail_low', 'hilo_fast' }
-- Our sirens in place of the car's own. The game asks for a siren with electrics.set_lightbar_signal(2), at moments we do
-- not see from outside; so that function itself is replaced in the car: 2 = lights (1) and one of ours. A source that was
-- stopped once cannot be stopped again (a known fault of the game), so every change makes a new one. If that fails, the
-- car gets its own function back (R.off) and tells us.
local TAME = 'local R = rawget(_G, "revoSiren") if not R then R = {} rawset(_G, "revoSiren", R) end '
  .. 'if not R.set then R.set = electrics.set_lightbar_signal '
  .. 'function R.stop() if R.s then local s = R.s R.s, R.n = nil, nil pcall(function() obj:setVolume(s, 0) end) obj:stopSFX(s) end end '
  .. 'function R.play(file) if R.n ~= file then local r = v and v.data and v.data.refNodes and v.data.refNodes[0] '
  .. 'local s = obj:createSFXSource(file, "AudioDefaultLoop3D", "revoSiren", r and r.ref or 0) '
  .. 'if not s then R.off() error("no sound source") end R.stop() R.s, R.n = s, file obj:playSFX(s) end '
  .. 'pcall(function() obj:setVolume(R.s, R.volume or 1) end) end '
  .. 'function R.off() local on = R.s or R.game or R.ours R.stop() electrics.set_lightbar_signal = R.set R.set, R.game, R.ours = nil, nil, nil '
  .. 'if on then electrics.set_lightbar_signal(2) end end '
  .. 'electrics.set_lightbar_signal = function(n) if not R.set then return electrics.set_lightbar_signal(n) end '
  .. 'if n == 2 then R.game = true R.set(1) if not R.s and not R.hush then local ok, err = pcall(R.play, R.file) if not ok then ' .. report('siren') .. ' end end '
  .. 'else R.game = nil R.set(n) if not R.ours then R.stop() end end end end '
local function sirenFile(n) return 'art/sound/revoBehaviours/siren/' .. M.SIRENS[n] .. '.ogg' end
M.sirenFile = sirenFile
-- from now on this car has no siren but ours; n = the one it uses when the game asks
function M.tame(n, volume)
  return guarded('siren', TAME .. string.format('R.file, R.volume = R.file or %q, %.2f if electrics.values.lightbar == 2 then electrics.set_lightbar_signal(2) end',
    sirenFile(n), volume))
end
-- siren n now, whatever the game asks for
function M.siren(n, volume)
  return guarded('siren', TAME .. string.format('R.hush = nil R.file, R.volume, R.ours = %q, %.2f, true R.play(R.file) if electrics.values.lightbar ~= 1 then R.set(1) end', sirenFile(n), volume))
end
-- lights only, also when the game asks for the siren: they just want somebody to pull over
function M.hush()
  return guarded('siren', TAME .. 'R.hush, R.ours = true, nil R.stop() if electrics.values.lightbar ~= 1 then R.set(1) end')
end
function M.unhush() return guarded('siren', 'local R = rawget(_G, "revoSiren") if R then R.hush = nil end') end
function M.sirenOff()
  return guarded('siren', 'local R = rawget(_G, "revoSiren") if R and R.set then R.ours, R.game = nil, nil R.stop() end')
end
-- a car that keeps its own siren: on in the chase, only the lights after it
function M.ownSiren(on)
  return guarded('siren', on and 'local R = rawget(_G, "revoSiren") if R and R.set then R.off() end if electrics.values.lightbar ~= 2 then electrics.set_lightbar_signal(2) end'
    or 'if electrics.values.lightbar == 2 then electrics.set_lightbar_signal(1) end')
end
-- the car's own siren again
function M.untame() return guarded('siren', 'local R = rawget(_G, "revoSiren") if R and R.set then R.off() end') end

return M

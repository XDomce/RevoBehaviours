-- The game runs this when RevoBehaviours is installed in the mods folder. It connects to RevoTraffic when that is running.
if not rawget(_G, 'revoBehaviours_manager') then
  setExtensionUnloadMode('revoBehaviours_manager', 'manual')
  extensions.load('revoBehaviours_manager')
end

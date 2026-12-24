# RevoBehaviours
Give your AI traffic personalities, races and smarter police.

> [!WARNING]
> **WORK IN PROGRESS**
>
> This is not finished and not perfect. Expect bugs, odd AI behaviour and changes between versions.

## What is it for?

Making traffic feel like people. Normally every AI car drives the same. With this, one driver is calm, the next one is late for work, another tailgates you, and someone at the red light wants to race.

It is an add-on for [RevoTraffic](https://github.com/XDomce/RevoTraffic) and works best on roads made with it. On normal maps the game's own traffic gets personalities too, but with fewer features.

## What it can do

- More than 30 driver personalities: learner, grandpa, taxi driver, courier, road rager, brake checker, phone caller, drifter and more
- Choose how common each group is, by day and by night, or make your own personality
- Ready-made mixes: Quiet town, Everyday, Rush hour, Chaos
- Optional "dumb drivers" who run red lights, don't yield or fall asleep at a green light
- Drivers react to your horn and high beams
- Street races: downshift, rev, honk or flash at a racer to challenge them
- Crashes: drivers stop, put their hazards on and wait for the police
- Police with 1 to 5 wanted stars, a loudspeaker, radio chatter and several sirens, with voices in English and Lithuanian, though I intend voicing the Lithuanian police myself in the future.
- Police stop you for speeding, racing and running red lights (red lights only on RevoTraffic roads)
- Cars move aside for sirens

## Made with AI

I want to be open about this: the code was made with an AI assistant (Claude). The police voices are computer generated (Supertonic 3, OpenRAIL-M licence) and the sirens are synthesised, not recordings. The ideas, the design decisions and the in-game testing are mine. It also went through many automated tests and simulated traffic. That does not make it bug free, which is why I need your reports.

## Install

Made for BeamNG.drive 0.41. For all features, install the newest [RevoTraffic](https://github.com/XDomce/RevoTraffic) first.

All folders below are in your BeamNG user folder: `C:\Users\<name>\AppData\Local\BeamNG\BeamNG.drive\current\`

1. Unzip `RevoBehaviours.zip`.
2. Copy:
   - the `revoBehaviours` folder from the zip's `lua\ge\extensions` into `current\lua\ge\extensions`
   - the file `revoBehaviours.lua` from the zip's `lua\ge\extensions\editor` into `current\lua\ge\extensions\editor`
   - the `art` folder into `current`

   **Be careful to not overwrite existing BeamNG game folders!** If Windows asks, merge the folders.
3. Restart the game, or reload Lua by pressing **Ctrl+L**.
4. Load a level and spawn traffic. For the police features, include police cars.
5. On RevoTraffic roads it starts together with RevoTraffic's traffic control. On other maps, run this once per session in the console (`~`), set to **GE - Lua**:

   ```lua
   extensions.load('revoBehaviours_manager')
   ```
6. For the settings, press **F11**, then **Window > RevoBehaviours**.

To remove it, delete `lua\ge\extensions\revoBehaviours`, `lua\ge\extensions\editor\revoBehaviours.lua` and `art\sound\revoBehaviours` from that same folder.

**Download:** [Releases](../../releases)

Every personality and setting is explained in the [manual](docs/manual.md).

## Known limits

- Without RevoTraffic roads some things are missing: dumb drivers, crash scenes, moving over for high beams and a few habits
- AI cars can still get stuck, touch each other or do something silly
- The game can freeze for a moment when racers or police cars are loaded
- May conflict with other mods that change traffic or police AI
- Not tested in multiplayer

## Found a bug?

Reply with your map, whether you use RevoTraffic, what happened, a screenshot or video, and any console lines that start with `revoBehaviours` or `revoTraffic`.

## Support

The mod is free. If you like it and want to help, you can donate here: https://ko-fi.com/xdomce

Donating is optional and unlocks nothing extra.

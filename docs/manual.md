# RevoBehaviours manual
Install: see the [README](../README.md). All features need the newest RevoTraffic; RevoTraffic works the same without this add-on.

- **Open:** World Editor (**F11**), then **Window → RevoBehaviours**. It starts together with RevoTraffic, also without the editor.
- **Personalities**, in groups that unfold. Each group has an on/off box, how common it is, and how much more common at night (21:00-6:00).
  - Everyday drivers: Normal, Commuter
  - Careful and slow: Calm, Slow, Learner, Grandpa, Sunday driver, Nervous, Over-polite (stops to let waiting cars out), Lost tourist
  - On the job: Taxi driver, Courier, Bus driver
  - Impatient and angry: Hurried, Aggressive, Tailgater, Honker, Bully, Road rager (follows you 45 s after a honk), Brake checker, Blocker
    (speeds up when you overtake), Red light gambler, Undertaker
  - Not paying attention: Distracted, Drunk, Sleepy, Phone caller
  - Racing (4 x as common at night): Racer, Night racer (normal by day), Wannabe racer, Pro racer, Drifter (handbrake in bends when nobody
    is near), Launcher, Teenager, Getaway driver (races off when a police car is within 70 m; the police does not chase him)
  - The special things (letting out, following, revving ...) happen only within 130 m of you.
  - **Roads without RevoTraffic lanes** (any normal map): the game's own traffic gets the personalities too, but the game still drives. Works: speed,
    driving style, waiting at junctions, horn, names, races, and the habits of Brake checker, Blocker, Road rager (hurries after you, but does not
    take your turns), Drifter, Getaway driver, Phone caller, Honker. Not there: dumb drivers, crash scenes, weaving, own following distance and
    gaps, moving over for high beams, and habits that need junction rules (Over-polite, Lost tourist, Red light gambler, revving at a red).
  - The **Drivers** tab has on/off and how common; the **Advanced** tab the rest. **Customise** there opens a personality's habits: speed, acceleration, braking, gaps, overtaking, place in the lane, weaving, horn and more.
  - **Copy as a new personality** makes your own.
- **Ready-made mix:** Quiet town, Everyday, Rush hour, Chaos. Sets how common each group is and the dumb drivers; single personalities stay as you set them.
- **Everybody:** *Squeezing in* (how small a gap is good enough), *Changing lanes* (how often just because) and *Overtaking*; 50 = as the personality says.
- **Sirens:** cars in front of a chasing police car (or yours, with its siren on) move to the edge of their lane and slow down until it is past.
- **Fast roads (70 km/h and more):** drivers keep to the slow lane, pull out before they have to brake for a slower car, and go back after it.
- **Dumb drivers** (off at first): *How many* of the cars, *How often* they get it wrong, and which mistakes: not yielding,
  rolling through stop signs, running red lights, cutting across lanes late, sleeping when the way is free.
  With this off no car breaks a rule on purpose; fast personalities can still touch now and then.
- Names above the cars show who is who, and what a dumb driver just did wrong.
- **Racers:** a rare personality, more common at night; Wannabe, Pro and (at night) Night racers take the same challenges. Three downshifts within 25 m of him, at least 3 s apart
  (shifting down for a corner counts once), two revs within 12 m, three honks from close up (12 m) or three flashes of the high beams from behind (60 m) are a
  challenge. After a race nobody asks for 90 s. He answers a downshift with a
  downshift and high beams with high beams. Aggressive drivers take three revs or four downshifts. He lines up right beside you, honks three
  times (at a light he waits for green) and goes. Without a lane beside yours he gives up after 45 s. The first to cover the set distance
  wins. One race at a time.
  - In the race he floors it whenever the road allows, with extra engine power, takes the straightest way and ignores the speed limit, lights,
    stop signs and yields. He changes lanes only to pass a slower car, never close to you, and brakes for bends and cars in his way. Afterwards he drives normally again.
  - Up to 3 racers per level get a fast car from the game's own list (0-100 km/h in 5.5 s or better), only when the traffic appears:
    loading a car freezes the game for a moment. The others keep their car and get more engine power in the race.
- **Always on:** horn, high beams, crashes and the better police have no settings. Street races are on while the *Racing* group is on.
- **Lag:** the window shows the slowest step of RevoTraffic and RevoBehaviours so far; the console lists steps of 25 ms and more.
- **Horn:** startles a driver now and then (small swerve inside the lane, speeds up). Angry ones slow down on purpose or honk back.
- **Turn signals:** cars signal 1.5 s before they change lanes. Not in a race, and not the dumb drivers who cut across.
- **High beams:** flash them and the car ahead moves to the slower lane (75 %), when there is a safe gap and a lane.
- **Crashes:** the drivers brake, switch the engine off (gearbox in neutral, handbrake once they stand), put the hazard lights on and wait. After 1 to 5 real minutes a police car starts on
  one of your roads and drives there with lights and siren. It stays about 20 seconds, then everybody drives on; a car that can't is
  put back on the road somewhere else, repaired. 5 % of crashes are a hit and run. Other cars go round the wreck if there is a second lane
  in their direction, otherwise they queue; police stuck in that queue counts as arrived.
- **Police** (needs police cars in the traffic):
  - They do not ram: near you they follow and brake in time. The longer the chase (20 s, 50 s), the closer they sit and the harder they drive.
  - When you stop they pull up behind you or in front of you, about 4.5 m away.
  - **Wanted level**, 1 to 5 stars on the screen:
    - ★ *Pull over*: lights without siren, two whoops and a calm order. They follow you while you look for a place to stop, a car park too, for up to
      3 minutes. Stop, and it ends with a fine.
    - ★★ *Chase*, with siren: when you stay more than 40 km/h over the limit (at least 80) for 2 s, ram them, or leave them far behind. After being caught you
      have 6 s to brake.
    - ★★★ to ★★★★★ after 45 s, 2 min and 4 min of chase, or 2, 4 and 7 hits. More cars join and they get angrier; the game may add road blocks.
    - Get away and they know your car for another minute: seen again, the chase goes on with the same stars.
  - **Which police cars drive around**: a list with every police car of the game and of your mods. European ones without Italian or American paint are ticked
    at first, or only the Lithuanian ones if a mod has them. Others are changed while you are not looking, up to 6 per level.
  - They stop you when they see you run a red light, race, or drive more than 20 km/h over the limit (adjustable). They look up to 100 m and
    not through walls. Red lights and limits are those of your RevoTraffic roads.
  - In a chase they drive harder with more engine power and keep to their own side of the road. RevoTraffic leaves them alone meanwhile.
  - Loudspeaker, Lithuanian or English: every car has one of four voices; calm at one star, firm at two, angry at three, shouting from four. `Test the voice` plays one; the window shows the last line and any missing file.
  - Police radio: dispatcher and officers describe your car, direction and speed, and read out your number plate from up to 40 m. Crackle at the start
    and end of every message, a beep after the dispatcher, two tones before a call to all. With police cars on the road you also hear other
    crews when nobody chases you. English uses American ten-codes, Lithuanian the articles 416, 417 and 420 of the Administrative Offences
    Code. Both parts can be switched off.
  - Sirens: each car changes between wail, yelp, two-tone and phaser. The game's own siren is replaced in every police car, except Lithuanian ones from a mod: those keep their own. Tick which ones are used; `Listen` plays one. Synthesised, not recordings.
  - The voices are computer speech (Supertonic 3 voice, OpenRAIL-M licence).
- Settings apply to cars already on the road and are saved to `settings/revoBehaviours.json`.

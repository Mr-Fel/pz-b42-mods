# Two Project Zomboid Build 42 mods, free to adopt

**Status: unsupported and archived.** These work in my single-player game on
Build 42.23. I'm not maintaining them, taking bug reports or reading issues.
If you want them, take them: fix them, change them, publish them on the
Workshop under your own name. The MIT license only asks that you keep the
license notice with the code.

**How they were made:** I came up with the ideas and wrote the prompts.
Claude, an AI model made by Anthropic, wrote 100% of the code.

## Pantry Watch

A window that lists every perishable food you're carrying and in the
containers around you, soonest to spoil first, with what to do about each:
toss, eat now, freeze, fridge, or fine. Open it by right-clicking any food or
a fridge/freezer, or bind a key in Options > Mods.

- Times are for where the food is right now, using your sandbox food-rot and
  fridge settings. Frozen food doesn't age at all in Build 42, so "Freeze"
  goes on whatever would spoil first even in a fridge.
- "Only what I'm carrying" tick box, for sorting a haul before it goes in the
  freezer.
- The window resizes from its corner, sizes its columns to your UI font, and
  remembers its size and position.
- Rotten food gets its own **Food - Rotten** category (optional, on by
  default), so it groups separately in the inventory.
- Works on its own. Works better with
  [Manage Containers](https://steamcommunity.com/sharedfiles/filedetails/?id=2650547917):
  assign a bin or compost to Food - Rotten and "Put in Assigned Containers"
  sorts rotten food straight into it.

## Rare Novelty Cars

Makes the KI5 movie, TV and game replica cars rarer, with a sandbox setting:
the Batmobile, KITT/KARR, the time-machine DeLorean, ECTO-1, the Mystery
Machine, the Mutt Cutts van, the Payday escape van, the A-Team van, Eleanor,
the Mad Max Pursuit Special, the Jurassic Park Wrangler and the Twister Jeep.
Choices run from unchanged to never; the default is a twentieth as often. A
second setting does the same for KI5's armored Apocalypse builds (off by
default). Only cars that haven't spawned yet are affected. Needs the KI5
vehicle mods it covers; does nothing for cars you don't have.

## Install

Copy `PantryWatch` and/or `RareNoveltyCars` into
`%UserProfile%\Zomboid\mods\` (Windows) or `~/Zomboid/mods/` (Linux/Mac),
then enable them in the game's mod list.

## Known limits

- Tested in single player on 42.23 only. Multiplayer is untested.
- English only.
- No Workshop poster images included.

# octo-magic
Create, combine and cast spells to conquer a graveyard. A top-down twin-stick
roguelite: you are an octopus mage, waves of undead come out of the tombs,
and the spells are words you write on scrolls, forged by an AI.

## What the game does

### The intro
- A short film in the engine (`game/intro.gd`), on the real graveyard with the
  mage's and the monsters' looks: who the mage is, why a graveyard, the scrolls
  and the dead languages. Narrated in French and English (ElevenLabs,
  `tools/narrate.py` from `assets/intro/lines.json`), subtitled; any key skips
  it. Played at the first launch, then from the title menu (Intro).

### A run
- One map: a hand-painted graveyard (`game/arena.gd`, zones in
  `assets/maps/graveyard/map.json`, edited with `tools/map_editor.py`). Trees and
  roofs are drawn above the mage and fade around it when it walks under them;
  mages and monsters slide around walls, tombs and trees.
- Endless waves of growing size; a monster's health and damage grow a little
  every wave (x2 by wave 30), and its speed up to a mage's by wave 30 (at most
  130% of it); a boss's health and damage grow faster and faster. Stronger
  kinds join late and grow common. Special waves in turn: zombies
  only, a swarm of one kind, a few tanky ones (elite), a horde of hundreds of
  skeletons. Monsters come out of open tombs, never inside a player's view; a
  boss every 10 waves.
- XP from kills: each level gives full health and mana back and blasts the
  monsters around the mage away.
- Drops: gold, mana and life orbs, blank scrolls, red and blue grimoires, and
  Quad Damage (x4 damage for 10 s). Everything on the floor flies to the mage
  at the end of a wave.
- Grimoires: a choice of 3 skills (red: hero, blue: spell); each pick raises a
  skill one level (I, II, III...) up to its max. Skills (`game/upgrades.gd`):
  Robur (HP), Receptaculum (mana), Fluxus (mana regen), Praecisio (crit chance, 100 % at V), Celeritas (cast rate),
  Pernicitas (speed), Magnes (pickup radius), Antidotum and Tutela Ignis
  (poison and fire resistance), Inspiratio (a 4th card), Parsimonia (mana cost),
  Potentia (+25 % damage of the run's spell a level, +8 % of its mana cost),
  Meditatio (x4 mana regen standing still).
  Sub-skills augment one base spell and are offered only when it is the run's
  spell; engine stats, never spell data, so no scroll can forge them. Each
  level of one (but Aether) makes the spell +8 % dearer in mana: Catena
  (Fulmen's arc jumps on to +1 enemy a level, up to V, each jump 90 % of
  the damage before), Procella (Flatus
  Gelidus pushes the enemies it strikes back, harder each level, up to V), Aether
  (-12 % Fulmen mana cost a level, up to V), Ventus Algidus (Flatus Gelidus
  slows its targets by 10 % a level, up to V), Rigor
  (Flatus Gelidus freezes its targets for 0.6 s, +3 % chance a strike a level,
  up to V), Plura Tela (Telum Magicum fires +1 missile a level, up to V), Conus Glaciei
  (Flatus Gelidus's cone +15 % longer and wider a level, up to V), Favillae
  (Pila Ignea leaves a trail of burning embers, +10 % of its damage a second a level, up to V), Immolatio (Pila Ignea sets its
  targets on fire, +20 % of its damage a second a level, up to V), Stupor
  (Fulmen stuns its targets for 0.6 s, +3 % chance a strike a level, up to V), Vis Teli
  (+20 % Telum Magicum damage a level, up to V), Displosio (Pila
  Ignea explodes on hit, 30 % of its damage +50 px around a level, up to V).
- Permadeath: the run ends when every mage is down; gold and scrolls are kept.
  A solo run is saved at the start of each wave (pause → Save and quit), in
  the cloud with the character: Play continues it on any device.
- Score from kills, waves and bosses; local leaderboard (best 10).

### Tutorial (`ui/tutorial.gd`)
- A new player's first Play is a short guided solo run (replayable from
  Options → Tutorial, skippable at any time): walk, aim and cast, pick up the
  loot, open a grimoire, cast the secondary spell (the ring of fire, lent for
  it) when surrounded, step out of telegraphed fire zones. One short hint at a
  time for the device in use (keys and mouse, gamepad, touch), arrows on the
  ground to the targets, the HUD slot it needs glowing. No waves, no save, no
  score, the mage cannot die; once done or skipped it is not shown again on
  that device (nor to a character that has played a run), and the first run
  starts.

### Monsters (`Run.ENEMIES`, `game/enemy.gd`)
- Undead only: skeletons, imps, archers and marksmen, zombies, skeletal
  warriors (helmet) and knights (gauntlets), wraiths, poison, frost, fire and
  lightning mages (some shielded), rotting zombies (leave poison pools),
  burning skeletons and archers, putrid archers.
- AIs: chase, weave (zigzags), still (archers and mages shoot from anywhere
  on the map, their shots flying until they leave it). The others attack only
  from on screen; ground attacks are always telegraphed.
- Effects on the mage: poison, freeze (slowed), stun, and fire damage.
- Bosses (`Run.BOSSES`): Lich King (wave 10: shot rings, summons skeletons at 30% hp),
  then the boss monsters, each adding an attack to the last one's: Bone Herald
  (20, missile volleys), Pyre Lord (30, + fire pools), Blight Eye (40, + green
  laser), Grave Maw (50, + vanishes and bites, + every 10 s an unblockable doom: it flies onto the mage,
  striking it through shield and armor), Archfiend (60 and every 10th
  wave after, + fire pools hatching hell imps, more each time). A boss dies in
  a staggering explosion (`game/boss_death.gd`) and scatters gold.
- Look (`game/monster3d.gd`, `game/monster_fx.gd`): KayKit skeletons (CC0,
  `assets/models/kaykit/`) and Argile Forge models (`assets/models/argile/`,
  rigged on the KayKit skeleton with `tools/rig_monster.py`), animated (walk, attacks, casts, deaths),
  recolored by kind, with auras, statuses and attacks as real VFX.

### The mage
- An octopus seen in 3D from above (built in code, `game/mage3d.gd`), with 8 physics tentacles that
  drive it along (the front ones reach and pull, the rear ones push), and bump into walls and monsters
  (`game/tentacle.gd`, visual only).
- Stats as data (`game/stats.gd`): HP, HP and mana regen, mana, mana cost,
  cooldown, cast rate, speed, pickup radius, armor, crit (x2 per cast),
  damage, gold, XP, poison and fire resistance, orbs, luck, grimoire choices.
  Every source (equipment, bonuses, perks, skills) is a bonus on them.
- One spell (left click), plus an active augment as secondary spell (right
  click / Space / RB). Short of mana, a spell still casts,
  weakened to the share of mana left.

### Spells (`spell/`, format in `docs/spells.md`)
- A spell is data: bodies (bolt, zone, beam, cone), patterns, motions (homing,
  wave, accelerate, boomerang, orbit), effects (damage, burn, poison, slow,
  freeze, stun, knockback, heal, sub-casts up to 3 deep). The engine clamps
  everything and prices it in mana: the AI describes, the engine balances.
- Sounds synthesized from the spell data (`spell/spell_sound.gd`), its 3D look
  (particles, lights, trails, arcs: `spell/spell_vfx.gd`) and its icon
  (`spell/spell_icon.gd`) built from it too: element, color, shapes, `vfx` knobs.
- 8 base spells (`game/spells.json`): 4 to start a character with, 4 unlocked
  by achievements.

### The forge (between runs, logged in)
- One word per blank scroll, in a dead language (Latin, Ancient Greek, Old
  Norse, Sanskrit...); several scrolls at once. A meaningless or living-language
  word is cancelled and its scroll given back.
- The server's forge (Claude, `server/forge.py`) rewrites the spell with the
  words (and how it looks, through its data); the result is a
  `.spell` bundle tied to the account. Several forges can run in parallel
  while you play; the new spell is equipped at the next run.

### Between runs
- Shop (`ui/shop.gd`): staffs, robes and rings; permanent bonuses (Vitality,
  Power, Focus, Swiftness, Frugality, Endurance, Keen eye, Attraction, Greed,
  Wisdom, and Feeling perky: +1 augment slot, twice); augments, bought once,
  3 slots per run: Ring of fire (active), Shield, and perks (Life up, Mana up,
  Quick feet, Creativity, Poison ward, Telekinesis, Battle mage, Scavenger,
  Blaze of glory, Fast caster, Potions, Gold rush, Head start, Great start,
  Weird eye, Lucky drops, Hardcore); the mage's look.
- Records (menu → Palmarès): 13 achievements, some unlocking spells; leaderboard;
  stats.

### Online
- Account (email/password or Google, Firebase), several characters per
  account (renamed or deleted on the characters screen), each with its
  profile, spells and saved run, synced to the server.
- Coop up to 8 players, WebRTC peer to peer (`game/net.gd`, `game/lobby.gd`):
  the host runs the game, each player keeps its own run; kills and drops are
  shared; players can join mid-run.
- Website (`web/`): landing page, account with stats and deletion, the web
  game, terms and privacy, in French and English.
- Admin panel (`admin/`, on https://octo-magic.admin.notdotio.com, and `/admin`
  of the game's host): Google login, only the verified emails
  of `ADMIN_EMAILS`. Dashboard (accounts, active ones, characters, spells, open
  coop rooms), players searched by email, uid or character name, each with its
  characters (stats, rename, delete, profile edited as JSON) and forged spells
  (download, delete), or erased whole.

### Everywhere
- Keyboard and mouse, gamepad, or touch (left half moves, right half aims).
- Options: language (English, French), UI size, fullscreen, volumes, key
  rebinding.
- A hand-painted interface (`ui/theme.gd`): iron and gold frames, gold and
  slate buttons, cards and spell slots painted with GPT image
  (`tools/paint_ui.py`, prompts in `assets/ui/prompts.json`) and 9-sliced, a
  painted graveyard behind the end screen; level-up cards dealt
  one by one, gold and run figures counting up, the gamepad's focus swelling.
- 14 music tracks (`assets/music/CREDITS.md`), retro sound effects synthesized
  at startup (`game/sfx.gd`).

## Code map
- `game/`: the game scene `main.gd` (waves, drops, coop wiring) and autoloads
  `Run` (`run.gd`: the current run, monster and boss data, waves), `Profile`
  (`profile.gd`: everything kept between runs, shop data, achievements, saved
  in `user://profile.json`), `Online` (`online.gd`: account and server),
  `Sfx`. Data-only classes: `Stats`, `Upgrades` (grimoire skills).
- `spell/`: the spell engine (`Spell`: sanitize, price, damage scaling;
  `SpellBody`, `SpellVfx`, `SpellIcon`, `SpellSound`).
- `ui/`: every screen (entry `ui/ui.gd`), HUD, shop, forge, options
  (`user://settings.cfg`), theme.
- `server/`: the spell forge (Python). `backend/`: the NestJS server. `web/`:
  the website. `admin/`: the admin panel (Vite + React, its API in
  `backend/src/admin/`). `tools/`: the icon and UI painters, the map editor and asset tools.
- Design decisions: `docs/design.md`.

## Run

- Game: open the folder in Godot 4.7 (`godot --path .`).
- Spell forge (needed only to write on scrolls):
  `ANTHROPIC_API_KEY=... python3 server/forge.py`
- Online (website, web game, accounts, forge, coop lobby, TURN):
  `cp example.env .env`, fill it, `docker compose up -d --build`, then
  http://localhost:8080.
  Locally, the game and the website then follow the working tree: edit, wait
  for `exported` in `docker compose logs -f game` (a few seconds), refresh
  (F5). Only the backend's code needs `--build` again.
  Locally without `ANTHROPIC_API_KEY` nor `CLAUDE_CODE_OAUTH_TOKEN`, also run
  `python3 server/forge.py` (your logged-in `claude` CLI) and set
  `FORGE_URL=http://host.docker.internal:8765` in `.env`. On the
  VPS, behind Traefik: https://octo-magic.notdotio.com (website and game),
  https://octo-magic.api.notdotio.com (API), TURN on
  octo-magic.turn.notdotio.com (see the end of `example.env`).
  Website: static pages without a build, same Firebase login as the game,
  shared with the web game through localStorage (`web/site.js`). `./web.sh`
  exports the game into `web/godot` for local dev.
  Server: NestJS in TypeScript (Firebase login guard, profiles and spells in
  Postgres through Prisma, forge proxy, coop lobby on `/play`, serves `web/`);
  API docs on `/api/docs`. Admin panel: built into the image, on `/admin`;
  local dev `cd admin && npm i && npm run dev` (http://localhost:3001/admin/,
  API from the server on :8080). Local dev: `cd backend && npm i && npm run start:dev`
  (with the variables of `example.env` and a `DATABASE_URL`); migrations in
  `backend/prisma/migrations`, applied at container start-up.
- Coop (menu → Coop, logged in): the server only introduces the
  players. The native game needs the WebRTC extension: `./webrtc.sh`
  (downloads `addons/webrtc_native`, not in git).
- Account in the game: menu → the character's name (top right) → Compte. Google needs, in the Firebase/Google
  Cloud console: the Google provider on, authorized domain
  `octo-magic.notdotio.com`, and on its OAuth web client the redirect URIs
  `https://octo-magic.notdotio.com/account` (site and web game) and
  `http://localhost:47815/` (native game). The native game talks to
  https://octo-magic.api.notdotio.com (`OCTO_SERVER=http://localhost:8080` for
  a local server); see `game/online.gd`.
- Tests: `GODOT=/path/to/godot tests/run.sh`. Screenshots by hand:
  `tests/shot.gd`, `tests/shot_forge.gd`.

# Spell format

A spell is one JSON object. The game never runs code from a spell: it reads
this data, clamps every value (`spell/spell.gd`, `Spell.sanitize`) and prices
it (`Spell.mana_cost`). Anything can produce a spell (the AI forge,
hand editing); the result is always safe and balanced by cost.

This file is also sent to the AI as the format reference: keep it accurate.

## Spell

- `name` (string), `description` (string, one sentence, player-facing, in English), `description_fr` (the same sentence in French; base spells leave it out and are translated by `locale/fr.po`)
- `element`: `fire` | `ice` | `lightning` | `poison` | `arcane` | `physical` (flavour,
  and the texture of the spell's sounds, synthesized by the engine from the
  element and each body's shape, size and speed: `spell/spell_sound.gd`)
- `color`: `#rrggbb`, main color of the visuals
- `vfx` (optional): how the spell looks, see **VFX**
- `cooldown`: seconds between casts, 0.08 to 5
- `words`: the words written on scrolls so far, oldest first
- `origin`: set by the forge, the name of the base spell it was forged from
- `emit`: an **Emit**, what happens when the spell is cast

## Emit: how bodies are launched

- `pattern`: `aim` (toward the aim, fanned over `spread`), `radial` (evenly in
  a full circle), `random` (random angle within `spread`), `nearest` (toward
  the nearest enemy, fanned over `spread`)
- `count`: bodies launched, 1 to 16
- `spread`: degrees, 0 to 360
- `burst_delay`: seconds between consecutive bodies (0 = all at once), up to 0.5
- `body`: a **Body**

## Body: one launched thing

- `shape`: `bolt` (hits enemies it touches) or `zone` (a lingering area that
  acts only through `on_tick` / `on_expire`; give it `speed` 0 to stay put)
  or a channeled shape, recast every `cooldown` while the button is held (each
  cast is one tick and costs mana; give it `lifetime` = `cooldown`). Both stay
  on the caster and apply `on_hit` once per cast: `beam` (an electric arc that
  grips the enemy within `speed` px and `angle` that is nearest and closest
  to the aim, picked again each cast) or `cone` (every enemy within `speed` px and `angle`)
- `speed`: pixels/s, 0 to 1400 (for `orbit` motion: the orbit radius)
- `size`: radius in pixels, 2 to 220
- `lifetime`: seconds, 0.05 to 10
- `angle`: degrees, 0 to 180, full width of a `beam`'s or `cone`'s reach
- `pierce`: extra enemies a bolt goes through, 0 to 20
- `bounce`: times a bolt jumps to the next nearest enemy, 0 to 10
- `motion`: list of `{type, strength}` (strength -10 to 10):
  `homing` (steers to enemies; a homing body ignores `lifetime`: it flies until
  it hits, or leaves the map while no enemy is left), `wave` (zigzags), `accelerate` (negative
  slows down), `boomerang` (returns to the caster), `orbit` (circles the caster)
- `on_hit`: **Effects** on each enemy a bolt touches
- `on_expire`: **Effects** where the body ends (lifetime over or stopped)
- `tick_interval`: seconds, 0.1 to 5; `on_tick`: **Effects** applied every interval

## VFX: how it looks

The game is seen in 3D from above. It draws every spell from its data, there
is no art to write: the `element` gives the flavour (fire: flames, smoke and
embers; ice: frost mist and shards; lightning: jagged arcs and sparks;
poison: bubbles, drips and a toxic haze; arcane: sparkles; physical: dust),
`color` the light, each body its form (a bolt is a glowing core with a comet
tail, a zone a swirling disc of light on the ground, a beam a lightning arc,
a cone a gust of particles), `size`, `speed` and `motion` the rest. The
optional `vfx` object tunes it (anything else is ignored):

- `color2`: `#rrggbb`, the color trails and particles fade to (default: `color`)
- `trail`: 0 to 2, the comet tail and particle trail of bolts (default 1, 0: none)
- `particles`: 0 to 2, how many element particles (default 1, 0: a clean look)
- `glow`: 0.5 to 2, the halo's size and the light it casts (default 1)

## Bundle format (version 1)

The forge returns a `.spell` bundle, a zip holding `manifest.json`: this
spell, plus `"format": 1`. Bundles forged when spells were pixel art also hold
PNG sprite sheets and an icon, and their manifest pixel grids (`palette`,
`icon`, `icon_file`, `sprite`, `particle`, `sheet`, `burst_sheet`): the game
ignores them. `python3 server/check_bundle.py file.spell` checks a bundle.

Screen size is 1280x720, an enemy has 20 HP at the start and a radius of 12.

## Effects

Each effect has a `type`. `radius` (0 to 300) makes it hit every enemy in that
area around the body; with radius 0 it hits the touched enemy (or, for a zone,
every enemy inside the zone).

- `damage`: `amount` (0 to 500)
- `status`: `status` = `burn` | `poison` (damage per second = power) |
  `slow` | `freeze` | `stun`; `power` (0 to 100), `duration` (0.1 to 10)
- `knockback`: `force` (-800 to 800, negative pulls toward the body)
- `heal`: heals the caster by `amount` (0 to 100)
- `cast`: `emit` = an **Emit** launched from where the effect happens. This is
  how spells split, explode into shards, leave zones behind... Nested at most
  3 levels deep.

## Balance

Mana cost is computed from the spell's damage potential (count, pierce,
bounce, ticks, areas, sub-casts). A stronger spell is not refused, it costs
more mana, with no cap. Two ways to cast: channeled (beam, cone:
the cost is per tick) or one at a time (the cost is per cast, the cooldown
between casts). A spell always casts: short of mana it is weakened
(`Spell.weakened`), takes the mana left and deals mana left / cost of the
damage (in 5 % steps, at least 5 %), drawn see-through, its hits only dealing
damage (no status, knockback or sub-cast).

Examples: `spell/examples.json`.

# Unweave Everything!

An incremental Roblox game about unravelling things knitted from yarn. You start by pulling
the loose thread on a tiny sock. Hours later you are unwinding dragons, castles and whole
galaxies onto a spinning spool.

This is a complete Rojo project in Luau. The game has 28 knitted objects across 7 tiers,
server-authoritative progression with saving, automation, prestige, rare fibres,
collections, daily rewards and monetisation hooks. The interface scales for phone, tablet,
PC and console.

## Run it

1. Install [Rojo](https://rojo.space) 7.x and its Studio plugin.
2. From this folder, run:

   ```bash
   rojo serve
   ```

3. In Studio, open an empty Baseplate, delete the `Baseplate` part, and connect the Rojo plugin.
4. Press Play. You spawn at your own workstation. Hold **E**, or click and hold your object.

To save progress in Studio, turn on *Game Settings → Security → Enable Studio Access to API
Services*. Without it the game still runs, and it tells the player that progress is not being saved.

In *Game Settings*, set max players to 8. That matches the 8 workstations.

## How it plays

| Step | What happens |
| :--- | :--- |
| Pull | Hold to pull the thread. The object unravels row by row from the top, and the yarn flies along a curved strand onto your spool. |
| Discover | Each thread can turn up a rare fibre, from Silk to Voidspun. The first find of each fibre raises yarn value for good. |
| Complete | A finished object pays a completion bonus and is added to your collection. The next object springs onto the pedestal. |
| Sell | The spool fills up. Tap **SELL** (or buy the Auto-Seller) to turn the yarn into coins. |
| Upgrade | Pull speed, spool size, yarn value, fibre luck and completion bonus. |
| Equipment | Seven tiers, from Crochet Hook to Cosmic Distaff. Each one unlocks a bigger collection of objects. |
| Automate | Bobbin Bot pulls for you, Auto-Seller sells for you, and Night Winder earns while you are offline. |
| Re-Spin | From the Grand Loom on, you can reset for Golden Threads: +10% value and +3% speed each, permanently. |

### Pacing

`tests/Balance.spec.luau` runs the real economy code with a greedy player who never lets
go. A real player is slower than this bot, so these are lower bounds:

| Milestone | Simulated |
| :--- | :--- |
| First interaction | Instant: a sock is already on the pedestal at spawn |
| First upgrade | about 16 s |
| Bobbin Bot (automation) | about 4.6 min |
| Knitting Needles (tier 2) | about 7 min |
| Grand Loom (tier 4, Re-Spin) | about 30 min |
| Industrial Winder (tier 5) | about 1.5 h without Re-Spins |

Every balancing number lives in `src/shared/Config/`. After changing any of them, run the
tests again (see [Tests](#tests)).

## How the unravelling works

The unravelling is an illusion, built so it stays cheap to run:

- **`KnitObject`** (`src/shared/KnitObject.luau`) is the reusable component. It reads an
  authored definition from `Config/Objects.luau`, slices each piece into knitted rows, and
  sorts the rows from top to bottom. Each row becomes one unravel stage. A row's share of the
  0–1 progress depends on how much yarn it holds (circumference × height). Most objects have
  10 to 40 stages.
- **The server** (`UnravelService`) owns the real progress. It advances it 10 times a second,
  awards threads and fibres, and copies `Progress` and `Rate` onto the workstation as attributes.
- **The client** (`WorkstationVisuals`) predicts ahead of those 10 Hz updates, so a hold
  responds at once. Then it:
  - shrinks the current row from its top edge while the loose thread walks around it;
  - "unzips" finished rows: each hops, twists towards the spool and shrinks away;
  - pops decorations (eyes, buttons, pompoms) off with their row;
  - leans the object towards the spool while it is pulled, with a squash on every tug;
  - drops each new object onto the pedestal with a squash-and-stretch landing and a dust puff;
  - on completion, cascades the last rows off top to bottom with a shockwave ring and confetti.
- **The thread** is a curved `Beam` from the exit point to the spool, with yarn beads sliding
  along the same Bézier curve. It hangs slack while idle and goes taut and vibrates while
  pulled. The spool spins with the pull rate, its wound yarn grows as the spool fills and
  shifts towards the colour of the incoming yarn, and it "gulps" with a reverse kick on a sale.
- **Characters** (`CharacterAnimator`) pull hand over hand whenever their workstation is pulling,
  layered over the default Roblox animations. It works for R15 and R6.
- **Models** (`KnitBuilder`) give every round row a solid core wrapped in a soft puff, so the
  outline bulges row by row like amigurumi. Block rows alternate an inset to make ribbing.

To add an object, add an entry to `Config/Objects.luau`. Build it from `lathe` (round rows),
`box` (sliced block) and `deco` pieces. The tests check that it builds valid stages and
unravels from the top.

## Project layout

```
src/shared/            ReplicatedStorage.Shared: pure logic and config, used by both sides
  Config/              Objects, Fibres, Progression, Monetisation, Rarities, Visuals
  Economy.luau         every formula (prices, rates, rewards, daily, offline, Re-Spin)
  KnitObject.luau      the unravel-stage component
  KnitBuilder.luau     builds the Roblox model for an object (pedestal and collection previews)
  ProfileTemplate.luau save format, with reconcile and migration
  Net.luau             the 5 remotes
src/server/Services/   DataService (session-locked saves), PlayerService, WorkstationService,
                       UnravelService, ShopService, MonetisationService, RateLimiter, DebugService
src/client/            State, InputController, WorkstationVisuals, CharacterAnimator,
                       AudioController, UIController
assets/                knit-color/normal/roughness.png: seamless stockinette maps for the Knit material
src/client/UI/         Theme, Kit, Hud, Panels, Feedback (toasts, banners, tutorial)
tests/                 pure-Luau unit tests, the balance simulation, and the sourcemap helper
```

## Security and saving

- Clients send only three things: "holding / let go", a named action with an optional string
  argument, and a purchase request. The server type-checks and rate-limits each one, checks
  it against the config tables, and checks that the player stands at their own workstation.
- Prices, rewards and progress exist only on the server. `dt` is clamped, so a hitch cannot
  award a burst of threads.
- `DataService` claims a session lock inside `UpdateAsync`, retries with backoff, autosaves
  every 90 s, saves on leave and on shutdown, and never overwrites a lock held by another server.
- `ProcessReceipt` is idempotent. Each purchase id is written to the profile and saved before
  the purchase is acknowledged.

## Before you publish

1. **Monetisation**: create the passes and products, then paste their ids into
   `Config/Monetisation.luau`. While an id is `0`, its item shows *Soon* and is never prompted.
2. **Audio**: upload clips (for example from this repository's `sfx/cc0-audio`) and paste the
   ids into `Config/Visuals.luau`. Each entry notes a suggested clip.
3. **Knit material (optional)**: in Studio open **View → Material Manager**, create a Fabric
   variant named `Knit`, and import `assets/knit-color.png` (Color), `assets/knit-normal.png`
   (Normal) and `assets/knit-roughness.png` (Roughness), with Studs Per Tile 2. Every knitted
   part uses it automatically once it exists.
4. Set max players to 8, and add a game icon and thumbnails.

## Tests

Get the `luau` CLI from [luau-lang/luau releases](https://github.com/luau-lang/luau/releases).
Then run:

```bash
python tests/run.py
```

`run.py` runs the unit tests and the balance simulation against the shared modules, outside Studio.

To type-check every script against the Roblox API with
[luau-lsp](https://github.com/JohnnyMorganz/luau-lsp), first generate a sourcemap:

```bash
python tests/sourcemap.py
```

Then run the analyzer:

```bash
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src
```

In Studio, chat commands are available for QA. They are disabled on live servers:
`/coins 1e9`, `/tier 5`, `/object dragon`, `/fill`, `/reset`.

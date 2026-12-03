# WorldState – status (0.33.0, 2026-12-03)

The dated log of every pass up to 0.25 is in `history/STATUS_LOG_2026-11.md`;
the release-by-release list is in `CHANGELOG.md`.

## The game

A complete loop from a £650 start to City500 and City Tycoon:

- **Start** – your apartment and old hatchback on Westbank; rent the cheapest
  unit, buy a pack at the cash & carry, unload, shelve, serve at the till.
- **Run shops** – six playable trades (convenience, bakery, café,
  takeaway, clothing, phone & tech), live shop floors with shoppers, queues and
  staff, prices, upgrades, levels 1–4 with fit-outs.
- **Grow** – staff and managers, auto-restock budgets, branches, the company
  brand and divisions, warehouse + fleet supply chain, contracts, ventures
  (club, car hire, hotel), City500 holdings, property and homes.
- **City** – weather and events, rival chains, 500 ranked companies, three
  islands (Commercial Island, Westbank, Skyport with its airport), traffic,
  crowds, long days with long sunsets, night lighting.
- **Hero** – Ade or Jules (11 and 13 outfits), cars, boats and aircraft,
  damage and repairs, garages, lifts and the Vehicle Collection.

## Checks (headless on the VPS)

| Check | Result |
| --- | --- |
| `tests/run_tests.gd` | 153 / 153 |
| `--autoplay` (start-to-empire playthrough) | 46 / 46 |
| `--scenarios=VD,SM,GA,CR,BZ,UI,U,K,IC` | 113 / 117 – the 4 are K's street-light/traffic rams when K runs after GA/CR in one process (as before this pass); `--scenarios=K` alone and `SM,K` pass 19/19. IC: 0 obstructed lane spots |

Rendered checks (xvfb, Mobile renderer): street, aerial, harbour, Westbank
junction, dusk, shop interior, phone home/businesses, settings, driving.

## Known limits

- No device measurements from the VPS: frame pacing, thermals and memory
  are for the TestFlight build. Night renders at full quality exceed the
  VPS's memory (use `--quality=1` and one view per run).
- Distant thin cables (bridge stays, masts) break into dots at 1 km+ –
  sub-pixel geometry without line anti-aliasing.
- Character: stairs-descent knee pops (airborne physics) and long dresses
  billowing when running, from the 0.32 character pass.
- The inherited CitySwing suites (`-- @inherited`) are not part of the
  release gate.

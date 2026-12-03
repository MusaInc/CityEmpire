# WorldState changelog

Earlier releases (0.1–0.32) are described in `history/STATUS_LOG_2026-11.md`
and in the commit messages tagged "WorldState x.y.z".

## 0.33.0 – finishing pass (2026-12-03)

Gameplay
- Shoppers queue at a till someone is serving: a cashier's till, else the
  one you stand behind. In shops with two tills they used to wait at the
  empty one and walk out while you served at the other.
- Settings: Reduce Motion (no camera shake, FOV kicks or speed streaks; the
  driving camera follows the toggle at once). Toggles light up when on,
  every row's controls line up.
- HUD weather says "Clear night" only after the long sunset has gone (it
  did at 20:00 with the sun still up).
- Phone home: the weather and your stage under the greeting (the day and
  time were shown twice); 7-day profit in whole pounds like sales.

World
- Traffic leaving the Commercial Island bridge ramp stays on the deck into
  its roundabout (the connector lanes dropped 0.7 m into the ramp).
- Ground is smooth-shaded: sloping junctions no longer show flat facets as
  dark patches with a crease. World sectors re-baked.
- Bridge decks use the streets' asphalt and paint their lanes from just
  past the junction they land in (the Westbank approach showed as a blank
  pale slab across its junction).

Clean-up
- One rule for the day's sky (EmpireGame.sky_for), shared by the game and
  the playthrough check; dead shop-floor fields removed.
- Scenario checks fixed to test the game, not their own order (garage quote
  waits for the car to stop, starting cash read first, Westbank traffic).
- README rewritten for WorldState; docs reorganised (current STATUS, this
  changelog, dated reports in docs/history).

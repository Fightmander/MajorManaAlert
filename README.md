# Major Mana Alert

A World of Warcraft: WoW Forever addon that tells you **when to use a mana
potion, mana gem or Demonic/Dark Rune so it restores as much mana as
possible without wasting any**.

## Features

- Alerts for mana potions, mana gems (mages) and Demonic/Dark Runes, each
  tracked separately because each has its own cooldown.
- Class mana cooldowns: Evocation (mage), Innervate (druid), Mana Tide Totem
  (shaman) and Life Tap (warlock), shown only on the class that has them.
- Pick a specific item per type, or let **Auto** use the best one in your bags.
- Three alert modes per type:
  - **Never waste (max roll)**: alerts only when even the highest roll fits.
  - **Average roll**
  - **Min roll (may waste)**
- Shows a "ready in Xs" timer when you need mana but the item is on cooldown.
- Runes can be limited to when your health is above their maximum cost (1000).
- Flashing alerts: pulse, glow border, both, or none.
- Optional sound, combat-only mode, movable alert, minimap button.
- Works in combat on the WoW Forever client, which hides exact mana from
  addons: the game itself shows or hides the alert based on your real mana.

## Usage

- `/mma` opens the settings (or left-click the minimap button).
- `/mma test` shows a test alert (or right-click the minimap button).
- `/mma unlock` / `/mma lock` to move the alert.
- `/mma on` / `/mma off`, `/mma minimap` to show or hide the minimap button.

## Supported items

| Type | Item | Mana restored |
| --- | --- | --- |
| Potion | Major Mana Potion | 1350-2250 |
| Potion | Superior Mana Potion | 900-1500 |
| Potion | Greater Mana Potion | 700-900 |
| Potion | Mana Potion | 455-585 |
| Potion | Lesser Mana Potion | 280-360 |
| Potion | Minor Mana Potion | 140-180 |
| Gem | Mana Ruby | 1000-1200 |
| Gem | Mana Citrine | 775-925 |
| Gem | Mana Jade | 550-650 |
| Gem | Mana Agate | 375-425 |
| Rune | Demonic Rune | 900-1500 |
| Rune | Dark Rune | 900-1500 |

| Class | Cooldown | Alerts when you're missing |
| --- | --- | --- |
| Mage | Evocation | 60% of your mana |
| Druid | Innervate | about 20s of 5x regen (estimated from your regen) |
| Shaman | Mana Tide Totem | all 4 ticks (680 / 920 / 1160 by rank) |
| Warlock | Life Tap | one tap (30-424 by rank) |

## Known limitations

- During combat the game hides your exact mana from addons, so the alert
  sound only plays out of combat and the "Missing X mana" line is replaced
  by the item count.

## Releasing

Pushing a version tag builds the zip with the
[BigWigs packager](https://github.com/BigWigsMods/packager) and uploads it to
CurseForge and GitHub Releases:

```
git tag v1.5
git push origin v1.5
```

Bump `## Version:` in the .toc and add a `CHANGELOG.md` entry first.

## License

MIT, see `LICENSE`.

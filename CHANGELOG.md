# Changelog

## 1.5.2
- If the potion/gem/rune you picked runs out, the alert now falls back to
  the best one you still have instead of showing nothing.
- In-combat alerts: the addon now measures how the game reports hidden mana
  (0-1 or 0-100) instead of assuming, and remembers your max mana in case
  the game hides that too. Either could stop the alert from showing.
- Bag scan also covers the reagent bag and ignores hidden values.
- New `/mma status` command: shows what the addon sees right now.
- Diagnostics (errors, last combat check) are saved with your settings.

## 1.5.1
- Fixed the rune health option text running past the edge of the settings window.

## 1.5
- New: class mana cooldowns, shown only on the class that has them.
  - Mage: Evocation (alerts when you're missing 60% of your mana).
  - Druid: Innervate on yourself (alerts when ~20s of boosted regen fits).
  - Shaman: Mana Tide Totem (alerts when all 4 ticks fit).
  - Warlock: Life Tap (alerts when one tap fits; optionally only above 50% health).
- Cooldown timers show minutes for long cooldowns (e.g. "ready in 7m 32s").
- If the game hides a cooldown during combat, the addon tracks it itself
  from when you last used that item or spell.
- Settings only list the types your character can use.

## 1.4.1
- Releases are now published to CurseForge automatically. No gameplay changes.

## 1.4
- Alerts can flash: pulse, glow border, both (default) or none.

## 1.3
- Fixed a flood of Lua errors in combat: WoW Forever hides exact mana from
  addons during combat, so the game now shows or hides the alert itself.
- Errors, if any, are reported once in chat instead of repeating.

## 1.2
- Minimap button (left-click settings, right-click test, drag to move).
- Icon in the AddOns list.
- Test alert only shows items you carry.
- Mana gems are ignored on characters that aren't mages.

## 1.1
- Support for all mana potions, mana gems and Demonic/Dark Runes.
- Settings window (`/mma`).

## 1.0
- First version: Major Mana Potion alert.

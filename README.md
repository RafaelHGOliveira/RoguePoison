# Rogue Poison

<p align="center"><img src="https://raw.githubusercontent.com/RafaelHGOliveira/RoguePoison/main/Media/logo.png" width="200" alt="Rogue Poison logo"></p>

A rogue addon for [WoW Forever](https://www.wowhead.com/forever). When a weapon you
hold has no poison or sharpening stone, a bar at the top of the screen says which one and
shows the poisons and stones in your bags. Click one and it goes on that weapon.

```
┌───────────────────────────────────────────────────────┐
│ [icon] Meteor Shard          [Instant] [Deadly] [Crip] │
│        Main hand: no poison or stone                   │
│ [icon] Vileblood Scimitar    [Instant] [Deadly] [Crip] │
│        Off hand: no poison or stone                    │
└───────────────────────────────────────────────────────┘
```

Each weapon gets its own row: its icon with a pulsing red glow, its name in its quality
colour, and the poisons lined up on the right. A click on the main-hand row always coats
the main hand. The number on a button is how many you carry. Hover a
poison or the weapon icon for its tooltip.

Sharpening stones (Rough to Dense) in your bags line up after the poisons on daggers, swords
and axes, weightstones on maces and fist weapons, and Elemental Sharpening Stone on any of
them, once your level can use them. A weapon with a stone counts as coated, like one with a
poison. Turn the stones off in the gear menu or with `/rpoison stones`.

Out of combat, click the gear to lock the full bar and mini panel independently, toggle
mini mode or the stones, set the full bar scale from 50% to 150%, or enable the experimental expiring
poison warning sound (off by default, 1 to 15 minutes before expiry, with a Test button; out
of combat it covers WeaponSwap's weapon in the bags too).
Drag a slider or type a number and press Enter. To move either unlocked layout, drag its
background or a weapon icon. Drag the settings window by its title. Settings are saved per
character. **Reset defaults** unlocks both layouts, enables mini mode and the stones, turns off the
experimental warning sound (resetting its timer to 2 minutes), and restores the default
size and both positions.

## When it shows

- You are a rogue, and either you carry a poison or you are level 20 or higher
  (Instant Poison's level). Below that, with no poisons, it shows only the
  weapons that a stone in your bags fits.
- A main-hand or off-hand weapon has no poison or stone. An off-hand item that is not a weapon
  is ignored.
- With [WeaponSwap](https://www.curseforge.com/wow/addons/rogue-weaponswap) installed,
  the dagger or sword it saved is waiting in your bags with no poison or stone. Its row reads
  "Dagger in bags" or "Sword in bags", and a click coats that weapon in the bags, so it
  is poisoned when WeaponSwap puts it in your hand.
- You are out of combat. The game does not let an addon show, hide or change click
  buttons in combat, so the bar hides when a fight starts and comes back when it ends.

## Mini panel

Mini mode is on by default. Once every weapon has a poison, the bar turns into a small panel
you can leave in a corner: weapon icons and poison buttons, no texts, so you can swap a
poison whenever you are out of combat. Each weapon icon shows the poison's time left
(`29m`, `45s`). When a weapon loses its poison, the full bar
comes back in its own position. Drag the small panel by its edge or a weapon icon;
its spot is saved separately per character. Hover a weapon icon to see which hand it
is in and the poison on it. Use `/rpoison mini` to toggle mini mode.

## Works with WeaponSwap

[WeaponSwap](https://www.curseforge.com/wow/addons/rogue-weaponswap) keeps a dagger in
your main hand for the opener and a sword for the rest of the fight. Rogue Poison reads
the two weapons saved in it, so besides what you hold it also watches the one waiting
in your bags. Poison it there and it comes out poisoned at the next swap. Each addon
works without the other.

## Install

Copy the `RoguePoison` folder to
`World of Warcraft\_forever_\Interface\AddOns\RoguePoison`, then log in or `/reload`.

## Commands

| Command | |
|---|---|
| `/rpoison` | say which weapons have a poison |
| `/rpoison mini` | turn the small panel on or off |
| `/rpoison stones` | show or hide sharpening stones and weightstones |
| `/rpoison scale 75` | set the full bar's size as a percentage |
| `/rpoison warn` | turn the experimental expiring poison sound on or off |
| `/rpoison warn 5` | enable and warn when a poison has 5 minutes left (1 to 15) |
| `/rpoison sound` | play the expiring warning sound to test it |
| `/rpoison reset` | restore the full bar's position and size |
| `/rpoison test` | show the bar on poisoned weapons too, to see it or replace a poison |
| `/rpoison debug` | turn the debug log on or off |

## How it works

Addon code cannot use items. Each poison is a secure action button set to use that
poison (`item:<id>`) on one equipment slot (`target-slot` 16 or 17). That is what the
macro `/use Instant Poison` followed by `/use 16` does. The addon only lays the buttons
out, out of combat; the click itself is the game's own code.

Whether a weapon is poisoned comes from `GetWeaponEnchantInfo`. Forever hides some
values from addons (`UnitPower` is one), so if this one is hidden too, `/rpoison`
says so and the bar stays hidden. That call only covers what you hold; for a weapon in
the bags, the addon reads its tooltip and looks for the poison's green line with the
time left, such as "Instant Poison II (29 min)". A poison button for a weapon in the
bags sets `target-bag` and `target-slot` to that bag slot.

The poisons it knows are listed by item id at the top of `RoguePoison.lua`: Instant,
Deadly, Wound, Crippling, Mind-numbing and Occult in every rank, plus Sebacious, Numbing
and Atrophic Poison. The stones are listed under them, with the weapon types each one fits.

## Debug log

With the debug log on, Rogue Poison records each change to the bar, each click and any
error reading the weapon enchants. After a `/reload`, it is in
`WTF\Account\<account>\<realm>\<character>\SavedVariables\RoguePoison.lua`.

## Support

<a href="https://buymeacoffee.com/rafaelh9six"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" height="42"></a>
<a href="https://ko-fi.com/rafaelh9six"><img src="https://storage.ko-fi.com/cdn/kofi2.png?v=3" alt="Support me on Ko-fi" height="42"></a>

## License

MIT. See [LICENSE](LICENSE).

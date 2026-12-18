# Dyre's Shields Up

A shield display for any class in World of Warcraft: Forever, and the one
shield display for all of Dyre's AddOns: Mage Tools Forever and Warlock Tools
Forever use it too. Settings are in **Options → AddOns → Dyre's AddOns →
Shields Up**, or type `/dsu`. They are saved per character. Needs **Dyre's
Toolkit** 2.0 or later, which the CurseForge app installs with it. Formerly
Shields Up Forever (`/suf`).

## Shield display

A segmented crescent beside your character that fills with your remaining
shield, full when it lands and draining as it absorbs, with the amount as a
number below. It tracks live, also in combat, and drops away the moment the
shield is used up.

- Any absorb on you counts: a Priest's **Power Word: Shield** (white), a
  Mage's **Ice Barrier** (blue), **Fire Ward** (orange), and **Frost Ward**
  (pale blue), a Warlock's **Shadow Ward** and Voidwalker **Sacrifice**
  (purples), a Paladin's **Templar's Bulwark** (steel), and any other absorb (a trinket, a potion, or one Forever adds)
  in a neutral gold.
- With several shields up, the crescent shows their combined total, refilled
  as each one lands, and a row of icons under the number shows which are up,
  each in its own spot. Each icon drops the moment its shield breaks or ends,
  also in combat.
- The icon row holds your own class's shields first, then the ones anyone can
  put on you: Power Word: Shield and Blessing of Protection. A Priest sees
  those two; a Mage sees Ice Barrier, Mana Shield, Fire Ward, Frost Ward,
  and Ice Block first; a Warlock Shadow Ward and Sacrifice; a Paladin Divine Shield,
  Divine Protection, and Templar's Bulwark.
- Shields with no absorb amount drain with their time left instead: a Mage's
  **Mana Shield** in a thinner purple crescent nested inside, and bubbles
  in a crescent innermost of all: a Mage's **Ice Block** in pale ice, and the
  Paladin bubbles (**Divine Shield**, **Divine Protection**, **Blessing of
  Protection**) in gold.
- **Display size** shrinks or grows the crescents from their center
  (50-150%). The number and the icons keep their size; **Text size** and
  **Icon size** set them (50-150% each), and **Reset size** puts all three
  back to 100%. The number and the icons can each be turned off ("Show
  shield icons" greys Icon size while off), and a sound can play when a
  shield ends or breaks, also in combat. The sounds come from **Dyre's
  Sounds**, which the CurseForge app installs with DSU; otherwise get it from
  CurseForge or github.com/Dyres-Addons/DyresSounds. Without it, DSU works but
  plays no sound.
- With **Dyre's Toolkit 2.30.0** or newer, the crescents sit in the
  Toolkit's arc ring around your character, beside the other arcs from Dyre's
  AddOns. You drag the ring once, and **Arc size** sizes all of its arcs
  together; it takes the place of Display size. The number and the icons grow
  with the ring, and Text size and Icon size still set them on top of that.
- **Crescent side** puts the crescents on the right of your character (the
  default), on the left, or on both sides at once. With both, the number and
  the icons show once, in the middle, and the pair moves as one. Each choice
  remembers where you dragged it.
- While a Paladin's Seal of Fury is up, tiny absorbs (under 25 points or 5%
  of your health, whichever is larger) never show, so its small shield on
  every melee hit doesn't flash the display. If it still flashes, raise
  **Seal of Fury minimum** (5 to 200 points). Any other time every shield
  shows until its last point.
- **Weakened Soul and Forbearance timers**: a Priest who knows Power Word:
  Shield sees Weakened Soul, and a Paladin who knows Divine Shield, Divine
  Protection, Blessing of Protection, or Templar's Bulwark sees Forbearance.
  They have their own frame, which you can move and size like the display
  (unlock, then drag it; **Timer size** sets its size). A large icon counts
  down the seconds until you can cast that spell on yourself again, and
  stays after the shield breaks. When your friendly target has one, the
  large icon shows theirs instead. Under it, up to five rows list everyone
  else in your group who has one, soonest first. The frame shows only while
  a timer runs. In combat the game hides debuffs from AddOns, so a timer
  starts from your own cast (a friend's from your Power Word: Shield or
  Blessing of Protection on them) and other players' casts show after
  combat. "Also on your target" and "Group members" each have a switch,
  on at first. The countdown is the game's own cooldown numbers.
- Locked (the default), it never blocks clicks on the world. Unlocked, it
  shows a full sample of every part, outlined, to drag; `/dsu reset` puts it
  back.

## Proc arcs and sounds moved

Since 1.5.0, Dyre's Shields Up shows shields only. The proc arcs and sounds
of 1.4 (Missile Barrage, Fingers of Frost, Nightfall, Decimation,
Clearcasting, Overpower, and Revenge) are now in **Dyre's Buff Reminders**,
with your choices. DSU's page has a button that opens its settings, and DSU
says it once in chat on a character that had a proc on.

## With Dyre's Toolkit

**Dyre's Toolkit** gives all of Dyre's AddOns one layout mode and one
settings home, and DSU needs it (2.0 or later): the shield display is one of
its widgets, placed, dragged, sized, and saved by the toolkit. The CurseForge
app installs it with DSU; without it, DSU stays off and says once at login to
install it from CurseForge.

- Unlocking (`/dsu unlock`, `/dyre unlock`, the toolkit's minimap button, or
  **Unlock frames** on the Dyre's AddOns page) unlocks every Dyre's AddOn's
  frames at once, and locking locks them all. Frames always start locked at
  login.
- Dropped near another Dyre's AddOn's frame, the shield display snaps beside
  it; Shift-drag moves a snapped group; with the toolkit's "Snap to the grid"
  on, it snaps to the grid.
- DSU's settings page sits under **Dyre's AddOns**, and DSU is listed under
  Dyre's Toolkit in the in-game AddOn list.
- With Dyre's Toolkit 2.10.0 or newer, DSU's settings, the display's place
  and sizes, and its sound are part of your **Dyre's Toolkit profile**: on
  the Toolkit's settings page, copy them from another character (or the
  Defaults), or export and import them as one line of text, with the rest of
  your Dyre's AddOns. A copy applies at once, with no reload.

## With Mage Tools Forever or Warlock Tools Forever

Mage Tools Forever (1.2.0 and later) and Warlock Tools Forever (1.3.0 and
later) leave the shield to Dyre's Shields Up and require it, so the
CurseForge app installs it with them. The first time Dyre's Shields Up runs
on a character, a Mage's shield settings from Mage Tools Forever (or a
Warlock's from Warlock Tools Forever) are copied once: place, sizes, the
number, and the sound. DSU says so in chat. A character that already has DSU
settings keeps them, and the other AddOn's own settings are left as they are.

With Dyre's Toolkit 2.17.0 or newer, their Shield pages show every DSU
setting too, as soon as they support it: a change there is the change on
DSU's own page. Until then they link to DSU's page.

Older versions of Mage Tools Forever and Warlock Tools Forever ship the same
display. Installed together, you still see one ring: the newest version
among the AddOns running on your character draws it, and on the same version
the first AddOn loaded does (Dyre's Shields Up, by folder order). When
another AddOn draws it, DSU says so once at login, and its settings and
commands point you to that AddOn's settings.

## Commands

| Command | What it does |
|---|---|
| `/dsu`, `/dsu options` | Opens the settings |
| `/dsu unlock`, `/dsu lock` | Unlocks every Dyre's AddOn's frames to drag them, and locks them again |
| `/dsu reset` | Moves the display and the lockout timers back to their default places |
| `/dsu debug_shield` | Diagnostics: the absorb APIs, which AddOn draws the ring, each shield, and the icon row |

`/shieldsup` works the same, in case another AddOn uses `/dsu`.

## Compatibility

For World of Warcraft: Forever 1.60.1 (tested on build 70450, Interface
16001) and World of Warcraft Classic Era 1.15.9 (tested on build 70003). If
a client update removes an API it needs, it says so in chat and the display
stays off.

On Classic Era the game gives AddOns no absorb amount, so the crescent's
number starts from the shield's base absorb for its rank (without spell
power, so a little under the real one) and goes down with what the combat
log says each hit absorbed; a shield of a rank it doesn't know drains with
its time left, with no number. The sound when a shield ends doesn't play
there yet: Classic Era has no way for an AddOn to ask for it.

**Verified in client:** Dyre's Shields Up loads and works on a Paladin, and
Forever uses Classic's spell IDs for the Paladin bubbles (Divine Shield,
Divine Protection, Blessing of Protection), which draw the gold innermost
crescent. With Mage Tools Forever and Warlock Tools Forever, which run this same shield
display: the crescent tracks the absorb total and its number, the icon row
shows each shield up, Mana Shield's inner crescent drains with time and
empties as the buff ends, and Forever uses Classic's spell IDs for Mana
Shield, Fire Ward, and Power Word: Shield (a Priest's shield on a Mage showed
correctly).

**Not yet verified in client:** a Priest casting Power Word: Shield on
themself, Warlock shields (Shadow Ward, Sacrifice), the break sound, the
ring dropping at zero absorb in combat, and the Weakened Soul and Forbearance timers. [TESTING.md](TESTING.md) has the
checklist.

WowUp users (2.24.0 or later): install from the repository URL; GitHub releases
carry the Forever metadata WowUp needs.

## Support

Dyre's AddOns are free. If you enjoy them, you can support them on Ko-fi: https://ko-fi.com/dyre_janelle

## License

MIT. See [LICENSE](LICENSE).

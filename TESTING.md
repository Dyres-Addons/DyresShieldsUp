# Testing

## Method

1. **Pinned source review.** Client behavior is read from Blizzard's FrameXML
   and generated API documentation at Gethe/wow-ui-source commit
   `943764493e6b16d63ded3ab304150d1f05e58b57` (`1.60.1.70338`); the client
   checks ran on build 70450, Interface 16001. Source establishes declared
   APIs, templates, and code paths, not operational behavior.
2. **Automated mock tests.** `tests/run.lua` exercises commands, saved
   settings, the shield display for each class, the settings page, and the
   election among AddOns shipping Shield.lua against a minimal mock of the
   client. Mocks model secret values as values that raise errors on
   comparison, concatenation, indexing, or printing.
   The suite loads the real Dyre's Toolkit from `../DyresToolkit` when that
   checkout is there, else the copy in `tests/toolkit` (as in CI). No test
   compares shared files across repositories.
3. **In-client checks.** The checklist below covers everything mocks cannot.

```sh
.tools/luarocks-3.13.0-win32/win32/lua5.1/bin/lua5.1.exe tests/run.lua
.tools/luarocks-3.13.0-win32/win32/lua5.1/bin/luac5.1.exe -p Commands.lua Core.lua Shield.lua Options.lua tests/run.lua
.tools/python-3.13.7/python.exe -m unittest discover -s tests -p 'test_*.py'
```

Tooling: portable Lua 5.1 (LuaRocks 3.13.0 Windows bundle) and the official
python.org 3.13.7 embeddable archive under the ignored `.tools/` folder (copied
from Mage Tools Forever); CI uses ubuntu-24.04's `lua5.1` package and native
`python3`.

## Source findings

- `UnitGetTotalAbsorbs` has `SecretReturns = true` (always secret);
  `UnitHealthMax` has `SecretWhenUnitHealthMaxRestricted`.
  `UNIT_ABSORB_AMOUNT_CHANGED` carries the unit. `StatusBar:SetValue`,
  `SetMinMaxValues`, and `SetStatusBarColor`, `FontString:SetText`,
  `Region:SetAlpha`, and `AbbreviateNumbers` declare
  `SecretArguments = "AllowedWhenTainted"`, read here as accepting secrets from
  AddOn code; curve objects' `Evaluate` (`AllowedWhenUntainted`) does not.
- AuraContainer `includeSpellIDs` is a set, `{[spellID] = true}`
  (Blizzard_CustomAuraContainer.lua: "Map of permitted spell IDs").

## Found in client

With DSU, MTF, and WTF, when all three shipped the same Shield.lua, so these
carry over:

- A list in `includeSpellIDs` matched nothing; the set shows the icons.
- Forever's shield buffs carry Classic IDs: Mana Shield 1463, Fire Ward 543,
  and Power Word: Shield (a Priest's shield on a Mage showed in its color).
  Fire Ward's aura points matched `UnitGetTotalAbsorbs`; Mana Shield's buff
  has no points and is not in the total.
- DSU on a Paladin: Forever's bubbles carry Classic IDs (Divine Shield 642,
  Divine Protection 498, Blessing of Protection 1022) and draw the gold
  innermost crescent.
- The AuraContainer icons' `IsShown` is secret to AddOn code, so each shield
  has a fixed spot in the row.
- Own cast events stay readable in combat; aura APIs error in combat for
  AddOn code.
- The minimum-absorb gate (shield display v5) works: a frame anchored to a
  StatusBar's fill texture follows a secret value, and its clipping hides the
  crescent while the fill is empty. A Paladin's Seal of Righteousness shield
  no longer flickers the ring (confirmed on a Paladin).
- The break sound: the client plays no game sound by path (RaidWarning.ogg
  stayed silent); an AddOn's own file plays, also through `AddAuraSound`
  with trigger Removed when Blessing of Protection runs out.

### Open client questions

1. Whether `SetAlpha` with the secret absorb hides the crescent at 0 in
   combat.
2. Whether the break sound plays when a shield breaks from damage in combat.
3. Which order the client loads MTF, DSU, and WTF in, which decides the ring's
   owner on equal versions.

## In-client checklist

- [ ] `/dsu` opens Options > AddOns > Dyre's Shields Up; the login banner
      shows the version and Dyre, on any class.
- [ ] As a Priest: Power Word: Shield on yourself shows the white crescent,
      empties as you take damage, also in combat, and drops the moment it is
      used up; its icon shows under the number; `/dsu debug_shield` names it.
- [ ] In a battleground (Forever), out of combat: a shield cast before the
      fight shows and stays after combat ends; `/dsu debug_shield` says
      `auraRestriction=PvPMatch aurasHidden=true` during the match and
      `auraRestriction=nil` after it, when a gone shield hides the ring.
- [ ] As a Warrior or Rogue: another player's Power Word: Shield shows; any
      other absorb shows in gold for 30 s.
- [ ] A Paladin's Blessing of Protection on you draws the gold innermost arc
      and its icon, also in combat; as a Paladin, Divine Shield and Divine
      Protection do too. `/dsu debug_shield` confirms the IDs.
- [ ] As a Mage, Ice Block draws the pale ice innermost arc and its icon, in
      and out of combat, drains over 10 s, and both go when it ends or is
      cancelled; `/dsu debug_shield` confirms ID 11958.
- [ ] As a Paladin with Seal of Fury up (cast out of combat and in combat),
      its tiny shield on each melee hit never shows the crescent, in or out
      of combat. `/dsu debug_shield` shows `minimumAbsorb` and
      `sealOfFury=true`; with no Seal of Fury, `sealOfFury=false`.
- [ ] Power Word: Shield (your own and another Priest's) stays shown, the
      crescent and the number, until its last point, in and out of combat.
- [ ] Without Dyre's Sounds, the display works and turning the break sound on
      says once in chat to install it; with it, the sound list shows Dyre's
      Picks and the imp sounds, and the chosen sound plays when a shield ends.
- [ ] Shield section (Toolkit 2.17.0, with an MTF or WTF that draws it): on
      the host's Shield page, every DSU setting shows (the three switches,
      the sound, the three sizes, Reset size) with no Lua error; each change
      there moves the ring at once and shows on DSU's own page, and the
      other way round. With the toolkit older than 2.17.0, the host shows its
      link and DSU's page is unchanged.
- [ ] Greying (Toolkit 2.17.0, sections version 3): "Shield display" sits on
      the host's top page, the other rows on its Shield page. With "Shield
      display" off, every row under it (and Reset size) is greyed, on DSU's
      page and on the host's Shield page; Sound is greyed also while "Sound
      when a shield ends" is off. Turned on again, they work at once.
- [ ] Reset size's row label (1.6.1): "Shield display" on MTF's and WTF's
      Shield pages, "Dyre's Shields Up" on DSU's own page.
- [ ] Settings: the switches, number, size slider, and break sound work;
      "Unlock to move it" and `/dsu unlock` show the full sample to drag;
      unticking or `/dsu lock` locks it, and the switch and commands stay in
      step; `/dsu reset` puts it back.
- [ ] Locked, clicks on the world pass through the display.
- [ ] With Mage Tools Forever on a Mage: one ring shows (MTF's), DSU says once
      that MTF shows it, and `/dsu unlock` points to MTF's settings. On a
      Priest with MTF installed, DSU's ring shows.
- [ ] With Warlock Tools Forever on a Warlock: one ring shows, and the other
      AddOn says which one draws it.
- [ ] The AddOn list shows DSU under Dyre's Toolkit; DSU's page is Options >
      AddOns > Dyre's AddOns > Shields Up, and `/dsu` opens it (in combat, the
      toolkit says it opens out of combat).
- [ ] After updating from 1.0.0, the shield display is where it was and the
      same size.
- [ ] Display size: dragging the slider grows and shrinks the crescents
      (Mana Shield's and the bubbles' too) from their center, without
      drifting, while the number and the icons keep their size and stay under
      the crescent's foot. Text size and Icon size change only the number and
      only the icons. Each gold mark sits at 100%, and Reset size puts all
      three back. Sizes and place are kept after `/reload`.
- [ ] "Crescent side" (Forever and Classic Era): Right looks as before the
      update. Left moves the display to the same spot across the screen and
      curves like "(". Both shows "(" and ")", with one number and one icon
      row in the middle. Unlocked, all three crescents show on each side
      shown, inside one outline.
- [ ] With Both, an absorb shield, Mana Shield, and a bubble drain from the
      top down at the same pace on each side, in the same colors, and both
      sides end together. On Forever the timed ones are two of the game's own
      aura containers.
- [ ] Change the side in combat with an absorb and a timed shield up: each
      side shows the right amount at once, with no error and no "blocked"
      message.
- [ ] Sides and places: drag Right, Left, and Both to different places, then
      switch between them, change Display size, and `/reload`. Each place
      comes back. With Both, Display size changes each crescent around its
      own center and the gap stays open at 50% and 150%. `/dsu reset` uses
      the default place of the side shown.
- [ ] Arc ring (Dyre's Toolkit 2.30.0, Forever and Classic Era): the
      crescents sit around your character, Right at its right, Left at its
      left, Both on each side, with the number under the shown crescent's
      foot (in the middle with Both). `/dsu unlock` shows the ring's one
      outline ("Arcs") with the shield sample inside; dragging it moves the
      shields and the proc arcs together. "Arc size" on DSU's page sizes all
      arcs, and Text size and Icon size still change the number and icons.
      With proc arcs on too, the proc arcs sit outside the shields, not on
      them. `/dsu debug_shield` says `lane=true`.
- [ ] Arc ring first login: a character whose shield display you had dragged
      keeps its crescents where they were (unless the proc arcs took the ring
      first). Turn "Shield display" off: the proc arcs move in; on: they move
      out (in combat, after combat). `/dsu reset` puts the ring back under
      your character.
- [ ] Arc ring, Forever: a timed shield and an absorb drain on both sides
      with Both, and a side change in combat gives no error or "blocked"
      message.
- [ ] "Show shield icons" off hides the icon row under the number, in and
      out of combat, with no gap, and the unlocked sample's icons too; Icon
      size greys the moment it is clicked, on DSU's page and on MTF's and
      WTF's Shield pages; on again, the icons come back at their size.
- [ ] Lockout timers frame: `/dsu unlock` shows its sample left of your
      character (a large icon with "15" and "You", two rows under it) with
      the outline "DSU: Lockout timers"; drag it, set Timer size, lock, and
      `/reload`: the place and size are kept. `/dsu reset` puts it back.
      Locked, it never blocks clicks.
- [ ] Forbearance, as a Paladin: Divine Protection out of combat shows the
      large Forbearance icon with a sweep and the seconds counting down, and
      "You", for 1 minute; it stays after the bubble ends and the frame hides
      when Forbearance goes. The same in combat (from the cast). Divine
      Shield and Templar's Bulwark do the same. If the seconds are missing,
      check the game's "Show numbers for cooldowns" option
      (countdownForCooldowns) and report it. With Sacred Duty 2/2,
      Forbearance lasts 50 s; the first one after login, cast in combat, may
      show 60 s until one is read out of combat (then `/dsu debug_shield`
      shows `forbearance:50(read)`), and every later cast shows 50 s.
- [ ] Weakened Soul, as a Priest in a party, in combat: Power Word: Shield on
      a party member adds a row with their name and 15 s; on yourself, the
      top line. Shield three members: the rows are shortest first. A cast
      that fails adds nothing. After combat the rows match the debuffs
      (another Priest's shield on a member counts; one dispelled is gone).
- [ ] Target: target a friendly player with a lockout: their timer takes the
      top line with their name, and yours moves to a row. A hostile target
      (an enemy Paladin's Forbearance) shows nothing. "Also on your target"
      off keeps you on top; "Group members" off hides the rows.
- [ ] Power Word: Shield on yourself by name (target yourself, or solo), in
      and out of a party or raid: only the "You" line shows Weakened Soul,
      never a row with your own name; `/dsu debug_shield` lists one timer for
      you.
- [ ] Default places: a character with no DSU save shows the ring below and
      right of the character and the lockout timers right of it, on the
      center line. A character that had DSU before, and never dragged them,
      keeps the ring a little right of the character and the timers left of
      it. `/dsu reset` moves both to the new places, and they stay there after
      `/reload`.
- [ ] On a Warrior with another Priest's shield, the frame never shows, and
      the three lockout rows and Timer size are greyed. `/dsu debug_shield`
      prints the `lockout known=`, `lockout frame`, and `lockout timer`
      lines with no `<SECRET>`.
- [ ] Templar's Bulwark: the steel crescent fills with its absorb and drains
      as it absorbs, its icon shows after Divine Protection's, and both go
      when the buff ends. If the icon is missing, `/dsu debug_shield` lists
      the buff's spell ID (the slot matches 1311015).
- [ ] A tiny absorb (Seal of Fury) shows neither the crescent nor
      the number, at any Text size.
- [ ] `/dsu unlock`, `/dyre unlock`, the minimap button, and "Unlock frames"
      each unlock every Dyre's AddOn's frames with one chat line from the
      toolkit and none from DSU; the shield sample and the toolkit's gold
      outline show and the display takes the mouse; locking any way hides
      them and clicks pass through again.
- [ ] Unlocked, the outline's label reads "DSU: Shields" (Toolkit 2.20.0),
      with no move instructions, and the sample shows 1234 under the crescent,
      not "drag me"; pointing at the ring shows the instructions in a tooltip, and a ring dragged to a screen edge keeps its label
      on screen.
- [ ] The shield display dropped near another Dyre's frame snaps beside it,
      snaps to the grid with "Snap to the grid" on, moves with a
      Shift-dragged group, and keeps its place after `/reload`; `/dsu reset`
      puts it back.
- [ ] The absorb fade still works: the crescent fades out the moment a
      shield is used up, also in combat, and tiny absorbs stay hidden.
- [ ] No BugSack (or chat) errors at login, unlocking, dragging, resizing,
      in combat, or on `/dsu debug_shield`.
- [ ] Settings copy: on a Mage with Mage Tools Forever, after moving its ring
      and changing its size, number, and sound, delete DSU's saved settings
      for that character (WTF\Account\<account>\<realm>\<character>\
      SavedVariables\DyresShieldsUp.lua) and log in: one "Copied your shield
      settings from Mage Tools Forever." line; the ring is where MTF had it,
      at MTF's sizes, with its number and sound; DSU's page shows them.
      `/reload`: no second line. The same on a Warlock with Warlock Tools
      Forever. A character with DSU settings keeps them, with no line.
- [ ] Classic Era and Anniversary: the icon row and the Mana Shield and bubble
      crescents show and go with the buffs, also in combat; the outer
      crescent fills with the shield's amount (or, with no amount from the
      client, drains with the shield's time and shows no number) and goes the
      moment the shield breaks, also in combat; `/dsu debug_shield` says
      `engine=lua`; no BugSack errors.
- [ ] Profile (Toolkit 2.10.0 or newer): on character A, set a size, the
      number off, and a sound, and move the display. On character B, on the
      Toolkit's settings page, copy A's profile: B's display moves and resizes
      at once, the number and sound follow, with no reload popup and no
      BugSack error; DSU's page shows A's values. Copy Defaults: everything
      goes back to 100%, the default place, and the default sound. Export,
      change a size, import the line: the size comes back. In combat, a copy
      is refused.
- [ ] Proc cues moved (1.5.0): on a Mage or Warlock that had DSU 1.4.x
      procs on, one chat line at the first login ("Proc arcs and sounds
      moved to Dyre's Buff Reminders."), never after a `/reload` or the next
      login; a Priest gets none. No DSU arcs, no proc sounds from DSU, no
      Procs rows, and `/dsu debug_procs` shows the usage. With Dyre's Buff
      Reminders 1.13.0: its proc arcs and sounds show with the choices made
      in DSU 1.4.x, and DSU's "Proc cues moved to Dyre's Buff Reminders"
      button opens its page. Without it, the button is greyed and its
      tooltip says to install it. The shields work as before.
- [ ] With Dyre's Toolkit disabled (or older than 2.0), DSU stays off and
      says once to install it from CurseForge.
- [ ] With an MTF or WTF that ships Shield.lua v10 on a Mage or Warlock
      without DSU: changing its display size keeps the ring's center.

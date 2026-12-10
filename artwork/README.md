# Dyre's Shields Up logo

Original vector artwork: a gold-edged heater shield with a deep blue face, a
radiant gold star and orb at its heart, beside a segmented crescent of shield
light that drains from the top, as the display does, with a thinner timed
crescent inside it, on a rich dark-brown background. It shares its frame and
colors with the Mage Tools Forever, Warlock Tools Forever, Weapon Sets
Forever, and Weapon Skills Forever logos. The design has no font or
external-image dependencies.

- `dyres-shields-up-logo.svg`: editable, resolution-independent source.
- `dyres-shields-up-logo.png`: 1024 x 1024 PNG master.
- `dyres-shields-up-logo-512.png`: 512 x 512 PNG for square project images.

The PNGs are rendered from the SVG with headless Chrome, for example:

```sh
chrome --headless=new --hide-scrollbars --window-size=1024,1024 --force-device-scale-factor=0.5 --screenshot=dyres-shields-up-logo-512.png dyres-shields-up-logo.svg
```

Use these files for project pages and distribution branding. Keep this directory
out of the runtime release ZIP; the TOC uses a built-in client icon
(Spell_Holy_PowerWordShield).

## Screenshots

- `screenshots/priest-shield-cover.png` (2026-12-08, the featured image on
  CurseForge; Dyre's Priest on WoW: Forever, converted from his WebP to PNG
  with the Windows image codecs, 796 x 900): a fresh Power Word: Shield as
  the full white crescent beside the character, 48 left to absorb, its icon
  under the number, inside the game's gold shield effect; top right, the
  lockout timers frame with Weakened Soul at 8 s for "You".
- `screenshots/shield-display.png`: the shield display with its crescents,
  absorb amount, and shield icons (captured by the author on the Forever beta
  client with Mage Tools Forever, which draws the same display).
- `screenshots/sacrifice-shield.png` (2026-11-27): a Warlock's Voidwalker
  Sacrifice: the purple crescent, 321 left to absorb, the Sacrifice icon
  above, and the Voidwalker at 0%. Cropped to drop Decursive's bar at the
  left, which also cuts the tip of the Voidwalker's horn. Also in Warlock
  Tools Forever's gallery.
- `screenshots/priest-power-word-shield.png` (2026-12-08, Dyre's new
  Priest on WoW: Forever, fighting a Timberling, converted from his WebP to
  PNG with the Windows image codecs): Power Word: Shield as the white
  crescent beside the character, drained to its lower segments with 11 left
  to absorb, its icon under the number, inside the game's gold shield
  effect; above, the lockout timers frame with Weakened Soul at 7 s for
  "You" only. Taken with Shield.lua version 17. It replaced the first shot
  of the day, which showed the player twice (as "You" and as a group row),
  the bug version 17 fixed. Dyre's Threat and Combat Tools' range bar and
  the game's "Absorb" text are in the shot too.

Retake a screenshot when the feature it shows changes visibly.

This artwork is covered by the repository's MIT License. Copyright (c) 2026
Dyre. Include the applicable license notice with distributed copies.

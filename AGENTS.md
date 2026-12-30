# Agent Guidelines

## Project purpose and scope

Dyre's Shields Up (DSU, `/dsu`) is a World of Warcraft: Forever AddOn that
ships the shared shield display from Mage Tools Forever (MTF) on its own, for
any class (author-approved: a Priest in the author's group asked for it).
Shields only: the proc overlays (arcs and sounds), here in 1.4.x, moved to
Dyre's Buff Reminders in 1.5.0 (Dyre, 2026-11-20: DBR is "a better fit for
all buffs/procs ... This lets DSU focus on managing just absorption shield
rendering"). Keep this feature set; do not add speculative features or
frameworks without agreement.

Naming (author-approved): renamed from Shields Up Forever (SUF, `/suf`)
before its CurseForge release. The title starts with "Dyre's", so players
can find all of the author's AddOns by searching for it. The apostrophe is
only in the title: the folder, TOC, repository, saved variables, and globals
use `DyresShieldsUp`. Commands `/dsu` and `/shieldsup` (the author's
backup), chat prefix `DSU:`. Listings say plainly that it is for WoW:
Forever.

### Shield.lua is shared (author-approved, important)

- Shield.lua and Textures/ShieldArc.tga, ShieldArcInner.tga, and
  ShieldArcInnermost.tga (built by scripts/build_arc.py, as their mirror
  images, the same names with "Left") were shared with MTF
  and Warlock Tools Forever (WTF). Since MTF 1.2.0 and WTF 1.3.0 only DSU
  ships them; older copies still elect one ring through the registry, so a
  behavior change still bumps `VERSION`. No test compares copies across
  repositories (author: "that's a stupid thing to test for a shared
  resource"). Keep DSU's own needs in Core.lua and Options.lua.
- Its whole interface: `ShieldDisplay.Initialize({settings, report,
  unlockHint, missingSounds, layout})`, `Sanitize` (it owns its defaults, the lock included),
  `SanitizeScale` and the scale constants, `SIZE`, `DEFAULT_PLACE`,
  `DEFAULT_BREAK_SOUND`, `SanitizeBreakSound`, `SoundChoices`, `SetupSoundMenu`,
  `PreviewBreakSound`, `Refresh`,
  `ApplyBreakSound`, `ResetPosition`, `ReportDebug`, `IsOwner`,
  `OwnerAddOn`, `KnowsLockout` (v15), and `LOCKOUT_WIDTH`,
  `LOCKOUT_HEIGHT`, `LOCKOUT_PLACE`, and `layout.adoptLockouts` and
  `resetLockouts` (v16), and `SIDES`, `DEFAULT_SIDE`, `PAIR_OFFSET`, and
  `FrameWidth` (v18), and `layout.lane`, `layout.release`, `LANE_OFFSET`,
  `LANE_INNER`, and `LANE_OUTER` (v19).
- Scope (author-approved): Shield.lua stays as it is. Its icon row holds the
  player's own class's shields (`class` on each entry), then the shared ones
  (Power Word: Shield, Blessing of Protection). Class shields only land on
  their caster, so every class already sees every shield that can be on it;
  a Priest's row is Power Word: Shield and Blessing of Protection. Classic
  Priests have no other absorb, so there are no Priest entries.
- Duplicates reconcile to one ring through the global `ShieldForeverRegistry`:
  each copy registers as its file loads and takes part once its AddOn calls
  `Initialize` (MTF only on a Mage, WTF only on a Warlock, DSU on any class).
  The newest `VERSION` draws, the first registered on a tie; the others draw
  nothing and say once which AddOn shows it. DSU's settings then do nothing,
  so `/dsu unlock`, `lock`, `reset`, and `options` say which AddOn to use
  (`DSU.ShownElsewhere`).
- The display's rules, from MTF's AGENTS.md (keep them): `UnitGetTotalAbsorbs`
  is always secret and is only passed, unread, to `StatusBar:SetValue`,
  `SetMinMaxValues`, `AbbreviateNumbers`, `FontString:SetText`, and
  `SetAlpha`; never compare or do math on it. Aura APIs error in combat; read
  buffs only out of combat. The icon row is a Blizzard AuraContainer with
  `includeSpellIDs` as a set; icons' `IsShown` is secret, so each shield has a
  fixed spot. The frame is plain (not secure), locked by default, and takes the
  mouse only while unlocked.
- Version 4 (with MTF and WTF): each crescent texture spans its own height (scripts/build_arc.py
  stretches it; Shield.lua's `*_SPAN` constants match, checked by a Python
  test), and every crescent texture and bar is drawn at that height. A
  StatusBar fills its whole height, so across the full square a timed bar
  emptied a segment or more before its buff ended (found in client; the
  fix confirmed on a Mage).
- Version 5 (with MTF and WTF; found in client): absorbs
  under the larger of 25 points and 5% of max health (25 when max health is
  secret) never show; a Paladin's Seal of Righteousness proc, 10-20 points,
  flickered the ring. The absorb cannot be compared, so a hidden gate
  StatusBar, one point wide and ending at the minimum, takes it as its value,
  and a clipping frame anchored to the gate's fill holds the crescent and the
  number (confirmed on a Paladin). Fixed constants, no setting.
- Version 14 (a player's report, InevitableHawk on CurseForge, 2026-12-04:
  Power Word: Shield "disappearing before the shield is broken all the way"):
  the v5 minimum hid every shield in its last 5% of max health (a fifth of
  a rank 10 Power Word: Shield at 4000 health). The tiny absorbs come from
  Forever's Seal of Fury (Dyre: a few points with every melee hit; v5 called
  it Seal of Righteousness), so the v5 minimum holds only while that seal is
  up (Dyre, 2026-12-04: gate on the seal, not the class); any other time the
  gates' minimum is 1 point, so every absorb shows to its last point. The
  seal: its cast (`UNIT_SPELLCAST_SUCCEEDED`, by name, every rank in
  `SEAL_OF_FURY`, Dyre's Buff Reminders' IDs) turns it on, also in combat;
  `CheckBuffs` sets it from the buff whenever buffs are readable. Another
  seal or a Judgement in combat leaves it on until buffs are read again.
  `/dsu debug_shield` prints `sealOfFury`. Not yet checked in client.
  The 25 points are the player's (`shield.furyMinimum`, 5-200 step 5,
  default 25, in the profile; the "Seal of Fury minimum" slider, greyed for
  other classes; Dyre, 2026-12-18, after dyne221 on CurseForge saw the seal's
  shield flicker). The 5% of health still wins when it is larger and readable.
  Durations (same version): a shield's end comes from its buff whenever
  buffs are readable; `seconds` in `SHIELDS` (each spell's longest Classic
  rank) is only the end from a cast until the buff is read. A cast never
  shortens an end read from the buff (the buff can be read first), and a buff
  still up with no end to read never keeps an end that has passed.
- Version 15 (a player's request on CurseForge, InevitableHawk; Dyre,
  2026-12-05: in DSU, not DBR, because it belongs with the shield; then "Add
  both now"): lockout timers. `LOCKOUTS`: Weakened Soul (6788, 15 s, from
  Power Word: Shield) and Forbearance (25771, 1 min, from Divine Shield,
  Divine Protection, Blessing of Protection, Templar's Bulwark), both debuffs, on Wowhead
  Forever as in Classic, found by name (`HARMFUL`). A second lockout is a
  `LOCKOUTS` row. v15 drew them as engine slots in the icon row; v16
  replaced that (below).
  - Templar's Bulwark (Forever 1.60.1, a Protection talent; 1311015 on
    Wowhead Forever, one rank; an absorb of your maximum health for 8 s that
    applies Forbearance; Dyre, 2026-12-05): a PALADIN absorb shield in
    steel {0.72, 0.78, 0.92}, after the bubbles in the icon row, and a cast
    in Forbearance's `casts`. The ring reads the absorb total and finds the
    buff by name; the icon slot matches 1311015 only. Not yet checked in
    client.
  - A lockout is yours when you know any rank of a spell in its `casts`
    (`KnowsLockout`, `IsPlayerSpell`), not by class; `EnsureLockouts` marks
    it at login or on `SPELLS_CHANGED` and reads everyone's debuffs then.
    A lockout that is not yours gets no timer, so a Priest with Forbearance
    on him sees nothing.
- Version 18 (a player's request on CurseForge, 2026-12-16: "the crescent sits
  on the left side of the character, curving like "(" instead of ")""; then
  Dyre, 2026-12-16: "give 3 options: right (default), left, or both"):
  "Crescent side" (`shield.side`, "right", "left", or "both"; in the profile).
  - Shield.lua draws two halves (`frame.halves`, right and left), each with
    every crescent: track, bar, Classic time bar, timed slots, and sample.
    `ApplySide`, from `Refresh`, shows one or both. The left half's textures
    are files of their own ("Left"), not texture coordinates: a StatusBar sets
    its texture's coordinates itself as it fills. Both fill from the bottom.
    `Halves(name, method, ...)` makes each fill call on both, the hidden one
    too, with the values unread. A new crescent is made per half.
  - The timed crescents: an aura button keeps one duration bar
    (Blizzard_CustomAuraButton.lua `SetDurationBar` at the pinned source packs
    one element, so a second call replaces the first; `SetTimerDuration` goes
    to that one), so each half has a container and slots of its own. The bar
    must sit inside its button (`ValidateInboundScriptObject`). A hidden
    container drops its events and reads all auras again as it shows
    (Blizzard_AuraContainer.lua OnShow, OnHide), so only the halves shown
    cost anything. Not confirmed in client: two containers with timed bars
    for one aura, and a half shown in combat.
  - The number and the icon row show once. On both sides they sit in the
    middle between the two feet, at the height they have on one side, so
    neither side owns them and the shields are not listed twice.
  - On both sides the ring is one widget, so it drags, snaps, and outlines as
    one pair. `measure` gives the toolkit its width (`FrameWidth`). Each
    side's center is `PAIR_OFFSET` (129, the default place's x) from the
    middle in UIParent units at every Display size, as alone: the crescents
    grow around their own centers and the pair never closes in.
  - Core.lua moves the ring (`DSU.SetSide`). Each choice has its own place:
    the one you leave is kept in `shield.places[side]` (the center from the
    screen's, in UIParent units, so a size change in between moves nothing).
    The first time, left and right go to the same spot across the screen's
    middle, unless the ring is on the wanted side already; both goes to its
    default (x 0, the same y), which is the two default places at once and
    clear of the lockout timers' old and new default places. The place is
    read from the anchor, not `GetCenter` (the toolkit's Layout.lua `Center`:
    taint), and written in the toolkit's CENTER on BOTTOMLEFT form. `/dsu
    reset` uses the shown side's default and forgets the other places; the
    toolkit's own default is the right side's, so `SanitizeDB` writes the
    side's into a save with no place. No Toolkit change.
  - A test build's `mirror` and `otherPlace` (never released) are read once
    as "left" and the other side's place.
  - The lockout timers do not move.
- Version 19 (Dyre, 2026-12-17: "What if the toolkit managed a shared 'Arc
  rendering widget' that the user places one time, and every 'arc' shaped
  'thing' gets a 'lane'... the user has one box to move, position, and
  size"; then yes to DSU's shields in their own lane, in DSU's next release).
  Dyre's Toolkit 2.30.0's arc ring (its AGENTS.md "Arc ring"; feature test
  `ARC_RING_VERSION == 1`, with `ArcLane` and `AddArcRingSettings`).
  - `layout.lane()` gives the shields lane's frame (a plain frame of the
    toolkit's, 2 x 140 square, centered on your character; the ring sets its
    scale). The display is made on it, 160 square, centered, scale 1, and is
    never re-anchored (`frame.inLane`). It counts as adopted: the display
    never places, scales, drags, outlines, or saves it, nor sets its mouse.
  - Geometry: in the lane each half's square sits `LANE_OFFSET` (77.5: 62
    texels at 160 per 128) out to its own side, whichever side shows, so the
    ring's center is 2 texels from the square's left edge. Level with it the
    crescents reach 77 texels (the innermost's inside) to 118 (the outer's
    outside), 96.25 to 147.5 units (`LANE_INNER`, `LANE_OUTER`). That is 7.5
    past the toolkit's lane, 89 to 140, on purpose (1.12.0; Dyre, 2026-12-29):
    the proc arcs' art leaves the room. The crescents curve less than the
    ring: scripts/build_arc.py draws them around `CENTER_X` -72.
  - The number's foot: under the shown crescent's foot (125.5 out), or at 0 with
    both sides. The number and the icon row keep `textScale` and `iconScale`
    against the display's scale (1), so they grow with the ring's Arc size.
  - Core.lua: `DSU.ArcRingToolkit` decides at login. `ArcLane` calls
    `ArcLane("shields", {adopt})` once DSU draws: `adopt` only for a saved
    place (a ring never moved starts at the ring's default), moved by the
    half's offset (`-sign * LANE_OFFSET`; none with both) so the crescents
    stay put, and the saved `scale`. The ring takes only the first adopt (the
    proc arcs' or DSU's). `DSU.UpdateLane` (from `RefreshShield`, so from
    settings only, and at the lane's start) sets the lane active while
    "Shield display" is on and DSU draws the display: any character can wear
    another player's shield, so no class or spell decides. `layout.release`
    (from the display's `Stop`) turns it off. The lane's `OnUnlock` sets
    `locked` and refreshes (the sample). `/dsu reset` resets the ring's place
    (`ResetPosition` on the ring widget) and the lockout timers.
  - No ring widget of DSU's is made. Options.lua: the ring's "Arc size" row
    (`AddArcRingSettings`, owner "DSU", the host's prefix on a host page,
    greyed with the display) takes Display size's place; Text size, Icon
    size, and their Reset size (`AddHostSizes` with two names) stay DSU's.
  - Places: `position`, `places`, and `scale` stay saved but unused while the
    ring is there; with an older toolkit (no `ARC_RING_VERSION`), the ring is
    DSU's own widget as in version 18.
  - The lockout timers keep their own widget. At their new default (245, 0)
    they are clear of every side in the lane; at the older default (-200, -20)
    the left crescent can overlap them (Left and Both only).
  - Not confirmed in client.
- Version 17 (Dyre, 2026-12-08, screenshot
  artwork/screenshots/priest-power-word-shield.png: his own Priest showed as a
  group row beside "You", "you shouldn't be in the 'others' list"). Cause: on
  Forever UnitName's second value is the surname, not a realm (Dyre's Toolkit
  AGENTS.md, "Profiles"), so `UnitKey("player")` is "First-Last", while
  UNIT_SPELLCAST_SENT names the target "First Last" (the probe in Shield.lua).
  `CastTarget` matched neither the key nor the short name, so the cast's timer
  kept "First Last" as a second person. The same split hit group members (a
  read timer "Bryn-Ashvale", a cast timer "Bryn Ashvale"). Now: `IsSelfName`
  (the rules of WTF's whisper check, written here, not copied: "First",
  "First Last", "First-Last"; a last name must match UnitName's or
  UnitFullName's second value, unless neither gives one; secret names never
  compared) sends every name that means you to `UnitKey("player")`; a full
  name matches a unit's key with spaces and hyphens taken out (`Squash`); a
  first name alone matches only when one person in the group or target has
  it, so two members named alike never share a timer. A cast name matched to
  no one is kept as given (`named`), and `LiveTimers` moves such a timer into
  yours when it turns out to be you, the later end kept. `/dsu debug_shield`
  prints each timer's key, not its short name.
  Also in v17 (one unreleased version), the default places (Dyre, 2026-12-08:
  "make these the defaults for new players", his places on his Priest, Dyre
  Shadow, on a 2133.33 x 1200 UI): `DEFAULT_PLACE` CENTER/CENTER +129, -196
  (was +20, -20) and `LOCKOUT_PLACE` CENTER/CENTER +245, 0 (was -200, -20),
  both right of your character. The toolkit saves a place only on a drag
  (Widgets.lua `RegisterMovable`'s save; `ResetPosition` sets it to nil), so
  a save with no place shows the default. DSU's Core.lua keeps old players
  where they were, as DDT 1.10.0 keeps its old look: `SanitizeDB` writes
  `DSU.OLD_PLACES` into `position` and `lockoutPosition` when they are
  missing from a save that already had a `shield` table, once
  (`db.placesKept`, a profile key, set on every save after); a new save (no
  `shield` table) gets the new places. So `/dsu reset` and profile Defaults
  (the toolkit sanitizes an empty table) use the new places. A first login
  that copies MTF's or WTF's ring with no place writes the old ring place.
  A host other than DSU gets the new defaults with no such step.
- Version 16 (Dyre, 2026-12-05, approved design): the lockout timers are a
  frame of their own that DSU draws (`CreateLockoutFrame`,
  `shield.lockFrame`, also `ShieldDisplay.lockFrame`), not engine slots.
  Why: in client the engine slot never drew (Dyre's debug: slot made, ID
  25771 matched, 8 s left, holder shown, every button value secret; nothing
  showed with Forbearance up for 36 s), and a tiny icon in the icon row was
  too small to see anyway. No AuraContainer for lockouts, no spot in the
  icon row.
  - The frame (`LOCKOUT_WIDTH` x `LOCKOUT_HEIGHT` at 100%, default place
    `LOCKOUT_PLACE`, right of your character since v17): a top line, a large icon
    (`LOCKOUT_ICON`) with a Cooldown sweep and the client's countdown
    numbers (`SetHideCountdownNumbers(false)`; `SetCountdownFont` when the
    client has it) and a label; under it up to `LOCKOUT_ROWS` rows (a small
    icon with the same cooldown, and the name). The top line is your
    friendly target's timer when it has one and `lockoutTarget` is on, else
    yours ("You"); the rows are every other live timer, shortest first,
    when `lockoutGroup` is on. Rows move up when there is no top line. The
    frame shows only while a timer shows, or as the unlocked sample (a still
    "15", "You", and two sample rows), and hides when the last ends. Lines
    and cooldowns take no mouse; no OnUpdate, no ticker, no sound.
  - A widget host passes `layout.adoptLockouts(frame)` (and
    `resetLockouts(frame)`, called by `ResetPosition`); DSU's Core makes it a
    toolkit widget (key `lockouts`, title and hint "Lockout timers", store
    `DyresShieldsUpDB.shield` with keys `lockoutPosition` and
    `lockoutScale`, `sizes.scale`, mouse "unlocked"). Its onUnlock sets
    `locked` as the ring's does, whichever the toolkit calls first. Without
    one it sits at `LOCKOUT_PLACE` and never takes the mouse.
  - Timers (`shield.timers`, by "person:lockout"): person is "Name" or
    "Name-Realm" (`UnitKey`, from `UnitName`; a secret name is no person).
    Out of combat (`CanReadAuras`: not `AurasHidden`), `ReadLockouts(unit)`
    reads each known lockout by name on that unit and sets the real end and
    length, or drops the timer once the debuff is gone. `ReadAllLockouts`
    reads you, your party (party1-4) or raid (raid1-40), and a friendly
    target, at login, `PLAYER_REGEN_ENABLED`, `GROUP_ROSTER_UPDATE`,
    `ADDON_RESTRICTION_STATE_CHANGED`, and a lockout newly known. One unit's
    `UNIT_AURA` reads that unit (`CheckLockoutUnit`): player and target on
    the main frame, party and raid units on `groupEvents`, a frame of its own
    that takes every unit's `UNIT_AURA`.
  - In combat: `UNIT_SPELLCAST_SENT` (unit "player" only; the client also
    sends it for "targettarget") gives the cast's target name, readable in
    combat (Dyre's probe on Forever: "player Dyre Straytes 1026 false");
    a spell only for yourself gives nil ("player nil 1311015 false"), which
    is you. `OnCastSent` keeps it by cast GUID (at most `MAX_PENDING`), and
    by spell ID for a secret GUID; a secret target is kept as unknown.
    `UNIT_SPELLCAST_SUCCEEDED` with the same readable GUID (only a secret or
    missing GUID goes by spell, so a failed cast's SENT never names another
    cast's target) and a spell in a known lockout's `casts` starts that
    person's timer for the lockout's `seconds`; an end read from the debuff
    within `CAST_SLACK` stays. The length is `LockoutLength`: the one last
    read this session from a debuff of yours (`AuraData.duration`, readable
    and above 0, whose `sourceUnit` is "player", or on you with no readable
    source), kept in `shield.lockouts[key].length` (a session value, not
    saved: each login reads it again), else the table's `seconds`. Talents
    change it (Sacred Duty 2/2: Forbearance 50 s for every source; Dyre's
    tooltip, 2026-12-05) and are never read, so the first Forbearance after
    login cast in combat may run 10 s long. `CastTarget` maps the name to you, a group
    member, or your target by full or short name; anyone else keeps the
    name as given. Other players' casts in combat cannot be seen; timers
    already up keep counting down. Each timer schedules one
    `ScheduleRefresh` at its end.
  - Switches: `lockout` ("Weakened Soul and Forbearance"), `lockoutTarget`
    ("Also on your target") and `lockoutGroup` ("Group members", new in
    v16; both under `lockout`), from `Sanitize`, default on. "Shield
    display" off turns the timers off too. The ring no longer stays up for
    a lockout.
  - AuraEngine.lua (DSU's one change to WTF's copy, from v15): a slot with
    no bar or time text never starts the OnUpdate ticker, since a Cooldown
    draws itself (the icon row's slots no longer tick).
  - `/dsu debug_shield` prints `lockout known=... lengths=key:N(read|base)
    switches=... pending=N`,
    `lockout frame shown= visible= adopted= scale= at= top=<label> rows=N`,
    and `lockout timer <name> <key> left=Ns of Ns` per live timer. Every
    value is DSU's own; names are kept only when not secret.
  - Open, not yet checked in client: the client may draw a Cooldown's
    numbers only with the game's "Show numbers for cooldowns" option
    (countdownForCooldowns) on; `UnitCanAssist` and `UnitName` may be
    secret in combat (then the target's timer, or a cast's name match,
    falls back as above).
- Version 6 (with MTF and WTF; found in client): the break sound is one of
  the AddOn's own files in Sounds/, byte-identical in all three, chosen in a
  dropdown under the sound switch (author-approved: a default you can change,
  Fading slow disappear). The client plays no game sound by path
  (RaidWarning.ogg stayed silent), while an AddOn's file plays, also through
  `C_UnitAuras.AddAuraSound` when a buff runs out. Turning the sound on, or
  choosing one, plays it once. The sounds are licensed from Envato
  (Elements and AudioJungle; the author keeps the license files,
  not in Git); they are not under the MIT License.
- Version 8 (with MTF and WTF): no AddOn ships sound files (author-approved:
  one copy for all of Dyre's AddOns). The break sound comes from the library
  Dyre's Sounds (`DyresSounds.RequireContract(1)`; its aura sounds: Dyre's
  Picks and game file IDs), listed as `## OptionalDeps: DyresSounds` and as a
  required dependency (slug `dyres-sounds`) on CurseForge. Interface:
  `SoundChoices()` and `SetupSoundMenu(initializer)` replace `BREAK_SOUNDS`.
  Without the library the display works, a saved choice is kept, and turning
  the sound on says once in chat to install Dyre's Sounds.
  A host with other sounds passes `missingSounds` to `Initialize`, and the
  display calls it instead of its own line, so each AddOn says it once
  (author-approved: one line per AddOn).
- Version 9 (with MTF and WTF): a host may pass `layout = {register,
  beginDrag, endDrag}` to `Initialize` (Dyre's Toolkit's `RegisterMovable`,
  `BeginDrag`, `EndDrag`); the ring registers with it and drags through it,
  so it snaps to the host's other frames and the grid, and the layout's
  `save(position)` stores the position. Without one it drags freely as before.
- Version 10 (shipped first in DSU 1.1.0; MTF and WTF copy it): a widget
  host passes `layout = {adopt(frame), resetPosition(frame)}`. The display
  builds the ring (`SIZE` square, default place `DEFAULT_PLACE`), then calls
  `adopt`; an adopted ring is the host's to place, drag, scale, outline, and
  save, and the display never touches its points, scale, mouse, or movability
  (author's rule: all layout lives in the toolkit). The display still fills
  it, shows or hides it, and shows the sample while the settings say
  unlocked. For any other host (v9's `{register, beginDrag, endDrag}`, or no
  layout), a scale change keeps the ring's center (found in client: a bare
  `SetScale` moved a ring anchored CENTER to UIParent's corner right and up)
  and saves `{CENTER, BOTTOMLEFT, x, y}`, as the toolkit's ResizeFromCenter
  does; only when it is placed and the scale really changed. The ring is
  scaled before it is placed at login, so saved offsets (in its own scaled
  units) land where they were. Shield.lua never names Dyre's Toolkit.
- Version 11 (with v10 in DSU 1.1.0; author-approved: large crescents with a
  large number were disconcerting): `scale` sizes the crescents only. The
  number and the icon row have their own sizes, `textScale` and `iconScale`
  (50-150%, from `Sanitize`), each in a frame scaled by its size over the
  crescents' scale, anchored with no offsets (the number to a point at the
  crescent's foot, the icons to the number), so they follow the crescents
  without growing. The number keeps the opacity frame and has a gate of its
  own (the same one-point range), since the crescent's clip no longer reaches
  below the ring. The engine's slots are never resized: icons and timed
  crescents are separate slots in two AuraContainers, the icons' under the
  icon row's frame, the timed crescents' in the ring (so they grow with the
  outer crescent), each set up only in its initializeFrame. A host without
  part sliders gets the number and the icons at 100%.
- Version 13 (Dyre, 2026-11-28: "a bubble-like arc for mage's ice block"):
  Ice Block (11958, Forever's ID as Dyre's Buff Reminders' chime uses it, 10 s)
  is a Mage bubble: timed, innermost, pale ice {0.8, 0.97, 1}, after Frost Ward
  in the Mage's icon row. Not yet checked in client.
- Version 12 (DSU 1.5.3; a player's report, 2026-11-26: no shields in
  battlegrounds on Forever): while an AddOn restriction that hides auras is
  active (`AURA_RESTRICTIONS`: Encounter, ChallengeMode, PvPMatch;
  `C_RestrictedActions.IsAddOnRestrictionActive`), out of combat too,
  `GetAuraDataBySpellName` returns nothing for buffs that are up (found in
  client by Dyre's Buff Reminders 1.13.2 in an encounter; PvPMatch inferred).
  `CheckBuffs` ended every shield then, so the ring hid out of combat in a
  match. Now `AurasHidden()` (combat, or such a restriction; never on Classic)
  stops `CheckBuffs` and keeps the display shown as in combat, its opacity the
  absorb; `ADDON_RESTRICTION_STATE_CHANGED` reads the buffs again. Map is not
  one (aura reads worked in Deadmines with it). `/dsu debug_shield` prints
  `auraRestriction` and `aurasHidden`.
- Classic Era and Anniversary (not yet released there; found in client on
  Era 1.15.9: the icons and Mana Shield's crescent showed, the outer ring was
  a faint ghost): no engine aura slots, so AuraEngine.lua's plain-Lua slots
  (copied from WTF) draw the icon row and the timed crescents; nothing is
  secret and buffs are readable in combat, so CheckBuffs runs in combat there
  and the ring shows only while a shield is up. The client's absorb total
  stays 0 and the buffs' points are empty there (Era, Fire Ward), so on that
  client only (`PlainClient`, the "lua" engine) `CLASSIC_AMOUNT` picks the
  amount: "auto" (the total when above 0, else `AuraData.points[1]` when it
  carries one, else the log, else the crescent drains with the time left
  through `StatusBar:SetTimerDuration` and shows no number), or "log",
  "points", "time" alone. The log: each rank's base absorb (`BASE_ABSORB`,
  Classic values without spell power, to be checked in client; seeded from
  your cast, or the buff's spell ID for a shield from someone else) less the
  `SPELL_ABSORBED` amounts from `COMBAT_LOG_EVENT_UNFILTERED`, registered only
  on that client for "auto" and "log" (Forever refuses it). A ward's amount
  drops only on its own school's hits.
  Forever never reaches any of it. The size is the most seen since the cast.
- Version 7 (with MTF and WTF; found in client): every crescent is anchored
  to the display itself. In v5 and v6 the outer crescent was fitted to its
  parent, the minimum-absorb clipping frame, which reaches 40 px below the
  display for the number, so it was drawn lower and taller than the inner
  crescents (seen on a Mage with Fire Ward and Mana Shield).

### DSU's own parts (built)

- One settings page, "Shields Up" under Dyre's Toolkit's "Dyre's AddOns"
  (vertical layout, proxy settings on `DyresShieldsUpDB.shield`): Shield
  display, Show the absorb amount, Sound when a shield ends and its Sound
  choice, Show shield icons (`icons`, default on; a CurseForge player's
  request, Dyre, 2026-11-28: "I agree with this one": off hides the icon
  row, the unlocked sample's too, in and out of combat; Icon size greys while
  it is off, found in the layout by its variable, `GreyIconSize`, since
  `AddWidgetSettings` has one predicate for every slider), "Weakened Soul
  and Forbearance" (`lockout`) and under it "Also on your target"
  (`lockoutTarget`) and "Group members" (`lockoutGroup`), all default on,
  greyed until you know a spell that puts one on (Shield.lua Versions 15
  and 16), then the
  toolkit's sliders (`AddWidgetSettings`, 50-150% in steps
  of 5, each with its default mark): Display size (the crescents), Text size,
  and Icon size, and Reset size for all three; labels carry no "(%)", since
  the values show the % sign. Then, on DSU's own page only, the lockout
  timers widget's Timer size and its Reset size (title "Lockout timers"),
  greyed with the lockout switch and until a lockout is known; host pages
  are Mage's and Warlock's, which never have one. While another AddOn draws
  the ring, a greyed slider of DSU's own keeps the saved size.
- The shield settings section (DSU 1.6.0; Dyre, 2026-11-26: class AddOns
  "should surface every setting in the wrapped addon's settings, and just
  pass-through the setting to the wrapped addon"; 2026-11-27: "Fix the
  settings delegation in MTF and WTF"): Options.lua's `BuildShieldSection`
  draws every row above, on DSU's page and on a host's page, through Dyre's
  Toolkit 2.17.0's settings sections (key `shield`; Toolkit AGENTS.md
  "Settings sections"). Core registers it at ADDON_LOADED, after LoadDB (a
  host builds its page at its own PLAYER_LOGIN, which can come first). Every
  variable goes through `ctx.variable`: prefixed (`DYRE_<HOST>__`) on a host
  page, as named on DSU's (`OwnSettingsContext`). Settings are read only in
  get, set, and predicates. Sizes: with the ring a widget, the toolkit's
  `AddWidgetSettings` (on a host page with `opts.variable`, sections version
  2); with no widget yet on a host page (its login came first), or a version
  1 toolkit, `AddHostSizes`: the same three sliders, the toolkit's variable
  names prefixed, and Reset size, writing through the widget once it exists,
  else the saved sizes repaired with `SanitizeScale`. Do not copy the
  toolkit's rows for anything else (lead, 2026-11-27: a copy drifts from its
  default marks, greying, and watch rules). The Reset row's name (1.6.1;
  Dyre, 2026-11-27, from WTF's page: one name per section, as WTF's Crowd
  Control page): "Shield display" on a host page (`opts.resetName`, toolkit
  flag `WIDGET_RESET_NAME`; `HostResetName` for `AddHostSizes`), "Dyre's
  Shields Up" on DSU's page and with an older toolkit. The display is the same
  for every class, so `ctx.class` and `ctx.filter` change nothing. The build
  returns false (the host shows its link) without the Settings API, before
  the saved settings load, or after DSU's login found it cannot run. Not in
  the section: the "Procs moved" link and "Unlock to move it", which belong
  to DSU's page. Without sections (a toolkit older than 2.17.0), DSU's page is
  as before. Not confirmed in client.
- One name (Dyre, 2026-11-27: "the same name used consistently everywhere"):
  "Shield display" (`SECTION_TITLE`) is the switch on DSU's page and on a
  host's top page, and the section's registered title, which hosts read with
  `SettingsSectionTitle` for their sub-page. DSU's page title stays
  "Dyre's Shields Up" (the AddOn).
- Parts and greying (sections version 3; Dyre, 2026-11-27, from his test of
  MTF's Shield page: "when the top-level is off, the settings that are
  controlling a disabled feature should be disabled too. Also, the top-level
  disable for each section should be on the top-level MTF panel"):
  `ctx.part` "master" draws "Shield display" alone (a host's top page),
  "rest" every other row (the host's Shield page), "all" (or none, before
  version 3) both. A row is greyed while DSU does not draw the ring or any
  switch above it is off (`Allowed` with `UNDER_DISPLAY`, `UNDER_SOUND`): the
  whole chain is checked in each row's modify predicate, so it also works on
  a host's Shield page where "Shield display" is on another page. The Sound
  dropdown keeps `SetParentInitializer` to its switch (always on the same
  page). The toolkit's sliders and Reset get the same check through
  `AddWidgetSettings` `opts.modify` (ignored before version 3); DSU's own
  host sliders and Reset (`AddHostSizes`) add it themselves. The greying
  applies on every toolkit; only the sliders from `AddWidgetSettings` need
  version 3 for it.
- Watching (Toolkit 2.17.0 `WatchSettings`, found by DBR): Blizzard checks a
  row's modify predicates again only when its direct parent's setting changes
  (Blizzard_SettingControls.lua 297-302), so a row greyed by a switch that is
  not its parent would change only when the page draws again. Each greyed row
  watches its switches' variables through `ctx.variable` (`Watch`, the
  initializer's own `AddEvaluateStateCVar`): "Shield display" for every row
  under it, and the sound switch too for Sound; `AddWidgetSettings` gets
  `opts.watch`. On a host's Shield page the watched "Shield display" is the
  top page's, under the same prefix. Feature-tested; without it, rows grey
  when the page draws again.
- Dyre's Toolkit 2.0 (contract 2) is required (author: "all the widget layout,
  snapping, modifier key move rules, etc., centralized in Dyre's Tools"):
  `## OptionalDeps: DyresToolkit` (the family rule, Dyre's Toolkit AGENTS.md
  "The family": never `## Dependencies`, which stops it loading; changed in
  the proc overlays' Phase 0), a CurseForge required dependency (slug
  `dyres-toolkit`). Core's `DSU.Toolkit()` checks the contract and the
  functions DSU uses; without them DSU stays off and says once to install or
  update it, naming only CurseForge. The display's `layout.adopt` makes the
  ring a widget (`CreateWidget`: key `shield`, store `DyresShieldsUpDB.shield`
  with its `position` and `scale` keys as saved before, `sizes.scale`, mouse
  "unlocked", sizes `scale`, `textScale`, and `iconScale`, hint
  "Shields", so the outline's label is "DSU: Shields" with toolkit 2.20.0,
  which moves the instructions to a tooltip, and "Shields Up: Shields" with an
  older one; Dyre, 2026-11-28: "DSU: Shields would be better, and you don't
  need the 'drag me' on the widget", so the unlocked sample shows the number
  1234, not "drag me"); `onLayout`
  refreshes the display, which re-scales the number and the icons; `onUnlock`
  sets `locked` and refreshes the display, which shows the sample. No widget opacity: the ring's inner frame's alpha is the secret
  absorb, and the widget's own alpha is never set. `/dsu unlock` and `lock`
  call the toolkit's lock; `/dsu reset` resets the widget; the page opens
  through `OpenSettings`, never in combat. DSU never scales
  the ring itself, and moves and saves it only when "Crescent side"
  changes and on a reset of the left side or both (`MoveRing`). tests/run.lua loads the real toolkit from ../DyresToolkit
  when that checkout is there, else the copy in tests/toolkit (as in CI), in
  the toolkit's TOC order, with ArcRing.lua and Macros.lua (its
  `OutOfCombat`) when the folder has them; fixtures drop `ARC_RING_VERSION`
  unless `arcRing` is set, so the suite also covers an older toolkit; no
  test compares the two, and a test checks that the toolkit it loads offers
  contract 2 and the functions DSU calls.
- Dyre's Toolkit Profile (Toolkit 2.10.0; Dyre, 2026-11-15/17: one profile
  per character, owned by the Toolkit, with "every setting for every Dyre
  addon"): `JoinProfile` in Core calls `RegisterProfilePart` at
  PLAYER_LOGIN, after the settings copy from MTF or WTF and before the ring
  is built, only when the Toolkit has it (older Toolkits: nothing changes;
  the minimum Toolkit stays contract 2). The part is `DyresShieldsUpDB`;
  `sanitize` is `DSU.SanitizeDB` (repairs any table, `{}` gives the
  defaults). Key audit:
  - `shield` (in the profile): every setting (enabled, number, breakSound,
    breakSoundKey, scale, textScale, iconScale, icons, side, lockout,
    lockoutTarget, lockoutGroup) and the ring's `position` and `places`, and the lockout
    timers' `lockoutPosition` and `lockoutScale` (`ReapplyWidgets` puts
    both widgets back).
    `shield.locked` goes along but means nothing there: `refresh` sets it
    from the Toolkit's lock.
  - `placesKept` (in the profile): the old default places were written once
    (see Version 17).
  - `migratedFrom` (a `characterKeys` entry, stays per character): the
    record of this character's one-time copy from MTF or WTF, not a setting.
  `refresh` is `DSU.ApplyProfile`: the lock from the Toolkit,
  `ReapplyWidgets` for the ring's place and sizes (the engine writes the
  table in place, so the widget's store is the same table), then
  `RefreshShield` (the number, the text and icon sizes, the colors, and the
  break sound). Live, no reload. No account table is registered.
- Settings from MTF and WTF (author-approved, 1.2.0, the first step of DSU
  drawing the shield for everyone): `DSU.CopyShieldSettings` at PLAYER_LOGIN,
  before the display starts, only when `DyresShieldsUpDB` was nil at load
  (`DSU.newCharacter`) and `db.migratedFrom` is unset. The source is by class
  (`MageToolsForeverDB.shield` on a Mage, `WarlockToolsForeverDB.shield` on a
  Warlock), since both make a default shield table on every class. Keys one
  to one (enabled, number, breakSound, breakSoundKey, scale, textScale,
  iconScale, position; never locked, the toolkit's), through `Sanitize`, so
  the copy is new tables and the source is never written. It records
  `migratedFrom` and says once "Copied your shield settings from <AddOn>."
  An AddOn disabled at that login is not loaded, so nothing is copied.
- Proc cues moved to Dyre's Buff Reminders (1.5.0; Dyre, 2026-11-20, "start").
  DSU 1.4.x drew proc arcs and played their sounds through Dyre's Toolkit's
  proc engine (2.11); DBR 1.13.0 (Toolkit 2.12.0) now holds the catalog, the
  art, the localized Missile Barrage macro, `procsWithSAO`, and the
  SpellActivationOverlay step-aside. Toolkit 2.12.0 draws a proc only while
  the registering AddOn owns its kind, and DBR claims at priority 20 over
  DSU's 10, so a DSU 1.4.x beside DBR 1.13.0 steps aside by itself.
  - No `RegisterProcs`, no Procs rows, no "Proc arc size", no
    `/dsu debug_procs` (it now shows the usage), no SAO step-aside.
  - The 1.4.x proc data stays in DyresShieldsUpDB as saved
    (`DSU.LEGACY_PROC_KEYS`: `procs`, the switches, sounds, the arcs' place
    and size; `procIDs`; `procsWithSAO`): `SanitizeDB` never repairs or
    removes it, since DBR 1.13.0 reads it once to import it. All three, and
    `procsMovedNoted`, are profile `characterKeys`, so a profile copy or
    import never writes them and they are never exported.
  - Settings: one row, "Proc cues moved to Dyre's Buff Reminders", the
    Toolkit's `AddSettingsLink` (2.3.0) to DBR's page ("Open Buff
    Reminders"), greyed while DBR has not joined the toolkit, with the note
    "... install it from CurseForge to keep them."; with an older Toolkit,
    no row. Every class gets it.
  - Chat, once per character (`db.procsMovedNoted`, set at the first 1.5.0
    login either way): "Proc arcs and sounds moved to Dyre's Buff
    Reminders.", only when 1.4.x left a proc of the character's own class
    (Procs.lua's `LEGACY_CLASS_PROCS`, the 1.4.x catalog's keys) with its
    arcs or sound on. 1.4.x saved a switch for every key on every character,
    so other classes' keys say nothing.
  - Art: Textures/ArcaneArc.tga, ArcaneArcLeft.tga, and
    scripts/make_arcane_arcs.py left DSU in 1.5.0; DBR 1.13.0 has the copy.
- Commands: `/dsu` and `/dsu options`, `unlock`, `lock`, `reset`,
  `debug_shield` (runs even when DSU is unavailable). Backup slash
  `/shieldsup`; a clash on `/dsu` is reported once at login.
- No class gate. DSU turns off only for a mixed install (missing Shield.lua or
  namespace functions); the shield component itself reports a client without
  the absorb API.

## Project structure

- Runtime files: DyresShieldsUp.toc, Commands.lua, Core.lua, AuraEngine.lua, Shield.lua,
  Procs.lua, Options.lua, loaded in that order, plus the three shield textures. Procs
  says where the proc cues went (the settings link and the one chat line) and
  names the 1.4.x proc data left for DBR. Commands parses
  `/dsu`; Core owns saved settings, the login banner, install checks, slash
  conflict reporting, the lock, and startup; AuraEngine (copied from WTF) gives
  the icon row plain-Lua aura slots where the engine is missing (Classic Era
  and Anniversary); Options owns the settings page.
- tests/run.lua holds the Lua 5.1 mock suite. tests/test_*.py cover the
  release helpers in scripts/, that the committed textures match
  scripts/build_arc.py, and that the shared files match MTF's and WTF's.
  .github/workflows/ holds CI, opt-in publishing, and the approval gate check.
- README.md is the user-facing overview, TESTING.md the verification method,
  source evidence, and in-client checklist, docs/RELEASE_PLAN.md the release
  process, docs/CURSEFORGE_LISTING.md the CurseForge form text, and
  CHANGELOG.md the per-release change list.
- Documentation describes purpose, design, rules, and methodology. Do not add
  dated status reports or test-result logs to the docs; CHANGELOG.md is the
  release record. Keep README's verified and not-yet-verified lists true.
- The project uses the MIT License. The public author name is `Dyre` (TOC
  `## Author`, login banner, listings); LICENSE holds the name Dyre, and the release builder requires that exact notice.
- The TOC has `## Group: DyresToolkit`, so the in-game AddOn list nests DSU
  under Dyre's Toolkit with the rest of Dyre's AddOns (the family groups under
  the toolkit). Keep `## Category: Buffs & Debuffs` identical to the
  CurseForge main category, because the list groups by exact text.
- Add no other runtime assets without agreement.
- Git origin: git@github.com:Dyres-Addons/DyresShieldsUp.git. Inspect Git state
  before acting and preserve user work. Text is LF under .gitattributes.

## Client and API verification

- Target: Forever beta 1.60.1, build 70450 (tested in client), Interface 16001,
  Lua 5.1. Pin source review to Gethe/wow-ui-source commit
  `943764493e6b16d63ded3ab304150d1f05e58b57` (the 70338 source; the client
  was tested on 70450). Treat target-client
  documentation and FrameXML as authoritative; Retail and Classic examples are
  references only.
- Do not gate the runtime on client version, build, Interface, or class. Gate
  only on required APIs.
- The target client has Midnight's secret values and AddOn restrictions. Never
  compare, concatenate, index, or print a value that may be secret.
- Never register `COMBAT_LOG_EVENT_UNFILTERED`: the client refuses it.
- WoW APIs can return no values rather than nil; store results in locals before
  passing them to `tostring`. The client may not show Lua error popups, so
  diagnostics report errors in chat.

## Clean coding

- Lua 5.1 syntax and libraries only. Four-space indentation. Prefer local
  variables and functions; share state through the AddOn namespace. Expose
  globals only when WoW requires them (slash commands, saved variables),
  prefixed `DyresShieldsUp` or `DSU`, and the shared `ShieldForeverRegistry`.
- Centralize meaningful constants; avoid unexplained magic numbers.
- Comment sparingly: non-obvious intent, API constraints, or tradeoffs.
- Event-driven work only; no polling or idle `OnUpdate` handlers.

## Safety and error reporting

- Validate commands before changing settings. Treat bad commands, missing APIs,
  and mixed installs as expected failures with concise feedback prefixed
  `DSU:`.
- Never prompt or open popups in combat. Never swallow errors with blanket
  `pcall` handlers or replace the error handler.
- Repair saved settings on load so a damaged or older table cannot break DSU.
- Startup is driven by Core at `PLAYER_LOGIN`; never rely on event handler
  order between files.

## Testing and documentation

- Run `.tools/luarocks-3.13.0-win32/win32/lua5.1/bin/lua5.1.exe tests/run.lua`
  and the bundled `luac5.1.exe -p` for syntax. Run
  `.tools/python-3.13.7/python.exe -m unittest discover -s tests -p 'test_*.py'`
  and actionlint on workflow changes. Report actual results; never invent them.
- Add focused tests alongside behavior changes. Mocks cannot prove
  protected-action rules, secret-value behavior, layout, or taint; those need
  the in-client checks in TESTING.md.

## Releases and collaboration

- Read docs/RELEASE_PLAN.md before packaging or changing release automation.
- Do not create commits, tags, uploads, or releases unless asked.
- Every release needs a `## <version>` section in CHANGELOG.md with
  player-facing changes; the builder puts it at the top of release-notes.md
  and fails without it.
- Package only DyresShieldsUp.toc, Commands.lua, Core.lua, AuraEngine.lua, Shield.lua,
  Procs.lua, Options.lua, LICENSE, Textures/ShieldArc.tga, Textures/ShieldArcInner.tga,
  Textures/ShieldArcInnermost.tga, and the "Left" file of each (no sounds: they ship only in Dyre's
  Sounds) under the top-level `DyresShieldsUp/`
  folder, named `DyresShieldsUp-<version>-forever.zip`, with the builder's
  BigWigs-format `release.json` (flavor `forever`) attached for WowUp.
- Publishing requires repository variables `ENABLE_GITHUB_RELEASES='true'`
  and, for CurseForge, `ENABLE_CURSEFORGE_UPLOADS='true'`, plus
  `CURSEFORGE_PROJECT_ID`, `CURSEFORGE_GAME_VERSION_ID`, and the `release`
  environment secret `CF_API_TOKEN` (an environment secret, never a repository
  secret). Both publish jobs use the `release` environment with a required
  reviewer; verify the gate with `gate-check.yml` before enabling publishing.
- Action pins are full commit SHAs; review any pin change against the GitHub API.
- Commit messages, when requested: imperative, capitalized subject, at most
  about 50 characters, no ending punctuation; short wrapped body when useful.

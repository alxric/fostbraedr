# Fostbraedr

A family addon for **World of Warcraft: Forever**: a shared chronicle and a rivalry tracker. Each brother runs his own copy, and the copies keep their data in sync.

## Install (for players)

1. Open **https://github.com/alxric/fostbraedr/releases/latest** and download `Fostbraedr-x.y.z-forever.zip`.
2. Unpack it into `World of Warcraft\_forever_\Interface\AddOns\`, so you get
   `...\AddOns\Fostbraedr\Fostbraedr_Forever.toc`. Replace the old `Fostbraedr` folder when updating.
3. Restart WoW.

When a brother has a newer version, the addon tells you in game.

**Automatic updates:** install [WowUp](https://wowup.io) (2.24.1 or newer supports Forever), choose
**Get Addons → Install from URL**, paste `https://github.com/alxric/fostbraedr`, and turn on auto-update for
Fostbraedr. WowUp then installs each new release by itself.

## Install (for development)

Clone this repo into your AddOns folder. The folder **must** be named `Fostbraedr`:

```
git clone https://github.com/alxric/fostbraedr.git Fostbraedr
```

Data is stored in `WTF\...\SavedVariables\Fostbraedr.lua` (outside the repo).

## Releasing

Bump `## Version:` in `Fostbraedr_Forever.toc`, commit, then tag that commit with the same version and push
the tag, e.g. `git tag v0.2.0 && git push origin v0.2.0`. GitHub Actions builds the zip (without `tests/`)
and publishes the release. It refuses to release if the tag and the `.toc` version differ.

## What's new

After an update that brings something new, a **What's new** window shows once (a few seconds after logging
in): what changed and how to use it, with a button to open the new tab. `/fost news` shows it again. The
notes live in `News.lua`; add an entry there for each version worth telling your brothers about.

## Settings

The **Settings** tab in the window has every option: which loot quality to record, pop-up notices and sounds, pokes, the minimap button, and your brother list. The commands below do the same from chat.

## First names on party and raid frames

The **Frames** tab can show only first names ("Thorgrim" instead of "Thorgrim Stormfjord") on Blizzard's
raid-style (compact) party and raid frames and on the classic party frames, for all surnames or only your
family's. It only changes the displayed text; clicking still targets and whispers the full name.

## Quest items

The **Quest items** tab lists the quest items in your bags in three groups:

- **Probably safe to delete:** no quest in your log uses or mentions the item, or it starts a quest you've
  already done, or one 5 or more levels below you.
- **Check first:** it starts a quest you haven't done, it's a book page, a quest objective mentions its
  main word ("Deliver the blade" for Beguiler's Blade), or it has a "Use:" effect (a tool like the Goblin
  Transponder, which teleports you into Gadgetzan).
- **Keep:** a quest in your log needs it (objective, usable item, named in the quest text, or the quest it
  starts is in your log).

The game has no link from an item to its quest, so this is a best guess from your quest log. Forever reports
level 1 for every quest item, so an item's own level can't tell an old leftover from one for the next step of
a chain; only items that start a quest have a level. Before deleting a leftover from a zone you're still
questing in, check it yourself. Nothing is deleted for you: click a row to pick the item up, then drop it
outside your bags.

## Gear in Rivalry

The Rivalry leaderboard has an **iLvl** column, the average item level of what each of you is wearing, and a
**Best Geared** award. It's what you wear now, so it's the same in every period. Someone with several characters
counts with his highest-level one. Item level is the only fair yardstick the game gives addons (which item is
better for a class is another question), and while levelling, the higher-level brother usually wins.
`/fost ilvltest` shows the item level of each of your slots as the game reports it.

## Family tab

One card per brother: online or last seen, level, class and zone, how much of the level is left, what he's
doing and his status text. The level line reads "37% left to 44 · 12% after 3 turn-ins": the second part
counts the XP of completed quests waiting to be handed in, or says "enough for 44" when they'd level you
(the game doesn't say how much the next level needs, so it can't go further). It's sent with the status your
copies already share, only when a number changes, and at most every 15 seconds. Brothers on an older version
show no %.

## Recruit

The **Recruit** tab helps you find people for your guild. The recruit list is shared: your brothers see who's on
it, who asked them, when, and the notes, so two of you never whisper the same person.

- **Recruit list:** at the top, players you've grouped with in the last 3 days who aren't in a guild (or whose
  guild couldn't be seen). **Add** the good ones, **Skip** the rest. After a dungeon, a pop-up tells you when
  there's someone new to rate. Below that is the list itself, with status (on the list, asked, invited, maybe
  later, joined, not interested) and notes.
- **Find players:** a `/who` for level 60 players, anywhere or in one zone, showing only those without a guild.
  The game returns at most 50 players per search.
- **Message:** describe your guild (what kind, when you play, who you're looking for) and pick one of three
  ready-made channel messages, then post it in General, Trade or LookingForGroup with one click. Each channel
  is limited to one post per 5 minutes so it doesn't turn into spam. The whisper for single players is set up
  here too.

Click a player to write a note, whisper them (the message is filled in and you can change it first), send a
guild invite, or mark them as "later" or "no". Whispering marks them as asked; "X has joined the guild" and
declined invites update the list by themselves. The game only allows `/who`, whispers, channel posts and
invites from a click, so the addon never sends anything on its own, and it can't whisper from inside a
dungeon. `/fost recruit` opens the tab.

## Crafts

The **Crafts** tab lists everything you and your brothers can craft, sorted by how much profit each item makes
on the auction house.

- **Recipes:** open a profession window (Leatherworking, for example) and the addon reads the recipes you know.
  Do this once per profession, and again after learning new recipes. Your brothers' recipes reach you through
  sync once they've done the same. A profession window that isn't yours (a linked one, or an NPC's) is ignored.
- **Prices** come from **[Auctionator](https://www.curseforge.com/wow/addons/auctionator)**: scan the
  auction house with it as usual, and the tab uses its prices. Materials use the cheaper of the auction house
  price and the vendor price (Auctionator learns vendor prices when you visit a vendor). Without Auctionator
  the tab still lists the recipes, but it says at the top that there are no prices, and profit can't be
  worked out.
- **Profit** is the crafted item's lowest auction house price, times how many one craft makes, minus the
  auction house's 5% cut, minus the materials. The deposit isn't counted. Items with a material nobody sells,
  or that nobody sells themselves, go at the bottom with a "?".

Hover a row for the materials and what each costs. Filter by profession, or show only profitable items.
`/fost crafts` opens the tab; `/fost crafttest` shows what the game and Auctionator report for the open
profession window.

## Deaths

Deaths are recorded in the chronicle and counted in Rivalry, except in battlegrounds and arenas (you die all the
time there). Battleground deaths recorded by older versions are left out too, by zone name.

## Don't release with a loot roll open

If you die in a dungeon or raid while a loot roll is still open and you release, you can't loot the item when you
come back in (a game bug). So when you die with a roll open, a big red **DON'T RELEASE!** warning shows until the
roll is over, and then tells you it's safe. While it's up, the Release Spirit button is covered: clicking it asks
whether to release anyway, and only **Unlock Release** lets you click the real button. `/fost rollwarntest` shows
the warning for 15 seconds.

## Brothers and alts

Add **one character per brother** (Settings tab, or `/fost brother add`). When his addon says hello it
sends the list of characters on his account, so his alts link to him automatically. Rivalry and Family
then show one entry per brother, combining all his characters. Each person's name is set by that
person (`/fost name`, or Settings), and defaults to the first name of their first character.

## Commands

- `/fost`: toggle the window (also available from the addon compartment button by the minimap)
- `/fost show | hide | reset`
- `/fost name [Name]`: the name your brothers see for you (covers all your characters)
- `/fost brother add [First Last]`: add a brother's character (with no name, adds your target)
- `/fost brother remove First Last`, `/fost brother list`
- `/fost minimap`: show/hide the minimap button
- `/fost ping [First Last]`: check that your brothers' addons answer
- `/fost sync`: exchange missing chronicle entries now
- `/fost peers`: which brothers are online, and when each was last seen
- `/fost debug`: show comm debug output
- `/fost status [text]`: set your status for the family (no text clears it)
- `/fost poke Name [message]`: poke a brother (his first name is enough)
- `/fost toasts`, `/fost pokes`: turn pop-up notices / receiving pokes on or off
- `/fost recruit`: open the Recruit tab
- `/fost crafts`: open the Crafts tab
- `/fost crafttest`: diagnostic, what the game and Auctionator report for the open profession window
- `/fost stats`: your quests, gold and time so far
- `/fost lootquality N`: lowest item quality recorded as notable loot (default 4 = epic; mounts always)
- `/fost rolls`: read the Loot History now and show which item rolls were recorded (and why not)
- `/fost ilvltest`: diagnostic, the item levels of your gear as Rivalry sees them
- `/fost synctest`: diagnostic, why a brother shows as offline (who was heard, friends list, ignored senders)
- `/fost rollwarntest`: show the "don't release, loot roll open" warning for 15 seconds
- `/fost questtest`: diagnostic, shows what the game says about your quests and quest items
- `/fost loottest`: diagnostic, prints what the game's Loot History lets addons read
- `/fost dump Name[.key]`, `/fost globals text`: diagnostics, show the structure of other addons' data tables
- `/fost news`: show the "What's new" window again
- `/fost version`

## Custom poke sound

Put an `.ogg` file at `Sounds/poke.ogg` in the addon folder and restart WoW; it plays when a brother pokes you.
Without it, the ready-check sound is used.

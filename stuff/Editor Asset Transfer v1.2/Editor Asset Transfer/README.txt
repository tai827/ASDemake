Editor Asset Transfer  v1.1.0
========================
Copies only the Pokemon side of a content editor mod into a new mod, or into a
mod you already have. Nothing in the source mod is changed.

HOW TO USE
1. Save the source mod in the content editor (the tool reads its saved project).
2. Double-click "Pokemon Transfer.bat".
3. Browse to the source mod's <name>.editor_project.lua (in the editor's mods folder).
4. Choose where the Pokemon go:
     A new mod             - give it a name.
     A mod I already have  - browse to its <name>.editor_project.lua.
                             Close that mod in the content editor first.
5. Press "Check" to see what would happen (changes nothing), or the button next
   to it to do it.
6. Open the mod in the content editor and Save once. Save writes the Pokemon into
   the mod's main.lua; after that it is ready to build on or play.

ADDING TO A MOD YOU ALREADY HAVE
- Only the Pokemon side is added. The mod's maps, scripts, trainers, encounters,
  text and everything else stay exactly as they are.
- A backup of the project file is made first (<name>.editor_project.lua.bak-transfer-<date>).
  To undo, put the backup back before you save in the editor.
- A Pokemon, move or item the mod already has its own version of is kept as it is;
  only what is missing is added. Tick "Replace ..." to take the source mod's
  versions instead. The log lists what was kept.
- If the mod already uses a new Pokemon's / move's / item's number for something
  else, the incoming one gets the next free number (its icon, Pokedex text and
  animations follow it). Nothing of the mod's own is ever renumbered.
- A Pokemon that already has a forms list gains the forms it is missing.
- Files are never written over. If the mod has a different file with the same
  name, the incoming one goes to assets\transfer\<source mod>\ instead.
- Running it twice adds nothing the second time.

WHAT IS COPIED
  Pokemon    every new Pokemon and every changed game Pokemon: stats, learnsets,
             TM/HM lists, evolutions, held items, Pokedex data and text, forms and
             megas (the Forms list and its rules), sprite offsets (the front/back
             Y set under Pokemon > Positions),
             sprites, shiny sprites, party icons, cries, breeding / egg settings
  Moves      new and changed moves, move animations, changed move effects,
             the physical/special split switch
  Items      new and changed items, their bag pictures, item strength settings
  Types      new types, their picture, the changed type chart
  Abilities  custom abilities and move effects (Effects > Create abilities / effects)

WHAT IS LEFT BEHIND
  Maps, map scripts, events, signs and people, trainers and their teams, wild
  encounters, roamers, starters, text, shops, music, title/intro screens,
  overworld sprites, trainer pictures, day/night settings, region imports.

Only files the copied records point at are copied, so leftover pictures in the old
mod's assets folder don't come along.

GOOD TO KNOW
- Needs the content editor's own LOVE (love\lovec.exe in the editor folder). It is
  found automatically when the source mod sits in the editor's mods folder.
- "A new mod" never writes over an existing mod: pick a name that isn't used yet.
- "Game": leave it on "Same game as the source mod" unless the new mod is for
  another Gen 3 game. Moving between FireRed/LeafGreen and Ruby/Sapphire/Emerald
  can leave a Pokemon using a move, item or ability the other game doesn't have;
  the editor shows those when you open the Pokemon.
- If you untick Moves, Items or Types, the log lists what the copied Pokemon still
  need from them.
- Each run is saved in the logs folder.

COMMAND LINE
  powershell -ExecutionPolicy Bypass -File tools\EditorAssetTransfer.ps1 -NoGui
      -Source <x.editor_project.lua or mod folder>
      -Name "New Mod Name" [-Id New_Mod_Id] [-ModsFolder <folder>] [-Game firered|leafgreen|emerald|ruby|sapphire]
   or -Target <y.editor_project.lua or mod folder> [-Replace]
      [-NoPokemon] [-NoMoves] [-NoItems] [-NoTypes] [-NoAbilities] [-Check] [-Love <lovec.exe>]

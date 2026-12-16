DS Pokemon Importer 1.0.0
=========================

Adds the Gen 4 and Gen 5 Pokemon from "The DS-style 64x64 Pokemon Sprite
Resource" to any Gen 3 content editor project (FireRed, LeafGreen, Ruby,
Sapphire, Emerald). Their stats, moves, evolutions etc. are read from your
own DS ROMs. Standalone: it doesn't need the content editor running.

HOW TO USE
1. Close the project in the content editor.
2. Double-click "DS Pokemon Importer.bat".
3. Pick:
   - the Gen 3 project: the <name>.editor_project.lua file in the editor's
     mods folder (e.g. ...\Gen1Recomp-Content-Editor-main\mods\gen3Sinnoh.editor_project.lua)
   - the sprite resource: the .zip as downloaded, or the unzipped folder
   - your DS ROMs (.nds): Gen 4 = Diamond, Pearl, Platinum, HeartGold,
     SoulSilver; Gen 5 = Black, White, Black 2, White 2. English ROMs only.
     Gen 5 Pokemon (#494-649) need a Gen 5 ROM.
4. "Check (no changes)" shows what would be added. "Import" does it.
5. Open the project in the content editor and Save once. The editor then
   writes everything into the mod as usual.

WHAT IT ADDS
- Each new Pokemon as a new species (numbers 440+, Pokedex number 387+):
  name, types, base stats, catch rate, exp, growth, gender, egg data,
  wild held items (when Gen 3 has them), abilities (Gen 3 ones only),
  level-up moves, TM/HM list (Gen 3 TMs), evolutions, Pokedex category,
  height and weight.
- Sprites: front, back, shiny front, shiny back (64x64 PNGs in the mod's
  assets\gen3\pokemon\ds\ folder) and a small 2-frame party icon made from
  the front sprite (replace it in the editor if you like).
- New moves for DS moves Gen 3 doesn't have. Moves whose effect Gen 3
  already has keep it exactly; some get a simpler Gen 3 effect (listed in
  the report); status moves Gen 3 can't do at all are left out.
- New evolution items (Dawn Stone, Shiny Stone, Dusk Stone, Oval Stone,
  Razor Claw/Fang, Protector, Electirizer, Magmarizer, Dubious Disc,
  Reaper Cloth, Ice Stone). They have no bag icon yet.
- Old Pokemon that evolve into new ones (Eevee, Magneton, Rhydon, Togetic,
  Roselia, Kirlia, Snorunt, ...) get those evolutions added.

EVOLUTIONS GEN 3 CAN'T DO (changed, and listed in the report)
- Level up at a magnetic field -> Thunderstone; near Moss Rock -> Leaf
  Stone; near Ice Rock -> Ice Stone (as in later games).
- Hold an item and level up at day/night -> use the item from the bag.
- Level up knowing a move -> the level it learns that move (else 40).
- Male/female-only evolutions work for both; Burmy splits by personality.
- Mantyke -> level 32.

OPTIONS
- Replace Pokemon already in the project: off = anything the project
  already has with the same name is left alone.
- Give Gen 1-3 Pokemon the DS-style sprites too: also restyles the 386
  original Pokemon with the pack's GenI/GenII/GenIII sheets.
- Forms (Arceus types, Rotom, Deoxys, Shellos, ...) and the female sprite
  rows are not imported.

SAFETY
- A backup of the project file is made first, next to it:
  <name>.editor_project.lua.bak-dsimport-<date>. To undo, delete the new
  .editor_project.lua and rename the backup (and delete assets\gen3\pokemon\ds).
- The import is added to the end of the project file and folded in when
  the editor saves. Running it twice before saving is fine.
- No ROM data is copied into the mod except the numbers/names above; the
  pictures come from the fan-made sprite resource.
- Each run's report is saved in the logs folder.

COMMAND LINE
powershell -ExecutionPolicy Bypass -File tools\DsPokemonImporter.ps1 -NoGui
    -Project <x.editor_project.lua> -Sprites <pack.zip> -Rom <a.nds>,<b.nds>
    [-NoGen4] [-NoGen5] [-NoNewMoves] [-NoNewItems] [-NoIcons]
    [-Replace] [-RestyleOld] [-DryRun]

PASH'S MODLOADER - MOD CONVERTER
================================

Makes a Gen1Recomp mod work on more than one game of its generation,
and can bundle several mods into one with in-game ON/OFF switches.
Example: a Gen 3 sprite mod made in Sapphire -> FireRed, LeafGreen, Ruby,
Sapphire and Emerald.

HOW TO USE
  1. Double-click "Mod Converter.bat"  (or drag a mod folder / .zip onto it).
     Tab 1 "Convert one mod":
  2. Open the mod. The list shows everything the mod changes and, per game:
       OK    works there
       Check should work - give it a quick test
       No    won't work there (e.g. overworld sprite numbers differ)
  3. Tick the games you want ("Only safe games" ticks the ones with no "No").
  4. Convert. The new copy goes in the "converted" folder:
       converted\<mod>\              the mod folder
       converted\<mod>.zip           ready to install / share
       converted\<mod> - conversion report.txt

BUNDLE MODS INTO ONE  (tab 2: "Bundle mods into one")
  Puts several mods into a single mod. In game, each one gets its own
  ON/OFF switch:  START > MODS > <bundle name> > MOD OPTIONS
  (also in the launcher's mod settings). Switches start ON and take
  effect the next time the game starts.
  1. Add two or more mods (buttons, or drag several onto the window /
     onto "Mod Converter.bat").
  2. Name the bundle - that's the name shown in the MODS list.
  3. Leave "Also make each mod work on" ticked to convert every mod to
     the ticked games as well (same OK / Check / No rules as above), or
     untick it to keep each mod's own games.
  4. Make bundle. Output: converted\<bundle>\, <bundle>.zip and a
     "bundle report". Install the zip and turn OFF the separate copies
     of those mods so they don't run twice.
  - Each mod only runs in the games it's made for, so one bundle can mix
    Gen 1 and Gen 3 mods.
  - A mod's own options show up under its switch.
  - If one mod in the bundle crashes, its changes are undone and the
    others still load (the error is in the game's log).

WHAT CARRIES OVER BETWEEN GEN 3 GAMES
  All five games  Pokemon stats/moves/learnsets, Pokemon sprites (PNG) and
                  cache pictures, Pokedex entries, moves, cries
  Sister game     FireRed <-> LeafGreen, Ruby <-> Sapphire:
                  maps, new maps, wild encounters, trainers, overworld
                  sprites, trainer pictures, music
  Original only   map scripts, FireRed Maps link (Emerald projects)

GOOD TO KNOW
  - The original mod is never changed.
  - The copy keeps the same mod id, so install it in place of the original.
  - Re-saving the mod in the Content Editor sets it back to one game -
    run the converter again afterwards.
  - Gen 1 / Gen 2 mods: only the games list is changed (content isn't checked).

COMMAND LINE
  powershell -ExecutionPolicy Bypass -File tools\ModConverter.ps1 -NoGui ^
    -Path "<mod folder or zip>" [-Games firered,leafgreen,ruby,sapphire,emerald] [-Force]
  powershell -ExecutionPolicy Bypass -File tools\ModConverter.ps1 -NoGui -Bundle ^
    -Name "My Pack" [-Games gen3] [-Force] "<mod 1>" "<mod 2>" ...
  -Games also takes gen3, frlg, rse or all. Without -Games a bundle keeps
  each mod's own games.

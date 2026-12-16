// DS Pokemon Importer - turns DS Pokemon data + DS-style sprites into Gen 3 editor records.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace DsImport
{
    public class ImportOptions
    {
        public string Project;            // <mod>.editor_project.lua or the mod folder
        public string SpritePack;         // zip or folder
        public List<string> Roms = new List<string>();
        public bool Gen4 = true;
        public bool Gen5 = true;
        public bool NewMoves = true;
        public bool NewItems = true;
        public bool Icons = true;
        public bool Replace = false;
        public bool RestyleOld = false;
        public bool DryRun = false;
    }

    public class ImportResult
    {
        public int Species, Moves, Items, Patches;
        public string ProjectFile, Backup;
        public List<string> Report = new List<string>();
    }

    public class Importer
    {
        public const string Version = "1.0.0";
        private static readonly string[] Growth = { "MEDIUM_FAST", "ERRATIC", "FLUCTUATING", "MEDIUM_SLOW", "FAST", "SLOW" };
        private static readonly HashSet<string> Gen3Games = new HashSet<string>(new[] { "firered", "leafgreen", "ruby", "sapphire", "emerald" });

        private readonly Action<string> log;
        private ImportOptions opt;
        private List<RomData> roms = new List<RomData>();
        private readonly Dictionary<int, string> natId = new Dictionary<int, string>();
        private readonly HashSet<int> importing = new HashSet<int>();
        private readonly HashSet<string> gen3Items = new HashSet<string>();
        private readonly HashSet<string> gen3TmMoves = new HashSet<string>();

        private readonly Dictionary<int, string> moveIds = new Dictionary<int, string>();  // DS move id -> Gen 3 id ("" = can't)
        private readonly List<LTable> newMoves = new List<LTable>();
        private readonly Dictionary<string, LTable> newItems = new Dictionary<string, LTable>();
        private readonly List<string> simplifiedMoves = new List<string>();
        private readonly List<string> skippedMoves = new List<string>();
        private readonly List<string> evoNotes = new List<string>();
        private readonly List<string> abilityNotes = new List<string>();

        public Importer(Action<string> log) { this.log = log ?? new Action<string>(delegate(string s) { }); }

        private void Log(string s) { log(s); }

        public static string ResolveProject(string path, out string modDir)
        {
            modDir = null;
            if (string.IsNullOrEmpty(path)) throw new Exception("Choose the Gen 3 project first.");
            string file = path;
            if (Directory.Exists(path))
            {
                string dir = path.TrimEnd('\\', '/');
                file = dir + ".editor_project.lua";
                if (!File.Exists(file) && File.Exists(Path.Combine(dir, "editor_project.lua")))
                    throw new Exception("This project still uses the old editor_project.lua inside the mod folder. Open it in the content editor and Save once, then try again.");
            }
            if (!file.EndsWith(".editor_project.lua", StringComparison.OrdinalIgnoreCase))
                throw new Exception("Pick the project's <name>.editor_project.lua file (it sits next to the mod folder in the editor's mods folder).");
            if (!File.Exists(file)) throw new Exception("Project file not found: " + file);
            modDir = file.Substring(0, file.Length - ".editor_project.lua".Length);
            if (!Directory.Exists(modDir)) throw new Exception("The mod folder next to the project file is missing: " + modDir);
            return file;
        }

        public static string GameOf(string projectText)
        {
            Match m = Regex.Match(projectText, @"p\.game\s*=\s*\(function\(\)\s*return\s*""([a-z0-9_]+)""");
            if (!m.Success) m = Regex.Match(projectText, @"\bgame\s*=\s*""([a-z0-9_]+)""");
            return m.Success ? m.Groups[1].Value : null;
        }

        public ImportResult Run(ImportOptions o)
        {
            opt = o;
            ImportResult result = new ImportResult();
            string modDir;
            string projectFile = ResolveProject(o.Project, out modDir);
            result.ProjectFile = projectFile;
            string projectText = File.ReadAllText(projectFile, new UTF8Encoding(false));
            string game = GameOf(projectText);
            if (game == null) throw new Exception("Couldn't tell which game this project is for. Open it in the content editor, pick the Gen 3 game and Save, then try again.");
            if (!Gen3Games.Contains(game)) throw new Exception("This project is for " + game + ". Pick a Gen 3 project (FireRed, LeafGreen, Ruby, Sapphire or Emerald).");
            if (projectText.Contains(Lua.Marker)) Log("Note: this project already has an import that hasn't been saved in the editor yet; the new import goes on top of it.");
            Log("Project: " + Path.GetFileName(projectFile) + " (" + game + ")");

            if (o.Roms.Count == 0) throw new Exception("Add at least one DS ROM (Diamond, Pearl, Platinum, HeartGold, SoulSilver, Black, White, Black 2 or White 2).");
            foreach (string path in o.Roms) roms.Add(RomData.Load(path, Log));
            foreach (RomData r in roms) foreach (string n in r.Notes) Log("  " + n);

            foreach (string name in Gen3Ref.ItemNames) { string id = Names.IdOf(name); if (id != null) gen3Items.Add(id); }
            foreach (int m in Gen3Ref.TmHmMoves) gen3TmMoves.Add(Names.IdOf(Gen3Ref.MoveNames[m]));

            // ids for every species the ROMs know (old ones keep their Gen 3 ids)
            for (int n = 1; n <= 649; n++)
            {
                RomData r = SourceFor(n);
                if (r != null) natId[n] = Names.IdOf(r.Species[n].Name);
            }

            List<int> wanted = new List<int>();
            List<string> missingRom = new List<string>();
            if (o.Gen4) for (int n = 387; n <= 493; n++) wanted.Add(n);
            if (o.Gen5) for (int n = 494; n <= 649; n++) wanted.Add(n);
            if (wanted.Count == 0 && !o.RestyleOld) throw new Exception("Nothing to import: tick Gen 4 and/or Gen 5 Pokemon.");
            foreach (int n in wanted)
            {
                if (SourceFor(n) == null) { missingRom.Add(n.ToString()); continue; }
                importing.Add(n);
            }
            if (o.Gen5 && missingRom.Count > 0 && importing.Count == 0 && !o.RestyleOld)
                throw new Exception("None of the chosen Pokemon are in the ROMs you added (Gen 5 Pokemon need Black, White, Black 2 or White 2).");
            if (missingRom.Count > 0)
                result.Report.Add("Not in any of your ROMs, skipped: #" + Range(missingRom) + (o.Gen5 ? " (Gen 5 Pokemon need Black, White, Black 2 or White 2)" : ""));

            using (SpritePack pack = new SpritePack(o.SpritePack))
            {
                string spriteDir = Path.Combine(modDir, "assets", "gen3", "pokemon", "ds");
                string iconDir = Path.Combine(modDir, "assets", "gen3", "pokemon", "icons");
                List<LTable> species = new List<LTable>();
                List<string> noSprite = new List<string>();
                List<int> ordered = new List<int>(importing);
                ordered.Sort();
                foreach (int n in ordered)
                {
                    RomData r = SourceFor(n);
                    DsSpecies s = r.Species[n];
                    string id = natId[n];
                    Rgba[] frames = LoadFrames(pack, n <= 493 ? "GenIV" : "GenV", n + 53);
                    if (frames == null) { noSprite.Add(Names.Display(s.Name)); importing.Remove(n); continue; }
                    string stem = id.ToLowerInvariant();
                    LTable sprites = WriteSprites(frames, spriteDir, "assets/gen3/pokemon/ds/", stem);
                    LTable row = new LTable();
                    row.Set("id", id).Set("want", n + 53).Set("national", n);
                    LTable rec = BuildSpecies(s, r, sprites);
                    row.Set("gen3", rec);
                    row.Set("extra", new LTable().Set("spriteShinyFront", sprites["shinyFront"]).Set("spriteShinyBack", sprites["shinyBack"]).Set("trueColor", true));
                    if (o.Icons && !o.DryRun)
                    {
                        Directory.CreateDirectory(iconDir);
                        File.WriteAllBytes(Path.Combine(iconDir, "ds_" + stem + ".rgba"), Sprites.MakeIcon(frames[0]));
                        row.Set("icon", "assets/gen3/pokemon/icons/ds_" + stem + ".rgba");
                    }
                    else if (o.Icons) row.Set("icon", "assets/gen3/pokemon/icons/ds_" + stem + ".rgba");
                    species.Add(row);
                }
                if (noSprite.Count > 0) result.Report.Add("No sprite in the sprite resource, skipped: " + string.Join(", ", noSprite.ToArray()));

                // Old species: evolutions into the new ones, and optionally the DS-style look.
                List<LTable> patches = new List<LTable>();
                List<string> noOldSprite = new List<string>();
                for (int n = 1; n <= 386; n++)
                {
                    LTable patch = new LTable().Set("id", natId.ContainsKey(n) ? natId[n] : null);
                    if (!natId.ContainsKey(n)) continue;
                    RomData r = SourceFor(n);
                    bool evolvesIntoNew = false;
                    foreach (int[] e in r.Species[n].Evolutions) if (importing.Contains(e[2])) evolvesIntoNew = true;
                    if (evolvesIntoNew)
                    {
                        List<object> full = new List<object>(), add = new List<object>();
                        foreach (int[] e in r.Species[n].Evolutions)
                        {
                            LTable row = EvolutionRow(r, r.Species[n], e);
                            if (row == null) continue;
                            full.Add(row);
                            if (importing.Contains(e[2])) add.Add(row);
                        }
                        patch.Set("full", full).Set("add", add);
                    }
                    if (o.RestyleOld)
                    {
                        Rgba[] frames = LoadOldFrames(pack, n);
                        if (frames != null)
                        {
                            LTable sp = WriteSprites(frames, spriteDir, "assets/gen3/pokemon/ds/", natId[n].ToLowerInvariant());
                            patch.Set("sprites", new LTable().Set("spriteFront", sp["front"]).Set("spriteBack", sp["back"])
                                .Set("spriteShinyFront", sp["shinyFront"]).Set("spriteShinyBack", sp["shinyBack"]));
                        }
                        else noOldSprite.Add(Names.Display(r.Species[n].Name));
                    }
                    if (patch.Count > 1) patches.Add(patch);
                }
                if (noOldSprite.Count > 0) result.Report.Add("No DS-style sprite in the resource, kept the game's: " + string.Join(", ", noOldSprite.ToArray()));

                LTable header = new LTable()
                    .Set("tool", "DS Pokemon Importer " + Version)
                    .Set("replace", o.Replace)
                    .Set("moveFloor", 354)
                    .Set("itemFloor", 399);
                List<LTable> items = new List<LTable>(newItems.Values);

                result.Species = species.Count;
                result.Moves = newMoves.Count;
                result.Items = items.Count;
                result.Patches = patches.Count;

                if (!o.DryRun)
                {
                    string backup = projectFile + ".bak-dsimport-" + DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
                    File.Copy(projectFile, backup);
                    result.Backup = backup;
                    string patched = Lua.PatchProject(projectText, header, species, newMoves, items, patches);
                    string tmp = projectFile + ".tmp";
                    File.WriteAllText(tmp, patched, new UTF8Encoding(false));
                    File.Delete(projectFile);
                    File.Move(tmp, projectFile);
                }
            }

            if (simplifiedMoves.Count > 0) result.Report.Add("Moves added with a simpler Gen 3 effect: " + string.Join(", ", simplifiedMoves.ToArray()));
            if (skippedMoves.Count > 0) result.Report.Add("Moves Gen 3 can't do, left out of level-up lists: " + string.Join(", ", skippedMoves.ToArray()));
            if (abilityNotes.Count > 0) result.Report.Add("Abilities Gen 3 doesn't have, left out: " + string.Join("; ", abilityNotes.ToArray()));
            if (evoNotes.Count > 0) result.Report.Add("Evolutions changed to fit Gen 3: " + string.Join("; ", evoNotes.ToArray()));
            return result;
        }

        private static string Range(List<string> nums)
        {
            if (nums.Count <= 2) return string.Join(", ", nums.ToArray());
            return nums[0] + "-" + nums[nums.Count - 1];
        }

        /// <summary>Which ROM to take a species from: its own generation first, newest game first.</summary>
        private RomData SourceFor(int n)
        {
            RomData best = null;
            int bestScore = int.MinValue;
            foreach (RomData r in roms)
            {
                if (!r.Species.ContainsKey(n)) continue;
                int ownGen = n <= 493 ? 4 : 5;
                int score = (r.Gen == ownGen ? 100 : 0) + r.Rank;
                if (score > bestScore) { best = r; bestScore = score; }
            }
            return best;
        }

        // ---- sprites -----------------------------------------------------
        private Rgba[] LoadFrames(SpritePack pack, string dir, int number)
        {
            byte[] png = pack.Read(dir, number);
            if (png == null) return null;
            Rgba[] frames = Sprites.Split(Png.Decode(png));
            if (Sprites.IsBlank(frames[0]) || Sprites.IsBlank(frames[2])) return null;
            if (Sprites.IsBlank(frames[1])) frames[1] = frames[0];
            if (Sprites.IsBlank(frames[3])) frames[3] = frames[2];
            return frames;
        }

        private Rgba[] LoadOldFrames(SpritePack pack, int national)
        {
            if (national <= 151) return LoadFrames(pack, "GenI", national);
            if (national <= 251) return LoadFrames(pack, "GenII", national);
            for (int i = 252; i < Gen3Ref.InternalToNational.Length; i++)
                if (Gen3Ref.InternalToNational[i] == national) return LoadFrames(pack, "GenIII", i);
            return null;
        }

        private LTable WriteSprites(Rgba[] frames, string dir, string rel, string stem)
        {
            LTable t = new LTable();
            string[] names = { "front", "shinyFront", "back", "shinyBack" };
            string[] files = { "_front.png", "_shinyfront.png", "_back.png", "_shinyback.png" };
            if (!opt.DryRun) Directory.CreateDirectory(dir);
            for (int i = 0; i < 4; i++)
            {
                if (!opt.DryRun) File.WriteAllBytes(Path.Combine(dir, stem + files[i]), Png.Encode(frames[i]));
                t[names[i]] = rel + stem + files[i];
            }
            return t;
        }

        // ---- species -----------------------------------------------------
        private LTable BuildSpecies(DsSpecies s, RomData r, LTable sprites)
        {
            LTable rec = new LTable();
            string display = Names.Display(s.Name);
            rec.Set("name", display).Set("dex", s.National);
            rec.Set("types", new List<object>(s.Types));
            rec.Set("baseStats", new LTable().Set("hp", s.Stats[0]).Set("attack", s.Stats[1]).Set("defense", s.Stats[2])
                .Set("speed", s.Stats[3]).Set("specialAttack", s.Stats[4]).Set("specialDefense", s.Stats[5]));
            rec.Set("catchRate", s.CatchRate).Set("baseExp", Math.Min(255, s.BaseExp));
            rec.Set("growthRate", s.Growth < Growth.Length ? Growth[s.Growth] : "MEDIUM_FAST");
            rec.Set("genderRatio", s.GenderRatio).Set("eggCycles", s.EggCycles).Set("friendship", s.Friendship);
            rec.Set("eggGroups", new List<object> { s.Egg1, s.Egg2 });
            rec.Set("itemCommon", HeldItem(r, s.Item1)).Set("itemRare", HeldItem(r, s.Item2));

            List<object> abilities = new List<object>();
            List<string> lost = new List<string>();
            foreach (int a in s.Abilities)
            {
                if (a <= 0) continue;
                if (a < Gen3Ref.AbilityNames.Length && a <= 76)
                {
                    string id = Names.IdOf(Gen3Ref.AbilityNames[a]);
                    if (!abilities.Contains(id)) abilities.Add(id);
                }
                else if (a < r.AbilityNames.Count && !lost.Contains(Names.Display(r.AbilityNames[a]))) lost.Add(Names.Display(r.AbilityNames[a]));
            }
            if (lost.Count > 0) abilityNotes.Add(display + " (" + string.Join(", ", lost.ToArray()) + (abilities.Count == 0 ? "; now has no ability" : "") + ")");
            rec.Set("abilities", abilities);

            List<object> learnset = new List<object>();
            HashSet<string> seen = new HashSet<string>();
            foreach (int[] row in s.Learnset)
            {
                string move = MoveId(row[1], r);
                if (move == null) continue;
                int level = Math.Max(1, Math.Min(100, row[0]));
                if (!seen.Add(level + "/" + move)) continue;
                learnset.Add(new LTable().Set("level", level).Set("move", move));
            }
            rec.Set("learnset", learnset);

            List<object> tmhm = new List<object>();
            foreach (int m in s.TmMoves)
            {
                if (m > 354) continue;
                string id = Names.IdOf(Gen3Ref.MoveNames[m]);
                if (gen3TmMoves.Contains(id) && !tmhm.Contains(id)) tmhm.Add(id);
            }
            rec.Set("tmhm", tmhm);

            List<object> evos = new List<object>();
            foreach (int[] e in s.Evolutions)
            {
                LTable row = EvolutionRow(r, s, e);
                if (row != null) evos.Add(row);
            }
            rec.Set("evolutions", evos);

            rec.Set("dexEntry", new LTable().Set("kind", string.IsNullOrEmpty(s.Category) ? "???" : s.Category)
                .Set("height", s.HeightDm).Set("weight", s.WeightHg));
            rec.Set("spriteFront", sprites["front"]).Set("spriteBack", sprites["back"]);
            rec.Set("trueColor", true);
            return rec;
        }

        private string HeldItem(RomData r, int item)
        {
            if (item <= 0 || item >= r.ItemNames.Count) return null;
            string id = Names.IdOf(r.ItemNames[item]);
            return id != null && gen3Items.Contains(id) ? id : null;
        }

        // ---- evolutions ----------------------------------------------------
        private LTable EvolutionRow(RomData r, DsSpecies s, int[] e)
        {
            int method = e[0], param = e[1], target = e[2];
            string into;
            if (target <= 386) { if (!natId.TryGetValue(target, out into)) return null; }
            else if (importing.Contains(target)) into = natId[target];
            else return null;
            string who = Names.Display(s.Name) + " -> " + Names.Display(r.Species.ContainsKey(target) ? r.Species[target].Name : into);
            LTable row = new LTable().Set("species", into);
            switch (method)
            {
                case 1: return row.Set("method", "EVO_FRIENDSHIP");
                case 2: return row.Set("method", "EVO_FRIENDSHIP_DAY");
                case 3: return row.Set("method", "EVO_FRIENDSHIP_NIGHT");
                case 4: return row.Set("method", "EVO_LEVEL").Set("level", param);
                case 5: return row.Set("method", "EVO_TRADE");
                case 6:
                    {
                        string item = EvoItem(r, param, false, who);
                        return item == null ? null : row.Set("method", "EVO_TRADE_ITEM").Set("item", item);
                    }
                case 7:
                    {
                        string item = EvoItem(r, param, true, who);
                        return item == null ? null : row.Set("method", "EVO_ITEM").Set("item", item);
                    }
                case 8: return row.Set("method", "EVO_LEVEL_ATK_GT_DEF").Set("level", param);
                case 9: return row.Set("method", "EVO_LEVEL_ATK_EQ_DEF").Set("level", param);
                case 10: return row.Set("method", "EVO_LEVEL_ATK_LT_DEF").Set("level", param);
                case 11: return row.Set("method", "EVO_LEVEL_SILCOON").Set("level", param);
                case 12: return row.Set("method", "EVO_LEVEL_CASCOON").Set("level", param);
                case 13: return row.Set("method", "EVO_LEVEL_NINJASK").Set("level", param);
                case 14: return row.Set("method", "EVO_LEVEL_SHEDINJA").Set("level", param);
                case 15: return row.Set("method", "EVO_BEAUTY").Set("param", param);
                case 16:
                case 17:
                    {
                        string item = EvoItem(r, param, true, who);
                        if (item == null) return null;
                        evoNotes.Add(who + ": " + item.Replace('_', ' ') + " works on either gender");
                        return row.Set("method", "EVO_ITEM").Set("item", item);
                    }
                case 18:
                case 19:
                    {
                        string item = EvoItem(r, param, true, who);
                        if (item == null) return null;
                        evoNotes.Add(who + ": use " + item.Replace('_', ' ') + " from the bag (was: level up holding it at " + (method == 18 ? "day" : "night") + ")");
                        return row.Set("method", "EVO_ITEM").Set("item", item);
                    }
                case 20:
                    {
                        int level = 0;
                        foreach (int[] l in s.Learnset) if (l[1] == param) { level = l[0]; break; }
                        if (level <= 1) level = 40;
                        string move = param < r.MoveNames.Count ? Names.Display(r.MoveNames[param]) : "a move";
                        evoNotes.Add(who + ": level " + level + " (was: level up knowing " + move + ")");
                        return row.Set("method", "EVO_LEVEL").Set("level", level);
                    }
                case 21:
                    evoNotes.Add(who + ": level 32 (was: level up with another Pokemon in the party)");
                    return row.Set("method", "EVO_LEVEL").Set("level", 32);
                case 22:
                case 23:
                    {
                        // Two gender rows on one species (Burmy): split by personality like Wurmple.
                        int pair = 0;
                        foreach (int[] o in s.Evolutions) if ((o[0] == 22 || o[0] == 23) && o[1] == param) pair++;
                        if (pair >= 2)
                        {
                            evoNotes.Add(who + ": split by personality instead of gender");
                            return row.Set("method", method == 23 ? "EVO_LEVEL_SILCOON" : "EVO_LEVEL_CASCOON").Set("level", param);
                        }
                        evoNotes.Add(who + ": level " + param + " for either gender");
                        return row.Set("method", "EVO_LEVEL").Set("level", param);
                    }
                case 24:
                    return ByStone(row, "THUNDERSTONE", who, "level up at a magnetic field");
                case 25:
                    return ByStone(row, "LEAF_STONE", who, "level up near a Moss Rock");
                case 26:
                    {
                        if (!opt.NewItems) return null;
                        AddItem("ICE_STONE", "ICE STONE", true);
                        evoNotes.Add(who + ": ICE STONE (was: level up near an Ice Rock)");
                        return row.Set("method", "EVO_ITEM").Set("item", "ICE_STONE");
                    }
            }
            evoNotes.Add(who + ": unknown evolution method " + method + ", left out");
            return null;
        }

        private LTable ByStone(LTable row, string stone, string who, string was)
        {
            evoNotes.Add(who + ": " + stone.Replace('_', ' ') + " (was: " + was + ")");
            return row.Set("method", "EVO_ITEM").Set("item", stone);
        }

        private string EvoItem(RomData r, int item, bool usable, string who)
        {
            if (item <= 0 || item >= r.ItemNames.Count) return null;
            string name = r.ItemNames[item];
            string id = Names.IdOf(name);
            if (id == null) return null;
            if (gen3Items.Contains(id)) return id;
            if (!opt.NewItems) { evoNotes.Add(who + ": needs " + Names.Display(name) + ", which Gen 3 doesn't have (left out)"); return null; }
            AddItem(id, Names.Display(name), usable);
            return id;
        }

        private void AddItem(string id, string name, bool usable)
        {
            LTable existing;
            if (newItems.TryGetValue(id, out existing))
            {
                if (usable) ((LTable)existing["gen3"]).Set("fieldUse", "evo");
                return;
            }
            LTable rec = new LTable().Set("name", name).Set("price", 2100).Set("pocket", "ITEMS")
                .Set("description", usable ? "A peculiar item\nthat makes certain\nspecies evolve." : "An item that some\nPOKeMON hold to\nevolve when traded.");
            if (usable) rec.Set("fieldUse", "evo");
            newItems[id] = new LTable().Set("id", id).Set("gen3", rec);
        }

        // ---- moves ----------------------------------------------------------
        private string MoveId(int ds, RomData from)
        {
            if (ds <= 0) return null;
            if (ds <= 354) return Names.IdOf(Gen3Ref.MoveNames[ds]);
            string cached;
            if (moveIds.TryGetValue(ds, out cached)) return cached.Length == 0 ? null : cached;
            string result = opt.NewMoves ? BuildMove(ds, from) : null;
            if (!opt.NewMoves && from.Moves.ContainsKey(ds)) skippedMoves.Add(Names.Display(from.Moves[ds].Name));
            moveIds[ds] = result ?? "";
            return result;
        }

        private string BuildMove(int ds, RomData from)
        {
            // Prefer the Gen 4 data for Gen 4 moves (its effects line up with Gen 3's).
            RomData src = null;
            foreach (RomData r in roms)
            {
                if (!r.Moves.ContainsKey(ds)) continue;
                int score = (r.EffectsMatchGen3 ? 10 : 0) + (r.Gen == 4 ? 5 : 0) + r.Rank;
                if (src == null || score > ((src.EffectsMatchGen3 ? 10 : 0) + (src.Gen == 4 ? 5 : 0) + src.Rank)) src = r;
            }
            if (src == null) return null;
            DsMove m = src.Moves[ds];
            string id = Names.IdOf(m.Name);
            string display = Names.Display(m.Name);
            int chance = m.Chance;
            bool simplified;
            int effect = Effect(m, src, ref chance, out simplified);
            if (effect < 0) { skippedMoves.Add(display); return null; }
            if (simplified) simplifiedMoves.Add(display);

            LTable rec = new LTable();
            rec.Set("name", display).Set("type", m.Type).Set("power", m.Power).Set("accuracy", Math.Min(100, m.Accuracy))
               .Set("pp", Math.Min(64, m.Pp)).Set("priority", Math.Max(-7, Math.Min(7, m.Priority)))
               .Set("effect", effect).Set("secondaryChance", Math.Min(100, chance))
               .Set("target", Target(m, src)).Set("flags", Flags(m, src, effect)).Set("category", m.Category);
            newMoves.Add(new LTable().Set("id", id).Set("want", ds).Set("gen3", rec));
            return id;
        }

        private static int E(string name) { return Gen3Ref.Effect("EFFECT_" + name); }

        private static readonly Dictionary<string, string> NamedEffects = new Dictionary<string, string>
        {
            { "ROOST", "RESTORE_HP" }, { "CLOSE_COMBAT", "SUPERPOWER" }, { "FLARE_BLITZ", "DOUBLE_EDGE" },
            { "HEAD_SMASH", "DOUBLE_EDGE" }, { "FIRE_FANG", "BURN_HIT" }, { "ICE_FANG", "FREEZE_HIT" },
            { "THUNDER_FANG", "PARALYZE_HIT" }, { "SEED_FLARE", "SPECIAL_DEFENSE_DOWN_HIT" },
            { "CAPTIVATE", "SPECIAL_ATTACK_DOWN_2" }, { "HAMMER_ARM", "HIT" }, { "U_TURN", "HIT" },
        };

        /// <summary>Gen 3 effect number, or -1 when Gen 3 can't do the move at all.</summary>
        private int Effect(DsMove m, RomData src, ref int chance, out bool simplified)
        {
            simplified = false;
            string named;
            if (NamedEffects.TryGetValue(Names.IdOf(m.Name), out named))
            {
                simplified = true;
                if (named == "HIT" || named == "RESTORE_HP" || named == "SUPERPOWER" || named == "DOUBLE_EDGE" || named == "SPECIAL_ATTACK_DOWN_2") chance = 0;
                if (chance == 0 && named.EndsWith("_HIT") && named != "HIT") chance = 10;
                return E(named);
            }
            if (src.EffectsMatchGen3 && m.NativeEffect < 214) return m.NativeEffect;
            if (m.Gen == 5) return Synth5(m, ref chance, ref simplified);
            if (m.Category == "status") return -1;
            simplified = true;
            chance = 0;
            return E("HIT");
        }

        // Gen 3 stat order: ATTACK, DEFENSE, SPEED, SPECIAL_ATTACK, SPECIAL_DEFENSE, ACCURACY, EVASION.
        private static readonly string[] StatNames = { null, "ATTACK", "DEFENSE", "SPECIAL_ATTACK", "SPECIAL_DEFENSE", "SPEED", "ACCURACY", "EVASION" };

        private int Synth5(DsMove m, ref int chance, ref bool simplified)
        {
            simplified = true;
            int s1 = m.StatIds[0], st1 = m.StatStages[0];
            int stats = 0;
            for (int i = 0; i < 3; i++) if (m.StatIds[i] > 0 && m.StatStages[i] != 0) stats++;
            bool self = m.NativeTarget == 7 || m.NativeTarget == 6 || m.NativeTarget == 10;
            if (m.Category != "status")
            {
                if (m.HitMax > 1) { chance = 0; return E(m.HitMin == 2 && m.HitMax == 2 ? "DOUBLE_HIT" : "MULTI_HIT"); }
                if (m.Recoil > 0) { chance = 0; simplified = m.Recoil != 50; return E("ABSORB"); }
                if (m.Recoil < 0) { chance = 0; return E(m.Recoil <= -33 ? "DOUBLE_EDGE" : "RECOIL"); }
                if (m.Inflict >= 1 && m.Inflict <= 6 && m.InflictChance > 0)
                {
                    string[] hit = { null, "PARALYZE_HIT", null, "FREEZE_HIT", "BURN_HIT", "POISON_HIT", "CONFUSE_HIT" };
                    if (hit[m.Inflict] != null) { chance = m.InflictChance; simplified = false; return E(hit[m.Inflict]); }
                }
                if (m.Flinch > 0) { chance = m.Flinch; simplified = false; return E("FLINCH_HIT"); }
                if (stats == 1 && st1 < 0 && s1 >= 1 && s1 <= 7 && !self && m.StatChances[0] > 0)
                {
                    chance = m.StatChances[0]; simplified = st1 != -1;
                    return E(StatNames[s1] + "_DOWN_HIT");
                }
                if (stats >= 1 && st1 > 0 && m.StatChances[0] > 0)
                {
                    chance = m.StatChances[0];
                    if (stats >= 5) return E("ALL_STATS_UP_HIT");
                    if (s1 == 1) return E("ATTACK_UP_HIT");
                    if (s1 == 2) return E("DEFENSE_UP_HIT");
                }
                if (stats >= 1 && st1 < 0 && (m.StatChances[0] == 0 || m.StatChances[0] == 100))
                {
                    chance = 0;
                    if (s1 == 3 && stats == 1) return E("OVERHEAT");
                    return E("SUPERPOWER");
                }
                chance = 0;
                if (m.Crit > 0) { simplified = false; return E("HIGH_CRITICAL"); }
                simplified = m.Inflict != 0 || stats != 0 || m.Heal != 0;
                return E("HIT");
            }
            chance = 0;
            if (stats >= 1 && s1 >= 1 && s1 <= 7)
            {
                HashSet<int> set = new HashSet<int>();
                for (int i = 0; i < 3; i++) if (m.StatIds[i] > 0 && m.StatStages[i] != 0) set.Add(m.StatIds[i]);
                if (st1 > 0)
                {
                    if (set.Count >= 2)
                    {
                        if (set.Contains(3) && set.Contains(4)) return E("CALM_MIND");
                        if (set.Contains(1) && set.Contains(5)) return E("DRAGON_DANCE");
                        if (set.Contains(1) && set.Contains(2)) return E("BULK_UP");
                        if (set.Contains(2) && set.Contains(4)) return E("COSMIC_POWER");
                    }
                    else simplified = false;
                    return E(StatNames[s1] + (st1 >= 2 ? "_UP_2" : "_UP"));
                }
                simplified = set.Count > 1;
                return E(StatNames[s1] + (st1 <= -2 ? "_DOWN_2" : "_DOWN"));
            }
            switch (m.Inflict)
            {
                case 1: simplified = false; return E("PARALYZE");
                case 2: simplified = false; return E("SLEEP");
                case 4: simplified = false; return E("WILL_O_WISP");
                case 5: simplified = false; return E("POISON");
                case 6: simplified = false; return E("CONFUSE");
            }
            if (m.Heal > 0 && self) return E("RESTORE_HP");
            return -1;
        }

        private static int Target(DsMove m, RomData src)
        {
            int t;
            if (src.TargetMap.TryGetValue(m.NativeTarget, out t)) return t;
            if (m.Gen == 5)
            {
                switch (m.NativeTarget)
                {
                    case 2: return 2;
                    case 4: return 32;
                    case 5: return 8;
                    case 6: case 7: case 8: case 10: case 12: return 16;
                    case 9: return 4;
                    case 11: return 64;
                    case 13: return 1;
                    default: return 0;
                }
            }
            return m.Category == "status" ? 16 : 0;
        }

        private static int Flags(DsMove m, RomData src, int effect)
        {
            int flags = 0;
            bool hitsOthers = Target(m, src) != 16;
            for (int bit = 0; bit < 6; bit++)
            {
                int nb = src.FlagBits[bit];
                bool on;
                if (nb >= 0) on = ((m.NativeFlags >> nb) & 1) != 0;
                else
                {
                    switch (bit)
                    {
                        case 0: on = m.Category == "physical"; break;
                        case 1: on = hitsOthers; break;
                        case 2: on = m.Category == "status" && hitsOthers; break;
                        case 3: on = m.Category == "status" && !hitsOthers; break;
                        case 4: on = hitsOthers; break;
                        default: on = m.Power > 0 && effect != E("FLINCH_HIT"); break;
                    }
                }
                if (on) flags |= 1 << bit;
            }
            return flags;
        }
    }
}

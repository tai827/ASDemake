// DS Pokemon Importer - reads Pokemon data out of Gen 4 / Gen 5 NDS ROMs.
using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

namespace DsImport
{
    public static class Names
    {
        /// <summary>Same rule as the engine's Schemas.gen3View.idOf.</summary>
        public static string IdOf(string name)
        {
            if (string.IsNullOrEmpty(name)) return null;
            string s = name.Replace("\u00e9", "E").Replace("\u00c9", "E")
                .Replace("\u2640", "_F").Replace("\u2642", "_M").Replace("'", "").Replace("\u2019", "");
            s = s.ToUpperInvariant();
            s = Regex.Replace(s, "[^A-Z0-9]+", "_");
            s = s.Trim('_');
            return s.Length == 0 ? null : s;
        }

        /// <summary>Gen 3 style display name: upper case, Gen 3 symbols.</summary>
        public static string Display(string name)
        {
            if (name == null) return "";
            string s = name.Replace("\u2019", "'").Trim();
            return s.ToUpperInvariant().Replace("\u00c9", "\u00e9");
        }
    }

    public class DsSpecies
    {
        public int National;
        public string Name;
        public int[] Stats = new int[6]; // HP, Atk, Def, Spe, SpA, SpD
        public string[] Types;
        public int CatchRate, BaseExp, GenderRatio, EggCycles, Friendship, Growth, Egg1, Egg2;
        public int[] Abilities;
        public int Item1, Item2;
        public List<int> TmMoves = new List<int>();
        public string Category;
        public int HeightDm, WeightHg;
        public List<int[]> Learnset = new List<int[]>();   // {level, move}
        public List<int[]> Evolutions = new List<int[]>(); // {gen 4 method, param, target national}
    }

    public class DsMove
    {
        public int Id;
        public string Name;
        public int Gen;
        public string Type;
        public string Category; // physical / special / status
        public int Power, Accuracy, Pp, Priority, Chance;
        public int NativeEffect, NativeTarget, NativeFlags;
        // Gen 5 structured fields
        public int Inflict, InflictChance, HitMin, HitMax, Crit, Flinch, Recoil, Heal;
        public int[] StatIds = new int[3], StatStages = new int[3], StatChances = new int[3];
    }

    public class RomData
    {
        public static readonly string[] Gen3Types = { "NORMAL", "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST", "STEEL", "MYSTERY", "FIRE", "WATER", "GRASS", "ELECTRIC", "PSYCHIC", "ICE", "DRAGON", "DARK" };
        public static readonly string[] Gen5Types = { "NORMAL", "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST", "STEEL", "FIRE", "WATER", "GRASS", "ELECTRIC", "PSYCHIC", "ICE", "DRAGON", "DARK" };

        public string Path;
        public NdsRom Rom;
        public int Gen;
        public string Game;
        public int Rank;
        public int MaxNational;
        public List<string> SpeciesNames, MoveNames, AbilityNames, ItemNames, Categories;
        public Dictionary<int, DsSpecies> Species = new Dictionary<int, DsSpecies>();
        public Dictionary<int, DsMove> Moves = new Dictionary<int, DsMove>();
        public int[] TmTable;
        public bool EffectsMatchGen3;
        public Dictionary<int, int> TargetMap = new Dictionary<int, int>();
        public int[] FlagBits = new int[6];
        public List<string> Notes = new List<string>();

        public override string ToString() { return "Pokemon " + Game + " (Gen " + Gen + ")"; }

        private static readonly Dictionary<string, string[]> Games = new Dictionary<string, string[]>
        {
            // code prefix -> game name, gen, rank, family
            { "ADA", new[] { "Diamond", "4", "1", "dp" } },
            { "APA", new[] { "Pearl", "4", "1", "dp" } },
            { "CPU", new[] { "Platinum", "4", "2", "pt" } },
            { "IPK", new[] { "HeartGold", "4", "3", "hgss" } },
            { "IPG", new[] { "SoulSilver", "4", "3", "hgss" } },
            { "IRB", new[] { "Black", "5", "1", "bw" } },
            { "IRA", new[] { "White", "5", "1", "bw" } },
            { "IRE", new[] { "Black 2", "5", "2", "bw" } },
            { "IRD", new[] { "White 2", "5", "2", "bw" } },
        };

        // personal, learnsets, evolutions, moves, text
        private static readonly Dictionary<string, string[]> Paths = new Dictionary<string, string[]>
        {
            { "dp", new[] { "poketool/personal/personal.narc", "poketool/personal/wotbl.narc", "poketool/personal/evo.narc", "poketool/waza/waza_tbl.narc", "msgdata/msg.narc" } },
            { "pt", new[] { "poketool/personal/pl_personal.narc", "poketool/personal/wotbl.narc", "poketool/personal/evo.narc", "poketool/waza/pl_waza_tbl.narc", "msgdata/pl_msg.narc" } },
            { "hgss", new[] { "a/0/0/2", "a/0/3/3", "a/0/3/4", "a/0/1/1", "a/0/2/7" } },
            { "bw", new[] { "a/0/1/6", "a/0/1/8", "a/0/1/9", "a/0/2/1", "a/0/0/2" } },
        };

        public static string Identify(string path, out string error)
        {
            error = null;
            try
            {
                using (System.IO.FileStream fs = System.IO.File.OpenRead(path))
                {
                    byte[] head = new byte[16];
                    if (fs.Read(head, 0, 16) < 16) { error = "not an NDS ROM"; return null; }
                    string code = Encoding.ASCII.GetString(head, 12, 4);
                    string[] g;
                    if (code.Length == 4 && Games.TryGetValue(code.Substring(0, 3), out g))
                        return "Pokemon " + g[0] + " (Gen " + g[1] + ", " + code + ")";
                    error = "not a Gen 4 or Gen 5 Pokemon game (code " + code + ")";
                    return null;
                }
            }
            catch (Exception ex) { error = ex.Message; return null; }
        }

        public static RomData Load(string path, Action<string> log)
        {
            RomData r = new RomData();
            r.Path = path;
            r.Rom = new NdsRom(path);
            string[] g;
            if (r.Rom.Code.Length != 4 || !Games.TryGetValue(r.Rom.Code.Substring(0, 3), out g))
                throw new Exception(System.IO.Path.GetFileName(path) + " is not a Gen 4 or Gen 5 Pokemon ROM (game code " + r.Rom.Code + ").");
            r.Game = g[0];
            r.Gen = int.Parse(g[1]);
            r.Rank = int.Parse(g[2]);
            r.MaxNational = r.Gen == 4 ? 493 : 649;
            string[] paths = Paths[g[3]];
            if (log != null) log("Reading " + r + " [" + r.Rom.Code + "]...");

            r.LoadText(paths[4]);
            List<byte[]> personal = r.FindNarc(paths[0], r.IsPersonal, "base stats");
            List<byte[]> learn = r.FindNarc(paths[1], r.IsLearnsets, "level-up moves");
            List<byte[]> evo = r.FindNarc(paths[2], r.IsEvolutions, "evolutions");
            List<byte[]> moves = r.FindNarc(paths[3], r.IsMoves, "moves");
            r.TmTable = r.FindTmTable();
            if (r.TmTable == null) r.Notes.Add("TM list not found in " + r.Game + "; TM compatibility skipped.");

            int[] heights = null, weights = null;
            if (r.Gen == 4) r.FindHeightsWeights(out heights, out weights);

            for (int n = 1; n <= r.MaxNational && n < personal.Count; n++)
            {
                DsSpecies s = r.ParsePersonal(personal[n], n);
                if (s == null) continue;
                s.Name = n < r.SpeciesNames.Count ? r.SpeciesNames[n] : ("SPECIES_" + n);
                s.Category = r.Categories != null && n < r.Categories.Count ? CleanCategory(r.Categories[n]) : "";
                if (heights != null) { s.HeightDm = heights[n]; s.WeightHg = weights[n]; }
                if (n < learn.Count) s.Learnset = r.ParseLearnset(learn[n]);
                if (n < evo.Count) s.Evolutions = r.ParseEvolutions(evo[n]);
                r.Species[n] = s;
            }
            if (moves[33].Length > 2 && moves[52].Length > 2 && moves[45].Length > 2 && moves[33][2] != moves[52][2])
            {
                r.catPhysical = moves[33][2]; r.catSpecial = moves[52][2];
            }
            for (int m = 1; m < moves.Count && m < r.MoveNames.Count; m++)
            {
                DsMove mv = r.ParseMove(moves[m], m);
                if (mv != null) r.Moves[m] = mv;
            }
            r.CheckAgainstGen3();
            if (log != null)
                log("  " + r.Species.Count + " Pokemon, " + r.Moves.Count + " moves" +
                    (r.TmTable != null ? ", " + r.TmTable.Length + " TMs/HMs" : "") +
                    (r.EffectsMatchGen3 ? "" : " (move effects rebuilt from move details)"));
            return r;
        }

        private static string CleanCategory(string s)
        {
            if (s == null) return "";
            s = s.Replace("\n", " ").Trim();
            int i = s.IndexOf(" Pok", StringComparison.OrdinalIgnoreCase);
            if (i > 0) s = s.Substring(0, i);
            return Names.Display(s);
        }

        // ---- text --------------------------------------------------------
        private void LoadText(string knownPath)
        {
            List<string> candidates = new List<string>();
            if (Rom.Has(knownPath)) candidates.Add(knownPath);
            foreach (string f in Rom.FileNames)
                if (!candidates.Contains(f) && (f.StartsWith("msgdata/") || (Gen == 5 && f == "a/0/0/3"))) candidates.Add(f);
            foreach (string path in candidates)
            {
                List<byte[]> files = Narc.TryParse(Rom.File(path));
                if (files == null) continue;
                for (int i = 0; i < files.Count; i++)
                {
                    List<string> t;
                    try { t = Gen == 4 ? Text4.Decode(files[i]) : Text5.Decode(files[i]); }
                    catch (Exception) { continue; }
                    if (t.Count < 3) continue;
                    if (SpeciesNames == null && t.Count >= MaxNational + 1 && At(t, 1) == "BULBASAUR" && At(t, 4) == "CHARMANDER") SpeciesNames = t;
                    else if (MoveNames == null && t.Count >= 468 && At(t, 1) == "POUND" && At(t, 33) == "TACKLE") MoveNames = t;
                    else if (AbilityNames == null && t.Count >= 124 && At(t, 1) == "STENCH" && At(t, 2) == "DRIZZLE") AbilityNames = t;
                    else if (ItemNames == null && t.Count >= 400 && At(t, 1) == "MASTER_BALL" && At(t, 2) == "ULTRA_BALL") ItemNames = t;
                    else if (Categories == null && t.Count >= MaxNational + 1 && Starts(t, 1, "SEED") && Starts(t, 4, "LIZARD") && Starts(t, 25, "MOUSE")) Categories = t;
                    if (SpeciesNames != null && MoveNames != null && AbilityNames != null && ItemNames != null && Categories != null) return;
                }
                if (SpeciesNames != null && MoveNames != null && AbilityNames != null && ItemNames != null) break;
            }
            if (SpeciesNames == null || MoveNames == null || AbilityNames == null || ItemNames == null)
                throw new Exception(Game + ": couldn't find the English Pokemon/move/ability/item names. Only English (USA/Europe) ROMs are supported.");
            if (Categories == null) Notes.Add(Game + ": Pokedex categories not found; left blank.");
        }

        private static string At(List<string> t, int i) { return i < t.Count ? Names.IdOf(t[i]) : null; }
        private static bool Starts(List<string> t, int i, string prefix)
        {
            string s = At(t, i);
            return s != null && s.StartsWith(prefix);
        }

        // ---- archives ----------------------------------------------------
        private List<byte[]> FindNarc(string knownPath, Func<List<byte[]>, bool> test, string what)
        {
            List<byte[]> known = Rom.Has(knownPath) ? Narc.TryParse(Rom.File(knownPath)) : null;
            if (known != null && test(known)) return known;
            foreach (string f in Rom.FileNames)
            {
                byte[] d = Rom.File(f);
                if (d == null || d.Length < 16 || d[0] != 'N' || d[1] != 'A' || d[2] != 'R' || d[3] != 'C') continue;
                List<byte[]> n = Narc.TryParse(d);
                if (n != null && test(n)) { Notes.Add(Game + ": " + what + " found at " + f); return n; }
            }
            throw new Exception(Game + ": couldn't find the " + what + " data in this ROM.");
        }

        private int PersonalSize { get { return Gen == 4 ? 44 : 60; } }

        private bool IsPersonal(List<byte[]> n)
        {
            if (n.Count <= MaxNational) return false;
            byte[] b = n[1];
            if (b.Length < PersonalSize || (Gen == 4 && b.Length != 44)) return false;
            return b[0] == 45 && b[1] == 49 && b[2] == 49 && b[3] == 45 && b[4] == 65 && b[5] == 65;
        }

        private bool IsLearnsets(List<byte[]> n)
        {
            if (n.Count <= MaxNational || n[1].Length < 4) return false;
            if (Gen == 4) return Bin.U16(n[1], 0) == (33 | (1 << 9)) && n[1].Length % 2 == 0;
            return Bin.U16(n[1], 0) == 33 && Bin.U16(n[1], 2) == 1;
        }

        private bool IsEvolutions(List<byte[]> n)
        {
            if (n.Count <= MaxNational || n[1].Length < 42) return false;
            return Bin.U16(n[1], 0) == 4 && Bin.U16(n[1], 2) == 16 && Bin.U16(n[1], 4) == 2;
        }

        private bool IsMoves(List<byte[]> n)
        {
            if (n.Count < (Gen == 4 ? 468 : 560) || n.Count > 2000) return false;
            byte[] t = n[33];
            if (Gen == 4) return t.Length == 16 && t[4] == 0 && t[6] == 35 && (t[3] == 35 || t[3] == 40 || t[3] == 50);
            return t.Length >= 36 && t[0] == 0 && t[5] == 35 && (t[3] == 35 || t[3] == 40 || t[3] == 50);
        }

        private int[] FindTmTable()
        {
            byte[] seq = Gen == 4 ? Bin.U16Seq(264, 337, 352, 347, 46) : Bin.U16Seq(468, 337, 473, 347, 46);
            int length = Gen == 4 ? 100 : 101;
            List<byte[]> blobs = new List<byte[]>();
            blobs.Add(Rom.Arm9());
            foreach (byte[] o in Rom.Overlays9()) blobs.Add(o);
            foreach (byte[] blob in blobs)
            {
                int p = Bin.IndexOf(blob, seq, 0);
                while (p >= 0)
                {
                    if (p % 2 == 0 && p + length * 2 <= blob.Length)
                    {
                        int[] table = new int[length];
                        bool ok = true;
                        for (int i = 0; i < length; i++)
                        {
                            table[i] = Bin.U16(blob, p + 2 * i);
                            if (table[i] == 0 || table[i] >= MoveNames.Count) { ok = false; break; }
                        }
                        if (ok) return table;
                    }
                    p = Bin.IndexOf(blob, seq, p + 1);
                }
            }
            return null;
        }

        private void FindHeightsWeights(out int[] heights, out int[] weights)
        {
            heights = null; weights = null;
            int h = Bin.IndexOf(Rom.Data, Bin.U32Seq(7, 10, 20, 6, 11, 17), 0);
            int w = Bin.IndexOf(Rom.Data, Bin.U32Seq(69, 130, 1000, 85, 190, 905), 0);
            if (h < 0 || w < 0 || h + 4 * MaxNational > Rom.Data.Length || w + 4 * MaxNational > Rom.Data.Length)
            {
                Notes.Add(Game + ": Pokedex heights/weights not found; left at 0.");
                return;
            }
            heights = new int[MaxNational + 1];
            weights = new int[MaxNational + 1];
            for (int n = 1; n <= MaxNational; n++)
            {
                heights[n] = Bin.I32(Rom.Data, h + 4 * (n - 1));
                weights[n] = Bin.I32(Rom.Data, w + 4 * (n - 1));
            }
            if (heights[25] != 4 || weights[25] != 60) { heights = null; weights = null; Notes.Add(Game + ": Pokedex heights/weights looked wrong; left at 0."); }
        }

        // ---- records -----------------------------------------------------
        private string TypeName(int t)
        {
            if (Gen == 4) return t >= 0 && t < Gen3Types.Length ? Gen3Types[t] : "NORMAL";
            return t >= 0 && t < Gen5Types.Length ? Gen5Types[t] : "NORMAL";
        }

        private DsSpecies ParsePersonal(byte[] b, int n)
        {
            if (b == null || b.Length < PersonalSize) return null;
            DsSpecies s = new DsSpecies();
            s.National = n;
            for (int i = 0; i < 6; i++) s.Stats[i] = b[i];
            string t1 = TypeName(b[6]), t2 = TypeName(b[7]);
            s.Types = t1 == t2 ? new[] { t1 } : new[] { t1, t2 };
            s.CatchRate = b[8];
            int tmOffset, tmBits;
            if (Gen == 4)
            {
                s.BaseExp = b[9];
                s.Item1 = Bin.U16(b, 12); s.Item2 = Bin.U16(b, 14);
                s.GenderRatio = b[16]; s.EggCycles = b[17]; s.Friendship = b[18]; s.Growth = b[19];
                s.Egg1 = b[20]; s.Egg2 = b[21];
                s.Abilities = new[] { (int)b[22], (int)b[23] };
                tmOffset = 28; tmBits = 100;
            }
            else
            {
                s.Item1 = Bin.U16(b, 12); s.Item2 = Bin.U16(b, 14);
                s.GenderRatio = b[18]; s.EggCycles = b[19]; s.Friendship = b[20]; s.Growth = b[21];
                s.Egg1 = b[22]; s.Egg2 = b[23];
                s.Abilities = new[] { (int)b[24], (int)b[25] };
                s.BaseExp = Bin.U16(b, 34);
                s.HeightDm = Bin.U16(b, 36); s.WeightHg = Bin.U16(b, 38);
                tmOffset = 40; tmBits = 101;
            }
            if (s.Stats[0] == 0) return null;
            if (TmTable != null)
            {
                for (int i = 0; i < tmBits && i < TmTable.Length; i++)
                {
                    int byteIndex = tmOffset + (i >> 3);
                    if (byteIndex < b.Length && (b[byteIndex] & (1 << (i & 7))) != 0) s.TmMoves.Add(TmTable[i]);
                }
            }
            return s;
        }

        private List<int[]> ParseLearnset(byte[] b)
        {
            List<int[]> rows = new List<int[]>();
            if (Gen == 4)
            {
                for (int o = 0; o + 1 < b.Length; o += 2)
                {
                    int v = Bin.U16(b, o);
                    if (v == 0xFFFF) break;
                    rows.Add(new[] { v >> 9, v & 0x1FF });
                }
            }
            else
            {
                for (int o = 0; o + 3 < b.Length; o += 4)
                {
                    int m = Bin.U16(b, o), l = Bin.U16(b, o + 2);
                    if (m == 0xFFFF) break;
                    rows.Add(new[] { l, m });
                }
            }
            return rows;
        }

        private List<int[]> ParseEvolutions(byte[] b)
        {
            List<int[]> rows = new List<int[]>();
            for (int i = 0; i < 7 && i * 6 + 5 < b.Length; i++)
            {
                int m = Bin.U16(b, i * 6), p = Bin.U16(b, i * 6 + 2), t = Bin.U16(b, i * 6 + 4);
                if (m == 0 || t == 0) continue;
                if (Gen == 5) m = m <= 6 ? m : (m == 7 ? 5 : m - 1); // to Gen 4 numbering
                rows.Add(new[] { m, p, t });
            }
            return rows;
        }

        private int catPhysical = 0, catSpecial = 1;

        private DsMove ParseMove(byte[] b, int id)
        {
            if (b == null) return null;
            DsMove m = new DsMove();
            m.Id = id; m.Gen = Gen;
            m.Name = MoveNames[id];
            int cat;
            if (Gen == 4)
            {
                if (b.Length < 12) return null;
                m.NativeEffect = Bin.U16(b, 0); cat = b[2]; m.Power = b[3]; m.Type = TypeName(b[4]);
                m.Accuracy = b[5]; m.Pp = b[6]; m.Chance = b[7]; m.NativeTarget = Bin.U16(b, 8);
                m.Priority = Bin.S8(b, 10); m.NativeFlags = b[11];
            }
            else
            {
                if (b.Length < 36) return null;
                m.Type = TypeName(b[0]); cat = b[2]; m.Power = b[3]; m.Accuracy = b[4]; m.Pp = b[5];
                m.Priority = Bin.S8(b, 6); m.HitMin = b[7] & 0xF; m.HitMax = b[7] >> 4;
                m.Inflict = Bin.U16(b, 8); m.InflictChance = b[10]; m.Crit = b[14]; m.Flinch = b[15];
                m.NativeEffect = Bin.U16(b, 16); m.Recoil = Bin.S8(b, 18); m.Heal = Bin.S8(b, 19);
                m.NativeTarget = b[20];
                for (int i = 0; i < 3; i++) { m.StatIds[i] = b[21 + i]; m.StatStages[i] = Bin.S8(b, 24 + i); m.StatChances[i] = b[27 + i]; }
                m.NativeFlags = Bin.I32(b, 32);
                m.Chance = m.InflictChance > 0 ? m.InflictChance : (m.Flinch > 0 ? m.Flinch : 0);
                if (m.Accuracy > 100) m.Accuracy = 0;
            }
            m.Category = cat == catPhysical ? "physical" : cat == catSpecial ? "special" : "status";
            if (m.Power == 0) m.Category = "status";
            return m;
        }

        /// <summary>Compares this game's data for moves 1..354 with Gen 3's to learn how effects, targets and flags line up.</summary>
        private void CheckAgainstGen3()
        {
            int agree = 0, total = 0;
            Dictionary<int, Dictionary<int, int>> targets = new Dictionary<int, Dictionary<int, int>>();
            for (int i = 1; i <= 354; i++)
            {
                DsMove m;
                if (!Moves.TryGetValue(i, out m)) continue;
                total++;
                if (m.NativeEffect == Gen3Ref.MoveEffects[i]) agree++;
                Dictionary<int, int> c;
                if (!targets.TryGetValue(m.NativeTarget, out c)) { c = new Dictionary<int, int>(); targets[m.NativeTarget] = c; }
                int g3 = Gen3Ref.MoveTargets[i];
                int count;
                c.TryGetValue(g3, out count);
                c[g3] = count + 1;
            }
            EffectsMatchGen3 = total > 300 && agree * 100 >= total * 80;
            foreach (KeyValuePair<int, Dictionary<int, int>> kv in targets)
            {
                int best = 0, bestCount = -1;
                foreach (KeyValuePair<int, int> c in kv.Value) if (c.Value > bestCount) { best = c.Key; bestCount = c.Value; }
                TargetMap[kv.Key] = best;
            }
            for (int bit = 0; bit < 6; bit++)
            {
                int bestBit = -1, bestScore = 0;
                for (int nb = 0; nb < 32; nb++)
                {
                    int score = 0;
                    for (int i = 1; i <= 354; i++)
                    {
                        DsMove m;
                        if (!Moves.TryGetValue(i, out m)) continue;
                        bool a = ((Gen3Ref.MoveFlags[i] >> bit) & 1) != 0;
                        bool b = ((m.NativeFlags >> nb) & 1) != 0;
                        if (a == b) score++;
                    }
                    if (score > bestScore) { bestScore = score; bestBit = nb; }
                }
                FlagBits[bit] = total > 0 && bestScore * 100 >= total * 85 ? bestBit : -1;
            }
        }
    }
}

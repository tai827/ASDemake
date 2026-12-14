// DS Pokemon Importer - Lua literal writer and the project patch.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace DsImport
{
    /// <summary>Ordered map used for Lua tables with string keys.</summary>
    public class LTable : SortedDictionary<string, object>
    {
        public LTable() : base(StringComparer.Ordinal) { }
        public LTable Set(string key, object value) { if (value != null) this[key] = value; return this; }
    }

    public static class Lua
    {
        private static readonly HashSet<string> Keywords = new HashSet<string>(new[] {
            "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
            "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "goto" });

        public static string Quote(string s)
        {
            StringBuilder sb = new StringBuilder("\"");
            foreach (byte b in Encoding.UTF8.GetBytes(s))
            {
                if (b == '\\') sb.Append("\\\\");
                else if (b == '"') sb.Append("\\\"");
                else if (b == '\n') sb.Append("\\n");
                else if (b == '\r') sb.Append("\\r");
                else if (b < 32 || b >= 127) sb.Append('\\').Append(((int)b).ToString("000"));
                else sb.Append((char)b);
            }
            return sb.Append('"').ToString();
        }

        private static string Key(string k)
        {
            if (Regex.IsMatch(k, "^[A-Za-z_][A-Za-z0-9_]*$") && !Keywords.Contains(k)) return k;
            return "[" + Quote(k) + "]";
        }

        public static string Write(object v, int indent)
        {
            StringBuilder sb = new StringBuilder();
            Write(v, sb, indent);
            return sb.ToString();
        }

        private static void Write(object v, StringBuilder sb, int indent)
        {
            string pad = new string(' ', indent * 2);
            if (v == null) { sb.Append("nil"); return; }
            if (v is bool) { sb.Append((bool)v ? "true" : "false"); return; }
            if (v is string) { sb.Append(Quote((string)v)); return; }
            if (v is int || v is long) { sb.Append(Convert.ToInt64(v).ToString(CultureInfo.InvariantCulture)); return; }
            if (v is double) { sb.Append(((double)v).ToString("R", CultureInfo.InvariantCulture)); return; }
            LTable t = v as LTable;
            if (t != null)
            {
                if (t.Count == 0) { sb.Append("{}"); return; }
                bool simple = true;
                foreach (object x in t.Values) if (x is LTable || x is IList) { simple = false; break; }
                if (simple && t.Count <= 4)
                {
                    sb.Append("{ ");
                    bool first = true;
                    foreach (KeyValuePair<string, object> kv in t)
                    {
                        if (!first) sb.Append(", ");
                        first = false;
                        sb.Append(Key(kv.Key)).Append(" = ");
                        Write(kv.Value, sb, indent + 1);
                    }
                    sb.Append(" }");
                    return;
                }
                sb.Append("{\n");
                foreach (KeyValuePair<string, object> kv in t)
                {
                    sb.Append(pad).Append("  ").Append(Key(kv.Key)).Append(" = ");
                    Write(kv.Value, sb, indent + 1);
                    sb.Append(",\n");
                }
                sb.Append(pad).Append("}");
                return;
            }
            IList list = v as IList;
            if (list != null)
            {
                if (list.Count == 0) { sb.Append("{}"); return; }
                bool simple = true;
                foreach (object x in list) if (x is LTable || x is IList) { simple = false; break; }
                if (simple)
                {
                    sb.Append("{ ");
                    for (int i = 0; i < list.Count; i++)
                    {
                        if (i > 0) sb.Append(", ");
                        Write(list[i], sb, indent + 1);
                    }
                    sb.Append(" }");
                    return;
                }
                sb.Append("{\n");
                foreach (object x in list)
                {
                    sb.Append(pad).Append("  ");
                    Write(x, sb, indent + 1);
                    sb.Append(",\n");
                }
                sb.Append(pad).Append("}");
                return;
            }
            throw new ArgumentException("can't write " + v.GetType().Name + " to Lua");
        }

        public const string Marker = "-- DS Pokemon Importer: ";

        /// <summary>
        /// Wraps the editor project file so it still returns the project table,
        /// with the imported records added when the editor loads it. The editor's
        /// next Save writes the file back in its normal form.
        /// </summary>
        public static string PatchProject(string original, LTable header, List<LTable> species, List<LTable> moves, List<LTable> items, List<LTable> patches)
        {
            StringBuilder sb = new StringBuilder();
            sb.Append(Marker).Append("this project was changed on ").Append(DateTime.Now.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture)).Append(".\n");
            sb.Append("-- Open it in the content editor and Save once: the editor writes it back in its usual form.\n");
            sb.Append("-- A backup of the file before the import sits next to it (.bak-dsimport-...).\n");
            sb.Append("local __dsimport_project = (function(...)\n");
            sb.Append(original.TrimEnd());
            sb.Append("\nend)(...)\n");
            sb.Append("local __dsimport_data = ").Append(Write(header, 0)).Append("\n");
            AppendList(sb, "species", species);
            AppendList(sb, "moves", moves);
            AppendList(sb, "items", items);
            AppendList(sb, "patches", patches);
            sb.Append(ApplyCode);
            sb.Append("return __dsimport_project\n");
            return sb.ToString();
        }

        // One small function per record keeps LuaJIT's per-function constant limit far away.
        private static void AppendList(StringBuilder sb, string name, List<LTable> rows)
        {
            sb.Append("__dsimport_data.").Append(name).Append(" = {}\n");
            foreach (LTable row in rows)
            {
                sb.Append("__dsimport_data.").Append(name).Append("[#__dsimport_data.").Append(name).Append(" + 1] = (function() return ")
                  .Append(Write(row, 0)).Append(" end)()\n");
            }
        }

        private const string ApplyCode = @"do
  local p, D = __dsimport_project, __dsimport_data
  local function copy(v)
    if type(v) ~= ""table"" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
  end
  if type(p) == ""table"" and type(D) == ""table"" then
    p.gen3 = p.gen3 or {}; p.gen3Modes = p.gen3Modes or {}; p.gen3Exact = p.gen3Exact or {}
    for _, bag in ipairs({ ""pokemon"", ""moves"", ""items"" }) do
      p[bag] = p[bag] or {}
      p.gen3[bag] = p.gen3[bag] or {}
      p.gen3Modes[bag] = p.gen3Modes[bag] or {}
      p.gen3Exact[bag] = p.gen3Exact[bag] or {}
    end
    local function used(bag)
      local u = {}
      for _, src in ipairs({ p[bag], p.gen3[bag] }) do
        for _, rec in pairs(src) do
          local n = type(rec) == ""table"" and tonumber(rec.index)
          if n then u[n] = true end
        end
      end
      return u
    end
    local function pick(u, want, floor)
      if want and want > floor and not u[want] then u[want] = true; return want end
      local n = floor
      for i in pairs(u) do if i > n then n = i end end
      n = n + 1; u[n] = true
      return n
    end
    local function undelete(bag, id)
      local gone = type(p.deleted) == ""table"" and p.deleted[bag]
      if type(gone) == ""table"" then
        gone[id] = nil
        for i = #gone, 1, -1 do if gone[i] == id then table.remove(gone, i) end end
      end
    end
    local function register(bag, row, u, floor)
      local old = p[bag][row.id] or p.gen3[bag][row.id]
      if old ~= nil and not D.replace then return nil end
      local index = type(old) == ""table"" and tonumber(old.index)
      if not (index and index > floor) then index = pick(u, row.want, floor) end
      local rec = copy(row.gen3)
      rec.id, rec.index = row.id, index
      p.gen3[bag][row.id] = copy(rec)
      p.gen3Modes[bag][row.id] = ""register""
      p.gen3Exact[bag][row.id] = true
      local work = copy(rec)
      for k, v in pairs(row.extra or {}) do work[k] = copy(v) end
      work._isNew = true
      p[bag][row.id] = work
      undelete(bag, row.id)
      return index
    end
    local itemsUsed, movesUsed, monsUsed = used(""items""), used(""moves""), used(""pokemon"")
    for _, row in ipairs(D.items or {}) do register(""items"", row, itemsUsed, D.itemFloor or 399) end
    for _, row in ipairs(D.moves or {}) do register(""moves"", row, movesUsed, D.moveFloor or 354) end
    for _, row in ipairs(D.species or {}) do
      local index = register(""pokemon"", row, monsUsed, 439)
      if index and row.icon then
        p.gen3Assets = p.gen3Assets or {}
        p.gen3Assets[""data/generated/gba/pokemon/icons/"" .. index .. "".rgba""] = { file = row.icon, width = 32, height = 64 }
      end
    end
    local function merge(rows, add)
      rows = type(rows) == ""table"" and rows or {}
      for _, r in ipairs(add or {}) do
        local found = false
        for _, o in ipairs(rows) do
          if type(o) == ""table"" and o.species == r.species and o.method == r.method then found = true end
        end
        if not found then rows[#rows + 1] = copy(r) end
      end
      return rows
    end
    local rebuild = false
    for _, row in ipairs(D.patches or {}) do
      local work, rec = p.pokemon[row.id], p.gen3.pokemon[row.id]
      if work ~= nil or rec ~= nil then
        for _, t in ipairs({ work or false, rec or false }) do
          if t then
            if row.add then t.evolutions = merge(t.evolutions, row.add) end
            for k, v in pairs(row.sprites or {}) do t[k] = v end
          end
        end
        if rec and not p.gen3Modes.pokemon[row.id] then p.gen3Modes.pokemon[row.id] = ""patch"" end
        if work == nil then rebuild = true end
      else
        local patch = {}
        if row.full then patch.evolutions = copy(row.full) end
        for k, v in pairs(row.sprites or {}) do patch[k] = v end
        if next(patch) ~= nil then
          p.gen3.pokemon[row.id] = patch
          p.gen3Modes.pokemon[row.id] = ""patch""
          rebuild = true
        end
      end
    end
    -- Let the editor rebuild its Pokemon list from p.gen3 so the patched
    -- species show up with their full game data.
    if rebuild and type(p.gen3ContentWorkspaces) == ""table"" then p.gen3ContentWorkspaces.pokemon = nil end
  end
end
";
    }
}

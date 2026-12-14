// DS Pokemon Importer - Gen 4 / Gen 5 message files (English only).
using System;
using System.Collections.Generic;
using System.Text;

namespace DsImport
{
    public static class Text4
    {
        private static readonly Dictionary<int, string> Map = BuildMap();

        private static Dictionary<int, string> BuildMap()
        {
            Dictionary<int, string> m = new Dictionary<int, string>();
            for (int i = 0; i < 10; i++) m[0x121 + i] = ((char)('0' + i)).ToString();
            for (int i = 0; i < 26; i++)
            {
                m[0x12B + i] = ((char)('A' + i)).ToString();
                m[0x145 + i] = ((char)('a' + i)).ToString();
            }
            m[0x188] = "\u00e9";
            m[0x1AB] = "!"; m[0x1AC] = "?"; m[0x1AD] = ","; m[0x1AE] = ".";
            m[0x1AF] = "..."; m[0x1B0] = "-"; m[0x1B1] = "/";
            m[0x1B2] = "'"; m[0x1B3] = "'"; m[0x1B4] = "\""; m[0x1B5] = "\"";
            m[0x1B9] = "("; m[0x1BA] = ")";
            m[0x1BB] = "\u2642"; m[0x1BC] = "\u2640";
            m[0x1BD] = "+"; m[0x1BE] = "-"; m[0x1BF] = "*"; m[0x1C0] = "#";
            m[0x1C1] = "="; m[0x1C2] = "&"; m[0x1C3] = "~"; m[0x1C4] = ":"; m[0x1C5] = ";";
            m[0x1DE] = " ";
            m[0xE000] = "\n"; m[0x25BC] = "\n"; m[0x25BD] = "\n";
            return m;
        }

        public static List<string> Decode(byte[] data)
        {
            int count = Bin.U16(data, 0);
            int seed = Bin.U16(data, 2);
            if (4 + 8 * count > data.Length) throw new FormatException("bad message table");
            List<string> result = new List<string>(count);
            for (int i = 0; i < count; i++)
            {
                uint key = (uint)((seed * 0x2FD * (i + 1)) & 0xFFFF);
                uint key2 = key | (key << 16);
                int off = (int)(Bin.U32(data, 4 + 8 * i) ^ key2);
                int size = (int)(Bin.U32(data, 8 + 8 * i) ^ key2);
                if (off < 0 || size < 0 || off + size * 2 > data.Length) throw new FormatException("bad message entry");
                int k = (0x91BD3 * (i + 1)) & 0xFFFF;
                int[] chars = new int[size];
                for (int j = 0; j < size; j++)
                {
                    chars[j] = Bin.U16(data, off + 2 * j) ^ k;
                    k = (k + 0x493D) & 0xFFFF;
                }
                result.Add(Render(chars));
            }
            return result;
        }

        private static string Render(int[] chars)
        {
            if (chars.Length > 0 && chars[0] == 0xF100) chars = Unpack9(chars);
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < chars.Length; i++)
            {
                int c = chars[i];
                if (c == 0xFFFF) break;
                if (c == 0xFFFE)
                {
                    // command: id, parameter count, parameters
                    if (i + 2 < chars.Length) i += 2 + chars[i + 2];
                    continue;
                }
                string s;
                if (Map.TryGetValue(c, out s)) sb.Append(s);
                else sb.Append('?');
            }
            return sb.ToString();
        }

        // Some Gen 4 strings are stored as packed 9-bit characters.
        private static int[] Unpack9(int[] chars)
        {
            List<int> outList = new List<int>();
            int container = 0, bits = 0;
            for (int i = 1; i < chars.Length; i++)
            {
                container |= chars[i] << bits;
                bits += 16;
                while (bits >= 9)
                {
                    int c = container & 0x1FF;
                    container >>= 9;
                    bits -= 9;
                    if (c == 0x1FF) { outList.Add(0xFFFF); return outList.ToArray(); }
                    outList.Add(c);
                }
            }
            outList.Add(0xFFFF);
            return outList.ToArray();
        }
    }

    public static class Text5
    {
        public static List<string> Decode(byte[] data)
        {
            int sections = Bin.U16(data, 0);
            int count = Bin.U16(data, 2);
            if (sections < 1 || sections > 8 || 12 + 4 * sections > data.Length) throw new FormatException("bad text header");
            int so = Bin.I32(data, 12);
            if (so <= 0 || so + 4 + 8 * count > data.Length) throw new FormatException("bad text section");
            List<string> result = new List<string>(count);
            for (int i = 0; i < count; i++)
            {
                int off = Bin.I32(data, so + 4 + 8 * i);
                int len = Bin.U16(data, so + 8 + 8 * i);
                int start = so + off;
                if (start < 0 || start + len * 2 > data.Length) throw new FormatException("bad text entry");
                int[] enc = new int[len];
                for (int j = 0; j < len; j++) enc[j] = Bin.U16(data, start + 2 * j);
                int[] dec = new int[len];
                if (len > 0)
                {
                    int key = enc[len - 1] ^ 0xFFFF;
                    for (int j = len - 1; j >= 0; j--)
                    {
                        dec[j] = enc[j] ^ key;
                        key = ((key >> 3) | (key << 13)) & 0xFFFF;
                    }
                }
                result.Add(Render(dec));
            }
            return result;
        }

        private static string Render(int[] chars)
        {
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < chars.Length; i++)
            {
                int c = chars[i];
                if (c == 0xFFFF) break;
                if (c == 0xFFFE) { sb.Append('\n'); continue; }
                if (c == 0xF000)
                {
                    if (i + 2 < chars.Length) i += 2 + chars[i + 2];
                    continue;
                }
                if (c == 0x246D) { sb.Append('\u2642'); continue; }
                if (c == 0x246E) { sb.Append('\u2640'); continue; }
                if (c == 0x2019 || c == 0x2018) { sb.Append('\''); continue; }
                if (c >= 0xD800 && c <= 0xDFFF) { sb.Append('?'); continue; }
                if (c < 0x20 && c != '\n') continue;
                sb.Append((char)c);
            }
            return sb.ToString();
        }
    }
}

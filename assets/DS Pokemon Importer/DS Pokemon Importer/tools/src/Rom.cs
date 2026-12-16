// DS Pokemon Importer - NDS file system, NARC archives, BLZ decompression.
// C# 5 only (Windows PowerShell 5.1 compiles this with Add-Type).
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace DsImport
{
    public static class Bin
    {
        public static int U8(byte[] d, int o) { return d[o]; }
        public static int S8(byte[] d, int o) { return (sbyte)d[o]; }
        public static int U16(byte[] d, int o) { return d[o] | (d[o + 1] << 8); }
        public static uint U32(byte[] d, int o)
        {
            return (uint)(d[o] | (d[o + 1] << 8) | (d[o + 2] << 16) | (d[o + 3] << 24));
        }
        public static int I32(byte[] d, int o) { return (int)U32(d, o); }

        public static byte[] Slice(byte[] d, int start, int length)
        {
            if (start < 0 || length < 0 || start + length > d.Length) return null;
            byte[] r = new byte[length];
            Buffer.BlockCopy(d, start, r, 0, length);
            return r;
        }

        public static int IndexOf(byte[] hay, byte[] needle, int start)
        {
            if (needle.Length == 0) return -1;
            byte first = needle[0];
            int last = hay.Length - needle.Length;
            for (int i = Math.Max(0, start); i <= last; i++)
            {
                if (hay[i] != first) continue;
                bool ok = true;
                for (int j = 1; j < needle.Length; j++)
                {
                    if (hay[i + j] != needle[j]) { ok = false; break; }
                }
                if (ok) return i;
            }
            return -1;
        }

        public static byte[] U16Seq(params int[] values)
        {
            byte[] r = new byte[values.Length * 2];
            for (int i = 0; i < values.Length; i++)
            {
                r[2 * i] = (byte)(values[i] & 0xFF);
                r[2 * i + 1] = (byte)((values[i] >> 8) & 0xFF);
            }
            return r;
        }

        public static byte[] U32Seq(params int[] values)
        {
            byte[] r = new byte[values.Length * 4];
            for (int i = 0; i < values.Length; i++)
            {
                uint v = (uint)values[i];
                r[4 * i] = (byte)(v & 0xFF);
                r[4 * i + 1] = (byte)((v >> 8) & 0xFF);
                r[4 * i + 2] = (byte)((v >> 16) & 0xFF);
                r[4 * i + 3] = (byte)((v >> 24) & 0xFF);
            }
            return r;
        }
    }

    /// <summary>Backward LZ ("BLZ") used for the ARM9 binary and overlays.</summary>
    public static class Blz
    {
        public static byte[] TryDecode(byte[] data)
        {
            if (data == null || data.Length < 8) return null;
            uint encLenHdr = Bin.U32(data, data.Length - 8);
            uint inc = Bin.U32(data, data.Length - 4);
            int hdrLen = (int)(encLenHdr >> 24);
            int encLen = (int)(encLenHdr & 0xFFFFFF);
            if (hdrLen < 8 || hdrLen > 11 || encLen > data.Length || encLen < hdrLen || inc == 0 || inc > 0x1000000) return null;
            try
            {
                byte[] output = new byte[data.Length + (int)inc];
                Buffer.BlockCopy(data, 0, output, 0, data.Length);
                int src = data.Length - hdrLen;
                int dst = output.Length;
                int end = data.Length - encLen;
                while (src > end)
                {
                    src--;
                    int flags = data[src];
                    for (int b = 0; b < 8; b++)
                    {
                        if (src <= end) break;
                        if ((flags & 0x80) != 0)
                        {
                            src -= 2;
                            int v = data[src] | (data[src + 1] << 8);
                            int len = (v >> 12) + 3;
                            int disp = (v & 0xFFF) + 3;
                            for (int k = 0; k < len; k++)
                            {
                                dst--;
                                output[dst] = output[dst + disp];
                            }
                        }
                        else
                        {
                            src--; dst--;
                            output[dst] = data[src];
                        }
                        flags = (flags << 1) & 0xFF;
                    }
                }
                return output;
            }
            catch (Exception) { return null; }
        }
    }

    public static class Narc
    {
        public static List<byte[]> TryParse(byte[] data)
        {
            try { return Parse(data); } catch (Exception) { return null; }
        }

        public static List<byte[]> Parse(byte[] data)
        {
            if (data == null || data.Length < 16 || data[0] != 'N' || data[1] != 'A' || data[2] != 'R' || data[3] != 'C')
                throw new InvalidDataException("Not a NARC archive");
            int p = Bin.U16(data, 0xC);
            if (Encoding.ASCII.GetString(data, p, 4) != "BTAF") throw new InvalidDataException("NARC: missing BTAF");
            int size = Bin.I32(data, p + 4);
            int count = Bin.U16(data, p + 8);
            int[] starts = new int[count];
            int[] ends = new int[count];
            for (int i = 0; i < count; i++)
            {
                starts[i] = Bin.I32(data, p + 12 + 8 * i);
                ends[i] = Bin.I32(data, p + 16 + 8 * i);
            }
            p += size;
            if (Encoding.ASCII.GetString(data, p, 4) != "BTNF") throw new InvalidDataException("NARC: missing BTNF");
            p += Bin.I32(data, p + 4);
            if (Encoding.ASCII.GetString(data, p, 4) != "GMIF") throw new InvalidDataException("NARC: missing GMIF");
            int baseOffset = p + 8;
            List<byte[]> files = new List<byte[]>(count);
            for (int i = 0; i < count; i++)
            {
                files.Add(Bin.Slice(data, baseOffset + starts[i], ends[i] - starts[i]) ?? new byte[0]);
            }
            return files;
        }
    }

    public class NdsRom
    {
        public string Path;
        public byte[] Data;
        public string Code;
        public string Title;
        private readonly Dictionary<string, int> files = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        private readonly List<int[]> fat = new List<int[]>();
        private byte[] arm9Cache;

        public NdsRom(string path)
        {
            Path = path;
            Data = System.IO.File.ReadAllBytes(path);
            if (Data.Length < 0x200) throw new InvalidDataException("File is too small to be an NDS ROM");
            Title = Encoding.ASCII.GetString(Data, 0, 12).TrimEnd('\0', ' ');
            Code = Encoding.ASCII.GetString(Data, 0xC, 4);
            int fntOff = Bin.I32(Data, 0x40);
            int fatOff = Bin.I32(Data, 0x48);
            int fatSize = Bin.I32(Data, 0x4C);
            if (fntOff <= 0 || fatOff <= 0 || fntOff >= Data.Length || fatOff + fatSize > Data.Length)
                throw new InvalidDataException("Not an NDS ROM (bad file tables)");
            for (int i = 0; i < fatSize / 8; i++)
                fat.Add(new int[] { Bin.I32(Data, fatOff + 8 * i), Bin.I32(Data, fatOff + 8 * i + 4) });
            Walk(fntOff, 0xF000, "", 0);
        }

        private void Walk(int fntOff, int dirId, string prefix, int depth)
        {
            if (depth > 32) return;
            int entry = fntOff + (dirId & 0xFFF) * 8;
            int sub = fntOff + Bin.I32(Data, entry);
            int fileId = Bin.U16(Data, entry + 4);
            int p = sub;
            while (p < Data.Length)
            {
                int b = Data[p++];
                if (b == 0) break;
                int n = b & 0x7F;
                string name = Encoding.GetEncoding(28591).GetString(Data, p, n);
                p += n;
                if ((b & 0x80) != 0)
                {
                    int child = Bin.U16(Data, p);
                    p += 2;
                    Walk(fntOff, child, prefix + name + "/", depth + 1);
                }
                else
                {
                    files[prefix + name] = fileId;
                    fileId++;
                }
            }
        }

        public IEnumerable<string> FileNames { get { return files.Keys; } }

        public bool Has(string path) { return files.ContainsKey(path); }

        public byte[] File(string path)
        {
            int id;
            if (!files.TryGetValue(path, out id)) return null;
            return FileById(id);
        }

        public byte[] FileById(int id)
        {
            if (id < 0 || id >= fat.Count) return null;
            int a = fat[id][0], b = fat[id][1];
            return Bin.Slice(Data, a, b - a);
        }

        /// <summary>ARM9 binary, decompressed when it is BLZ-compressed.</summary>
        public byte[] Arm9()
        {
            if (arm9Cache != null) return arm9Cache;
            int off = Bin.I32(Data, 0x20);
            int size = Bin.I32(Data, 0x2C);
            byte[] raw = Bin.Slice(Data, off, size);
            byte[] dec = Blz.TryDecode(raw);
            arm9Cache = dec ?? raw ?? new byte[0];
            return arm9Cache;
        }

        /// <summary>ARM9 overlays, decompressed where flagged.</summary>
        public IEnumerable<byte[]> Overlays9()
        {
            int ovtOff = Bin.I32(Data, 0x50);
            int ovtSize = Bin.I32(Data, 0x54);
            for (int i = 0; i + 32 <= ovtSize; i += 32)
            {
                int fileId = Bin.I32(Data, ovtOff + i + 24);
                uint comp = Bin.U32(Data, ovtOff + i + 28);
                byte[] raw = FileById(fileId);
                if (raw == null) continue;
                byte[] dec = (comp >> 24 & 1) != 0 ? Blz.TryDecode(raw) : null;
                yield return dec ?? raw;
            }
        }
    }
}

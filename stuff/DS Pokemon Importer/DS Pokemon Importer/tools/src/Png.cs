// DS Pokemon Importer - small PNG reader/writer and sprite sheet handling.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;

namespace DsImport
{
    public class Rgba
    {
        public int Width, Height;
        public byte[] Pixels; // RGBA8, row major

        public Rgba(int w, int h) { Width = w; Height = h; Pixels = new byte[w * h * 4]; }

        public Rgba Crop(int x, int y, int w, int h)
        {
            Rgba r = new Rgba(w, h);
            for (int yy = 0; yy < h; yy++)
            {
                int sy = y + yy;
                if (sy < 0 || sy >= Height) continue;
                for (int xx = 0; xx < w; xx++)
                {
                    int sx = x + xx;
                    if (sx < 0 || sx >= Width) continue;
                    Buffer.BlockCopy(Pixels, (sy * Width + sx) * 4, r.Pixels, (yy * w + xx) * 4, 4);
                }
            }
            return r;
        }
    }

    public static class Png
    {
        private static readonly uint[] CrcTable = MakeCrcTable();

        private static uint[] MakeCrcTable()
        {
            uint[] t = new uint[256];
            for (uint n = 0; n < 256; n++)
            {
                uint c = n;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
                t[n] = c;
            }
            return t;
        }

        private static uint Crc(byte[] type, byte[] data)
        {
            uint c = 0xFFFFFFFFu;
            foreach (byte b in type) c = CrcTable[(c ^ b) & 0xFF] ^ (c >> 8);
            foreach (byte b in data) c = CrcTable[(c ^ b) & 0xFF] ^ (c >> 8);
            return c ^ 0xFFFFFFFFu;
        }

        private static int BE32(byte[] d, int o) { return (d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3]; }

        public static Rgba Decode(byte[] png)
        {
            if (png == null || png.Length < 33 || png[1] != 'P' || png[2] != 'N' || png[3] != 'G') throw new InvalidDataException("not a PNG file");
            int p = 8, width = 0, height = 0, depth = 0, colorType = 0, interlace = 0;
            byte[] palette = null, trns = null;
            MemoryStream idat = new MemoryStream();
            while (p + 8 <= png.Length)
            {
                int len = BE32(png, p);
                string type = Encoding.ASCII.GetString(png, p + 4, 4);
                int body = p + 8;
                if (type == "IHDR")
                {
                    width = BE32(png, body); height = BE32(png, body + 4);
                    depth = png[body + 8]; colorType = png[body + 9]; interlace = png[body + 12];
                }
                else if (type == "PLTE") palette = Bin.Slice(png, body, len);
                else if (type == "tRNS") trns = Bin.Slice(png, body, len);
                else if (type == "IDAT") idat.Write(png, body, len);
                else if (type == "IEND") break;
                p = body + len + 4;
            }
            if (depth != 8 || interlace != 0) throw new InvalidDataException("unsupported PNG (needs 8-bit, not interlaced)");
            int channels = colorType == 0 ? 1 : colorType == 2 ? 3 : colorType == 3 ? 1 : colorType == 4 ? 2 : colorType == 6 ? 4 : 0;
            if (channels == 0) throw new InvalidDataException("unsupported PNG colour type");
            byte[] zdata = idat.ToArray();
            byte[] raw;
            using (MemoryStream ms = new MemoryStream(zdata, 2, zdata.Length - 2))
            using (DeflateStream ds = new DeflateStream(ms, CompressionMode.Decompress))
            using (MemoryStream outMs = new MemoryStream())
            {
                ds.CopyTo(outMs);
                raw = outMs.ToArray();
            }
            int stride = width * channels;
            byte[] cur = new byte[stride], prev = new byte[stride];
            Rgba img = new Rgba(width, height);
            int rp = 0;
            for (int y = 0; y < height; y++)
            {
                int filter = raw[rp++];
                Buffer.BlockCopy(raw, rp, cur, 0, stride);
                rp += stride;
                for (int i = 0; i < stride; i++)
                {
                    int a = i >= channels ? cur[i - channels] : 0;
                    int b = prev[i];
                    int c = i >= channels ? prev[i - channels] : 0;
                    int v = cur[i];
                    switch (filter)
                    {
                        case 1: v += a; break;
                        case 2: v += b; break;
                        case 3: v += (a + b) >> 1; break;
                        case 4:
                            int pp = a + b - c, pa = Math.Abs(pp - a), pb = Math.Abs(pp - b), pc = Math.Abs(pp - c);
                            v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
                            break;
                    }
                    cur[i] = (byte)v;
                }
                for (int x = 0; x < width; x++)
                {
                    int o = (y * width + x) * 4;
                    int s = x * channels;
                    byte r, g, bl, al = 255;
                    switch (colorType)
                    {
                        case 0: r = g = bl = cur[s]; if (trns != null && trns.Length >= 2 && trns[1] == cur[s]) al = 0; break;
                        case 2:
                            r = cur[s]; g = cur[s + 1]; bl = cur[s + 2];
                            if (trns != null && trns.Length >= 6 && trns[1] == r && trns[3] == g && trns[5] == bl) al = 0;
                            break;
                        case 3:
                            int idx = cur[s];
                            r = palette[idx * 3]; g = palette[idx * 3 + 1]; bl = palette[idx * 3 + 2];
                            if (trns != null && idx < trns.Length) al = trns[idx];
                            break;
                        case 4: r = g = bl = cur[s]; al = cur[s + 1]; break;
                        default: r = cur[s]; g = cur[s + 1]; bl = cur[s + 2]; al = cur[s + 3]; break;
                    }
                    img.Pixels[o] = r; img.Pixels[o + 1] = g; img.Pixels[o + 2] = bl; img.Pixels[o + 3] = al;
                }
                byte[] t = prev; prev = cur; cur = t;
            }
            return img;
        }

        public static byte[] Encode(Rgba img)
        {
            MemoryStream rawMs = new MemoryStream();
            for (int y = 0; y < img.Height; y++)
            {
                rawMs.WriteByte(0);
                rawMs.Write(img.Pixels, y * img.Width * 4, img.Width * 4);
            }
            byte[] raw = rawMs.ToArray();
            MemoryStream z = new MemoryStream();
            z.WriteByte(0x78); z.WriteByte(0x9C);
            using (DeflateStream ds = new DeflateStream(z, CompressionMode.Compress, true)) ds.Write(raw, 0, raw.Length);
            uint a = 1, b = 0;
            foreach (byte x in raw) { a = (a + x) % 65521; b = (b + a) % 65521; }
            uint adler = (b << 16) | a;
            z.WriteByte((byte)(adler >> 24)); z.WriteByte((byte)(adler >> 16)); z.WriteByte((byte)(adler >> 8)); z.WriteByte((byte)adler);

            MemoryStream outMs = new MemoryStream();
            outMs.Write(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }, 0, 8);
            byte[] ihdr = new byte[13];
            PutBE(ihdr, 0, img.Width); PutBE(ihdr, 4, img.Height);
            ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
            Chunk(outMs, "IHDR", ihdr);
            Chunk(outMs, "IDAT", z.ToArray());
            Chunk(outMs, "IEND", new byte[0]);
            return outMs.ToArray();
        }

        private static void PutBE(byte[] d, int o, int v)
        {
            d[o] = (byte)(v >> 24); d[o + 1] = (byte)(v >> 16); d[o + 2] = (byte)(v >> 8); d[o + 3] = (byte)v;
        }

        private static void Chunk(Stream s, string type, byte[] data)
        {
            byte[] len = new byte[4];
            PutBE(len, 0, data.Length);
            s.Write(len, 0, 4);
            byte[] t = Encoding.ASCII.GetBytes(type);
            s.Write(t, 0, 4);
            s.Write(data, 0, data.Length);
            byte[] crc = new byte[4];
            PutBE(crc, 0, (int)Crc(t, data));
            s.Write(crc, 0, 4);
        }
    }

    /// <summary>The DS-style sprite resource: a .zip or an unzipped folder.</summary>
    public class SpritePack : IDisposable
    {
        private ZipArchive zip;
        private readonly string folder;
        private readonly Dictionary<string, string> index = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        public SpritePack(string path)
        {
            if (Directory.Exists(path))
            {
                folder = path;
                foreach (string f in Directory.GetFiles(path, "*.png", SearchOption.AllDirectories))
                    Add(f.Substring(path.Length).TrimStart('\\', '/'), f);
            }
            else
            {
                zip = ZipFile.OpenRead(path);
                foreach (ZipArchiveEntry e in zip.Entries)
                    if (e.FullName.EndsWith(".png", StringComparison.OrdinalIgnoreCase)) Add(e.FullName, e.FullName);
            }
            if (!Has("GenIV", 440) && !Has("GenV", 547) && !Has("GenI", 1))
                throw new Exception("This doesn't look like the DS-style 64x64 sprite resource (no GenI / GenIV / GenV folders with numbered PNGs).");
        }

        // Keys look like "GenIV/440" (folder name + file number), whatever the zip's top folder is.
        private void Add(string rel, string source)
        {
            string[] parts = rel.Replace('\\', '/').Split('/');
            if (parts.Length < 2) return;
            string dir = parts[parts.Length - 2];
            string file = Path.GetFileNameWithoutExtension(parts[parts.Length - 1]);
            int n;
            if (!int.TryParse(file, out n)) return;
            index[dir + "/" + n] = source;
        }

        public bool Has(string dir, int n) { return index.ContainsKey(dir + "/" + n); }

        public byte[] Read(string dir, int n)
        {
            string src;
            if (!index.TryGetValue(dir + "/" + n, out src)) return null;
            if (folder != null) return File.ReadAllBytes(src);
            ZipArchiveEntry e = zip.GetEntry(src);
            using (Stream s = e.Open())
            using (MemoryStream ms = new MemoryStream())
            {
                s.CopyTo(ms);
                return ms.ToArray();
            }
        }

        public void Dispose() { if (zip != null) { zip.Dispose(); zip = null; } }
    }

    public static class Sprites
    {
        /// <summary>Front, shiny front, back, shiny back (64x64 each, transparent background).</summary>
        public static Rgba[] Split(Rgba sheet)
        {
            if (sheet.Width < 256 || sheet.Height < 64) throw new InvalidDataException("sprite sheet is " + sheet.Width + "x" + sheet.Height + ", expected 256x64");
            Rgba[] frames = new Rgba[4];
            for (int i = 0; i < 4; i++)
            {
                Rgba f = sheet.Crop(i * 64, 0, 64, 64);
                byte kr = f.Pixels[0], kg = f.Pixels[1], kb = f.Pixels[2], ka = f.Pixels[3];
                for (int p = 0; p < f.Pixels.Length; p += 4)
                {
                    bool clear = ka < 128 ? f.Pixels[p + 3] < 128
                        : f.Pixels[p] == kr && f.Pixels[p + 1] == kg && f.Pixels[p + 2] == kb;
                    if (clear || f.Pixels[p + 3] < 128) { f.Pixels[p] = f.Pixels[p + 1] = f.Pixels[p + 2] = f.Pixels[p + 3] = 0; }
                    else f.Pixels[p + 3] = 255;
                }
                frames[i] = f;
            }
            return frames;
        }

        public static bool IsBlank(Rgba f)
        {
            for (int p = 3; p < f.Pixels.Length; p += 4) if (f.Pixels[p] != 0) return false;
            return true;
        }

        /// <summary>A 32x64 two-frame party icon made from the front sprite (raw RGBA bytes).</summary>
        public static byte[] MakeIcon(Rgba front)
        {
            // Halve the sprite: keep a 2x2 block when at least two pixels are solid,
            // using its darkest solid colour so outlines survive.
            Rgba half = new Rgba(32, 32);
            for (int y = 0; y < 32; y++)
                for (int x = 0; x < 32; x++)
                {
                    int solid = 0, best = -1, bestLum = int.MaxValue;
                    for (int dy = 0; dy < 2; dy++)
                        for (int dx = 0; dx < 2; dx++)
                        {
                            int o = ((y * 2 + dy) * 64 + x * 2 + dx) * 4;
                            if (front.Pixels[o + 3] == 0) continue;
                            solid++;
                            int lum = front.Pixels[o] * 3 + front.Pixels[o + 1] * 6 + front.Pixels[o + 2];
                            if (lum < bestLum) { bestLum = lum; best = o; }
                        }
                    if (solid >= 2)
                    {
                        int d = (y * 32 + x) * 4;
                        Buffer.BlockCopy(front.Pixels, best, half.Pixels, d, 3);
                        half.Pixels[d + 3] = 255;
                    }
                }
            int minX = 32, maxX = -1, maxY = -1;
            for (int y = 0; y < 32; y++)
                for (int x = 0; x < 32; x++)
                    if (half.Pixels[(y * 32 + x) * 4 + 3] != 0) { minX = Math.Min(minX, x); maxX = Math.Max(maxX, x); maxY = Math.Max(maxY, y); }
            byte[] icon = new byte[32 * 64 * 4];
            if (maxX < 0) return icon;
            int shiftX = (32 - (maxX - minX + 1)) / 2 - minX;
            int shiftY = 30 - maxY;
            for (int frame = 0; frame < 2; frame++)
            {
                int sy = shiftY - frame; // second frame bobs up one pixel
                for (int y = 0; y < 32; y++)
                    for (int x = 0; x < 32; x++)
                    {
                        int s = (y * 32 + x) * 4;
                        if (half.Pixels[s + 3] == 0) continue;
                        int tx = x + shiftX, ty = y + sy;
                        if (tx < 0 || tx >= 32 || ty < 0 || ty >= 32) continue;
                        Buffer.BlockCopy(half.Pixels, s, icon, ((frame * 32 + ty) * 32 + tx) * 4, 4);
                    }
            }
            return icon;
        }
    }
}

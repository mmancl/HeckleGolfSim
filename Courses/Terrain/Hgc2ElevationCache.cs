using System;
using System.IO;
using System.IO.Compression;
using System.Text;

/// <summary>
/// Compact binary sidecar ("HGC2") for Phase 1 Ultra terrain elevation and regional DEM data.
/// Stored alongside legacy HGCA v1 <c>&lt;slug&gt;.assets</c> (mobile 128x128) so mobile packages
/// stay tiny while desktop Ultra keeps native 1m (1024-2048px) elevation at 1-2cm precision
/// plus a 20-30km regional DEM ring.
///
/// Layout (little-endian):
///   Header (16 bytes):
///     4 bytes : ASCII magic "HGC2"
///     uint16  : version (1)
///     uint16  : sectionType (1 = elev_ultra, 2 = regional_dem)
///     uint8   : compression (1 = GZip, 2 = Zstd [reserved], 3 = Brotli)
///     uint8   : reserved0
///     uint16  : reserved1
///     uint32  : payloadLen
///   Payload: compressed stream containing:
///     int32   : width, height
///     float64 : leftLon, rightLon, topLat, bottomLat
///     float32 : minHeightMeters, scaleMetersPerUnit
///     uint8   : isLidar (0/1)
///     uint8   : sourceNameLen
///     utf8    : sourceName
///     int16[] : width * height row-delta quantized uint16 heights
/// </summary>
public static class Hgc2ElevationCache
{
    public const string Magic = "HGC2";
    public const ushort FormatVersion = 1;
    public const ushort SectionElevUltra = 1;
    public const ushort SectionRegionalDem = 2;

    public const byte CodecGZip = 1;
    public const byte CodecZstdReserved = 2;
    public const byte CodecBrotli = 3;

    public const float DefaultUltraScaleMeters = 0.01f;    // 1 cm precision, 0..655.35 m relief (auto-widens if larger)
    public const float DefaultRegionalScaleMeters = 0.10f; // 10 cm precision, 0..6553.5 m relief

    public sealed class Hgc2Grid
    {
        public ushort SectionType { get; init; } = SectionElevUltra;
        public int Width { get; init; }
        public int Height { get; init; }
        public double LeftLon { get; init; }
        public double RightLon { get; init; }
        public double TopLat { get; init; }
        public double BottomLat { get; init; }
        public bool IsLidar { get; init; }
        public string SourceName { get; init; } = "";
        public float[] Heights { get; init; } = Array.Empty<float>();
        public float ScaleMetersUsed { get; init; }
    }

    public static byte[] Encode(Hgc2Grid grid, float scaleMeters = 0.0f, byte codec = CodecBrotli)
    {
        if (grid == null || grid.Width <= 0 || grid.Height <= 0 || grid.Heights.Length != grid.Width * grid.Height)
            throw new ArgumentException("Invalid HGC2 grid payload.");

        if (scaleMeters <= 0.0f)
            scaleMeters = grid.SectionType == SectionRegionalDem ? DefaultRegionalScaleMeters : DefaultUltraScaleMeters;

        if (codec != CodecGZip && codec != CodecBrotli)
            codec = CodecGZip;

        float minH = float.MaxValue;
        float maxH = float.MinValue;
        for (int i = 0; i < grid.Heights.Length; i++)
        {
            float v = grid.Heights[i];
            if (float.IsFinite(v))
            {
                if (v < minH) minH = v;
                if (v > maxH) maxH = v;
            }
        }
        if (minH == float.MaxValue)
        {
            minH = 0.0f;
            maxH = 0.0f;
        }

        // Clamp precision to 1-2cm when relief allows, otherwise widen smoothly so uint16 never clips.
        float span = maxH - minH;
        if (grid.SectionType == SectionElevUltra && span > 65535.0f * scaleMeters)
        {
            scaleMeters = MathF.Max(0.02f, span / 65535.0f);
        }
        else if (span > 65535.0f * scaleMeters)
        {
            scaleMeters = span / 65535.0f;
        }

        byte[] sourceBytes = Encoding.UTF8.GetBytes(grid.SourceName ?? "");
        if (sourceBytes.Length > 255)
        {
            Array.Resize(ref sourceBytes, 255);
        }

        byte[] uncompressed;
        using (var rawMs = new MemoryStream(64 + grid.Heights.Length * 2))
        using (var writer = new BinaryWriter(rawMs, Encoding.UTF8, leaveOpen: true))
        {
            writer.Write(grid.Width);
            writer.Write(grid.Height);
            writer.Write(grid.LeftLon);
            writer.Write(grid.RightLon);
            writer.Write(grid.TopLat);
            writer.Write(grid.BottomLat);
            writer.Write(minH);
            writer.Write(scaleMeters);
            writer.Write((byte)(grid.IsLidar ? 1 : 0));
            writer.Write((byte)sourceBytes.Length);
            if (sourceBytes.Length > 0)
                writer.Write(sourceBytes);

            float invScale = 1.0f / scaleMeters;
            for (int y = 0; y < grid.Height; y++)
            {
                int rowOffset = y * grid.Width;
                ushort prev = 0;
                for (int x = 0; x < grid.Width; x++)
                {
                    float h = grid.Heights[rowOffset + x];
                    if (!float.IsFinite(h)) h = minH;
                    int qi = (int)MathF.Round((h - minH) * invScale);
                    if (qi < 0) qi = 0;
                    else if (qi > 65535) qi = 65535;
                    ushort q = (ushort)qi;
                    short delta = unchecked((short)(q - prev));
                    writer.Write(delta);
                    prev = q;
                }
            }
            uncompressed = rawMs.ToArray();
        }

        byte[] compressed;
        using (var compMs = new MemoryStream())
        {
            if (codec == CodecBrotli)
            {
                using var br = new BrotliStream(compMs, CompressionLevel.Optimal, leaveOpen: true);
                br.Write(uncompressed, 0, uncompressed.Length);
            }
            else
            {
                using var gz = new GZipStream(compMs, CompressionLevel.Optimal, leaveOpen: true);
                gz.Write(uncompressed, 0, uncompressed.Length);
            }
            compressed = compMs.ToArray();
        }

        using var outMs = new MemoryStream(16 + compressed.Length);
        using (var header = new BinaryWriter(outMs, Encoding.ASCII, leaveOpen: true))
        {
            header.Write(Encoding.ASCII.GetBytes(Magic));
            header.Write(FormatVersion);
            header.Write(grid.SectionType);
            header.Write(codec);
            header.Write((byte)0);
            header.Write((ushort)0);
            header.Write((uint)compressed.Length);
            header.Write(compressed);
        }
        return outMs.ToArray();
    }

    public static Hgc2Grid? Decode(byte[] rawBytes)
    {
        if (rawBytes == null || rawBytes.Length < 16)
            return null;

        try
        {
            using var ms = new MemoryStream(rawBytes, writable: false);
            using var header = new BinaryReader(ms, Encoding.ASCII, leaveOpen: false);

            byte[] magic = header.ReadBytes(4);
            if (magic.Length != 4 || Encoding.ASCII.GetString(magic) != Magic)
                return null;

            ushort version = header.ReadUInt16();
            if (version != FormatVersion)
                return null;

            ushort sectionType = header.ReadUInt16();
            byte codec = header.ReadByte();
            _ = header.ReadByte();
            _ = header.ReadUInt16();
            uint payloadLen = header.ReadUInt32();
            if (payloadLen == 0 || ms.Position + payloadLen > ms.Length)
                return null;

            byte[] comp = header.ReadBytes((int)payloadLen);
            using var compMs = new MemoryStream(comp, writable: false);
            using var outMs = new MemoryStream();
            if (codec == CodecBrotli)
            {
                using var br = new BrotliStream(compMs, CompressionMode.Decompress);
                br.CopyTo(outMs);
            }
            else if (codec == CodecGZip)
            {
                using var gz = new GZipStream(compMs, CompressionMode.Decompress);
                gz.CopyTo(outMs);
            }
            else
            {
                return null;
            }

            outMs.Position = 0;
            using var reader = new BinaryReader(outMs, Encoding.UTF8, leaveOpen: false);
            if (outMs.Length < 50)
                return null;

            int width = reader.ReadInt32();
            int height = reader.ReadInt32();
            if (width <= 0 || height <= 0 || width > 4096 || height > 4096)
                return null;

            double leftLon = reader.ReadDouble();
            double rightLon = reader.ReadDouble();
            double topLat = reader.ReadDouble();
            double bottomLat = reader.ReadDouble();
            float minH = reader.ReadSingle();
            float scale = reader.ReadSingle();
            bool isLidar = reader.ReadByte() != 0;
            int sourceLen = reader.ReadByte();
            string sourceName = sourceLen > 0 ? Encoding.UTF8.GetString(reader.ReadBytes(sourceLen)) : "";

            int count = width * height;
            if (outMs.Position + (long)count * 2 > outMs.Length)
                return null;

            float[] heights = new float[count];
            for (int y = 0; y < height; y++)
            {
                int rowOffset = y * width;
                ushort prev = 0;
                for (int x = 0; x < width; x++)
                {
                    short delta = reader.ReadInt16();
                    ushort q = unchecked((ushort)(prev + delta));
                    heights[rowOffset + x] = minH + q * scale;
                    prev = q;
                }
            }

            return new Hgc2Grid
            {
                SectionType = sectionType,
                Width = width,
                Height = height,
                LeftLon = leftLon,
                RightLon = rightLon,
                TopLat = topLat,
                BottomLat = bottomLat,
                IsLidar = isLidar,
                SourceName = sourceName,
                Heights = heights,
                ScaleMetersUsed = scale
            };
        }
        catch
        {
            return null;
        }
    }

    public static string GetUltraElevPath(string slug) => $"user://cached_geometry/{slug}.elev_ultra";
    public static string GetRegionalDemPath(string slug) => $"user://cached_geometry/{slug}.regional_dem";
}

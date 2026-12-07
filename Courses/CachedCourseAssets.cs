using System;
using System.IO;
using System.IO.Compression;
using System.Text;

/// <summary>
/// Compact binary container ("HGCA" v1) for pre-cached course assets stored alongside
/// <c>&lt;slug&gt;.json.gz</c> as <c>&lt;slug&gt;.assets</c>.
///
/// Layout (all integers/floats little-endian):
///   Header (8 bytes):
///     4 bytes: ASCII magic "HGCA"
///     uint16 : version (1)
///     uint16 : flags (bit 0 = has elevation, bit 1 = has aerial image)
///
///   Section 1 - Elevation (if flags &amp; 1):
///     uint32 : gzipByteLen
///     bytes  : GZip stream containing:
///       uint16  : width
///       uint16  : height
///       float64 : leftLon, rightLon, topLat, bottomLat
///       float32 : minHeightMeters, scaleMetersPerUnit
///       int16[] : width * height row-delta-encoded quantized heights (modular uint16 arithmetic)
///
///   Section 2 - Aerial / Satellite View (if flags &amp; 2):
///     float64 : lonMin, latMin, lonMax, latMax
///     uint8   : imageFormat (1 = WebP, 2 = JPEG, 3 = PNG)
///     uint32  : imageByteLen
///     bytes   : raw encoded image bytes
/// </summary>
public sealed class CachedCourseAssets
{
    public const string Magic = "HGCA";
    public const ushort FormatVersion = 1;
    public const ushort FlagHasElevation = 1;
    public const ushort FlagHasAerial = 2;

    public const byte ImageFormatWebP = 1;
    public const byte ImageFormatJpeg = 2;
    public const byte ImageFormatPng = 3;

    public const float DefaultElevationScaleMeters = 0.10f; // 10 cm precision, 0..6553.5 m relief

    public sealed class ElevationPayload
    {
        public int Width { get; init; }
        public int Height { get; init; }
        public double LeftLon { get; init; }
        public double RightLon { get; init; }
        public double TopLat { get; init; }
        public double BottomLat { get; init; }
        public float[] Heights { get; init; } = Array.Empty<float>();
    }

    public sealed class AerialPayload
    {
        public double LonMin { get; init; }
        public double LatMin { get; init; }
        public double LonMax { get; init; }
        public double LatMax { get; init; }
        public byte ImageFormat { get; init; }
        public byte[] ImageBytes { get; init; } = Array.Empty<byte>();
    }

    public ElevationPayload? Elevation { get; init; }
    public AerialPayload? Aerial { get; init; }

    public bool HasElevation => Elevation != null && Elevation.Width > 0 && Elevation.Height > 0 &&
                                Elevation.Heights.Length == Elevation.Width * Elevation.Height;

    public bool HasAerial => Aerial != null && Aerial.ImageBytes.Length > 0 &&
                             Aerial.LonMax > Aerial.LonMin && Aerial.LatMax > Aerial.LatMin;

    public static byte DetectImageFormat(byte[] bytes)
    {
        if (bytes == null || bytes.Length < 12)
            return 0;
        // RIFF....WEBP
        if (bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
            bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50)
            return ImageFormatWebP;
        // JPEG SOI
        if (bytes[0] == 0xFF && bytes[1] == 0xD8)
            return ImageFormatJpeg;
        // PNG signature
        if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47)
            return ImageFormatPng;
        return 0;
    }

    public static byte[] Encode(
        ElevationPayload? elevation,
        AerialPayload? aerial,
        float elevationScaleMeters = DefaultElevationScaleMeters)
    {
        ushort flags = 0;
        bool hasElev = elevation != null && elevation.Width > 0 && elevation.Height > 0 &&
                       elevation.Heights.Length == elevation.Width * elevation.Height;
        bool hasAerial = aerial != null && aerial.ImageBytes.Length > 0 &&
                         aerial.LonMax > aerial.LonMin && aerial.LatMax > aerial.LatMin;

        if (hasElev) flags |= FlagHasElevation;
        if (hasAerial) flags |= FlagHasAerial;

        using var ms = new MemoryStream();
        using (var writer = new BinaryWriter(ms, Encoding.ASCII, leaveOpen: true))
        {
            writer.Write(Encoding.ASCII.GetBytes(Magic));
            writer.Write(FormatVersion);
            writer.Write(flags);

            if (hasElev && elevation != null)
            {
                byte[] gzElev = EncodeElevationSection(elevation, elevationScaleMeters);
                writer.Write((uint)gzElev.Length);
                writer.Write(gzElev);
            }

            if (hasAerial && aerial != null)
            {
                writer.Write(aerial.LonMin);
                writer.Write(aerial.LatMin);
                writer.Write(aerial.LonMax);
                writer.Write(aerial.LatMax);
                byte fmt = aerial.ImageFormat != 0 ? aerial.ImageFormat : DetectImageFormat(aerial.ImageBytes);
                writer.Write(fmt);
                writer.Write((uint)aerial.ImageBytes.Length);
                writer.Write(aerial.ImageBytes);
            }
        }

        return ms.ToArray();
    }

    public static CachedCourseAssets? Decode(byte[] rawBytes)
    {
        if (rawBytes == null || rawBytes.Length < 8)
            return null;

        try
        {
            using var ms = new MemoryStream(rawBytes, writable: false);
            using var reader = new BinaryReader(ms, Encoding.ASCII, leaveOpen: false);

            byte[] magicBytes = reader.ReadBytes(4);
            if (magicBytes.Length != 4 || Encoding.ASCII.GetString(magicBytes) != Magic)
                return null;

            ushort version = reader.ReadUInt16();
            if (version != FormatVersion)
                return null;

            ushort flags = reader.ReadUInt16();
            ElevationPayload? elevation = null;
            AerialPayload? aerial = null;

            if ((flags & FlagHasElevation) != 0)
            {
                uint elevLen = reader.ReadUInt32();
                if (elevLen == 0 || ms.Position + elevLen > ms.Length)
                    return null;
                byte[] gzElev = reader.ReadBytes((int)elevLen);
                elevation = DecodeElevationSection(gzElev);
            }

            if ((flags & FlagHasAerial) != 0)
            {
                if (ms.Position + 37 > ms.Length)
                    return null;
                double lonMin = reader.ReadDouble();
                double latMin = reader.ReadDouble();
                double lonMax = reader.ReadDouble();
                double latMax = reader.ReadDouble();
                byte fmt = reader.ReadByte();
                uint imgLen = reader.ReadUInt32();
                if (imgLen == 0 || ms.Position + imgLen > ms.Length)
                    return null;
                byte[] imgBytes = reader.ReadBytes((int)imgLen);
                if (fmt == 0) fmt = DetectImageFormat(imgBytes);

                if (double.IsFinite(lonMin) && double.IsFinite(latMin) &&
                    double.IsFinite(lonMax) && double.IsFinite(latMax) &&
                    lonMax > lonMin && latMax > latMin)
                {
                    aerial = new AerialPayload
                    {
                        LonMin = lonMin,
                        LatMin = latMin,
                        LonMax = lonMax,
                        LatMax = latMax,
                        ImageFormat = fmt,
                        ImageBytes = imgBytes
                    };
                }
            }

            return new CachedCourseAssets
            {
                Elevation = elevation,
                Aerial = aerial
            };
        }
        catch
        {
            return null;
        }
    }

    private static byte[] EncodeElevationSection(ElevationPayload elev, float scaleMeters)
    {
        if (scaleMeters <= 0.0f) scaleMeters = DefaultElevationScaleMeters;

        float minH = float.MaxValue;
        float maxH = float.MinValue;
        for (int i = 0; i < elev.Heights.Length; i++)
        {
            float v = elev.Heights[i];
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

        // Automatically widen scale if course relief exceeds uint16 range
        float span = maxH - minH;
        if (span > 65535.0f * scaleMeters)
        {
            scaleMeters = span / 65535.0f;
        }

        using var rawStream = new MemoryStream();
        using (var writer = new BinaryWriter(rawStream, Encoding.ASCII, leaveOpen: true))
        {
            writer.Write((ushort)elev.Width);
            writer.Write((ushort)elev.Height);
            writer.Write(elev.LeftLon);
            writer.Write(elev.RightLon);
            writer.Write(elev.TopLat);
            writer.Write(elev.BottomLat);
            writer.Write(minH);
            writer.Write(scaleMeters);

            float invScale = 1.0f / scaleMeters;
            for (int y = 0; y < elev.Height; y++)
            {
                int rowOffset = y * elev.Width;
                ushort prev = 0;
                for (int x = 0; x < elev.Width; x++)
                {
                    float h = elev.Heights[rowOffset + x];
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
        }

        using var gzOut = new MemoryStream();
        using (var gz = new GZipStream(gzOut, CompressionLevel.SmallestSize, leaveOpen: true))
        {
            byte[] uncompressed = rawStream.ToArray();
            gz.Write(uncompressed, 0, uncompressed.Length);
        }
        return gzOut.ToArray();
    }

    private static ElevationPayload? DecodeElevationSection(byte[] gzBytes)
    {
        using var inMs = new MemoryStream(gzBytes, writable: false);
        using var gz = new GZipStream(inMs, CompressionMode.Decompress);
        using var outMs = new MemoryStream();
        gz.CopyTo(outMs);
        outMs.Position = 0;

        using var reader = new BinaryReader(outMs, Encoding.ASCII, leaveOpen: false);
        if (outMs.Length < 44)
            return null;

        int width = reader.ReadUInt16();
        int height = reader.ReadUInt16();
        if (width <= 0 || height <= 0 || width > 4096 || height > 4096)
            return null;

        double leftLon = reader.ReadDouble();
        double rightLon = reader.ReadDouble();
        double topLat = reader.ReadDouble();
        double bottomLat = reader.ReadDouble();
        float minH = reader.ReadSingle();
        float scale = reader.ReadSingle();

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

        return new ElevationPayload
        {
            Width = width,
            Height = height,
            LeftLon = leftLon,
            RightLon = rightLon,
            TopLat = topLat,
            BottomLat = bottomLat,
            Heights = heights
        };
    }

    public static string GetAssetsPathFromGeometryPath(string geometryPath)
    {
        if (string.IsNullOrWhiteSpace(geometryPath))
            return "";
        if (geometryPath.EndsWith(".json.gz", StringComparison.OrdinalIgnoreCase))
            return geometryPath.Substring(0, geometryPath.Length - ".json.gz".Length) + ".assets";
        if (geometryPath.EndsWith(".json", StringComparison.OrdinalIgnoreCase))
            return geometryPath.Substring(0, geometryPath.Length - ".json".Length) + ".assets";
        return geometryPath + ".assets";
    }
}

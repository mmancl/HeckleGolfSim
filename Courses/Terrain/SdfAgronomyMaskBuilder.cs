using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Godot;

/// <summary>
/// Phase 1 Change 1.5: Dual-Resolution Signed Distance Field (SDF) Agronomy Masks
/// + De-Lighted Aerial Orthophoto Macro-Tint.
/// Uses Felzenszwalb-Huttenlocher exact O(W*H) 2D Euclidean Distance Transform to encode
/// razor-sharp signed distances for green, collar, apron, tee, fairway, first-cut, rough,
/// native fescue, bunker sand, mulch/pine straw, cart path, and shoreline.
/// </summary>
public static class SdfAgronomyMaskBuilder
{
    private const string LogPrefix = "[SdfAgronomy]";
    public const float RangeGreenMeters = 6.0f;
    public const float RangeFairwayMeters = 6.0f;
    public const float RangeBunkerMeters = 4.0f;
    public const float RangeMulchMeters = 4.0f;
    public const float RangeCartPathMeters = 4.0f;
    public const float RangeWaterMeters = 6.0f;
    public const float RangeTeeMeters = 4.0f;

    public sealed class AgronomyInputs
    {
        public List<Vector2[]> Greens { get; init; } = new();
        public List<Vector2[]> Fairways { get; init; } = new();
        public List<Vector2[]> Tees { get; init; } = new();
        public List<Vector2[]> Bunkers { get; init; } = new();
        public List<Vector2[]> Waters { get; init; } = new();
        public List<Vector2[]> CartPaths { get; init; } = new();
        public List<Vector2> TreePositions { get; init; } = new();
        public float MulchRadiusMeters { get; init; } = 2.2f;
        public float CartPathHalfWidthMeters { get; init; } = 1.25f;
    }

    public sealed class SdfResult
    {
        public int Size { get; init; }
        public float MinX { get; init; }
        public float MaxX { get; init; }
        public float MinZ { get; init; }
        public float MaxZ { get; init; }
        public byte[] RgbaA { get; init; } = Array.Empty<byte>();
        public byte[] RgbaB { get; init; } = Array.Empty<byte>();
    }

    /// <summary>
    /// Bakes dual RGBA8 linear SDF agronomy maps over [minX..maxX, minZ..maxZ].
    /// </summary>
    public static SdfResult BakeSdfMaps(
        float minX, float maxX, float minZ, float maxZ,
        int size,
        AgronomyInputs inputs)
    {
        int count = size * size;
        float worldW = MathF.Max(1.0f, maxX - minX);
        float worldD = MathF.Max(1.0f, maxZ - minZ);
        float sx = worldW / (size - 1);
        float sz = worldD / (size - 1);

        // Rasterize boolean masks
        bool[] greenMask = RasterizePolygons(inputs.Greens, minX, minZ, sx, sz, size);
        bool[] fairwayMask = RasterizePolygons(inputs.Fairways, minX, minZ, sx, sz, size);
        bool[] teeMask = RasterizePolygons(inputs.Tees, minX, minZ, sx, sz, size);
        bool[] bunkerMask = RasterizePolygons(inputs.Bunkers, minX, minZ, sx, sz, size);
        bool[] waterMask = RasterizePolygons(inputs.Waters, minX, minZ, sx, sz, size);
        bool[] pathMask = RasterizePolylines(inputs.CartPaths, inputs.CartPathHalfWidthMeters, minX, minZ, sx, sz, size);
        bool[] mulchMask = RasterizeDisks(inputs.TreePositions, inputs.MulchRadiusMeters, minX, minZ, sx, sz, size);

        // Compute exact signed distances in meters in parallel across layers
        float[] sdfGreen = null!;
        float[] sdfFairway = null!;
        float[] sdfBunker = null!;
        float[] sdfMulch = null!;
        float[] sdfPath = null!;
        float[] sdfWater = null!;
        float[] sdfTee = null!;

        Parallel.Invoke(
            () => sdfGreen = ComputeSignedDistanceMeters(greenMask, size, sx, sz),
            () => sdfFairway = ComputeSignedDistanceMeters(fairwayMask, size, sx, sz),
            () => sdfBunker = ComputeSignedDistanceMeters(bunkerMask, size, sx, sz),
            () => sdfMulch = ComputeSignedDistanceMeters(mulchMask, size, sx, sz),
            () => sdfPath = ComputeSignedDistanceMeters(pathMask, size, sx, sz),
            () => sdfWater = ComputeSignedDistanceMeters(waterMask, size, sx, sz),
            () => sdfTee = ComputeSignedDistanceMeters(teeMask, size, sx, sz)
        );

        byte[] rgbaA = new byte[count * 4];
        byte[] rgbaB = new byte[count * 4];

        Parallel.For(0, size, y =>
        {
            int row = y * size;
            for (int x = 0; x < size; x++)
            {
                int idx = row + x;
                int o = idx * 4;

                float dG = sdfGreen[idx];
                float dF = sdfFairway[idx];
                float dB = sdfBunker[idx];
                float dM = sdfMulch[idx];
                float dP = sdfPath[idx];
                float dW = sdfWater[idx];
                float dT = sdfTee[idx];

                // Pack Map A: R=Green, G=Fairway, B=Bunker, A=Mulch
                rgbaA[o + 0] = EncodeSignedDistance(dG, RangeGreenMeters);
                rgbaA[o + 1] = EncodeSignedDistance(dF, RangeFairwayMeters);
                rgbaA[o + 2] = EncodeSignedDistance(dB, RangeBunkerMeters);
                rgbaA[o + 3] = EncodeSignedDistance(dM, RangeMulchMeters);

                // Compute unmown native fescue tier from minimum distance outside all mown surfaces
                float dMownOut = MathF.Min(
                    MathF.Min(MathF.Max(0f, -dG), MathF.Max(0f, -dF)),
                    MathF.Min(MathF.Max(0f, -dT), MathF.Max(0f, -dP)));
                bool inMown = dG > 0f || dF > 0f || dT > 0f || dP > 0f || dB > 0f;
                float fescue = inMown ? 0.0f : Math.Clamp((dMownOut - 4.0f) / 14.0f, 0.0f, 1.0f);

                // Pack Map B: R=CartPath, G=Water/Shoreline, B=Tee, A=Native Fescue tier
                rgbaB[o + 0] = EncodeSignedDistance(dP, RangeCartPathMeters);
                rgbaB[o + 1] = EncodeSignedDistance(dW, RangeWaterMeters);
                rgbaB[o + 2] = EncodeSignedDistance(dT, RangeTeeMeters);
                rgbaB[o + 3] = (byte)Math.Clamp((int)MathF.Round(fescue * 255.0f), 0, 255);
            }
        });

        GD.Print($"{LogPrefix} Baked SDF maps {size}x{size} ({(sx + sz) * 0.5f:F3} m/texel) for {inputs.Greens.Count} greens, {inputs.Fairways.Count} fairways, {inputs.Bunkers.Count} bunkers, {inputs.Tees.Count} tees, {inputs.Waters.Count} waters.");
        return new SdfResult
        {
            Size = size,
            MinX = minX,
            MaxX = maxX,
            MinZ = minZ,
            MaxZ = maxZ,
            RgbaA = rgbaA,
            RgbaB = rgbaB
        };
    }

    public static void SaveSdfMapsAsPng(SdfResult result, string pathA, string pathB)
    {
        var imgA = Image.CreateFromData(result.Size, result.Size, false, Image.Format.Rgba8, result.RgbaA);
        var imgB = Image.CreateFromData(result.Size, result.Size, false, Image.Format.Rgba8, result.RgbaB);
        imgA.SavePng(pathA);
        imgB.SavePng(pathB);
    }

    public static void SaveVectorsSidecar(string path, AgronomyInputs inputs)
    {
        using var fs = File.Open(path, FileMode.Create, System.IO.FileAccess.Write);
        using var bw = new BinaryWriter(fs);
        bw.Write(0x56464453); // "SDFV" magic
        bw.Write(1);          // version
        WritePolyList(bw, inputs.Greens);
        WritePolyList(bw, inputs.Fairways);
        WritePolyList(bw, inputs.Tees);
        WritePolyList(bw, inputs.Bunkers);
        WritePolyList(bw, inputs.Waters);
        WritePolyList(bw, inputs.CartPaths);
        bw.Write(inputs.TreePositions.Count);
        foreach (var tp in inputs.TreePositions)
        {
            bw.Write(tp.X);
            bw.Write(tp.Y);
        }
        bw.Write(inputs.MulchRadiusMeters);
        bw.Write(inputs.CartPathHalfWidthMeters);
    }

    public static AgronomyInputs? LoadVectorsSidecar(string path)
    {
        if (!File.Exists(path)) return null;
        try
        {
            using var fs = File.OpenRead(path);
            using var br = new BinaryReader(fs);
            if (br.ReadInt32() != 0x56464453) return null;
            if (br.ReadInt32() != 1) return null;
            var greens = ReadPolyList(br);
            var fairways = ReadPolyList(br);
            var tees = ReadPolyList(br);
            var bunkers = ReadPolyList(br);
            var waters = ReadPolyList(br);
            var paths = ReadPolyList(br);
            int treeCount = br.ReadInt32();
            var trees = new List<Vector2>(Math.Max(0, treeCount));
            for (int i = 0; i < treeCount; i++)
                trees.Add(new Vector2(br.ReadSingle(), br.ReadSingle()));
            float mulchR = br.ReadSingle();
            float pathHW = br.ReadSingle();
            return new AgronomyInputs
            {
                Greens = greens,
                Fairways = fairways,
                Tees = tees,
                Bunkers = bunkers,
                Waters = waters,
                CartPaths = paths,
                TreePositions = trees,
                MulchRadiusMeters = mulchR,
                CartPathHalfWidthMeters = pathHW
            };
        }
        catch
        {
            return null;
        }
    }

    /// <summary>
    /// Normalizes satellite aerial imagery into a de-lighted macro-tint texture (0.80..1.20 around neutral 1.0)
    /// stripping baked tree shadows while preserving 15-25% organic soil/moisture turf variation.
    /// </summary>
    public static Image? BuildDelightedAerialMacroTint(Image? satelliteImg, int targetSize = 1024)
    {
        if (satelliteImg == null || satelliteImg.IsEmpty())
            return null;

        int outSize = Math.Clamp(targetSize, 256, 2048);
        var img = (Image)satelliteImg.Duplicate();
        img.Convert(Image.Format.Rgb8);
        if (img.GetWidth() != outSize || img.GetHeight() != outSize)
            img.Resize(outSize, outSize, Image.Interpolation.Lanczos);

        byte[] raw = img.GetData();
        int count = outSize * outSize;
        float[] rArr = new float[count];
        float[] gArr = new float[count];
        float[] bArr = new float[count];
        float[] luma = new float[count];

        double sumLuma = 0.0;
        double sumR = 0.0, sumG = 0.0, sumB = 0.0;
        int turfSamples = 0;
        for (int i = 0; i < count; i++)
        {
            float r = raw[i * 3 + 0] / 255.0f;
            float g = raw[i * 3 + 1] / 255.0f;
            float b = raw[i * 3 + 2] / 255.0f;
            float l = r * 0.2126f + g * 0.7152f + b * 0.0722f;
            rArr[i] = r; gArr[i] = g; bArr[i] = b; luma[i] = l;
            // Weight sunlit vegetated turf pixels to establish neutral daylight baseline
            if (g > r * 0.90f && g > b * 0.95f && l > 0.16f && l < 0.72f)
            {
                sumLuma += l;
                sumR += r; sumG += g; sumB += b;
                turfSamples++;
            }
        }
        float baseLuma = turfSamples > 100 ? (float)(sumLuma / turfSamples) : 0.34f;
        float baseR = turfSamples > 100 ? (float)(sumR / turfSamples) : 0.30f;
        float baseG = turfSamples > 100 ? (float)(sumG / turfSamples) : 0.39f;
        float baseB = turfSamples > 100 ? (float)(sumB / turfSamples) : 0.24f;

        // Lift dark baked tree shadows smoothly toward baseline turf color BEFORE broad smoothing
        for (int i = 0; i < count; i++)
        {
            float l = luma[i];
            if (l < baseLuma * 0.65f)
            {
                float shadowT = Math.Clamp((baseLuma * 0.65f - l) / MathF.Max(0.05f, baseLuma * 0.65f), 0f, 1f);
                shadowT = shadowT * shadowT * (3f - 2f * shadowT);
                rArr[i] = Mathf.Lerp(rArr[i], baseR, shadowT * 0.90f);
                gArr[i] = Mathf.Lerp(gArr[i], baseG, shadowT * 0.90f);
                bArr[i] = Mathf.Lerp(bArr[i], baseB, shadowT * 0.90f);
            }
            // Clamp bright concrete/sand rooftops softly so they never blow out neighboring fairway macro-tint
            else if (l > baseLuma * 1.55f)
            {
                float hiScale = (baseLuma * 1.55f) / MathF.Max(0.001f, l);
                rArr[i] *= hiScale; gArr[i] *= hiScale; bArr[i] *= hiScale;
            }
        }

        // Broad separable box blur removes high-frequency tree speckles & leaves broad moisture/soil bands
        int radius = Math.Clamp(outSize / 48, 8, 28);
        rArr = BoxBlurSeparable(rArr, outSize, outSize, radius);
        gArr = BoxBlurSeparable(gArr, outSize, outSize, radius);
        bArr = BoxBlurSeparable(bArr, outSize, outSize, radius);

        // Normalize ratio around neutral 0.5 (= 1.0 multiplier in shader, range 0.80..1.20 -> [0.0..1.0])
        // Specifically encode RGB directly as normalized tint * 0.5 so 128 = 1.0 neutral multiplier!
        byte[] outBytes = new byte[count * 3];
        float invBaseR = 1.0f / MathF.Max(0.08f, baseR);
        float invBaseG = 1.0f / MathF.Max(0.08f, baseG);
        float invBaseB = 1.0f / MathF.Max(0.08f, baseB);
        for (int i = 0; i < count; i++)
        {
            // Keep mostly natural agronomy warmth/moisture variation clamped strictly to [0.80, 1.20]
            float tr = Math.Clamp(0.55f + 0.45f * (rArr[i] * invBaseR), 0.80f, 1.20f);
            float tg = Math.Clamp(0.55f + 0.45f * (gArr[i] * invBaseG), 0.80f, 1.20f);
            float tb = Math.Clamp(0.55f + 0.45f * (bArr[i] * invBaseB), 0.80f, 1.20f);
            outBytes[i * 3 + 0] = (byte)Math.Clamp((int)MathF.Round(tr * 0.5f * 255.0f), 0, 255);
            outBytes[i * 3 + 1] = (byte)Math.Clamp((int)MathF.Round(tg * 0.5f * 255.0f), 0, 255);
            outBytes[i * 3 + 2] = (byte)Math.Clamp((int)MathF.Round(tb * 0.5f * 255.0f), 0, 255);
        }

        return Image.CreateFromData(outSize, outSize, false, Image.Format.Rgb8, outBytes);
    }

    public static byte EncodeSignedDistance(float signedDistMeters, float rangeMeters)
    {
        float norm = Math.Clamp((signedDistMeters / rangeMeters) * 0.5f + 0.5f, 0.0f, 1.0f);
        return (byte)Math.Clamp((int)MathF.Round(norm * 255.0f), 0, 255);
    }

    public static float DecodeSignedDistance(byte encoded, float rangeMeters)
    {
        return ((encoded / 255.0f) - 0.5f) * 2.0f * rangeMeters;
    }

    private static void WritePolyList(BinaryWriter bw, List<Vector2[]> list)
    {
        bw.Write(list.Count);
        foreach (var poly in list)
        {
            bw.Write(poly?.Length ?? 0);
            if (poly != null)
            {
                foreach (var p in poly)
                {
                    bw.Write(p.X);
                    bw.Write(p.Y);
                }
            }
        }
    }

    private static List<Vector2[]> ReadPolyList(BinaryReader br)
    {
        int count = br.ReadInt32();
        var list = new List<Vector2[]>(Math.Max(0, count));
        for (int i = 0; i < count; i++)
        {
            int n = br.ReadInt32();
            var poly = new Vector2[n];
            for (int j = 0; j < n; j++)
                poly[j] = new Vector2(br.ReadSingle(), br.ReadSingle());
            list.Add(poly);
        }
        return list;
    }

    // ------------------------------------------------------------------------
    // Fast Scanline Rasterizers
    // ------------------------------------------------------------------------
    private static bool[] RasterizePolygons(List<Vector2[]> polys, float minX, float minZ, float sx, float sz, int size)
    {
        var mask = new bool[size * size];
        if (polys == null || polys.Count == 0) return mask;

        float invSx = 1.0f / sx;
        float invSz = 1.0f / sz;

        foreach (var poly in polys)
        {
            if (poly == null || poly.Length < 3) continue;
            float pMinZ = float.MaxValue, pMaxZ = float.MinValue;
            foreach (var p in poly)
            {
                if (p.Y < pMinZ) pMinZ = p.Y;
                if (p.Y > pMaxZ) pMaxZ = p.Y;
            }
            int y0 = Math.Clamp((int)MathF.Floor((pMinZ - minZ) * invSz), 0, size - 1);
            int y1 = Math.Clamp((int)MathF.Ceiling((pMaxZ - minZ) * invSz), 0, size - 1);
            var xs = new List<float>(16);

            for (int y = y0; y <= y1; y++)
            {
                float wz = minZ + y * sz;
                xs.Clear();
                for (int i = 0, j = poly.Length - 1; i < poly.Length; j = i++)
                {
                    var a = poly[j];
                    var b = poly[i];
                    if ((a.Y <= wz && b.Y > wz) || (b.Y <= wz && a.Y > wz))
                    {
                        float t = (wz - a.Y) / (b.Y - a.Y);
                        xs.Add(a.X + t * (b.X - a.X));
                    }
                }
                if (xs.Count < 2) continue;
                xs.Sort();
                int row = y * size;
                for (int k = 0; k + 1 < xs.Count; k += 2)
                {
                    int x0 = Math.Clamp((int)MathF.Ceiling((xs[k] - minX) * invSx), 0, size - 1);
                    int x1 = Math.Clamp((int)MathF.Floor((xs[k + 1] - minX) * invSx), 0, size - 1);
                    for (int x = x0; x <= x1; x++)
                        mask[row + x] = true;
                }
            }
        }
        return mask;
    }

    private static bool[] RasterizePolylines(List<Vector2[]> lines, float halfWidth, float minX, float minZ, float sx, float sz, int size)
    {
        var mask = new bool[size * size];
        if (lines == null || lines.Count == 0) return mask;
        float invSx = 1.0f / sx;
        float invSz = 1.0f / sz;
        float hwSq = halfWidth * halfWidth;

        foreach (var line in lines)
        {
            if (line == null || line.Length < 2) continue;
            for (int i = 0; i < line.Length - 1; i++)
            {
                Vector2 a = line[i];
                Vector2 b = line[i + 1];
                int x0 = Math.Clamp((int)MathF.Floor((MathF.Min(a.X, b.X) - halfWidth - minX) * invSx), 0, size - 1);
                int x1 = Math.Clamp((int)MathF.Ceiling((MathF.Max(a.X, b.X) + halfWidth - minX) * invSx), 0, size - 1);
                int y0 = Math.Clamp((int)MathF.Floor((MathF.Min(a.Y, b.Y) - halfWidth - minZ) * invSz), 0, size - 1);
                int y1 = Math.Clamp((int)MathF.Ceiling((MathF.Max(a.Y, b.Y) + halfWidth - minZ) * invSz), 0, size - 1);
                Vector2 ab = b - a;
                float lenSq = ab.LengthSquared();
                for (int y = y0; y <= y1; y++)
                {
                    float wz = minZ + y * sz;
                    int row = y * size;
                    for (int x = x0; x <= x1; x++)
                    {
                        float wx = minX + x * sx;
                        var p = new Vector2(wx, wz);
                        float t = lenSq > 1e-8f ? Math.Clamp((p - a).Dot(ab) / lenSq, 0f, 1f) : 0f;
                        if ((p - (a + ab * t)).LengthSquared() <= hwSq)
                            mask[row + x] = true;
                    }
                }
            }
        }
        return mask;
    }

    private static bool[] RasterizeDisks(List<Vector2> centers, float radius, float minX, float minZ, float sx, float sz, int size)
    {
        var mask = new bool[size * size];
        if (centers == null || centers.Count == 0) return mask;
        float invSx = 1.0f / sx;
        float invSz = 1.0f / sz;
        float rSq = radius * radius;
        foreach (var c in centers)
        {
            int x0 = Math.Clamp((int)MathF.Floor((c.X - radius - minX) * invSx), 0, size - 1);
            int x1 = Math.Clamp((int)MathF.Ceiling((c.X + radius - minX) * invSx), 0, size - 1);
            int y0 = Math.Clamp((int)MathF.Floor((c.Y - radius - minZ) * invSz), 0, size - 1);
            int y1 = Math.Clamp((int)MathF.Ceiling((c.Y + radius - minZ) * invSz), 0, size - 1);
            for (int y = y0; y <= y1; y++)
            {
                float dz = (minZ + y * sz) - c.Y;
                int row = y * size;
                for (int x = x0; x <= x1; x++)
                {
                    float dx = (minX + x * sx) - c.X;
                    if (dx * dx + dz * dz <= rSq)
                        mask[row + x] = true;
                }
            }
        }
        return mask;
    }

    // ------------------------------------------------------------------------
    // Felzenszwalb-Huttenlocher Exact O(W*H) 2D Euclidean Distance Transform
    // ------------------------------------------------------------------------
    private static float[] ComputeSignedDistanceMeters(bool[] insideMask, int size, float sx, float sz)
    {
        int n = size * size;
        bool anyIn = false;
        for (int i = 0; i < n; i++)
        {
            if (insideMask[i]) { anyIn = true; break; }
        }
        float[] sdf = new float[n];
        if (!anyIn)
        {
            Array.Fill(sdf, -100.0f);
            return sdf;
        }

        const float INF = 1e14f;
        float[] distOutSq = new float[n];
        float[] distInSq = new float[n];
        for (int i = 0; i < n; i++)
        {
            distOutSq[i] = insideMask[i] ? 0f : INF;
            distInSq[i] = insideMask[i] ? INF : 0f;
        }

        Edt2D(distOutSq, size, sx * sx, sz * sz);
        Edt2D(distInSq, size, sx * sx, sz * sz);

        float avgHalfPixel = (sx + sz) * 0.25f;
        Parallel.For(0, n, i =>
        {
            if (insideMask[i])
                sdf[i] = MathF.Max(0f, MathF.Sqrt(MathF.Max(0f, distInSq[i])) - avgHalfPixel);
            else
                sdf[i] = -MathF.Max(0f, MathF.Sqrt(MathF.Max(0f, distOutSq[i])) - avgHalfPixel);
        });
        return sdf;
    }

    private static void Edt2D(float[] gridSq, int size, float sx2, float sz2)
    {
        // Pass 1: Along columns (Z axis, weight sz2)
        Parallel.For(0, size, x =>
        {
            float[] f = new float[size];
            float[] d = new float[size];
            int[] v = new int[size];
            float[] z = new float[size + 1];
            for (int y = 0; y < size; y++)
                f[y] = gridSq[y * size + x];
            Edt1D(f, d, v, z, size, sz2);
            for (int y = 0; y < size; y++)
                gridSq[y * size + x] = d[y];
        });

        // Pass 2: Along rows (X axis, weight sx2)
        Parallel.For(0, size, y =>
        {
            int row = y * size;
            float[] f = new float[size];
            float[] d = new float[size];
            int[] v = new int[size];
            float[] z = new float[size + 1];
            Array.Copy(gridSq, row, f, 0, size);
            Edt1D(f, d, v, z, size, sx2);
            Array.Copy(d, 0, gridSq, row, size);
        });
    }

    private static void Edt1D(float[] f, float[] d, int[] v, float[] z, int n, float stepSq)
    {
        int first = -1;
        for (int i = 0; i < n; i++)
        {
            if (f[i] < 1e13f) { first = i; break; }
        }
        if (first < 0)
        {
            Array.Fill(d, 1e14f);
            return;
        }

        int k = 0;
        v[0] = first;
        z[0] = float.NegativeInfinity;
        z[1] = float.PositiveInfinity;
        for (int q = first + 1; q < n; q++)
        {
            float fq = f[q];
            if (fq >= 1e13f) continue;
            float s;
            while (true)
            {
                int r = v[k];
                float num = (fq + (float)q * q * stepSq) - (f[r] + (float)r * r * stepSq);
                s = num / ((q - r) * 2.0f * stepSq);
                if (s > z[k] || k == 0)
                    break;
                k--;
            }
            k++;
            v[k] = q;
            z[k] = s;
            z[k + 1] = float.PositiveInfinity;
        }
        k = 0;
        for (int q = 0; q < n; q++)
        {
            while (z[k + 1] < q) k++;
            float dx = q - v[k];
            d[q] = dx * dx * stepSq + f[v[k]];
        }
    }

    private static float[] BoxBlurSeparable(float[] src, int w, int h, int radius)
    {
        float[] tmp = new float[w * h];
        float[] dst = new float[w * h];
        Parallel.For(0, h, y =>
        {
            int row = y * w;
            float sum = 0f;
            int cnt = 0;
            for (int x = 0; x <= Math.Min(radius, w - 1); x++) { sum += src[row + x]; cnt++; }
            for (int x = 0; x < w; x++)
            {
                tmp[row + x] = sum / cnt;
                int add = x + radius + 1;
                if (add < w) { sum += src[row + add]; cnt++; }
                int rem = x - radius;
                if (rem >= 0) { sum -= src[row + rem]; cnt--; }
            }
        });
        Parallel.For(0, w, x =>
        {
            float sum = 0f;
            int cnt = 0;
            for (int y = 0; y <= Math.Min(radius, h - 1); y++) { sum += tmp[y * w + x]; cnt++; }
            for (int y = 0; y < h; y++)
            {
                dst[y * w + x] = sum / cnt;
                int add = y + radius + 1;
                if (add < h) { sum += tmp[add * w + x]; cnt++; }
                int rem = y - radius;
                if (rem >= 0) { sum -= tmp[rem * w + x]; cnt--; }
            }
        });
        return dst;
    }
}

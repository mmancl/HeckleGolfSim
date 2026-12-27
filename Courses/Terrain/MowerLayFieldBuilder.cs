using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Godot;

/// <summary>
/// Phase 2 Change 2.4: Per-Hole 1024x1024 RG8 Mower-Lay Direction Field Builder.
/// Encodes signed horizontal grass blade-lean tangent vectors (leanX, leanZ) in RG8:
///   R = clamp(leanX * 0.5 + 0.5, 0, 1)
///   G = clamp(leanZ * 0.5 + 0.5, 0, 1)
/// Unmown surfaces (rough, bunker, mulch, water) encode neutral (128, 128) = zero lean.
/// At pass borders where opposite-signed stripes meet, linear filtering naturally dips
/// vector length toward zero, replicating the real physical roller-seam crease!
///
/// Patterns:
///   - Greens: 95cm alternating parallel cross-mow passes + 1 perimeter contour cleanup pass.
///   - Fairways: Contour-following 1.6m ribbons curving along the hole centerline + 2-pass contour collar cut.
///   - Tees: Crisp 1.0m stripes aligned along the shot line + 0.9m perimeter contour cleanup pass.
/// </summary>
public static class MowerLayFieldBuilder
{
    public const int DefaultSize = 1024;
    public const float GreenPassWidthMeters = 0.95f;
    public const float FairwayPassWidthMeters = 1.60f;
    public const float TeePassWidthMeters = 1.00f;

    /// <summary>
    /// Bakes a 1024x1024 RG8 mower-lay direction field directly from a baked Phase 1 SDF clipmap
    /// (or course-wide SDF) and the active hole's centerline polyline.
    /// </summary>
    public static byte[] BakeFromSdf(
        SdfAgronomyMaskBuilder.SdfResult sdf,
        Vector2[] holeCenterline,
        int outSize = DefaultSize)
    {
        if (sdf == null || sdf.Size < 2 || outSize < 2)
            return Array.Empty<byte>();

        float minX = sdf.MinX;
        float minZ = sdf.MinZ;
        float worldW = MathF.Max(1.0f, sdf.MaxX - sdf.MinX);
        float worldD = MathF.Max(1.0f, sdf.MaxZ - sdf.MinZ);
        int sSize = sdf.Size;
        byte[] a = sdf.RgbaA;
        byte[] b = sdf.RgbaB;

        // Ensure at least one valid forward axis
        Vector2[] path = NormalizeHolePath(holeCenterline, new Vector2(minX + worldW * 0.5f, minZ + worldD * 0.5f));
        Vector2 primaryDir = path.Length >= 2 && (path[^1] - path[0]).LengthSquared() > 1e-4f
            ? (path[^1] - path[0]).Normalized()
            : new Vector2(0.0f, -1.0f);
        // Greens get a ~25 degree pleasing cross-mow relative to approach line
        float c25 = MathF.Cos(0.436f);
        float s25 = MathF.Sin(0.436f);
        Vector2 greenMowA = new Vector2(primaryDir.X * c25 - primaryDir.Y * s25, primaryDir.X * s25 + primaryDir.Y * c25);
        Vector2 greenPerpA = new Vector2(-greenMowA.Y, greenMowA.X);

        byte[] rg = new byte[outSize * outSize * 2];
        float stepSampleWorld = MathF.Max(worldW, worldD) / MathF.Max(outSize - 1, 1);
        float gradEpsWorld = MathF.Max(0.35f, stepSampleWorld * 2.0f);

        Parallel.For(0, outSize, py =>
        {
            float v = py / (float)(outSize - 1);
            float wz = minZ + v * worldD;
            int row = py * outSize;

            for (int px = 0; px < outSize; px++)
            {
                float u = px / (float)(outSize - 1);
                float wx = minX + u * worldW;
                int oi = (row + px) * 2;

                float dGreen = SampleSignedDist(a, 0, SdfAgronomyMaskBuilder.RangeGreenMeters, sSize, u, v);
                float dFairway = SampleSignedDist(a, 1, SdfAgronomyMaskBuilder.RangeFairwayMeters, sSize, u, v);
                float dBunker = SampleSignedDist(a, 2, SdfAgronomyMaskBuilder.RangeBunkerMeters, sSize, u, v);
                float dTee = SampleSignedDist(b, 2, SdfAgronomyMaskBuilder.RangeTeeMeters, sSize, u, v);

                // Suppress mowing lean inside carved sand bunkers
                if (dBunker > 0.0f)
                {
                    rg[oi + 0] = 128;
                    rg[oi + 1] = 128;
                    continue;
                }

                Vector2 lean = Vector2.Zero;

                if (dGreen > -0.46f) // Green + 45cm collar
                {
                    if (dGreen < GreenPassWidthMeters)
                    {
                        // Perimeter cleanup pass tangent to the green border contour
                        Vector2 grad = ComputeSdfGrad(a, 0, SdfAgronomyMaskBuilder.RangeGreenMeters, sSize, minX, minZ, worldW, worldD, wx, wz, gradEpsWorld);
                        Vector2 tang = new Vector2(-grad.Y, grad.X);
                        float ringSign = dGreen < 0.0f ? -1.0f : 1.0f;
                        lean = tang * ringSign;
                    }
                    else
                    {
                        // Alternating 95cm walk-mower cross-mow passes
                        float across = wx * greenPerpA.X + wz * greenPerpA.Y;
                        float s = StripeWave(across, GreenPassWidthMeters, 0.14f);
                        lean = greenMowA * s;
                    }
                }
                else if (dTee > -0.15f)
                {
                    if (dTee < TeePassWidthMeters * 0.9f)
                    {
                        // Crisp perimeter cleanup pass tangent to the tee border contour (0..0.9m)
                        Vector2 grad = ComputeSdfGrad(b, 2, SdfAgronomyMaskBuilder.RangeTeeMeters, sSize, minX, minZ, worldW, worldD, wx, wz, gradEpsWorld);
                        Vector2 tang = new Vector2(-grad.Y, grad.X);
                        float ringSign = dTee < 0.0f ? -1.0f : 1.0f;
                        lean = tang * ringSign;
                    }
                    else
                    {
                        // Align 1.0m tee stripes along the shot line with soft roller-seam overlap
                        NearestPathInfo np = ProjectOntoPath(path, new Vector2(wx, wz));
                        float s = StripeWave(np.SignedLateral, TeePassWidthMeters, 0.34f);
                        lean = np.Tangent * s;
                    }
                }
                else if (dFairway > -1.85f) // Fairway + 1.8m first-cut collar
                {
                    if (dFairway < FairwayPassWidthMeters * 2.0f)
                    {
                        // 2-pass contour collar cut following the fairway edge
                        Vector2 grad = ComputeSdfGrad(a, 1, SdfAgronomyMaskBuilder.RangeFairwayMeters, sSize, minX, minZ, worldW, worldD, wx, wz, gradEpsWorld);
                        Vector2 tang = new Vector2(-grad.Y, grad.X);
                        float passSign = dFairway < 0.0f
                            ? -1.0f
                            : StripeWave(dFairway, FairwayPassWidthMeters, 0.34f);
                        lean = tang * passSign;
                    }
                    else
                    {
                        // Organic contour-following 1.6m mowing ribbons aligned to nearest hole centerline segment
                        NearestPathInfo np = ProjectOntoPath(path, new Vector2(wx, wz));
                        float s = StripeWave(np.SignedLateral, FairwayPassWidthMeters, 0.34f);
                        lean = np.Tangent * s;
                    }
                }

                rg[oi + 0] = EncodeSignedByte(lean.X);
                rg[oi + 1] = EncodeSignedByte(lean.Y);
            }
        });

        return rg;
    }

    /// <summary>
    /// Saves baked RG8 mower-lay bytes to a PNG file (RGB8 lossless PNG encoding R=leanX, G=leanZ, B=128
    /// so Godot loads cleanly without any RG->L/LA format quirks while keeping exact byte precision).
    /// </summary>
    public static void SaveAsPng(byte[] rgBytes, int size, string outputPath)
    {
        if (rgBytes == null || rgBytes.Length < size * size * 2)
            return;
        string? parent = Path.GetDirectoryName(outputPath);
        if (!string.IsNullOrEmpty(parent) && !Directory.Exists(parent))
            Directory.CreateDirectory(parent);

        using var img = Image.CreateFromData(size, size, false, Image.Format.Rg8, rgBytes);
        img.SavePng(outputPath);
    }

    public static bool VerifyMowerLaySelfTest(out int nonNeutralPixels, out float minSignedX, out float maxSignedX)
    {
        nonNeutralPixels = 0;
        minSignedX = 0f;
        maxSignedX = 0f;

        var inputs = new SdfAgronomyMaskBuilder.AgronomyInputs
        {
            Greens = new List<Vector2[]> { new[] { new Vector2(-10, -10), new Vector2(10, -10), new Vector2(10, 10), new Vector2(-10, 10) } },
            Fairways = new List<Vector2[]> { new[] { new Vector2(-18, -40), new Vector2(18, -40), new Vector2(18, 40), new Vector2(-18, 40) } },
            Tees = new List<Vector2[]> { new[] { new Vector2(-6, 30), new Vector2(6, 30), new Vector2(6, 38), new Vector2(-6, 38) } },
        };
        var sdf = SdfAgronomyMaskBuilder.BakeSdfMaps(-40, 40, -45, 45, 256, inputs);
        byte[] rg = BakeFromSdf(sdf, new[] { new Vector2(0, 38), new Vector2(0, 0) }, 128);

        for (int i = 0; i < rg.Length; i += 2)
        {
            float lx = (rg[i] - 128.0f) / 127.0f;
            float lz = (rg[i + 1] - 128.0f) / 127.0f;
            if (lx * lx + lz * lz > 0.1f)
            {
                nonNeutralPixels++;
                if (lx < minSignedX) minSignedX = lx;
                if (lx > maxSignedX) maxSignedX = lx;
            }
        }
        return nonNeutralPixels > 500 && minSignedX < -0.5f && maxSignedX > 0.5f;
    }

    private struct NearestPathInfo
    {
        public Vector2 Tangent;
        public float SignedLateral;
    }

    private static Vector2[] NormalizeHolePath(Vector2[] path, Vector2 fallbackCenter)
    {
        if (path != null && path.Length >= 2)
            return path;
        return new[] { fallbackCenter + new Vector2(0f, 50f), fallbackCenter + new Vector2(0f, -50f) };
    }

    private static NearestPathInfo ProjectOntoPath(Vector2[] path, Vector2 p)
    {
        float bestDistSq = float.MaxValue;
        Vector2 bestTan = new Vector2(0f, -1f);
        float bestSigned = 0f;

        for (int i = 0; i < path.Length - 1; i++)
        {
            Vector2 a = path[i];
            Vector2 b = path[i + 1];
            Vector2 ab = b - a;
            float lenSq = ab.LengthSquared();
            if (lenSq < 1e-4f)
                continue;
            float len = MathF.Sqrt(lenSq);
            Vector2 tan = ab / len;
            Vector2 perp = new Vector2(-tan.Y, tan.X);
            float t = Math.Clamp((p - a).Dot(ab) / lenSq, 0f, 1f);
            Vector2 closest = a + ab * t;
            Vector2 d = p - closest;
            float distSq = d.LengthSquared();
            if (distSq < bestDistSq)
            {
                bestDistSq = distSq;
                bestTan = tan;
                bestSigned = d.Dot(perp);
            }
        }
        return new NearestPathInfo { Tangent = bestTan, SignedLateral = bestSigned };
    }

    private static float StripeWave(float coordMeters, float passWidthMeters, float seamSoftness)
    {
        // Alternating +/-1 plateau with smooth cosine roller-seam transition between passes
        float phase = (coordMeters / MathF.Max(passWidthMeters, 0.2f)) * MathF.PI;
        float s = MathF.Sin(phase);
        float absS = MathF.Abs(s);
        float soft = Math.Clamp(absS / MathF.Max(seamSoftness, 0.05f), 0f, 1f);
        float smooth = soft * soft * (3f - 2f * soft);
        return s >= 0f ? smooth : -smooth;
    }

    private static float SampleSignedDist(byte[] rgba, int ch, float rangeM, int size, float u, float v)
    {
        float fx = Math.Clamp(u, 0f, 1f) * (size - 1);
        float fy = Math.Clamp(v, 0f, 1f) * (size - 1);
        int x0 = (int)fx;
        int y0 = (int)fy;
        int x1 = Math.Min(x0 + 1, size - 1);
        int y1 = Math.Min(y0 + 1, size - 1);
        float tx = fx - x0;
        float ty = fy - y0;

        float v00 = rgba[(y0 * size + x0) * 4 + ch] / 255.0f;
        float v10 = rgba[(y0 * size + x1) * 4 + ch] / 255.0f;
        float v01 = rgba[(y1 * size + x0) * 4 + ch] / 255.0f;
        float v11 = rgba[(y1 * size + x1) * 4 + ch] / 255.0f;

        float top = v00 + (v10 - v00) * tx;
        float bot = v01 + (v11 - v01) * tx;
        float val = top + (bot - top) * ty;
        return (val - 0.5f) * (rangeM * 2.0f);
    }

    private static Vector2 ComputeSdfGrad(
        byte[] rgba, int ch, float rangeM, int size,
        float minX, float minZ, float worldW, float worldD,
        float wx, float wz, float eps)
    {
        float uL = (wx - eps - minX) / worldW;
        float uR = (wx + eps - minX) / worldW;
        float vD = (wz - eps - minZ) / worldD;
        float vU = (wz + eps - minZ) / worldD;
        float gx = SampleSignedDist(rgba, ch, rangeM, size, uR, (wz - minZ) / worldD)
                 - SampleSignedDist(rgba, ch, rangeM, size, uL, (wz - minZ) / worldD);
        float gz = SampleSignedDist(rgba, ch, rangeM, size, (wx - minX) / worldW, vU)
                 - SampleSignedDist(rgba, ch, rangeM, size, (wx - minX) / worldW, vD);
        Vector2 g = new Vector2(gx, gz);
        return g.LengthSquared() > 1e-6f ? g.Normalized() : new Vector2(0f, 1f);
    }

    private static byte EncodeSignedByte(float v)
    {
        float c = Math.Clamp(v * 0.5f + 0.5f, 0f, 1f);
        return (byte)Math.Clamp((int)MathF.Round(c * 255.0f), 0, 255);
    }
}

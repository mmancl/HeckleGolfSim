using System;
using System.Collections.Generic;
using Godot;

/// <summary>
/// Phase 3 Change 3.4: Minimap-Matched Canopy Placement &amp; Mandatory Zero-Tree
/// Playable-Surface Clearance Validator.
/// Guarantees zero trees (including stray OSM nodes) intersect tee boxes (+6.0 m),
/// 12-degree forward launch sightlines (0-35 m ahead of every tee), greens (+4.0 m collar),
/// fairways (+2.0 m), bunkers (+2.0 m), water bodies (+2.0 m), or cart paths (+2.0 m).
/// Also provides a LiDAR Canopy Height Model (CHM = DSM - DTM) local-maxima tree peak detector.
/// </summary>
public static class TreePlacementValidator
{
    public const float TeeBufferMeters = 6.0f;
    public const float TeeSightlineRangeMeters = 35.0f;
    public const float TeeSightlineHalfAngleDeg = 6.0f; // 12-degree total forward corridor
    public const float GreenBufferMeters = 4.0f;
    public const float FairwayBufferMeters = 2.0f;
    public const float BunkerBufferMeters = 2.0f;
    public const float WaterBufferMeters = 2.0f;
    public const float CartPathBufferMeters = 2.0f;

    public readonly struct SightlineCone
    {
        public readonly Vector2 Origin;
        public readonly Vector2 Dir; // unit 2D vector
        public readonly float RangeMeters;
        public readonly float CosHalfAngle;

        public SightlineCone(Vector2 origin, Vector2 dir, float rangeMeters = TeeSightlineRangeMeters, float totalAngleDeg = TeeSightlineHalfAngleDeg * 2.0f)
        {
            Origin = origin;
            Dir = dir.LengthSquared() > 1e-6f ? dir.Normalized() : Vector2.Right;
            RangeMeters = rangeMeters;
            CosHalfAngle = Mathf.Cos(Mathf.DegToRad(totalAngleDeg * 0.5f));
        }

        public bool Contains(Vector2 pt)
        {
            Vector2 rel = pt - Origin;
            float distSq = rel.LengthSquared();
            if (distSq < 1e-4f) return true;
            if (distSq > RangeMeters * RangeMeters) return false;
            float dist = Mathf.Sqrt(distSq);
            float forwardDot = rel.Dot(Dir) / dist;
            if (forwardDot >= CosHalfAngle) return true;
            // Also enforce minimum 2.5m lateral corridor clearance directly off tee lip
            float proj = rel.Dot(Dir);
            if (proj >= 0f && proj <= 12.0f)
            {
                Vector2 closest = Origin + Dir * proj;
                if (pt.DistanceSquaredTo(closest) <= 6.25f) return true;
            }
            return false;
        }
    }

    public readonly struct ChmTreePeak
    {
        public readonly Vector2 PositionXZ;
        public readonly float HeightMeters;
        public readonly float CrownRadiusMeters;

        public ChmTreePeak(Vector2 posXZ, float heightMeters, float crownRadiusMeters)
        {
            PositionXZ = posXZ;
            HeightMeters = heightMeters;
            CrownRadiusMeters = crownRadiusMeters;
        }
    }

    public sealed class ClearanceContext
    {
        public List<Vector2[]> TeePolygons { get; } = new();
        public List<Vector2> TeeCenters { get; } = new();
        public List<SightlineCone> TeeSightlines { get; } = new();
        public List<Vector2[]> GreenPolygons { get; } = new();
        public List<Vector2[]> FairwayPolygons { get; } = new();
        public List<Vector2[]> BunkerPolygons { get; } = new();
        public List<Vector2[]> WaterPolygons { get; } = new();
        public List<Vector2[]> CartPaths { get; } = new();

        public string CheckViolation(Vector2 pt)
        {
            // 1. Tee boxes (+6.0m buffer)
            foreach (var p in TeePolygons)
            {
                if (IsInsideOrWithin(pt, p, TeeBufferMeters))
                    return "tee_box";
            }
            foreach (var tc in TeeCenters)
            {
                if (pt.DistanceSquaredTo(tc) < TeeBufferMeters * TeeBufferMeters)
                    return "tee_point";
            }
            // 2. 12-degree forward launch sightline (0-35m)
            foreach (var cone in TeeSightlines)
            {
                if (cone.Contains(pt))
                    return "tee_sightline";
            }
            // 3. Greens (+4.0m collar buffer)
            foreach (var p in GreenPolygons)
            {
                if (IsInsideOrWithin(pt, p, GreenBufferMeters))
                    return "green";
            }
            // 4. Fairways (+2.0m clearance)
            foreach (var p in FairwayPolygons)
            {
                if (IsInsideOrWithin(pt, p, FairwayBufferMeters))
                    return "fairway";
            }
            // 5. Bunkers (+2.0m clearance)
            foreach (var p in BunkerPolygons)
            {
                if (IsInsideOrWithin(pt, p, BunkerBufferMeters))
                    return "bunker";
            }
            // 6. Water bodies (+2.0m clearance)
            foreach (var p in WaterPolygons)
            {
                if (IsInsideOrWithin(pt, p, WaterBufferMeters))
                    return "water";
            }
            // 7. Cart paths (+2.0m clearance)
            foreach (var cp in CartPaths)
            {
                if (cp == null || cp.Length < 2) continue;
                for (int i = 0; i < cp.Length - 1; i++)
                {
                    if (DistanceToSegment(pt, cp[i], cp[i + 1]) < CartPathBufferMeters)
                        return "cart_path";
                }
            }
            return "";
        }

        public bool IsClear(Vector2 pt) => CheckViolation(pt).Length == 0;
    }

    public static bool IsInsideOrWithin(Vector2 pt, Vector2[] poly, float bufferMeters)
    {
        if (poly == null || poly.Length < 3) return false;
        if (PointInPolygon(pt, poly)) return true;
        if (bufferMeters <= 0f) return false;
        return DistanceToPolygon(pt, poly) < bufferMeters;
    }

    public static bool PointInPolygon(Vector2 pt, Vector2[] poly)
    {
        bool inside = false;
        int j = poly.Length - 1;
        for (int i = 0; i < poly.Length; i++)
        {
            if (((poly[i].Y > pt.Y) != (poly[j].Y > pt.Y)) &&
                (pt.X < (poly[j].X - poly[i].X) * (pt.Y - poly[i].Y) / (poly[j].Y - poly[i].Y + 1e-12f) + poly[i].X))
            {
                inside = !inside;
            }
            j = i;
        }
        return inside;
    }

    public static float DistanceToPolygon(Vector2 pt, Vector2[] poly)
    {
        float minDist = float.MaxValue;
        int n = poly.Length;
        for (int i = 0; i < n; i++)
        {
            float d = DistanceToSegment(pt, poly[i], poly[(i + 1) % n]);
            if (d < minDist) minDist = d;
        }
        return minDist;
    }

    public static float DistanceToSegment(Vector2 p, Vector2 a, Vector2 b)
    {
        Vector2 ab = b - a;
        float lenSq = ab.LengthSquared();
        if (lenSq < 1e-8f) return p.DistanceTo(a);
        float t = Math.Clamp((p - a).Dot(ab) / lenSq, 0f, 1f);
        return p.DistanceTo(a + ab * t);
    }

    /// <summary>
    /// Computes individual tree canopy peaks and estimated crown radii from a LiDAR
    /// Canopy Height Model (CHM = DSM - DTM) using variable-radius local-maxima filtering.
    /// </summary>
    public static List<ChmTreePeak> ComputeChmTreePeaks(
        float[] dsmHeights,
        float[] dtmHeights,
        int width,
        int height,
        float originX,
        float originZ,
        float cellSizeMeters,
        float minTreeHeightMeters = 3.2f,
        float minPeakSpacingMeters = 3.5f)
    {
        var peaks = new List<ChmTreePeak>();
        if (dsmHeights == null || dtmHeights == null || width < 3 || height < 3)
            return peaks;
        int expected = width * height;
        if (dsmHeights.Length < expected || dtmHeights.Length < expected)
            return peaks;

        float[] chm = new float[expected];
        for (int i = 0; i < expected; i++)
        {
            float d = dsmHeights[i] - dtmHeights[i];
            chm[i] = float.IsFinite(d) ? Math.Max(0f, d) : 0f;
        }

        int winRad = Math.Max(1, (int)Math.Round(minPeakSpacingMeters / Math.Max(0.25f, cellSizeMeters)));
        for (int y = winRad; y < height - winRad; y++)
        {
            for (int x = winRad; x < width - winRad; x++)
            {
                float h = chm[y * width + x];
                if (h < minTreeHeightMeters) continue;

                bool isMax = true;
                for (int dy = -winRad; dy <= winRad && isMax; dy++)
                {
                    int row = (y + dy) * width;
                    for (int dx = -winRad; dx <= winRad; dx++)
                    {
                        if (dx == 0 && dy == 0) continue;
                        if (dx * dx + dy * dy > winRad * winRad) continue;
                        float nh = chm[row + x + dx];
                        if (nh > h || (nh == h && (dy < 0 || (dy == 0 && dx < 0))))
                        {
                            isMax = false;
                            break;
                        }
                    }
                }
                if (!isMax) continue;

                // Estimate crown radius via 4-direction watershed drop to 40% of peak height
                float threshold = h * 0.40f;
                float rSum = 0f;
                int[] dxs = { 1, -1, 0, 0 };
                int[] dys = { 0, 0, 1, -1 };
                for (int dir = 0; dir < 4; dir++)
                {
                    int step = 1;
                    while (step <= 16)
                    {
                        int nx = x + dxs[dir] * step;
                        int ny = y + dys[dir] * step;
                        if (nx < 0 || ny < 0 || nx >= width || ny >= height) break;
                        if (chm[ny * width + nx] < threshold) break;
                        step++;
                    }
                    rSum += step * cellSizeMeters;
                }
                float crownR = Math.Clamp(rSum * 0.25f, 1.4f, 9.0f);
                peaks.Add(new ChmTreePeak(
                    new Vector2(originX + x * cellSizeMeters, originZ + y * cellSizeMeters),
                    h,
                    crownR
                ));
            }
        }
        return peaks;
    }
}

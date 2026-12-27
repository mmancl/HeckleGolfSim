using System;
using System.Collections.Generic;
using Godot;

/// <summary>
/// Phase 1 Change 1.4: True Carved 3D Concave Bunkers, Directional Sand Flashing,
/// Beveled Overhanging Rolled-Sod Lip Strips, and Continuous Underwater Pond Beds.
/// </summary>
public static class CourseTerrainFeatures
{
    public sealed class BunkerProfile
    {
        public Vector2 Centroid { get; init; }
        public float AreaSqMeters { get; init; }
        public float TargetDepthMeters { get; init; }
        public Vector2 FlashDir { get; init; } // Points from bunker toward nearest green/target
        public bool IsGreenside { get; init; }
    }

    public static BunkerProfile ComputeBunkerProfile(
        Vector2[] polygon,
        float minX, float maxX, float minY, float maxY,
        IReadOnlyList<Vector2> greenCenters)
    {
        Vector2 centroid = Vector2.Zero;
        if (polygon != null && polygon.Length > 0)
        {
            foreach (var p in polygon) centroid += p;
            centroid /= polygon.Length;
        }
        float area = ComputePolygonArea(polygon);
        float minGreenDist = float.MaxValue;
        Vector2 nearestGreen = centroid + new Vector2(0f, -1f);
        if (greenCenters != null)
        {
            foreach (var gc in greenCenters)
            {
                float d = centroid.DistanceTo(gc);
                if (d < minGreenDist)
                {
                    minGreenDist = d;
                    nearestGreen = gc;
                }
            }
        }
        bool isGreenside = minGreenDist < 42.0f;
        Vector2 flashDir = centroid.DirectionTo(nearestGreen);
        if (flashDir.LengthSquared() < 0.01f)
            flashDir = new Vector2(0f, -1f);

        // Scale carved depth cleanly within guide bounds: 0.35 - 1.55m
        float areaFactor = Math.Clamp(MathF.Sqrt(MathF.Max(area, 12.0f)) / 18.0f, 0.35f, 1.0f);
        float targetDepth = isGreenside
            ? Mathf.Lerp(0.75f, 1.50f, areaFactor)
            : Mathf.Lerp(0.40f, 0.95f, areaFactor);

        return new BunkerProfile
        {
            Centroid = centroid,
            AreaSqMeters = area,
            TargetDepthMeters = targetDepth,
            FlashDir = flashDir,
            IsGreenside = isGreenside
        };
    }

    /// <summary>
    /// Computes carved concave bunker depression offset and outer berm height with
    /// directional flashing toward the approach/tee side while keeping slopes playable (&lt;= ~40 deg).
    /// </summary>
    public static float EvaluateCarvedBunkerOffset(
        Vector2 pt,
        bool inside,
        float edgeDist,
        float radiusX,
        float radiusY,
        BunkerProfile profile,
        out float outerLipFactor)
    {
        outerLipFactor = 0f;
        const float outerLipRadius = 3.6f;
        float lipHeight = 0.28f; // Must match OsmMapLoader carvedLipHeight exactly for zero rim cliff!

        if (!inside)
        {
            if (edgeDist < outerLipRadius)
            {
                float u = edgeDist / outerLipRadius;
                outerLipFactor = 1.0f - Quintic01(u);
            }
            return 0f;
        }

        // Compute directional asymmetry: deeper entry near approach side, steep rising flashing face on green-side
        float extent = MathF.Max(2.2f, MathF.Sqrt(radiusX * radiusX + radiusY * radiusY) * 0.45f);
        float proj = (pt - profile.Centroid).Dot(profile.FlashDir) / extent;
        float flashBias = Math.Clamp(proj, -1.0f, 1.0f); // +1 = green-side flashing face, -1 = tee entry side

        float bowlRadius = profile.IsGreenside ? 2.8f : 3.2f;
        // Sharper drop on the approach side or green-side lip so sand face reads clearly from 150-250 yd
        float localRadius = Mathf.Lerp(bowlRadius * 1.15f, bowlRadius * 0.85f, Math.Clamp(flashBias * 0.5f + 0.5f, 0f, 1f));
        float t = Math.Clamp(edgeDist / MathF.Max(0.8f, localRadius), 0.0f, 1.0f);
        float concave = 1.0f - MathF.Pow(1.0f - t, 2.35f);

        // Tilted floor tilts upward toward the green/back edge so camera sees gleaming silica sand face.
        // At edgeDist == 0 (concave == 0), sandOffset == +lipHeight, matching outer rim EXACTLY (zero cliff/sawtooth!).
        float maxDepth = profile.TargetDepthMeters;
        float floorTilt = flashBias * MathF.Min(0.32f, maxDepth * 0.28f) * concave;
        float sandOffset = lipHeight - (lipHeight + maxDepth) * concave + floorTilt;

        // Soft physical safety floor: ensure depth stays strictly within [-1.60, +0.42]
        return Math.Clamp(sandOffset, -1.60f, 0.42f);
    }

    /// <summary>
    /// Computes carved underwater pond/lake bed depth below water level (-0.25m shoreline drop
    /// ramping smoothly to -2.0m to -3.5m deep basin floor).
    /// </summary>
    public static float EvaluateCarvedPondBedDepth(float edgeDist, float polygonAreaSqM)
    {
        float areaScale = Math.Clamp(MathF.Sqrt(MathF.Max(polygonAreaSqM, 50.0f)) / 45.0f, 0.0f, 1.0f);
        float bankDrop = 0.25f;
        float maxDepth = Mathf.Lerp(2.0f, 3.5f, areaScale);
        float transitionDist = Mathf.Lerp(3.5f, 8.0f, areaScale);
        float t = Math.Clamp(edgeDist / transitionDist, 0.0f, 1.0f);
        float smoothT = t * t * (3.0f - 2.0f * t);
        return bankDrop + (maxDepth - bankDrop) * smoothT;
    }

    /// <summary>
    /// Builds dedicated beveled overhanging rolled-sod lip strips (`BunkerLipStrips`) along every
    /// carved bunker perimeter so real overhanging turf brows cast crisp directional shadows onto
    /// the raked sand basin below without z-fighting.
    /// </summary>
    public static Node3D BuildBunkerLipStripsNode(
        Node3D ownerRoot,
        IReadOnlyList<Vector2[]> rawBunkerPolygons,
        Func<float, float, float> sampleHeight,
        IReadOnlyList<Vector2> greenCenters)
    {
        var container = new Node3D { Name = "BunkerLipStrips" };
        ownerRoot.AddChild(container);
        container.Owner = ownerRoot;
        if (rawBunkerPolygons == null || rawBunkerPolygons.Count == 0)
            return container;

        var shader = GD.Load<Shader>("res://Courses/Environments/shaders/bunker_lip_ultra.gdshader");
        ShaderMaterial? lipMat = null;
        if (shader != null)
        {
            lipMat = new ShaderMaterial { Shader = shader };
            if (ResourceLoader.Exists("res://Courses/Environments/grass-rough/albedo.png"))
                lipMat.SetShaderParameter("tex_turf", GD.Load<Texture2D>("res://Courses/Environments/grass-rough/albedo.png"));
            if (ResourceLoader.Exists("res://Courses/Environments/grass-rough/normal.png"))
                lipMat.SetShaderParameter("normal_turf", GD.Load<Texture2D>("res://Courses/Environments/grass-rough/normal.png"));
            if (ResourceLoader.Exists("res://Courses/Environments/tree-bark/albedo.png"))
                lipMat.SetShaderParameter("tex_soil", GD.Load<Texture2D>("res://Courses/Environments/tree-bark/albedo.png"));
            if (ResourceLoader.Exists("res://Courses/Environments/tree-bark/normal.png"))
                lipMat.SetShaderParameter("normal_soil", GD.Load<Texture2D>("res://Courses/Environments/tree-bark/normal.png"));
            if (ResourceLoader.Exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))
                lipMat.SetShaderParameter("noise_macro_lut", GD.Load<Texture2D>("res://Courses/Environments/ultra/luts/noise_macro_lut.png"));
            if (ResourceLoader.Exists("res://Courses/Environments/ultra/luts/noise_detail_lut.png"))
                lipMat.SetShaderParameter("noise_detail_lut", GD.Load<Texture2D>("res://Courses/Environments/ultra/luts/noise_detail_lut.png"));
        }

        int built = 0;
        foreach (var raw in rawBunkerPolygons)
        {
            if (raw == null || raw.Length < 3)
                continue;

            var work = new List<Vector2>(raw);
            if (SignedArea(work.ToArray()) < 0f)
                work.Reverse();

            var resampled = ResampleClosedPolygonUniform(work.ToArray(), 0.30f, 24, 640);
            var smooth = TaubinSmoothClosedPolygon(resampled, 8, 0.45f, -0.47f);
            if (smooth.Length < 6)
                continue;
            if (SignedArea(smooth) < 0f)
                Array.Reverse(smooth);

            Vector2 centroid = Vector2.Zero;
            foreach (var p in smooth) centroid += p;
            centroid /= smooth.Length;

            float minGreenDist = float.MaxValue;
            Vector2 flashDir = new Vector2(0f, -1f);
            if (greenCenters != null)
            {
                foreach (var gc in greenCenters)
                {
                    float d = centroid.DistanceTo(gc);
                    if (d < minGreenDist)
                    {
                        minGreenDist = d;
                        flashDir = centroid.DirectionTo(gc);
                    }
                }
            }
            bool isGreenside = minGreenDist < 42.0f;

            int n = smooth.Length;
            const int Rings = 6;
            Color[] ringCols =
            {
                new Color(1.00f, 0.00f, 0.00f, 1.0f), // 0: outer turf skirt
                new Color(0.96f, 0.04f, 0.00f, 1.0f), // 1: outer rolled shoulder
                new Color(0.86f, 0.14f, 0.00f, 1.0f), // 2: rounded brow crest
                new Color(0.55f, 0.38f, 0.07f, 1.0f), // 3: rounded bullnose lip nose
                new Color(0.10f, 0.42f, 0.48f, 1.0f), // 4: sloped sand-loam transition
                new Color(0.00f, 0.06f, 0.94f, 1.0f), // 5: sand anchor skirt
            };

            // Smooth inward normals (2 passes) & signed curvature for pinch-free tight peninsulas
            var inDirs = new Vector2[n];
            var kappa = new float[n];
            for (int i = 0; i < n; i++)
            {
                Vector2 prev = smooth[(i - 1 + n) % n];
                Vector2 curr = smooth[i];
                Vector2 next = smooth[(i + 1) % n];
                Vector2 e1Raw = curr - prev;
                Vector2 e2Raw = next - curr;
                float l1 = MathF.Max(e1Raw.Length(), 1e-4f);
                float l2 = MathF.Max(e2Raw.Length(), 1e-4f);
                Vector2 e1 = e1Raw / l1;
                Vector2 e2 = e2Raw / l2;
                Vector2 nAvg = new Vector2(-e1.Y - e2.Y, e1.X + e2.X);
                inDirs[i] = nAvg.LengthSquared() > 1e-4f ? nAvg.Normalized() : new Vector2(-e1.Y, e1.X);
                float crossZ = e1.X * e2.Y - e1.Y * e2.X;
                float dotE = Math.Clamp(e1.Dot(e2), -1f, 1f);
                kappa[i] = MathF.Atan2(crossZ, dotE) / MathF.Max((l1 + l2) * 0.5f, 0.15f);
            }
            for (int pass = 0; pass < 2; pass++)
            {
                var ns = new Vector2[n];
                for (int i = 0; i < n; i++)
                {
                    Vector2 v = inDirs[(i - 1 + n) % n] + inDirs[i] * 2f + inDirs[(i + 1) % n];
                    ns[i] = v.LengthSquared() > 1e-4f ? v.Normalized() : inDirs[i];
                }
                inDirs = ns;
            }

            var ringPts = new Vector3[Rings, n];
            var ringTy = new float[Rings, n];
            var yEdges = new float[n];

            for (int i = 0; i < n; i++)
            {
                Vector2 curr = smooth[i];
                Vector2 inDir = inDirs[i];
                float absK = MathF.Max(MathF.Abs(kappa[i]), 0.15f);
                float maxOff = 0.42f / absK;

                float flashSide = Math.Clamp((curr - centroid).Normalized().Dot(flashDir) * 0.5f + 0.5f, 0.0f, 1.0f);
                float lipRamp = Math.Clamp((flashSide - 0.10f) / 0.28f, 0.0f, 1.0f);
                lipRamp = lipRamp * lipRamp * (3.0f - 2.0f * lipRamp);
                float brow = Mathf.Lerp(0.042f, isGreenside ? 0.095f : 0.078f, lipRamp);

                Vector2[] p2 =
                {
                    curr - inDir * MathF.Min(0.44f, maxOff),
                    curr - inDir * MathF.Min(0.16f, maxOff),
                    curr + inDir * MathF.Min(0.03f, maxOff),
                    curr + inDir * MathF.Min(0.11f, maxOff),
                    curr + inDir * MathF.Min(0.19f, maxOff),
                    curr + inDir * MathF.Min(0.36f, maxOff),
                };

                float yEdge = sampleHeight(curr.X, curr.Y);
                yEdges[i] = yEdge;
                for (int r = 0; r < Rings; r++)
                    ringTy[r, i] = sampleHeight(p2[r].X, p2[r].Y);

                float y2 = MathF.Max(yEdge, ringTy[2, i]) + brow;
                float[] ys =
                {
                    ringTy[0, i] - 0.015f,
                    ringTy[1, i] + brow * 0.42f,
                    y2,
                    MathF.Max(ringTy[3, i] + 0.015f, y2 - brow * 0.55f),
                    ringTy[4, i] + 0.008f,
                    ringTy[5, i] - 0.110f,
                };
                for (int r = 0; r < Rings; r++)
                    ringPts[r, i] = new Vector3(p2[r].X, ys[r], p2[r].Y);
            }

            // 5-pass closed-loop vertical Gaussian smoothing across all rings
            for (int pass = 0; pass < 5; pass++)
            {
                for (int r = 0; r < Rings; r++)
                {
                    var ys = new float[n];
                    for (int i = 0; i < n; i++)
                        ys[i] = (ringPts[r, (i - 1 + n) % n].Y + ringPts[r, i].Y * 2f + ringPts[r, (i + 1) % n].Y) * 0.25f;
                    for (int i = 0; i < n; i++)
                        ringPts[r, i].Y = ys[i];
                }
            }

            // Enforce guaranteed above-terrain clearance on rolled brow/nose rings
            for (int i = 0; i < n; i++)
            {
                ringPts[1, i].Y = MathF.Max(ringPts[1, i].Y, ringTy[1, i] + 0.014f);
                ringPts[2, i].Y = MathF.Max(ringPts[2, i].Y, MathF.Max(yEdges[i], ringTy[2, i]) + 0.036f);
                ringPts[3, i].Y = MathF.Max(ringPts[3, i].Y, ringTy[3, i] + 0.010f);
            }
            for (int pass = 0; pass < 2; pass++)
            {
                for (int r = 0; r < Rings; r++)
                {
                    var ys = new float[n];
                    for (int i = 0; i < n; i++)
                        ys[i] = (ringPts[r, (i - 1 + n) % n].Y + ringPts[r, i].Y * 2f + ringPts[r, (i + 1) % n].Y) * 0.25f;
                    for (int i = 0; i < n; i++)
                        ringPts[r, i].Y = ys[i];
                }
            }
            for (int i = 0; i < n; i++)
                ringPts[2, i].Y = MathF.Max(ringPts[2, i].Y, MathF.Max(yEdges[i], ringTy[2, i]) + 0.028f);

            int totalV = n * Rings;
            var verts = new Vector3[totalV];
            var norms = new Vector3[totalV];
            var cols = new Color[totalV];
            for (int i = 0; i < n; i++)
            {
                int bIdx = i * Rings;
                for (int r = 0; r < Rings; r++)
                {
                    verts[bIdx + r] = ringPts[r, i];
                    norms[bIdx + r] = Vector3.Zero;
                    cols[bIdx + r] = ringCols[r];
                }
            }

            var indices = new int[n * (Rings - 1) * 6];
            int wi = 0;
            for (int i = 0; i < n; i++)
            {
                int ni = (i + 1) % n;
                int a0 = i * Rings;
                int b0 = ni * Rings;
                for (int r = 0; r < Rings - 1; r++)
                {
                    int a = a0 + r;
                    int b = b0 + r;
                    int c = a0 + r + 1;
                    int d = b0 + r + 1;
                    indices[wi + 0] = a; indices[wi + 1] = c; indices[wi + 2] = b;
                    indices[wi + 3] = b; indices[wi + 4] = c; indices[wi + 5] = d;
                    wi += 6;
                    Vector3 n1 = (verts[c] - verts[a]).Cross(verts[b] - verts[a]);
                    Vector3 n2 = (verts[c] - verts[b]).Cross(verts[d] - verts[b]);
                    norms[a] += n1; norms[c] += n1; norms[b] += n1;
                    norms[b] += n2; norms[c] += n2; norms[d] += n2;
                }
            }
            for (int k = 0; k < totalV; k++)
                norms[k] = norms[k].LengthSquared() > 1e-10f ? norms[k].Normalized() : Vector3.Up;

            var arr = new Godot.Collections.Array();
            arr.Resize((int)Mesh.ArrayType.Max);
            arr[(int)Mesh.ArrayType.Vertex] = verts;
            arr[(int)Mesh.ArrayType.Normal] = norms;
            arr[(int)Mesh.ArrayType.Color] = cols;
            arr[(int)Mesh.ArrayType.Index] = indices;
            var finalMesh = new ArrayMesh();
            finalMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arr);
            if (lipMat != null)
                finalMesh.SurfaceSetMaterial(0, lipMat);

            var mi = new MeshInstance3D
            {
                Name = $"BunkerLip_{built++}",
                Mesh = finalMesh,
                CastShadow = GeometryInstance3D.ShadowCastingSetting.On,
                VisibilityRangeEnd = 420.0f,
                VisibilityRangeEndMargin = 30.0f,
                VisibilityRangeFadeMode = GeometryInstance3D.VisibilityRangeFadeModeEnum.Self
            };
            container.AddChild(mi);
            mi.Owner = ownerRoot;
        }

        container.SetMeta("lip_strip_count", built);
        return container;
    }

    public static float ComputePolygonArea(Vector2[]? poly)
    {
        if (poly == null || poly.Length < 3) return 0f;
        return MathF.Abs(SignedArea(poly));
    }

    public static float SignedArea(Vector2[] poly)
    {
        double sum = 0.0;
        for (int i = 0; i < poly.Length; i++)
        {
            var a = poly[i];
            var b = poly[(i + 1) % poly.Length];
            sum += (double)a.X * b.Y - (double)b.X * a.Y;
        }
        return (float)(sum * 0.5);
    }

    /// <summary>
    /// Subdivides long polygon edges without shrinking corners inward, keeping bunker lip strips
    /// locked 1:1 to the exact SDF sand cutout boundary.
    /// </summary>
    private static Vector2[] SmoothClosedPolygon(Vector2[] poly, int iterations)
    {
        var cur = poly;
        for (int it = 0; it < iterations; it++)
        {
            if (cur.Length < 3 || cur.Length > 256) break;
            var next = new List<Vector2>(cur.Length * 2);
            for (int i = 0; i < cur.Length; i++)
            {
                Vector2 a = cur[i];
                Vector2 b = cur[(i + 1) % cur.Length];
                next.Add(a * 0.75f + b * 0.25f);
                next.Add(a * 0.25f + b * 0.75f);
            }
            cur = next.ToArray();
        }
        return cur;
    }

    private static Vector2[] SubdividePerimeterExact(Vector2[] poly, float maxEdgeMeters)
    {
        var outPts = new List<Vector2>(poly.Length * 2);
        for (int i = 0; i < poly.Length; i++)
        {
            Vector2 a = poly[i];
            Vector2 b = poly[(i + 1) % poly.Length];
            float len = a.DistanceTo(b);
            if (len < 0.06f) continue;
            int steps = Math.Clamp((int)MathF.Ceiling(len / maxEdgeMeters), 1, 12);
            for (int s = 0; s < steps; s++)
            {
                outPts.Add(a.Lerp(b, s / (float)steps));
            }
        }
        return outPts.ToArray();
    }

    private static Vector2[] ResampleClosedPolygonUniform(Vector2[] poly, float stepMeters, int minPts, int maxPts)
    {
        int n = poly.Length;
        if (n < 3) return poly;
        var cum = new float[n + 1];
        for (int i = 0; i < n; i++)
            cum[i + 1] = cum[i] + poly[i].DistanceTo(poly[(i + 1) % n]);
        float total = cum[n];
        if (total < 0.5f) return poly;
        int count = Math.Clamp((int)MathF.Round(total / MathF.Max(stepMeters, 0.15f)), minPts, maxPts);
        var outPts = new Vector2[count];
        int seg = 0;
        for (int i = 0; i < count; i++)
        {
            float target = (i / (float)count) * total;
            while (seg < n - 1 && cum[seg + 1] < target) seg++;
            float segLen = MathF.Max(cum[seg + 1] - cum[seg], 1e-6f);
            float t = Math.Clamp((target - cum[seg]) / segLen, 0f, 1f);
            outPts[i] = poly[seg].Lerp(poly[(seg + 1) % n], t);
        }
        return outPts;
    }

    private static Vector2[] TaubinSmoothClosedPolygon(Vector2[] poly, int iterations, float lam, float mu)
    {
        int n = poly.Length;
        if (n < 4) return poly;
        var cur = (Vector2[])poly.Clone();
        var tmp = new Vector2[n];
        for (int it = 0; it < iterations; it++)
        {
            for (int ph = 0; ph < 2; ph++)
            {
                float k = ph == 0 ? lam : mu;
                for (int i = 0; i < n; i++)
                {
                    Vector2 avg = (cur[(i - 1 + n) % n] + cur[(i + 1) % n]) * 0.5f;
                    tmp[i] = cur[i] + (avg - cur[i]) * k;
                }
                (cur, tmp) = (tmp, cur);
            }
        }
        return cur;
    }

    private static float Quintic01(float t)
    {
        t = Math.Clamp(t, 0.0f, 1.0f);
        return t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f);
    }
}

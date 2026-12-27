using System;
using System.Collections.Generic;
using Godot;

/// <summary>
/// Fast native C# ground-conforming helper for existing saved course scenes.
/// Seats roads (and cart paths / bunker lips on adaptive quadtree courses) flush
/// onto exact rendered UnifiedTerrain triangles in tens of milliseconds even on
/// large 2.4km+ courses with 750k+ terrain triangles and 1M+ road vertices.
/// </summary>
public partial class CourseGroundingHelper : Node
{
    private const float CrownLift = 0.056f;
    private const float EdgeLift = 0.032f;
    private const float GutterLift = 0.024f;
    private const float CurbLift = 0.160f;
    private const float SkirtDrop = -0.060f;

    private interface IHeightLookup
    {
        float Sample(float wx, float wz, float fallback);
    }

    private sealed class RegularGridLookup : IHeightLookup
    {
        private readonly float _minX;
        private readonly float _minZ;
        private readonly float _spanX;
        private readonly float _spanZ;
        private readonly int _cols;
        private readonly int _rows;
        private readonly bool _diagUrDl;
        private readonly float[] _heights;

        public RegularGridLookup(Vector3[] verts, int[]? indices, int cols, int rows, Transform3D xform)
        {
            _cols = cols;
            _rows = rows;
            _heights = new float[cols * rows];
            float minX = float.MaxValue, maxX = float.MinValue;
            float minZ = float.MaxValue, maxZ = float.MinValue;
            for (int i = 0; i < verts.Length; i++)
            {
                Vector3 w = xform * verts[i];
                _heights[i] = w.Y;
                if (w.X < minX) minX = w.X;
                if (w.X > maxX) maxX = w.X;
                if (w.Z < minZ) minZ = w.Z;
                if (w.Z > maxZ) maxZ = w.Z;
            }
            _minX = minX;
            _minZ = minZ;
            _spanX = MathF.Max(1e-4f, maxX - minX);
            _spanZ = MathF.Max(1e-4f, maxZ - minZ);
            _diagUrDl = true;
            if (indices != null && indices.Length >= 3)
            {
                int i0 = indices[0], i1 = indices[1], i2 = indices[2];
                bool has0 = i0 == 0 || i1 == 0 || i2 == 0;
                bool hasDiag = i0 == cols + 1 || i1 == cols + 1 || i2 == cols + 1;
                if (has0 && hasDiag) _diagUrDl = false;
            }
        }

        public float Sample(float wx, float wz, float fallback)
        {
            if (_cols < 2 || _rows < 2) return fallback;
            float u = Math.Clamp((wx - _minX) / _spanX, 0f, 1f) * (_cols - 1);
            float v = Math.Clamp((wz - _minZ) / _spanZ, 0f, 1f) * (_rows - 1);
            int c0 = Math.Min((int)MathF.Floor(u), _cols - 2);
            int r0 = Math.Min((int)MathF.Floor(v), _rows - 2);
            float tc = u - c0;
            float tr = v - r0;
            int row0 = r0 * _cols + c0;
            int row1 = row0 + _cols;
            float h00 = _heights[row0];
            float h10 = _heights[row0 + 1];
            float h01 = _heights[row1];
            float h11 = _heights[row1 + 1];
            if (_diagUrDl)
            {
                if (tc + tr <= 1.0f) return h00 + tc * (h10 - h00) + tr * (h01 - h00);
                return h11 + (1.0f - tc) * (h01 - h11) + (1.0f - tr) * (h10 - h11);
            }
            if (tc >= tr) return h00 + tc * (h10 - h00) + tr * (h11 - h10);
            return h00 + tr * (h01 - h00) + tc * (h11 - h01);
        }
    }

    private sealed class TriMeshLookup : IHeightLookup
    {
        private readonly AdaptiveTerrainMeshBuilder.TerrainTriangleSampler _sampler;
        private readonly float[]? _fallbackGrid;
        private readonly int _fbCols;
        private readonly int _fbRows;
        private readonly float _fbMinX, _fbMinZ, _fbSpanX, _fbSpanZ;

        public TriMeshLookup(AdaptiveTerrainMeshBuilder.TerrainTriangleSampler sampler, Godot.Collections.Dictionary? oldHgInfo)
        {
            _sampler = sampler;
            if (oldHgInfo != null && oldHgInfo.ContainsKey("is_regular_grid") && oldHgInfo["is_regular_grid"].AsBool())
            {
                _fbCols = oldHgInfo["cols"].AsInt32();
                _fbRows = oldHgInfo["rows"].AsInt32();
                _fbMinX = oldHgInfo["grid_min_x"].AsSingle();
                _fbMinZ = oldHgInfo["grid_min_z"].AsSingle();
                _fbSpanX = MathF.Max(1e-4f, oldHgInfo["grid_max_x"].AsSingle() - _fbMinX);
                _fbSpanZ = MathF.Max(1e-4f, oldHgInfo["grid_max_z"].AsSingle() - _fbMinZ);
                _fallbackGrid = oldHgInfo["height_array"].AsFloat32Array();
            }
        }

        public float Sample(float wx, float wz, float fallback)
        {
            if (_sampler.TrySampleHeight(wx, wz, out float y)) return y;
            if (_fallbackGrid != null && _fbCols >= 2 && _fbRows >= 2)
            {
                return SampleOldHeightGrid(wx, wz, fallback);
            }
            return fallback;
        }

        public float SampleOldHeightGrid(float wx, float wz, float fallback)
        {
            if (_fallbackGrid == null || _fbCols < 2 || _fbRows < 2 || _fallbackGrid.Length != _fbCols * _fbRows)
                return fallback;
            float u = Math.Clamp((wx - _fbMinX) / _fbSpanX, 0f, 1f) * (_fbCols - 1);
            float v = Math.Clamp((wz - _fbMinZ) / _fbSpanZ, 0f, 1f) * (_fbRows - 1);
            int c0 = Math.Min((int)MathF.Floor(u), _fbCols - 2);
            int r0 = Math.Min((int)MathF.Floor(v), _fbRows - 2);
            float tc = u - c0;
            float tr = v - r0;
            int row0 = r0 * _fbCols + c0;
            int row1 = row0 + _fbCols;
            float h00 = _fallbackGrid[row0];
            float h10 = _fallbackGrid[row0 + 1];
            float h01 = _fallbackGrid[row1];
            float h11 = _fallbackGrid[row1 + 1];
            if (tc + tr <= 1.0f) return h00 + tc * (h10 - h00) + tr * (h01 - h00);
            return h11 + (1.0f - tc) * (h01 - h11) + (1.0f - tr) * (h10 - h11);
        }
    }

    public Godot.Collections.Dictionary ConformCourseMeshesInstance(
        MeshInstance3D terrain,
        bool isAdaptive,
        Godot.Collections.Array roadMeshes,
        Godot.Collections.Array cartMeshes,
        Godot.Collections.Dictionary cartStaticBySuffix,
        Godot.Collections.Array lipMeshes,
        Godot.Collections.Dictionary oldHgInfo)
    {
        return ConformCourseMeshes(terrain, isAdaptive, roadMeshes, cartMeshes, cartStaticBySuffix, lipMeshes, oldHgInfo);
    }

    public static Godot.Collections.Dictionary ConformCourseMeshes(
        MeshInstance3D terrain,
        bool isAdaptive,
        Godot.Collections.Array roadMeshes,
        Godot.Collections.Array cartMeshes,
        Godot.Collections.Dictionary cartStaticBySuffix,
        Godot.Collections.Array lipMeshes,
        Godot.Collections.Dictionary oldHgInfo)
    {
        var stats = new Godot.Collections.Dictionary
        {
            ["roads"] = 0,
            ["cart_paths"] = 0,
            ["bunker_lips"] = 0,
            ["skipped"] = false
        };

        if (terrain == null || terrain.Mesh == null || terrain.Mesh.GetSurfaceCount() == 0)
        {
            stats["skipped"] = true;
            return stats;
        }

        var tArrays = terrain.Mesh.SurfaceGetArrays(0);
        if (tArrays.Count <= (int)Mesh.ArrayType.Vertex)
        {
            stats["skipped"] = true;
            return stats;
        }
        var tVerts = tArrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
        if (tVerts == null || tVerts.Length < 3)
        {
            stats["skipped"] = true;
            return stats;
        }
        int[]? tIdx = tArrays.Count > (int)Mesh.ArrayType.Index && tArrays[(int)Mesh.ArrayType.Index].VariantType != Variant.Type.Nil
            ? tArrays[(int)Mesh.ArrayType.Index].AsInt32Array()
            : null;
        Transform3D tXf = terrain.IsInsideTree() ? terrain.GlobalTransform : terrain.Transform;

        IHeightLookup lookup;
        TriMeshLookup? triLookup = null;
        if (!isAdaptive && TryDetectRegularGrid(tVerts, out int cols, out int rows))
        {
            lookup = new RegularGridLookup(tVerts, tIdx, cols, rows, tXf);
        }
        else
        {
            var worldVerts = new Vector3[tVerts.Length];
            float minX = float.MaxValue, maxX = float.MinValue;
            float minZ = float.MaxValue, maxZ = float.MinValue;
            bool isIdentity = tXf == Transform3D.Identity;
            for (int i = 0; i < tVerts.Length; i++)
            {
                Vector3 w = isIdentity ? tVerts[i] : (tXf * tVerts[i]);
                worldVerts[i] = w;
                if (w.X < minX) minX = w.X;
                if (w.X > maxX) maxX = w.X;
                if (w.Z < minZ) minZ = w.Z;
                if (w.Z > maxZ) maxZ = w.Z;
            }
            int[] idxArr;
            if (tIdx != null && tIdx.Length >= 3)
            {
                idxArr = tIdx;
            }
            else
            {
                idxArr = new int[worldVerts.Length];
                for (int i = 0; i < worldVerts.Length; i++) idxArr[i] = i;
            }
            var sampler = new AdaptiveTerrainMeshBuilder.TerrainTriangleSampler(minX, maxX, minZ, maxZ, worldVerts, idxArr, 16.0f);
            triLookup = new TriMeshLookup(sampler, oldHgInfo);
            lookup = triLookup;
        }

        int roadsDone = 0;
        for (int ri = 0; ri < roadMeshes.Count; ri++)
        {
            if (roadMeshes[ri].AsGodotObject() is MeshInstance3D rm)
                roadsDone += ConformRoadMesh(rm, lookup);
        }

        int cartsDone = 0;
        for (int ci = 0; ci < cartMeshes.Count; ci++)
        {
            if (cartMeshes[ci].AsGodotObject() is MeshInstance3D cm)
            {
                string cnl = cm.Name.ToString().ToLowerInvariant();
                string sfx = cnl.StartsWith("cartpath_") ? cnl.Substring(9) : "";
                StaticBody3D? sb = cartStaticBySuffix.ContainsKey(sfx) ? cartStaticBySuffix[sfx].AsGodotObject() as StaticBody3D : null;
                cartsDone += ConformCartPathMesh(cm, sb, lookup);
            }
        }

        int lipsDone = 0;
        for (int li = 0; li < lipMeshes.Count; li++)
        {
            if (lipMeshes[li].AsGodotObject() is MeshInstance3D lm)
                lipsDone += ConformBunkerLipMesh(lm, lookup, triLookup);
        }

        stats["roads"] = roadsDone;
        stats["cart_paths"] = cartsDone;
        stats["bunker_lips"] = lipsDone;
        return stats;
    }

    private static bool TryDetectRegularGrid(Vector3[] verts, out int cols, out int rows)
    {
        cols = 0;
        rows = 0;
        int n = verts.Length;
        float z0 = verts[0].Z;
        for (int i = 1; i < n; i++)
        {
            if (MathF.Abs(verts[i].Z - z0) > 0.001f)
            {
                cols = i;
                break;
            }
        }
        if (cols < 2 || (n % cols) != 0) return false;
        rows = n / cols;
        return rows >= 2;
    }

    private static float GetRoadHalfWidth(MeshInstance3D mi)
    {
        static float? ReadHW(Material? m)
        {
            if (m is ShaderMaterial sm)
            {
                Variant v = sm.GetShaderParameter("road_half_width");
                if (v.VariantType != Variant.Type.Nil)
                    return MathF.Max(v.AsSingle(), 1.0f);
            }
            return null;
        }
        float? hw = ReadHW(mi.MaterialOverride);
        if (hw.HasValue) return hw.Value;
        if (mi.HasMeta("orig_ultra_mat_override"))
        {
            hw = ReadHW(mi.GetMeta("orig_ultra_mat_override").AsGodotObject() as Material);
            if (hw.HasValue) return hw.Value;
        }
        if (mi.Mesh != null && mi.Mesh.GetSurfaceCount() > 0)
        {
            hw = ReadHW(mi.Mesh.SurfaceGetMaterial(0));
            if (hw.HasValue) return hw.Value;
        }
        return 3.5f;
    }

    private static long PackVertexKey(float x, float z, float u, int kind)
    {
        // High-collision-free 64-bit hash for matching identical unindexed corner vertices
        unchecked
        {
            int ix = (int)MathF.Round(x * 100f);
            int iz = (int)MathF.Round(z * 100f);
            int iu = (int)MathF.Round(u * 100f);
            long h = 1469598103934665603L;
            h = (h ^ ix) * 1099511628211L;
            h = (h ^ iz) * 1099511628211L;
            h = (h ^ iu) * 1099511628211L;
            h = (h ^ kind) * 1099511628211L;
            return h;
        }
    }

    private static long PackRowKey(float uvY, float uvX)
    {
        int ry = (int)MathF.Round(uvY * 200f);
        int side = uvX < 0f ? 0 : 1;
        return ((long)ry << 1) | (uint)side;
    }

    private static int ConformRoadMesh(MeshInstance3D mi, IHeightLookup lookup)
    {
        if (mi.Mesh == null || mi.Mesh.GetSurfaceCount() == 0) return 0;
        var arrays = mi.Mesh.SurfaceGetArrays(0);
        if (arrays.Count <= (int)Mesh.ArrayType.TexUV) return 0;
        var vertsLocal = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
        var uvs = arrays[(int)Mesh.ArrayType.TexUV].AsVector2Array();
        if (vertsLocal == null || uvs == null || vertsLocal.Length < 3 || uvs.Length != vertsLocal.Length) return 0;

        Color[]? cols = arrays.Count > (int)Mesh.ArrayType.Color && arrays[(int)Mesh.ArrayType.Color].VariantType != Variant.Type.Nil
            ? arrays[(int)Mesh.ArrayType.Color].AsColorArray()
            : null;
        bool hasCols = cols != null && cols.Length == vertsLocal.Length;

        int[]? idxArr = arrays.Count > (int)Mesh.ArrayType.Index && arrays[(int)Mesh.ArrayType.Index].VariantType != Variant.Type.Nil
            ? arrays[(int)Mesh.ArrayType.Index].AsInt32Array()
            : null;
        bool hasIdx = idxArr != null && idxArr.Length >= 3;

        float halfW = GetRoadHalfWidth(mi);
        float edgeInset = MathF.Min(0.35f, halfW * 0.25f);
        float edgeLat = MathF.Max(0.1f, halfW - edgeInset);

        Transform3D xf = mi.IsInsideTree() ? mi.GlobalTransform : mi.Transform;
        Transform3D invXf = xf.AffineInverse();
        bool isId = xf == Transform3D.Identity;
        int n = vertsLocal.Length;

        var worldVerts = new Vector3[n];
        var vKind = new byte[n]; // 0=asphalt, 1=curb, 2=skirt
        var vKeys = new long[n];
        var vRowKeys = new long[n];

        for (int i = 0; i < n; i++)
        {
            Vector3 wv = isId ? vertsLocal[i] : (xf * vertsLocal[i]);
            Vector2 uv = uvs[i];
            float absLat = MathF.Abs(uv.X);
            float ty = lookup.Sample(wv.X, wv.Z, wv.Y);
            byte kind;
            float newY;

            if (absLat <= halfW + 0.01f)
            {
                kind = 0;
                float lift = absLat <= edgeLat
                    ? Mathf.Lerp(CrownLift, EdgeLift, absLat / edgeLat)
                    : Mathf.Lerp(EdgeLift, GutterLift, Math.Clamp((absLat - edgeLat) / MathF.Max(0.01f, halfW - edgeLat), 0f, 1f));
                newY = ty + lift;
            }
            else if (absLat <= halfW + 0.22f)
            {
                if (hasCols && cols![i].G > cols[i].R + 0.015f && cols[i].R < 0.25f)
                {
                    kind = 2;
                    newY = ty + SkirtDrop;
                }
                else
                {
                    kind = 1;
                    float jb = hasCols ? Math.Clamp((0.78f - cols![i].R) / (0.78f - 0.18f), 0f, 1f) : 0f;
                    newY = ty + Mathf.Lerp(CurbLift, EdgeLift, jb);
                }
            }
            else
            {
                kind = 2;
                newY = ty + SkirtDrop;
            }

            worldVerts[i] = new Vector3(wv.X, newY, wv.Z);
            vKind[i] = kind;
            vKeys[i] = PackVertexKey(wv.X, wv.Z, uv.X, kind);
            vRowKeys[i] = PackRowKey(uv.Y, uv.X);
        }

        // 2-pass exact convex-crease edge & centroid clearance lift on asphalt triangles
        int triCount = hasIdx ? idxArr!.Length / 3 : n / 3;
        var liftsByKey = new Dictionary<long, float>(n / 4);
        var gutterRowLifts = new Dictionary<long, float>(n / 8);

        for (int pass = 0; pass < 2; pass++)
        {
            liftsByKey.Clear();
            gutterRowLifts.Clear();
            for (int t = 0; t < triCount; t++)
            {
                int i0 = hasIdx ? idxArr![t * 3] : t * 3;
                int i1 = hasIdx ? idxArr![t * 3 + 1] : t * 3 + 1;
                int i2 = hasIdx ? idxArr![t * 3 + 2] : t * 3 + 2;
                if (vKind[i0] != 0 || vKind[i1] != 0 || vKind[i2] != 0) continue;

                Vector3 p0 = worldVerts[i0];
                Vector3 p1 = worldVerts[i1];
                Vector3 p2 = worldVerts[i2];

                void CheckEdge(int ia, int ib, Vector3 pa, Vector3 pb)
                {
                    for (int s = 1; s <= 3; s++)
                    {
                        float f = s * 0.25f;
                        float mx = pa.X + (pb.X - pa.X) * f;
                        float mz = pa.Z + (pb.Z - pa.Z) * f;
                        float my = pa.Y + (pb.Y - pa.Y) * f;
                        float def = (lookup.Sample(mx, mz, my) + 0.024f) - my;
                        if (def > 0f)
                        {
                            long ka = vKeys[ia], kb = vKeys[ib];
                            if (!liftsByKey.TryGetValue(ka, out float ca) || def > ca) liftsByKey[ka] = def;
                            if (!liftsByKey.TryGetValue(kb, out float cb) || def > cb) liftsByKey[kb] = def;
                        }
                    }
                }

                CheckEdge(i0, i1, p0, p1);
                CheckEdge(i1, i2, p1, p2);
                CheckEdge(i2, i0, p2, p0);

                float cx = (p0.X + p1.X + p2.X) * (1f / 3f);
                float cy = (p0.Y + p1.Y + p2.Y) * (1f / 3f);
                float cz = (p0.Z + p1.Z + p2.Z) * (1f / 3f);
                float cDef = (lookup.Sample(cx, cz, cy) + 0.024f) - cy;
                if (cDef > 0f)
                {
                    long k0 = vKeys[i0], k1 = vKeys[i1], k2 = vKeys[i2];
                    if (!liftsByKey.TryGetValue(k0, out float a0) || cDef > a0) liftsByKey[k0] = cDef;
                    if (!liftsByKey.TryGetValue(k1, out float a1) || cDef > a1) liftsByKey[k1] = cDef;
                    if (!liftsByKey.TryGetValue(k2, out float a2) || cDef > a2) liftsByKey[k2] = cDef;
                }
            }

            if (liftsByKey.Count == 0) break;

            for (int i = 0; i < n; i++)
            {
                if (vKind[i] == 0 && liftsByKey.TryGetValue(vKeys[i], out float lift) && lift > 0f)
                {
                    worldVerts[i].Y += lift;
                    if (MathF.Abs(uvs[i].X) >= halfW - 0.05f)
                    {
                        long rk = vRowKeys[i];
                        if (!gutterRowLifts.TryGetValue(rk, out float gl) || lift > gl)
                            gutterRowLifts[rk] = lift;
                    }
                }
            }
            if (gutterRowLifts.Count > 0)
            {
                for (int i = 0; i < n; i++)
                {
                    if (vKind[i] == 1 && gutterRowLifts.TryGetValue(vRowKeys[i], out float gl))
                        worldVerts[i].Y += gl;
                }
            }
        }

        var newLocal = new Vector3[n];
        for (int i = 0; i < n; i++)
            newLocal[i] = isId ? worldVerts[i] : (invXf * worldVerts[i]);
        arrays[(int)Mesh.ArrayType.Vertex] = newLocal;

        Material? oldMat = mi.Mesh.SurfaceGetMaterial(0);
        var newMesh = new ArrayMesh();
        newMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        if (oldMat != null)
            newMesh.SurfaceSetMaterial(0, oldMat);
        mi.Mesh = newMesh;

        if (mi.GetParent() is StaticBody3D parent &&
            (parent.Name.ToString().ToLowerInvariant().StartsWith("road_static_") || parent.HasMeta("is_road") && parent.GetMeta("is_road").AsBool()))
        {
            var colFaces = new List<Vector3>(triCount * 3);
            for (int t = 0; t < triCount; t++)
            {
                int i0 = hasIdx ? idxArr![t * 3] : t * 3;
                int i1 = hasIdx ? idxArr![t * 3 + 1] : t * 3 + 1;
                int i2 = hasIdx ? idxArr![t * 3 + 2] : t * 3 + 2;
                if (vKind[i0] == 2 || vKind[i1] == 2 || vKind[i2] == 2) continue;
                colFaces.Add(newLocal[i0]);
                colFaces.Add(newLocal[i1]);
                colFaces.Add(newLocal[i2]);
            }
            if (colFaces.Count >= 3)
            {
                foreach (var child in parent.GetChildren())
                {
                    if (child is CollisionShape3D cs)
                    {
                        cs.Shape = new ConcavePolygonShape3D { BackfaceCollision = true, Data = colFaces.ToArray() };
                        break;
                    }
                }
            }
        }
        return 1;
    }

    private static int ConformCartPathMesh(MeshInstance3D mi, StaticBody3D? staticBody, IHeightLookup lookup)
    {
        if (mi.Mesh == null || mi.Mesh.GetSurfaceCount() == 0) return 0;
        var arrays = mi.Mesh.SurfaceGetArrays(0);
        if (arrays.Count <= (int)Mesh.ArrayType.TexUV) return 0;
        var vertsLocal = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
        var uvs = arrays[(int)Mesh.ArrayType.TexUV].AsVector2Array();
        if (vertsLocal == null || uvs == null || vertsLocal.Length < 3 || uvs.Length != vertsLocal.Length) return 0;

        int[]? idxArr = arrays.Count > (int)Mesh.ArrayType.Index && arrays[(int)Mesh.ArrayType.Index].VariantType != Variant.Type.Nil
            ? arrays[(int)Mesh.ArrayType.Index].AsInt32Array()
            : null;
        bool hasIdx = idxArr != null && idxArr.Length >= 3;

        Transform3D xf = mi.IsInsideTree() ? mi.GlobalTransform : mi.Transform;
        Transform3D invXf = xf.AffineInverse();
        bool isId = xf == Transform3D.Identity;
        int n = vertsLocal.Length;

        var worldVerts = new Vector3[n];
        for (int i = 0; i < n; i++)
        {
            Vector3 wv = isId ? vertsLocal[i] : (xf * vertsLocal[i]);
            float ty = lookup.Sample(wv.X, wv.Z, wv.Y);
            float edgeD = MathF.Abs(uvs[i].X - 0.5f) * 2.0f;
            float lift = Mathf.Lerp(0.034f, 0.022f, Math.Clamp(edgeD, 0f, 1f));
            worldVerts[i] = new Vector3(wv.X, ty + lift, wv.Z);
        }

        int triCount = hasIdx ? idxArr!.Length / 3 : n / 3;
        var lifts = new float[n];
        for (int pass = 0; pass < 2; pass++)
        {
            Array.Clear(lifts, 0, n);
            bool anyLift = false;
            for (int t = 0; t < triCount; t++)
            {
                int i0 = hasIdx ? idxArr![t * 3] : t * 3;
                int i1 = hasIdx ? idxArr![t * 3 + 1] : t * 3 + 1;
                int i2 = hasIdx ? idxArr![t * 3 + 2] : t * 3 + 2;
                Vector3 p0 = worldVerts[i0], p1 = worldVerts[i1], p2 = worldVerts[i2];

                void CheckEdge(int ia, int ib, Vector3 pa, Vector3 pb)
                {
                    for (int s = 1; s <= 3; s++)
                    {
                        float f = s * 0.25f;
                        float mx = pa.X + (pb.X - pa.X) * f;
                        float mz = pa.Z + (pb.Z - pa.Z) * f;
                        float my = pa.Y + (pb.Y - pa.Y) * f;
                        float def = (lookup.Sample(mx, mz, my) + 0.020f) - my;
                        if (def > 0f)
                        {
                            if (def > lifts[ia]) lifts[ia] = def;
                            if (def > lifts[ib]) lifts[ib] = def;
                            anyLift = true;
                        }
                    }
                }
                CheckEdge(i0, i1, p0, p1);
                CheckEdge(i1, i2, p1, p2);
                CheckEdge(i2, i0, p2, p0);

                float cx = (p0.X + p1.X + p2.X) * (1f / 3f);
                float cy = (p0.Y + p1.Y + p2.Y) * (1f / 3f);
                float cz = (p0.Z + p1.Z + p2.Z) * (1f / 3f);
                float cDef = (lookup.Sample(cx, cz, cy) + 0.020f) - cy;
                if (cDef > 0f)
                {
                    if (cDef > lifts[i0]) lifts[i0] = cDef;
                    if (cDef > lifts[i1]) lifts[i1] = cDef;
                    if (cDef > lifts[i2]) lifts[i2] = cDef;
                    anyLift = true;
                }
            }
            if (!anyLift) break;
            for (int i = 0; i < n; i++)
                if (lifts[i] > 0f) worldVerts[i].Y += lifts[i];
        }

        var newLocal = new Vector3[n];
        for (int i = 0; i < n; i++)
            newLocal[i] = isId ? worldVerts[i] : (invXf * worldVerts[i]);
        arrays[(int)Mesh.ArrayType.Vertex] = newLocal;

        Material? oldMat = mi.Mesh.SurfaceGetMaterial(0);
        var newMesh = new ArrayMesh();
        newMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        if (oldMat != null)
            newMesh.SurfaceSetMaterial(0, oldMat);
        mi.Mesh = newMesh;

        if (staticBody != null)
        {
            var colFaces = newMesh.GetFaces();
            for (int fi = 0; fi < colFaces.Length; fi++)
                colFaces[fi] = new Vector3(colFaces[fi].X, colFaces[fi].Y - 0.010f, colFaces[fi].Z);
            foreach (var child in staticBody.GetChildren())
            {
                if (child is CollisionShape3D cs)
                {
                    cs.Shape = new ConcavePolygonShape3D { BackfaceCollision = true, Data = colFaces };
                    break;
                }
            }
        }
        return 1;
    }

    private static int ConformBunkerLipMesh(MeshInstance3D mi, IHeightLookup lookup, TriMeshLookup? triLookup)
    {
        if (mi.Mesh == null || mi.Mesh.GetSurfaceCount() == 0) return 0;
        var arrays = mi.Mesh.SurfaceGetArrays(0);
        if (arrays.Count <= (int)Mesh.ArrayType.Vertex) return 0;
        var vertsLocal = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
        if (vertsLocal == null || vertsLocal.Length == 0) return 0;
        Color[]? cols = arrays.Count > (int)Mesh.ArrayType.Color && arrays[(int)Mesh.ArrayType.Color].VariantType != Variant.Type.Nil
            ? arrays[(int)Mesh.ArrayType.Color].AsColorArray()
            : null;
        bool hasCols = cols != null && cols.Length == vertsLocal.Length;

        Transform3D xf = mi.IsInsideTree() ? mi.GlobalTransform : mi.Transform;
        Transform3D invXf = xf.AffineInverse();
        bool isId = xf == Transform3D.Identity;
        var newLocal = new Vector3[vertsLocal.Length];
        var worldVerts = new Vector3[vertsLocal.Length];

        for (int i = 0; i < vertsLocal.Length; i++)
        {
            Vector3 wv = isId ? vertsLocal[i] : (xf * vertsLocal[i]);
            float ty = lookup.Sample(wv.X, wv.Z, wv.Y);
            float newY;
            if (hasCols && cols![i].R > 0.99f && cols[i].G < 0.01f)
            {
                newY = ty - 0.015f;
            }
            else if (triLookup != null)
            {
                float oldTy = triLookup.SampleOldHeightGrid(wv.X, wv.Z, ty);
                float authoredOff = Math.Clamp(wv.Y - oldTy, -0.35f, 0.35f);
                newY = ty + authoredOff;
            }
            else
            {
                newY = ty + 0.02f;
            }
            if (hasCols && cols![i].R > 0.80f && cols[i].R < 0.99f)
                newY = MathF.Max(newY, ty + 0.018f);
            worldVerts[i] = new Vector3(wv.X, newY, wv.Z);
            newLocal[i] = isId ? worldVerts[i] : (invXf * worldVerts[i]);
        }

        // Recompute smooth area-weighted vertex normals across conformed 4-ring or 6-ring strip
        if (arrays.Count > (int)Mesh.ArrayType.Index && arrays[(int)Mesh.ArrayType.Index].VariantType != Variant.Type.Nil)
        {
            var idx = arrays[(int)Mesh.ArrayType.Index].AsInt32Array();
            if (idx != null && idx.Length >= 3)
            {
                var norms = new Vector3[vertsLocal.Length];
                for (int t = 0; t + 2 < idx.Length; t += 3)
                {
                    int i0 = idx[t], i1 = idx[t + 1], i2 = idx[t + 2];
                    if ((uint)i0 >= (uint)newLocal.Length || (uint)i1 >= (uint)newLocal.Length || (uint)i2 >= (uint)newLocal.Length)
                        continue;
                    Vector3 fn = (newLocal[i1] - newLocal[i0]).Cross(newLocal[i2] - newLocal[i0]);
                    if (fn.Y < 0f && hasCols && (cols![i0].R > 0.5f || cols[i1].R > 0.5f || cols[i2].R > 0.5f))
                        fn = -fn;
                    norms[i0] += fn; norms[i1] += fn; norms[i2] += fn;
                }
                for (int i = 0; i < norms.Length; i++)
                    norms[i] = norms[i].LengthSquared() > 1e-10f ? norms[i].Normalized() : Vector3.Up;
                arrays[(int)Mesh.ArrayType.Normal] = norms;
            }
        }

        arrays[(int)Mesh.ArrayType.Vertex] = newLocal;
        Material? oldMat = mi.Mesh.SurfaceGetMaterial(0);
        var newMesh = new ArrayMesh();
        newMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        if (oldMat != null)
            newMesh.SurfaceSetMaterial(0, oldMat);
        mi.Mesh = newMesh;
        return 1;
    }
}

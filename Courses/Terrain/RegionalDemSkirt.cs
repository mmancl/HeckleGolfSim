using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Godot;

/// <summary>
/// Phase 1 Change 1.2: Real 20-30 km Regional Background DEM Skirt.
/// Fetches, caches (HGC2), validates, and builds a continuous stitched annular terrain mesh
/// surrounding the playable course boundary out to ±22 km, replacing synthetic horizon rings
/// and participating 100% in unified atmospheric aerial perspective.
/// </summary>
public static class RegionalDemSkirt
{
    private const string LogPrefix = "[RegionalDemSkirt]";
    public const float DefaultRadiusMeters = 22000.0f;
    public const int DefaultGridSize = 384;
    public const int RadialRings = 28;
    public const int AngularSegmentsPerSide = 40; // 160 total perimeter segments around course

    public sealed class ContinuityReport
    {
        public bool Passed { get; init; }
        public float MaxSeamDeltaMeters { get; init; }
        public int InvalidVertexCount { get; init; }
        public int SpikeCount { get; init; }
        public float MinElevationMeters { get; init; }
        public float MaxElevationMeters { get; init; }
        public int VertexCount { get; init; }
        public int TriangleCount { get; init; }
    }

    public static (double LeftLon, double RightLon, double TopLat, double BottomLat) ComputeRegionalBBox(
        double refLat, double refLon, double metersPerLat, double metersPerLon, float radiusMeters = DefaultRadiusMeters)
    {
        double dLat = radiusMeters / Math.Max(1.0, metersPerLat);
        double dLon = radiusMeters / Math.Max(1.0, metersPerLon);
        return (refLon - dLon, refLon + dLon, refLat + dLat, refLat - dLat);
    }

    public static async Task<Hgc2ElevationCache.Hgc2Grid?> FetchOrLoadRegionalDemAsync(
        System.Net.Http.HttpClient client,
        string courseSlug,
        string globalCourseDir,
        double refLat,
        double refLon,
        double metersPerLat,
        double metersPerLon,
        float radiusMeters = DefaultRadiusMeters,
        int gridSize = DefaultGridSize,
        CancellationToken ct = default)
    {
        // 1. Check per-course cached regional_dem.dat first
        string localPath = Path.Combine(globalCourseDir, "regional_dem.dat");
        if (File.Exists(localPath))
        {
            var cached = Hgc2ElevationCache.Decode(File.ReadAllBytes(localPath));
            if (cached != null && cached.Heights.Length == cached.Width * cached.Height)
            {
                GD.Print($"{LogPrefix} Loaded local regional DEM cache ({cached.Width}x{cached.Height}, src={cached.SourceName}).");
                return cached;
            }
        }

        // 2. Check shared user://cached_geometry/<slug>.regional_dem
        string sharedPath = ProjectSettings.GlobalizePath(Hgc2ElevationCache.GetRegionalDemPath(courseSlug));
        if (!string.IsNullOrEmpty(courseSlug) && File.Exists(sharedPath))
        {
            var cached = Hgc2ElevationCache.Decode(File.ReadAllBytes(sharedPath));
            if (cached != null && cached.Heights.Length == cached.Width * cached.Height)
            {
                GD.Print($"{LogPrefix} Loaded shared regional DEM cache ({cached.Width}x{cached.Height}, src={cached.SourceName}).");
                return cached;
            }
        }

        var (leftLon, rightLon, topLat, bottomLat) = ComputeRegionalBBox(refLat, refLon, metersPerLat, metersPerLon, radiusMeters);
        Hgc2ElevationCache.Hgc2Grid? fetched = null;

        // 3. Try USGS 3DEP ImageServer inside US coverage
        var usgs = new ElevationProviders.Usgs3DepElevationProvider();
        if (usgs.CoversBBox(leftLon, rightLon, topLat, bottomLat))
        {
            try
            {
                string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", leftLon, bottomLat, rightLon, topLat);
                string url = $"https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage?bbox={bboxStr}&bboxSR=4326&size={gridSize},{gridSize}&imageSR=3857&format=bip&pixelType=F32&f=image";
                using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                cts.CancelAfter(TimeSpan.FromSeconds(25));
                using var resp = await client.GetAsync(url, cts.Token);
                if (resp.IsSuccessStatusCode)
                {
                    byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
                    int expected = gridSize * gridSize * 4;
                    if (bytes.Length >= expected)
                    {
                        float[] data = new float[gridSize * gridSize];
                        Buffer.BlockCopy(bytes, 0, data, 0, expected);
                        if (ElevationProviders.ValidateHeightGrid(data))
                        {
                            SanitizeRegionalHeights(data);
                            fetched = new Hgc2ElevationCache.Hgc2Grid
                            {
                                SectionType = Hgc2ElevationCache.SectionRegionalDem,
                                Width = gridSize,
                                Height = gridSize,
                                LeftLon = leftLon,
                                RightLon = rightLon,
                                TopLat = topLat,
                                BottomLat = bottomLat,
                                IsLidar = false,
                                SourceName = "USGS_3DEP_Regional",
                                Heights = data
                            };
                        }
                    }
                }
            }
            catch (Exception ex)
            {
                GD.Print($"{LogPrefix} USGS regional DEM fetch skipped: {ex.Message}");
            }
        }

        // 4. Global fallback: AWS S3 Terrarium z10 tiles covering ±22km (typically 2x2 to 3x3 tiles)
        if (fetched == null)
        {
            fetched = await FetchAwsTerrariumRegionalAsync(client, leftLon, rightLon, topLat, bottomLat, Math.Min(gridSize, 320), ct);
        }

        if (fetched != null)
        {
            try
            {
                byte[] encoded = Hgc2ElevationCache.Encode(fetched, Hgc2ElevationCache.DefaultRegionalScaleMeters);
                Directory.CreateDirectory(globalCourseDir);
                File.WriteAllBytes(localPath, encoded);
                if (!string.IsNullOrEmpty(courseSlug))
                {
                    string sharedDir = Path.GetDirectoryName(sharedPath) ?? "";
                    if (!string.IsNullOrEmpty(sharedDir))
                        Directory.CreateDirectory(sharedDir);
                    File.WriteAllBytes(sharedPath, encoded);
                }
                GD.Print($"{LogPrefix} Saved regional DEM ({fetched.Width}x{fetched.Height}, {encoded.Length / 1024.0:F1} KB, src={fetched.SourceName}).");
            }
            catch (Exception ex)
            {
                GD.PrintErr($"{LogPrefix} Failed to persist regional DEM cache: {ex.Message}");
            }
        }

        return fetched;
    }

    public static async Task<string?> FetchOrLoadRegionalAerialDrapeAsync(
        System.Net.Http.HttpClient client,
        string globalCourseDir,
        double leftLon,
        double rightLon,
        double topLat,
        double bottomLat,
        int size = 1024,
        CancellationToken ct = default)
    {
        string outPath = Path.Combine(globalCourseDir, "regional_aerial.jpg");
        if (File.Exists(outPath) && new FileInfo(outPath).Length > 4096)
            return outPath;

        try
        {
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", leftLon, bottomLat, rightLon, topLat);
            string url = $"https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/export?bbox={bboxStr}&bboxSR=4326&size={size},{size}&imageSR=4326&format=jpg&f=image";
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(18));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;

            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            if (bytes.Length < 4096)
                return null;

            // Validate JPG decode and apply mild shadow-lift de-lighting so baked cloud/ridge shadows soften.
            var img = new Image();
            if (img.LoadJpgFromBuffer(bytes) != Error.Ok || img.IsEmpty())
                return null;

            img.Convert(Image.Format.Rgb8);
            byte[] raw = img.GetData();
            int w = img.GetWidth();
            int h = img.GetHeight();
            // Gentle shadow-floor normalization preserving lakes, forests, and ridges.
            for (int i = 0; i < raw.Length; i += 3)
            {
                float r = raw[i] / 255.0f;
                float g = raw[i + 1] / 255.0f;
                float b = raw[i + 2] / 255.0f;
                float luma = r * 0.2126f + g * 0.7152f + b * 0.0722f;
                if (luma < 0.16f && luma > 0.01f && b < r * 1.15f + 0.03f)
                {
                    float lift = 1.0f + (0.16f - luma) * 1.45f;
                    r = Math.Min(1.0f, r * lift);
                    g = Math.Min(1.0f, g * lift);
                    b = Math.Min(1.0f, b * lift);
                }
                raw[i] = (byte)Math.Clamp((int)MathF.Round(r * 255.0f), 0, 255);
                raw[i + 1] = (byte)Math.Clamp((int)MathF.Round(g * 255.0f), 0, 255);
                raw[i + 2] = (byte)Math.Clamp((int)MathF.Round(b * 255.0f), 0, 255);
            }
            var delighted = Image.CreateFromData(w, h, false, Image.Format.Rgb8, raw);
            Directory.CreateDirectory(globalCourseDir);
            delighted.SaveJpg(outPath, 0.86f);
            GD.Print($"{LogPrefix} Saved regional aerial drape ({w}x{h}) to {outPath}.");
            return outPath;
        }
        catch (Exception ex)
        {
            GD.Print($"{LogPrefix} Regional aerial drape fetch skipped: {ex.Message}");
            return null;
        }
    }

    private static async Task<Hgc2ElevationCache.Hgc2Grid?> FetchAwsTerrariumRegionalAsync(
        System.Net.Http.HttpClient client,
        double leftLon, double rightLon, double topLat, double bottomLat,
        int targetSize, CancellationToken ct)
    {
        const int z = 10;
        int minX = LonToTileX(leftLon, z);
        int maxX = LonToTileX(rightLon, z);
        int minY = LatToTileY(topLat, z);
        int maxY = LatToTileY(bottomLat, z);
        int numX = maxX - minX + 1;
        int numY = maxY - minY + 1;
        if (numX <= 0 || numY <= 0 || numX > 6 || numY > 6)
            return null;

        int srcW = numX * 256;
        int srcH = numY * 256;
        float[] src = new float[srcW * srcH];
        int ok = 0;

        for (int ty = minY; ty <= maxY; ty++)
        {
            for (int tx = minX; tx <= maxX; tx++)
            {
                try
                {
                    string url = $"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{tx}/{ty}.png";
                    using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    cts.CancelAfter(TimeSpan.FromSeconds(12));
                    using var resp = await client.GetAsync(url, cts.Token);
                    if (!resp.IsSuccessStatusCode) continue;
                    byte[] png = await resp.Content.ReadAsByteArrayAsync(cts.Token);
                    var img = new Image();
                    if (img.LoadPngFromBuffer(png) != Error.Ok) continue;
                    int sx = (tx - minX) * 256;
                    int sy = (ty - minY) * 256;
                    for (int py = 0; py < 256; py++)
                    {
                        for (int px = 0; px < 256; px++)
                        {
                            Color c = img.GetPixel(px, py);
                            src[(sy + py) * srcW + (sx + px)] =
                                (c.R * 255.0f * 256.0f) + (c.G * 255.0f) + (c.B * 255.0f / 256.0f) - 32768.0f;
                        }
                    }
                    ok++;
                }
                catch { }
            }
        }
        if (ok == 0)
            return null;

        double tileLeft = TileXToLon(minX, z);
        double tileRight = TileXToLon(maxX + 1, z);
        double tileTop = TileYToLat(minY, z);
        double tileBot = TileYToLat(maxY + 1, z);
        double mTop = MercatorY(tileTop);
        double mBot = MercatorY(tileBot);

        float[] dst = new float[targetSize * targetSize];
        Parallel.For(0, targetSize, y =>
        {
            double lat = topLat - (y / (double)(targetSize - 1)) * (topLat - bottomLat);
            double v = Math.Clamp((MercatorY(lat) - mTop) / (mBot - mTop), 0.0, 1.0) * (srcH - 1);
            for (int x = 0; x < targetSize; x++)
            {
                double lon = leftLon + (x / (double)(targetSize - 1)) * (rightLon - leftLon);
                double u = Math.Clamp((lon - tileLeft) / (tileRight - tileLeft), 0.0, 1.0) * (srcW - 1);
                dst[y * targetSize + x] = SampleBilinear(src, srcW, srcH, (float)u, (float)v);
            }
        });
        SanitizeRegionalHeights(dst);
        return new Hgc2ElevationCache.Hgc2Grid
        {
            SectionType = Hgc2ElevationCache.SectionRegionalDem,
            Width = targetSize,
            Height = targetSize,
            LeftLon = leftLon,
            RightLon = rightLon,
            TopLat = topLat,
            BottomLat = bottomLat,
            IsLidar = false,
            SourceName = "AWS_Terrarium_z10_Regional",
            Heights = dst
        };
    }

    /// <summary>
    /// Builds a stitched 360-degree annular terrain skirt extending seamlessly from
    /// [courseMinX..courseMaxX, courseMinZ..courseMaxZ] out to the regional DEM bounds.
    /// </summary>
    public static (MeshInstance3D? Node, ContinuityReport Report) BuildSkirtNode(
        Hgc2ElevationCache.Hgc2Grid dem,
        float courseMinX,
        float courseMaxX,
        float courseMinZ,
        float courseMaxZ,
        double refLat,
        double refLon,
        double metersPerLat,
        double metersPerLon,
        float elevationOffset,
        Func<float, float, float> courseEdgeHeightSampler,
        float? regionalWaterLevelY = null,
        string? aerialDrapePath = null)
    {
        float cx = (courseMinX + courseMaxX) * 0.5f;
        float cz = (courseMinZ + courseMaxZ) * 0.5f;
        float halfW = (courseMaxX - courseMinX) * 0.5f;
        float halfD = (courseMaxZ - courseMinZ) * 0.5f;

        float regMinX = (float)((dem.LeftLon - refLon) * metersPerLon);
        float regMaxX = (float)((dem.RightLon - refLon) * metersPerLon);
        float regMinZ = (float)(-(dem.TopLat - refLat) * metersPerLat);
        float regMaxZ = (float)(-(dem.BottomLat - refLat) * metersPerLat);
        float outerRadius = MathF.Min(
            MathF.Min(cx - regMinX, regMaxX - cx),
            MathF.Min(cz - regMinZ, regMaxZ - cz)) * 0.985f;
        float innerHalfMax = MathF.Max(halfW, halfD);
        if (outerRadius <= innerHalfMax + 500.0f)
        {
            return (null, new ContinuityReport { Passed = false });
        }

        // Compute consistent vertical anchor offset from course edge mean vs regional DEM mean along course edge
        int perimeterCount = AngularSegmentsPerSide * 4;
        float sumDelta = 0f;
        var innerPts = new Vector2[perimeterCount];
        var innerHeights = new float[perimeterCount];
        for (int i = 0; i < perimeterCount; i++)
        {
            Vector2 p = PerimeterPoint(i, AngularSegmentsPerSide, courseMinX, courseMaxX, courseMinZ, courseMaxZ);
            innerPts[i] = p;
            float ceY = courseEdgeHeightSampler(p.X, p.Y);
            innerHeights[i] = ceY;
            float regY = SampleRegionalHeight(dem, p.X, p.Y, refLat, refLon, metersPerLat, metersPerLon) - elevationOffset;
            sumDelta += (ceY - regY);
        }
        float seamBias = sumDelta / perimeterCount;
        // Clamp anchor bias softly so regional elevation offset never swings wildly on extreme edge lakes/cliffs
        seamBias = Math.Clamp(seamBias, -12.0f, 12.0f);

        int ringVertCount = RadialRings + 1;
        int totalVerts = ringVertCount * perimeterCount;
        var verts = new Vector3[totalVerts];
        var uvs = new Vector2[totalVerts];       // Regional aerial [0..1]
        var colors = new Color[totalVerts];      // R=blendFactor(0=seam,1=dem), G=waterMask, B=slope/flatness
        var edgeHeights = new float[totalVerts];

        float minY = float.MaxValue;
        float maxY = float.MinValue;
        int invalidCount = 0;
        float maxSeamDelta = 0f;

        // Pre-estimate probable water elevation (if regional DEM has a flat lake basin such as Lake Coeur d'Alene)
        float lakeLevel = regionalWaterLevelY ?? EstimateRegionalLakeLevel(dem, elevationOffset - seamBias);

        for (int r = 0; r <= RadialRings; r++)
        {
            // Exponential/logarithmic radial expansion: fine ~20-40m steps near course, broad ~1-2km steps at horizon
            float uR = r / (float)RadialRings;
            float expDist = MathF.Pow(uR, 2.35f);
            float distOut = expDist * (outerRadius - innerHalfMax);
            // Smooth C2 transition from course boundary height into regional DEM across first 280m
            float blendDem = Quintic01(distOut / 280.0f);

            for (int i = 0; i < perimeterCount; i++)
            {
                Vector2 pIn = innerPts[i];
                Vector2 outDir = (pIn - new Vector2(cx, cz));
                float dirLen = outDir.Length();
                outDir = dirLen > 0.001f ? outDir / dirLen : new Vector2(1, 0);

                // Outer ring morphs smoothly from course rectangle into a wide 360-degree circular horizon
                float circleFactor = MathF.Pow(uR, 0.75f);
                Vector2 pRect = pIn + outDir * distOut;
                Vector2 pCirc = new Vector2(cx, cz) + outDir * (innerHalfMax + distOut);
                Vector2 p = pRect.Lerp(pCirc, circleFactor);

                float ceY = innerHeights[i];
                float regY = SampleRegionalHeight(dem, p.X, p.Y, refLat, refLon, metersPerLat, metersPerLon) - elevationOffset + seamBias;
                float y = (r == 0) ? ceY : (ceY * (1.0f - blendDem) + regY * blendDem);

                if (!float.IsFinite(y))
                {
                    invalidCount++;
                    y = ceY;
                }
                if (r == 0)
                {
                    float delta = MathF.Abs(y - courseEdgeHeightSampler(pIn.X, pIn.Y));
                    if (delta > maxSeamDelta) maxSeamDelta = delta;
                }
                if (y < minY) minY = y;
                if (y > maxY) maxY = y;

                int idx = r * perimeterCount + i;
                verts[idx] = new Vector3(p.X, y, p.Y);
                edgeHeights[idx] = regY;

                float au = Mathf.Clamp((p.X - regMinX) / MathF.Max(1f, regMaxX - regMinX), 0f, 1f);
                float av = Mathf.Clamp((p.Y - regMinZ) / MathF.Max(1f, regMaxZ - regMinZ), 0f, 1f);
                uvs[idx] = new Vector2(au, av);

                // Compute local flatness to help detect large regional lake surfaces
                float regHxp = SampleRegionalHeight(dem, p.X + 90f, p.Y, refLat, refLon, metersPerLat, metersPerLon) - elevationOffset + seamBias;
                float regHzp = SampleRegionalHeight(dem, p.X, p.Y + 90f, refLat, refLon, metersPerLat, metersPerLon) - elevationOffset + seamBias;
                float localSlope = MathF.Sqrt((regHxp - regY) * (regHxp - regY) + (regHzp - regY) * (regHzp - regY)) / 90f;
                float isWater = (r >= 2 && MathF.Abs(regY - lakeLevel) < 1.8f && localSlope < 0.015f) ? 1.0f : 0.0f;
                colors[idx] = new Color(blendDem, isWater, Math.Clamp(localSlope, 0f, 1f), 1.0f);
            }
        }

        // Compute smooth vertex normals across annular grid
        var normals = new Vector3[totalVerts];
        for (int r = 0; r <= RadialRings; r++)
        {
            int rPrev = Math.Max(0, r - 1);
            int rNext = Math.Min(RadialRings, r + 1);
            for (int i = 0; i < perimeterCount; i++)
            {
                int iPrev = (i - 1 + perimeterCount) % perimeterCount;
                int iNext = (i + 1) % perimeterCount;
                Vector3 tAng = verts[r * perimeterCount + iNext] - verts[r * perimeterCount + iPrev];
                Vector3 tRad = verts[rNext * perimeterCount + i] - verts[rPrev * perimeterCount + i];
                Vector3 n = tAng.Cross(tRad);
                if (n.Y < 0f) n = -n;
                normals[r * perimeterCount + i] = n.LengthSquared() > 1e-6f ? n.Normalized() : Vector3.Up;
            }
        }

        // Winding: outward-facing UP normals on XZ annular strips
        int quadCount = RadialRings * perimeterCount;
        var indices = new int[quadCount * 6];
        int ptr = 0;
        int spikeCount = 0;
        for (int r = 0; r < RadialRings; r++)
        {
            for (int i = 0; i < perimeterCount; i++)
            {
                int ni = (i + 1) % perimeterCount;
                int i00 = r * perimeterCount + i;
                int i10 = r * perimeterCount + ni;
                int i01 = (r + 1) * perimeterCount + i;
                int i11 = (r + 1) * perimeterCount + ni;

                // Godot right-handed Y-up uses CLOCKWISE front faces when viewed from +Y,
                // which correspond to negative cross.Y for (v1-v0) x (v2-v0).
                Vector3 cross = (verts[i10] - verts[i00]).Cross(verts[i01] - verts[i00]);
                if (cross.Y <= 0f)
                {
                    indices[ptr++] = i00;
                    indices[ptr++] = i10;
                    indices[ptr++] = i01;
                    indices[ptr++] = i10;
                    indices[ptr++] = i11;
                    indices[ptr++] = i01;
                }
                else
                {
                    indices[ptr++] = i00;
                    indices[ptr++] = i01;
                    indices[ptr++] = i10;
                    indices[ptr++] = i10;
                    indices[ptr++] = i01;
                    indices[ptr++] = i11;
                }

                float hDiff = MathF.Abs(verts[i01].Y - verts[i00].Y);
                float horiz = new Vector2(verts[i01].X - verts[i00].X, verts[i01].Z - verts[i00].Z).Length();
                if (horiz > 0.1f && (hDiff / horiz) > 4.5f)
                    spikeCount++;
            }
        }

        var arr = new Godot.Collections.Array();
        arr.Resize((int)Mesh.ArrayType.Max);
        arr[(int)Mesh.ArrayType.Vertex] = verts;
        arr[(int)Mesh.ArrayType.Normal] = normals;
        arr[(int)Mesh.ArrayType.TexUV] = uvs;
        arr[(int)Mesh.ArrayType.Color] = colors;
        arr[(int)Mesh.ArrayType.Index] = indices;

        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arr);

        var shader = GD.Load<Shader>("res://Courses/Environments/shaders/regional_dem_ultra.gdshader");
        if (shader != null)
        {
            var mat = new ShaderMaterial { Shader = shader };
            mat.SetShaderParameter("dem_min_elevation", minY);
            mat.SetShaderParameter("dem_max_elevation", maxY);
            mat.SetShaderParameter("dem_water_level", lakeLevel);
            mat.SetShaderParameter("course_center_xz", new Vector2(cx, cz));
            if (ResourceLoader.Exists("res://Courses/Environments/grass-rough/albedo.png"))
                mat.SetShaderParameter("tex_ground", GD.Load<Texture2D>("res://Courses/Environments/grass-rough/albedo.png"));
            if (!string.IsNullOrEmpty(aerialDrapePath) && File.Exists(aerialDrapePath))
            {
                var aImg = new Image();
                if (aImg.Load(aerialDrapePath) == Error.Ok && !aImg.IsEmpty())
                {
                    aImg.GenerateMipmaps();
                    mat.SetShaderParameter("tex_regional_aerial", ImageTexture.CreateFromImage(aImg));
                    mat.SetShaderParameter("has_regional_aerial", true);
                }
            }
            mesh.SurfaceSetMaterial(0, mat);
        }

        var mi = new MeshInstance3D
        {
            Name = "RegionalDemSkirt",
            Mesh = mesh,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            ExtraCullMargin = outerRadius + 2000.0f
        };
        mi.SetMeta("regional_dem_source", dem.SourceName);
        mi.SetMeta("regional_dem_radius_m", outerRadius);
        mi.SetMeta("regional_dem_grid", $"{dem.Width}x{dem.Height}");
        mi.SetMeta("regional_seam_delta_m", maxSeamDelta);
        mi.SetMeta("regional_min_y", minY);
        mi.SetMeta("regional_max_y", maxY);
        if (!string.IsNullOrEmpty(aerialDrapePath) && File.Exists(aerialDrapePath))
        {
            mi.SetMeta("regional_aerial_file", Path.GetFileName(aerialDrapePath));
        }
        mi.SetMeta("seam_bias", seamBias);
        mi.SetMeta("elevation_offset", elevationOffset);

        var report = new ContinuityReport
        {
            Passed = invalidCount == 0 && maxSeamDelta <= 0.05f && spikeCount <= Math.Max(4, quadCount / 200),
            MaxSeamDeltaMeters = maxSeamDelta,
            InvalidVertexCount = invalidCount,
            SpikeCount = spikeCount,
            MinElevationMeters = minY,
            MaxElevationMeters = maxY,
            VertexCount = totalVerts,
            TriangleCount = indices.Length / 3
        };
        GD.Print($"{LogPrefix} Built RegionalDemSkirt: {report.VertexCount} verts, {report.TriangleCount} tris, seamDelta={report.MaxSeamDeltaMeters:F4}m, range=[{minY:F1}m, {maxY:F1}m], spikes={spikeCount}, passed={report.Passed}.");
        return (mi, report);
    }

    private static Vector2 PerimeterPoint(int idx, int perSide, float minX, float maxX, float minZ, float maxZ)
    {
        int side = idx / perSide;
        float t = (idx % perSide) / (float)perSide;
        return side switch
        {
            0 => new Vector2(minX + (maxX - minX) * t, minZ), // North edge -> East
            1 => new Vector2(maxX, minZ + (maxZ - minZ) * t), // East edge -> South
            2 => new Vector2(maxX - (maxX - minX) * t, maxZ), // South edge -> West
            _ => new Vector2(minX, maxZ - (maxZ - minZ) * t), // West edge -> North
        };
    }

    public static float SampleRegionalHeightWorld(
        Hgc2ElevationCache.Hgc2Grid dem, float worldX, float worldZ,
        double refLat, double refLon, double metersPerLat, double metersPerLon,
        float elevationOffset = 0f, float seamBias = 0f)
    {
        return SampleRegionalHeight(dem, worldX, worldZ, refLat, refLon, metersPerLat, metersPerLon)
            - elevationOffset + seamBias;
    }

    private static float SampleRegionalHeight(
        Hgc2ElevationCache.Hgc2Grid dem, float worldX, float worldZ,
        double refLat, double refLon, double metersPerLat, double metersPerLon)
    {
        double lon = refLon + worldX / metersPerLon;
        double lat = refLat - worldZ / metersPerLat;
        double u = Math.Clamp((lon - dem.LeftLon) / Math.Max(1e-9, dem.RightLon - dem.LeftLon), 0.0, 1.0) * (dem.Width - 1);
        double mTop = MercatorY(dem.TopLat);
        double mBot = MercatorY(dem.BottomLat);
        double v = Math.Clamp((MercatorY(lat) - mTop) / (mBot - mTop), 0.0, 1.0) * (dem.Height - 1);
        return SampleBilinear(dem.Heights, dem.Width, dem.Height, (float)u, (float)v);
    }

    private static float SampleBilinear(float[] data, int w, int h, float x, float y)
    {
        int x0 = Math.Clamp((int)MathF.Floor(x), 0, w - 1);
        int y0 = Math.Clamp((int)MathF.Floor(y), 0, h - 1);
        int x1 = Math.Min(x0 + 1, w - 1);
        int y1 = Math.Min(y0 + 1, h - 1);
        float fx = x - x0;
        float fy = y - y0;
        float top = data[y0 * w + x0] + (data[y0 * w + x1] - data[y0 * w + x0]) * fx;
        float bot = data[y1 * w + x0] + (data[y1 * w + x1] - data[y1 * w + x0]) * fx;
        return top + (bot - top) * fy;
    }

    private static void SanitizeRegionalHeights(float[] data)
    {
        float sum = 0f;
        int cnt = 0;
        for (int i = 0; i < data.Length; i++)
        {
            if (float.IsFinite(data[i]) && data[i] > -500f && data[i] < 9000f)
            {
                sum += data[i];
                cnt++;
            }
        }
        float avg = cnt > 0 ? sum / cnt : 0f;
        for (int i = 0; i < data.Length; i++)
        {
            if (!float.IsFinite(data[i]) || data[i] <= -500f || data[i] >= 9000f)
                data[i] = avg;
        }
    }

    private static float EstimateRegionalLakeLevel(Hgc2ElevationCache.Hgc2Grid dem, float offset)
    {
        // Find modal elevation among flat cells in the lower 30% of the DEM (detects large lakes accurately).
        var flatLow = new List<float>();
        float minH = float.MaxValue;
        float maxH = float.MinValue;
        foreach (float h in dem.Heights)
        {
            if (h < minH) minH = h;
            if (h > maxH) maxH = h;
        }
        float thresh = minH + (maxH - minH) * 0.25f;
        for (int y = 1; y < dem.Height - 1; y += 2)
        {
            for (int x = 1; x < dem.Width - 1; x += 2)
            {
                float c = dem.Heights[y * dem.Width + x];
                if (c > thresh) continue;
                float diff = MathF.Max(
                    MathF.Abs(dem.Heights[y * dem.Width + x + 1] - c),
                    MathF.Abs(dem.Heights[(y + 1) * dem.Width + x] - c));
                if (diff < 0.25f)
                    flatLow.Add(c);
            }
        }
        if (flatLow.Count < 40)
            return -99999.0f; // No dominant lake basin
        flatLow.Sort();
        return flatLow[flatLow.Count / 2] - offset;
    }

    private static float Quintic01(float t)
    {
        t = Math.Clamp(t, 0.0f, 1.0f);
        return t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f);
    }

    private static double MercatorY(double latDeg) => Math.Log(Math.Tan(latDeg * Math.PI / 360.0 + Math.PI / 4.0));
    private static int LonToTileX(double lon, int zoom) => (int)Math.Floor((lon + 180.0) / 360.0 * (1 << zoom));
    private static int LatToTileY(double lat, int zoom)
    {
        double rad = lat * Math.PI / 180.0;
        return (int)Math.Floor((1.0 - Math.Log(Math.Tan(rad) + 1.0 / Math.Cos(rad)) / Math.PI) / 2.0 * (1 << zoom));
    }
    private static double TileXToLon(int x, int zoom) => x / (double)(1 << zoom) * 360.0 - 180.0;
    private static double TileYToLat(int y, int zoom)
    {
        double n = Math.PI - 2.0 * Math.PI * y / (double)(1 << zoom);
        return 180.0 / Math.PI * Math.Atan(0.5 * (Math.Exp(n) - Math.Exp(-n)));
    }
}

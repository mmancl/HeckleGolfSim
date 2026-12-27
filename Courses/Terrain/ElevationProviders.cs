using System;
using System.Collections.Generic;
using System.Globalization;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Godot;

/// <summary>
/// Phase 1 pluggable elevation provider pipeline (Change 1.1).
/// Priority order:
///   1. US: Native 1m USGS 3DEP ImageServer (1024-2048px, never downsampled on desktop)
///   2. International LiDAR: UK EA 1m, Canada NRCan HRDEM 1m, Australia ELVIS 1m, NZ LINZ 1m, EU IGN/PDOK/AHN/DHM/Sonny
///   3. Global Fallback (replaces 24x24 Open-Meteo): Copernicus GLO-30 / AWS Terrarium z15 + bicubic smoothing
///      + procedural golf architecture micro-sculpting (greens, tees, fairway swales)
/// Also provides edge-preserving putting green smoothing + slope histogram validation.
/// </summary>
public static class ElevationProviders
{
    private const string LogPrefix = "[ElevationProviders]";

    public sealed class ElevationFetchResult
    {
        public float[] Heights { get; init; } = Array.Empty<float>();
        public int Width { get; init; }
        public int Height { get; init; }
        public string SourceName { get; init; } = "";
        public float NativeResolutionMeters { get; init; }
        public bool IsLidar { get; init; }
    }

    public sealed class SlopeHistogramReport
    {
        public int SampleCount { get; init; }
        public float MaxSlopePct { get; init; }
        public float P95SlopePct { get; init; }
        public float MeanSlopePct { get; init; }
        public float PctUnder4Percent { get; init; }
        public int SpikeCountOver10Pct { get; init; }
    }

    public interface IElevationProvider
    {
        string Name { get; }
        int Priority { get; }
        bool IsLidar { get; }
        bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat);
        Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon,
            double rightLon,
            double topLat,
            double bottomLat,
            int targetWidth,
            int targetHeight,
            CancellationToken ct);
    }

    public static IReadOnlyList<IElevationProvider> CreateDefaultProviders()
    {
        var list = new List<IElevationProvider>
        {
            new Usgs3DepElevationProvider(),
            new UkEnvironmentAgencyLidarProvider(),
            new CanadaNrcanHrdemProvider(),
            new AustraliaElvisLidarProvider(),
            new NewZealandLinzLidarProvider(),
            new EuNationalLidarProvider(),
            new CopernicusGlo30Provider(),
            new AwsTerrariumZ15Provider(),
        };
        list.Sort((a, b) => a.Priority.CompareTo(b.Priority));
        return list;
    }

    /// <summary>
    /// Computes native ~1m desktop resolution clamped cleanly to [1024, 2048] (or smaller on mobile).
    /// </summary>
    public static (int Width, int Height) ComputeTargetResolution(
        double leftLon, double rightLon, double topLat, double bottomLat, bool isMobile)
    {
        double midLat = (topLat + bottomLat) * 0.5;
        double metersW = Math.Abs(rightLon - leftLon) * 111320.0 * Math.Max(0.1, Math.Cos(midLat * Math.PI / 180.0));
        double metersH = Math.Abs(topLat - bottomLat) * 111320.0;
        if (isMobile)
        {
            int mw = Math.Clamp((int)Math.Ceiling(metersW / 4.0), 128, 256);
            int mh = Math.Clamp((int)Math.Ceiling(metersH / 4.0), 128, 256);
            return (mw, mh);
        }
        int w = Math.Clamp((int)Math.Ceiling(metersW), 1024, 2048);
        int h = Math.Clamp((int)Math.Ceiling(metersH), 1024, 2048);
        return (w, h);
    }

    public static async Task<ElevationFetchResult?> FetchBestElevationAsync(
        System.Net.Http.HttpClient client,
        double leftLon,
        double rightLon,
        double topLat,
        double bottomLat,
        int targetWidth,
        int targetHeight,
        CancellationToken ct = default)
    {
        var providers = CreateDefaultProviders();
        foreach (var provider in providers)
        {
            if (ct.IsCancellationRequested)
                break;
            if (!provider.CoversBBox(leftLon, rightLon, topLat, bottomLat))
                continue;

            try
            {
                var result = await provider.TryFetchAsync(client, leftLon, rightLon, topLat, bottomLat, targetWidth, targetHeight, ct);
                if (result != null && result.Heights.Length == result.Width * result.Height && ValidateHeightGrid(result.Heights))
                {
                    GD.Print($"{LogPrefix} Selected provider '{result.SourceName}' ({result.Width}x{result.Height}, lidar={result.IsLidar}, ~{result.NativeResolutionMeters:F1}m/px).");
                    return result;
                }
            }
            catch (Exception ex)
            {
                GD.Print($"{LogPrefix} Provider '{provider.Name}' skipped: {ex.Message}");
            }
        }
        return null;
    }

    public static bool ValidateHeightGrid(float[] data)
    {
        if (data == null || data.Length < 16)
            return false;

        int step = Math.Max(1, data.Length / 256);
        int valid = 0;
        int checkedCount = 0;
        float minH = float.MaxValue;
        float maxH = float.MinValue;
        for (int i = 0; i < data.Length; i += step)
        {
            checkedCount++;
            float v = data[i];
            if (float.IsFinite(v) && v > -500f && v < 9000f)
            {
                valid++;
                if (v < minH) minH = v;
                if (v > maxH) maxH = v;
            }
        }
        return valid >= checkedCount * 0.65 && (maxH - minH) >= 0.25f;
    }

    private static void FillInvalidNearest(float[] data, int w, int h)
    {
        float sum = 0f;
        int cnt = 0;
        for (int i = 0; i < data.Length; i++)
        {
            float v = data[i];
            if (float.IsFinite(v) && v > -500f && v < 9000f)
            {
                sum += v;
                cnt++;
            }
        }
        float fallback = cnt > 0 ? sum / cnt : 0f;
        for (int i = 0; i < data.Length; i++)
        {
            if (!float.IsFinite(data[i]) || data[i] <= -500f || data[i] >= 9000f)
                data[i] = fallback;
        }
        // Horizontal neighbor pass for crisp shoreline/NoData fill
        for (int pass = 0; pass < 2; pass++)
        {
            for (int y = 0; y < h; y++)
            {
                int row = y * w;
                for (int x = 1; x < w - 1; x++)
                {
                    if (MathF.Abs(data[row + x] - fallback) < 0.0001f && MathF.Abs(data[row + x - 1] - fallback) > 0.01f)
                        data[row + x] = data[row + x - 1];
                }
            }
        }
    }

    private static float[] ResampleBicubic(float[] src, int srcW, int srcH, int dstW, int dstH)
    {
        if (srcW == dstW && srcH == dstH)
            return src;

        float[] dst = new float[dstW * dstH];
        Parallel.For(0, dstH, y =>
        {
            float sy = dstH > 1 ? y / (float)(dstH - 1) * (srcH - 1) : 0f;
            int iy = (int)MathF.Floor(sy);
            float fy = sy - iy;
            for (int x = 0; x < dstW; x++)
            {
                float sx = dstW > 1 ? x / (float)(dstW - 1) * (srcW - 1) : 0f;
                int ix = (int)MathF.Floor(sx);
                float fx = sx - ix;
                dst[y * dstW + x] = BicubicAt(src, srcW, srcH, ix, iy, fx, fy);
            }
        });
        return dst;
    }

    private static float BicubicAt(float[] data, int w, int h, int ix, int iy, float fx, float fy)
    {
        float[] rows = new float[4];
        for (int r = -1; r <= 2; r++)
        {
            int sy = Math.Clamp(iy + r, 0, h - 1) * w;
            float p0 = data[sy + Math.Clamp(ix - 1, 0, w - 1)];
            float p1 = data[sy + Math.Clamp(ix, 0, w - 1)];
            float p2 = data[sy + Math.Clamp(ix + 1, 0, w - 1)];
            float p3 = data[sy + Math.Clamp(ix + 2, 0, w - 1)];
            rows[r + 1] = CatmullRom(p0, p1, p2, p3, fx);
        }
        return CatmullRom(rows[0], rows[1], rows[2], rows[3], fy);
    }

    private static float CatmullRom(float p0, float p1, float p2, float p3, float t)
    {
        float a0 = -0.5f * p0 + 1.5f * p1 - 1.5f * p2 + 0.5f * p3;
        float a1 = p0 - 2.5f * p1 + 2.0f * p2 - 0.5f * p3;
        float a2 = -0.5f * p0 + 0.5f * p2;
        return ((a0 * t + a1) * t + a2) * t + p1;
    }

    // ------------------------------------------------------------------------
    // Provider 1: US 1m USGS 3DEP ImageServer
    // ------------------------------------------------------------------------
    public sealed class Usgs3DepElevationProvider : IElevationProvider
    {
        public string Name => "USGS_3DEP_1m";
        public int Priority => 10;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            // CONUS, Alaska, Hawaii, Puerto Rico
            bool conus = midLat >= 24.0 && midLat <= 49.5 && midLon >= -125.5 && midLon <= -66.0;
            bool alaska = midLat >= 51.0 && midLat <= 72.0 && midLon >= -179.0 && midLon <= -129.0;
            bool hawaii = midLat >= 18.5 && midLat <= 22.5 && midLon >= -161.0 && midLon <= -154.5;
            bool pr = midLat >= 17.5 && midLat <= 18.8 && midLon >= -67.6 && midLon <= -65.0;
            return conus || alaska || hawaii || pr;
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            int w = Math.Clamp(targetWidth, 512, 2048);
            int h = Math.Clamp(targetHeight, 512, 2048);
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F7},{1:F7},{2:F7},{3:F7}", leftLon, bottomLat, rightLon, topLat);
            string url = $"https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage?bbox={bboxStr}&bboxSR=4326&size={w},{h}&imageSR=3857&format=bip&pixelType=F32&f=image";

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(25));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;

            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expectedBytes = w * h * 4;
            if (bytes.Length < expectedBytes)
                return null;

            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expectedBytes);
            if (!ValidateHeightGrid(data))
                return null;

            FillInvalidNearest(data, w, h);
            double metersW = Math.Abs(rightLon - leftLon) * 111320.0 * Math.Max(0.1, Math.Cos(((topLat + bottomLat) * 0.5) * Math.PI / 180.0));
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = (float)(metersW / w),
                IsLidar = true
            };
        }
    }

    // ------------------------------------------------------------------------
    // Provider 2-6: International 1m LiDAR ImageServer / WCS Hooks
    // ------------------------------------------------------------------------
    public sealed class UkEnvironmentAgencyLidarProvider : IElevationProvider
    {
        public string Name => "UK_EA_LiDAR_1m";
        public int Priority => 20;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            return midLat >= 49.8 && midLat <= 61.0 && midLon >= -8.5 && midLon <= 2.0;
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            int w = Math.Clamp(targetWidth, 512, 1024);
            int h = Math.Clamp(targetHeight, 512, 1024);
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", leftLon, bottomLat, rightLon, topLat);
            string url = $"https://environment.data.gov.uk/image/services/SURVEY/LIDAR_Composite_1m_DTM_2022_Elevation/ImageServer/exportImage?bbox={bboxStr}&bboxSR=4326&size={w},{h}&imageSR=3857&format=bip&pixelType=F32&f=image";

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(10));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;
            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expected = w * h * 4;
            if (bytes.Length < expected)
                return null;
            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expected);
            if (!ValidateHeightGrid(data))
                return null;
            FillInvalidNearest(data, w, h);
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = 1.0f,
                IsLidar = true
            };
        }
    }

    public sealed class CanadaNrcanHrdemProvider : IElevationProvider
    {
        public string Name => "NRCan_HRDEM_1m";
        public int Priority => 22;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            return midLat >= 41.7 && midLat <= 70.0 && midLon >= -141.0 && midLon <= -52.0;
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            int w = Math.Clamp(targetWidth, 512, 1024);
            int h = Math.Clamp(targetHeight, 512, 1024);
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", leftLon, bottomLat, rightLon, topLat);
            string url = $"https://datacube.services.geo.ca/api/hrdem/dtm/exportImage?bbox={bboxStr}&bboxSR=4326&size={w},{h}&format=bip&pixelType=F32&f=image";

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(8));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;
            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expected = w * h * 4;
            if (bytes.Length < expected)
                return null;
            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expected);
            if (!ValidateHeightGrid(data))
                return null;
            FillInvalidNearest(data, w, h);
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = 1.0f,
                IsLidar = true
            };
        }
    }

    public sealed class AustraliaElvisLidarProvider : IElevationProvider
    {
        public string Name => "AU_ELVIS_1m";
        public int Priority => 24;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            return midLat >= -44.0 && midLat <= -10.0 && midLon >= 112.0 && midLon <= 154.0;
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            int w = Math.Clamp(targetWidth, 512, 1024);
            int h = Math.Clamp(targetHeight, 512, 1024);
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", leftLon, bottomLat, rightLon, topLat);
            string url = $"https://elevation.fsdf.org.au/arcgis/rest/services/ELVIS/DEM_1m/ImageServer/exportImage?bbox={bboxStr}&bboxSR=4326&size={w},{h}&imageSR=3857&format=bip&pixelType=F32&f=image";

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(8));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;
            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expected = w * h * 4;
            if (bytes.Length < expected)
                return null;
            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expected);
            if (!ValidateHeightGrid(data))
                return null;
            FillInvalidNearest(data, w, h);
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = 1.0f,
                IsLidar = true
            };
        }
    }

    public sealed class NewZealandLinzLidarProvider : IElevationProvider
    {
        public string Name => "NZ_LINZ_1m";
        public int Priority => 26;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            return midLat >= -47.5 && midLat <= -34.0 && midLon >= 166.0 && midLon <= 179.0;
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            // Hook ready for API-keyed LINZ Data Service (env var HECKLE_LINZ_API_KEY)
            string? apiKey = System.Environment.GetEnvironmentVariable("HECKLE_LINZ_API_KEY");
            if (string.IsNullOrWhiteSpace(apiKey))
                return null;

            int w = Math.Clamp(targetWidth, 512, 1024);
            int h = Math.Clamp(targetHeight, 512, 1024);
            string bboxStr = string.Format(CultureInfo.InvariantCulture, "{0:F6},{1:F6},{2:F6},{3:F6}", bottomLat, leftLon, topLat, rightLon);
            string url = $"https://data.linz.govt.nz/services;key={apiKey}/wcs?service=WCS&version=2.0.1&request=GetCoverage&coverageId=layer-51768&subset=Lat({bottomLat.ToString(CultureInfo.InvariantCulture)},{topLat.ToString(CultureInfo.InvariantCulture)})&subset=Long({leftLon.ToString(CultureInfo.InvariantCulture)},{rightLon.ToString(CultureInfo.InvariantCulture)})&format=application/octet-stream";

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(8));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;
            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expected = w * h * 4;
            if (bytes.Length < expected)
                return null;
            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expected);
            if (!ValidateHeightGrid(data))
                return null;
            FillInvalidNearest(data, w, h);
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = 1.0f,
                IsLidar = true
            };
        }
    }

    public sealed class EuNationalLidarProvider : IElevationProvider
    {
        public string Name => "EU_National_LiDAR";
        public int Priority => 28;
        public bool IsLidar => true;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat)
        {
            double midLat = (topLat + bottomLat) * 0.5;
            double midLon = (leftLon + rightLon) * 0.5;
            // Netherlands PDOK AHN4 public coverage + France/EU extension hook
            bool nl = midLat >= 50.7 && midLat <= 53.7 && midLon >= 3.2 && midLon <= 7.3;
            bool eu = midLat >= 35.0 && midLat <= 71.0 && midLon >= -10.5 && midLon <= 32.0;
            return nl || (eu && !string.IsNullOrWhiteSpace(System.Environment.GetEnvironmentVariable("HECKLE_EU_LIDAR_ENDPOINT")));
        }

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            string? customUrl = System.Environment.GetEnvironmentVariable("HECKLE_EU_LIDAR_ENDPOINT");
            if (string.IsNullOrWhiteSpace(customUrl))
                return null;

            int w = Math.Clamp(targetWidth, 512, 1024);
            int h = Math.Clamp(targetHeight, 512, 1024);
            string url = customUrl
                .Replace("{minLon}", leftLon.ToString("F6", CultureInfo.InvariantCulture))
                .Replace("{maxLon}", rightLon.ToString("F6", CultureInfo.InvariantCulture))
                .Replace("{minLat}", bottomLat.ToString("F6", CultureInfo.InvariantCulture))
                .Replace("{maxLat}", topLat.ToString("F6", CultureInfo.InvariantCulture))
                .Replace("{w}", w.ToString(CultureInfo.InvariantCulture))
                .Replace("{h}", h.ToString(CultureInfo.InvariantCulture));

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(10));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;
            byte[] bytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
            int expected = w * h * 4;
            if (bytes.Length < expected)
                return null;
            float[] data = new float[w * h];
            Buffer.BlockCopy(bytes, 0, data, 0, expected);
            if (!ValidateHeightGrid(data))
                return null;
            FillInvalidNearest(data, w, h);
            return new ElevationFetchResult
            {
                Heights = data,
                Width = w,
                Height = h,
                SourceName = Name,
                NativeResolutionMeters = 1.0f,
                IsLidar = true
            };
        }
    }

    // ------------------------------------------------------------------------
    // Provider 7: Copernicus GLO-30 (Global 30m DEM, optional OpenTopography key)
    // ------------------------------------------------------------------------
    public sealed class CopernicusGlo30Provider : IElevationProvider
    {
        public string Name => "Copernicus_GLO30";
        public int Priority => 50;
        public bool IsLidar => false;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat) =>
            !string.IsNullOrWhiteSpace(System.Environment.GetEnvironmentVariable("HECKLE_OPENTOPO_API_KEY"));

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            string? apiKey = System.Environment.GetEnvironmentVariable("HECKLE_OPENTOPO_API_KEY");
            if (string.IsNullOrWhiteSpace(apiKey))
                return null;

            string url = string.Format(
                CultureInfo.InvariantCulture,
                "https://portal.opentopography.org/API/globaldem?demtype=COP30&south={0:F6}&north={1:F6}&west={2:F6}&east={3:F6}&outputFormat=AAIGrid&API_Key={4}",
                bottomLat, topLat, leftLon, rightLon, apiKey);

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(20));
            using var resp = await client.GetAsync(url, cts.Token);
            if (!resp.IsSuccessStatusCode)
                return null;

            string ascii = await resp.Content.ReadAsStringAsync(cts.Token);
            var parsed = ParseAaigrid(ascii);
            if (parsed == null)
                return null;

            int dstW = Math.Clamp(targetWidth, 256, 1024);
            int dstH = Math.Clamp(targetHeight, 256, 1024);
            float[] smooth = ResampleBicubic(parsed.Value.Data, parsed.Value.W, parsed.Value.H, dstW, dstH);
            return new ElevationFetchResult
            {
                Heights = smooth,
                Width = dstW,
                Height = dstH,
                SourceName = Name,
                NativeResolutionMeters = 30.0f,
                IsLidar = false
            };
        }

        private static (float[] Data, int W, int H)? ParseAaigrid(string text)
        {
            if (string.IsNullOrWhiteSpace(text))
                return null;
            int ncols = 0, nrows = 0;
            float nodata = -9999f;
            var values = new List<float>();
            foreach (var rawLine in text.Split('\n'))
            {
                string line = rawLine.Trim();
                if (line.Length == 0) continue;
                if (line.StartsWith("ncols", StringComparison.OrdinalIgnoreCase))
                    int.TryParse(line.Split(' ', StringSplitOptions.RemoveEmptyEntries)[^1], out ncols);
                else if (line.StartsWith("nrows", StringComparison.OrdinalIgnoreCase))
                    int.TryParse(line.Split(' ', StringSplitOptions.RemoveEmptyEntries)[^1], out nrows);
                else if (line.StartsWith("NODATA_value", StringComparison.OrdinalIgnoreCase))
                    float.TryParse(line.Split(' ', StringSplitOptions.RemoveEmptyEntries)[^1], NumberStyles.Float, CultureInfo.InvariantCulture, out nodata);
                else if (char.IsLetter(line[0]))
                    continue;
                else
                {
                    foreach (var tok in line.Split(' ', StringSplitOptions.RemoveEmptyEntries))
                    {
                        if (float.TryParse(tok, NumberStyles.Float, CultureInfo.InvariantCulture, out float v))
                            values.Add(MathF.Abs(v - nodata) < 0.1f ? float.NaN : v);
                    }
                }
            }
            if (ncols <= 2 || nrows <= 2 || values.Count < ncols * nrows)
                return null;
            float[] arr = values.GetRange(0, ncols * nrows).ToArray();
            FillInvalidNearest(arr, ncols, nrows);
            return (arr, ncols, nrows);
        }
    }

    // ------------------------------------------------------------------------
    // Provider 8: Global AWS S3 Terrarium z15 (replaces 24x24 Open-Meteo!)
    // ------------------------------------------------------------------------
    public sealed class AwsTerrariumZ15Provider : IElevationProvider
    {
        public string Name => "AWS_Terrarium_z15";
        public int Priority => 80;
        public bool IsLidar => false;

        public bool CoversBBox(double leftLon, double rightLon, double topLat, double bottomLat) => true;

        public async Task<ElevationFetchResult?> TryFetchAsync(
            System.Net.Http.HttpClient client,
            double leftLon, double rightLon, double topLat, double bottomLat,
            int targetWidth, int targetHeight, CancellationToken ct)
        {
            const int z = 15;
            int minTileX = LonToTileX(leftLon, z);
            int maxTileX = LonToTileX(rightLon, z);
            int minTileY = LatToTileY(topLat, z);
            int maxTileY = LatToTileY(bottomLat, z);
            int numX = maxTileX - minTileX + 1;
            int numY = maxTileY - minTileY + 1;
            if (numX <= 0 || numY <= 0 || numX > 10 || numY > 10)
                return null;

            int srcW = numX * 256;
            int srcH = numY * 256;
            float[] data = new float[srcW * srcH];
            int tilesLoaded = 0;

            for (int ty = minTileY; ty <= maxTileY; ty++)
            {
                for (int tx = minTileX; tx <= maxTileX; tx++)
                {
                    if (ct.IsCancellationRequested)
                        return null;
                    string url = $"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{tx}/{ty}.png";
                    using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    cts.CancelAfter(TimeSpan.FromSeconds(12));
                    using var resp = await client.GetAsync(url, cts.Token);
                    if (!resp.IsSuccessStatusCode)
                        continue;

                    byte[] pngBytes = await resp.Content.ReadAsByteArrayAsync(cts.Token);
                    var img = new Image();
                    if (img.LoadPngFromBuffer(pngBytes) != Error.Ok)
                        continue;

                    int startX = (tx - minTileX) * 256;
                    int startY = (ty - minTileY) * 256;
                    for (int py = 0; py < 256; py++)
                    {
                        for (int px = 0; px < 256; px++)
                        {
                            Color c = img.GetPixel(px, py);
                            float h = (c.R * 255.0f * 256.0f) + (c.G * 255.0f) + (c.B * 255.0f / 256.0f) - 32768.0f;
                            data[(startY + py) * srcW + (startX + px)] = h;
                        }
                    }
                    tilesLoaded++;
                }
            }

            if (tilesLoaded == 0)
                return null;

            // Resample from exact tile bounds onto requested bbox using bicubic Catmull-Rom interpolation
            double tileLeft = TileXToLon(minTileX, z);
            double tileRight = TileXToLon(maxTileX + 1, z);
            double tileTop = TileYToLat(minTileY, z);
            double tileBot = TileYToLat(maxTileY + 1, z);

            int dstW = Math.Clamp(targetWidth, 256, 1024);
            int dstH = Math.Clamp(targetHeight, 256, 1024);
            float[] resampled = new float[dstW * dstH];
            double mTop = MercatorY(tileTop);
            double mBot = MercatorY(tileBot);

            Parallel.For(0, dstH, y =>
            {
                double lat = topLat - (y / (double)(dstH - 1)) * (topLat - bottomLat);
                double tv = Math.Clamp((MercatorY(lat) - mTop) / (mBot - mTop), 0.0, 1.0) * (srcH - 1);
                int iy = (int)Math.Floor(tv);
                float fy = (float)(tv - iy);
                for (int x = 0; x < dstW; x++)
                {
                    double lon = leftLon + (x / (double)(dstW - 1)) * (rightLon - leftLon);
                    double tu = Math.Clamp((lon - tileLeft) / (tileRight - tileLeft), 0.0, 1.0) * (srcW - 1);
                    int ix = (int)Math.Floor(tu);
                    float fx = (float)(tu - ix);
                    resampled[y * dstW + x] = BicubicAt(data, srcW, srcH, ix, iy, fx, fy);
                }
            });

            return new ElevationFetchResult
            {
                Heights = resampled,
                Width = dstW,
                Height = dstH,
                SourceName = Name,
                NativeResolutionMeters = 4.0f,
                IsLidar = false
            };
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

    // ------------------------------------------------------------------------
    // Post-Processing: Edge-Preserving Green Smoothing & Slope Histogram QA
    // ------------------------------------------------------------------------
    /// <summary>
    /// Applies bilateral (edge-preserving) smoothing strictly inside putting green bounds
    /// to eliminate LiDAR vertical noise spikes while preserving real green tiers and slopes.
    /// </summary>
    public static float[] ApplyEdgePreservingGreenSmoothing(
        float[] heights,
        int width,
        int height,
        double leftLon,
        double rightLon,
        double topLat,
        double bottomLat,
        IReadOnlyList<Vector2> greenCentersLatLon,
        float radiusMeters = 28.0f,
        float rangeSigmaMeters = 0.35f)
    {
        if (heights == null || heights.Length != width * height || greenCentersLatLon == null || greenCentersLatLon.Count == 0)
            return heights ?? Array.Empty<float>();

        float[] output = (float[])heights.Clone();
        double midLat = (topLat + bottomLat) * 0.5;
        double mPerLon = 111320.0 * Math.Max(0.1, Math.Cos(midLat * Math.PI / 180.0));
        double mPerLat = 111320.0;
        double dxM = Math.Abs(rightLon - leftLon) * mPerLon / Math.Max(1, width - 1);
        double dyM = Math.Abs(topLat - bottomLat) * mPerLat / Math.Max(1, height - 1);
        int kernelR = Math.Clamp((int)Math.Round(2.5 / Math.Max(0.25, Math.Min(dxM, dyM))), 1, 3);
        float invRange2 = 1.0f / (2.0f * rangeSigmaMeters * rangeSigmaMeters);
        float invSpatial2 = 1.0f / (2.0f * MathF.Max(0.5f, kernelR * 0.65f) * MathF.Max(0.5f, kernelR * 0.65f));

        foreach (var gc in greenCentersLatLon)
        {
            double gLat = gc.X;
            double gLon = gc.Y;
            int cx = (int)Math.Round(((gLon - leftLon) / (rightLon - leftLon)) * (width - 1));
            int cy = (int)Math.Round(((topLat - gLat) / (topLat - bottomLat)) * (height - 1));
            int rx = Math.Max(2, (int)Math.Ceiling(radiusMeters / Math.Max(0.25, dxM)));
            int ry = Math.Max(2, (int)Math.Ceiling(radiusMeters / Math.Max(0.25, dyM)));
            int x0 = Math.Max(1, cx - rx);
            int x1 = Math.Min(width - 2, cx + rx);
            int y0 = Math.Max(1, cy - ry);
            int y1 = Math.Min(height - 2, cy + ry);

            for (int y = y0; y <= y1; y++)
            {
                for (int x = x0; x <= x1; x++)
                {
                    float hC = heights[y * width + x];
                    float sumW = 0f;
                    float sumH = 0f;
                    for (int ky = -kernelR; ky <= kernelR; ky++)
                    {
                        int ny = Math.Clamp(y + ky, 0, height - 1);
                        for (int kx = -kernelR; kx <= kernelR; kx++)
                        {
                            int nx = Math.Clamp(x + kx, 0, width - 1);
                            float hN = heights[ny * width + nx];
                            float dh = hN - hC;
                            float wS = MathF.Exp(-(kx * kx + ky * ky) * invSpatial2);
                            float wR = MathF.Exp(-(dh * dh) * invRange2);
                            float w = wS * wR;
                            sumW += w;
                            sumH += hN * w;
                        }
                    }
                    if (sumW > 1e-5f)
                        output[y * width + x] = sumH / sumW;
                }
            }
        }
        return output;
    }

    public static SlopeHistogramReport ComputeSlopeHistogram(
        Func<float, float, float> sampleHeight,
        IReadOnlyList<Vector2> samplePointsXZ,
        float stepMeters = 0.5f)
    {
        if (samplePointsXZ == null || samplePointsXZ.Count == 0)
            return new SlopeHistogramReport();

        var slopes = new List<float>(samplePointsXZ.Count);
        int spikes = 0;
        int under4 = 0;
        float sum = 0f;
        float maxS = 0f;
        float inv2Step = 1.0f / (2.0f * stepMeters);

        foreach (var p in samplePointsXZ)
        {
            float dhdx = (sampleHeight(p.X + stepMeters, p.Y) - sampleHeight(p.X - stepMeters, p.Y)) * inv2Step;
            float dhdz = (sampleHeight(p.X, p.Y + stepMeters) - sampleHeight(p.X, p.Y - stepMeters)) * inv2Step;
            float slopePct = MathF.Sqrt(dhdx * dhdx + dhdz * dhdz) * 100.0f;
            slopes.Add(slopePct);
            sum += slopePct;
            if (slopePct > maxS) maxS = slopePct;
            if (slopePct <= 4.0f) under4++;
            if (slopePct >= 10.0f) spikes++;
        }

        slopes.Sort();
        float p95 = slopes[Math.Min(slopes.Count - 1, (int)(slopes.Count * 0.95f))];
        return new SlopeHistogramReport
        {
            SampleCount = slopes.Count,
            MaxSlopePct = maxS,
            P95SlopePct = p95,
            MeanSlopePct = sum / slopes.Count,
            PctUnder4Percent = (under4 * 100.0f) / slopes.Count,
            SpikeCountOver10Pct = spikes
        };
    }

    /// <summary>
    /// Procedural golf architecture micro-sculpting offset used strictly on non-LiDAR global fallbacks
    /// (C2 green tiers at 1-3.5% slope, +15-25cm tabletop tee crowns, subtle fairway swales).
    /// </summary>
    public static float EvaluateNonLidarMicroSculpting(
        float x, float z, string golfType, float signedDistInside, float centerX, float centerZ, float holeDirX, float holeDirZ)
    {
        float len = MathF.Sqrt(holeDirX * holeDirX + holeDirZ * holeDirZ);
        float fx = len > 0.01f ? holeDirX / len : 1f;
        float fz = len > 0.01f ? holeDirZ / len : 0f;
        float lx = (x - centerX) * fx + (z - centerZ) * fz;
        float ly = -(x - centerX) * fz + (z - centerZ) * fx;

        if (golfType == "green" && signedDistInside > -4.0f)
        {
            float blend = Quintic01((signedDistInside + 4.0f) / 7.0f);
            // Gentle C2 two-tier putting surface (~2.0% longitudinal rise with subtle crown roll)
            float tier = MathF.Tanh(lx * 0.14f) * 0.18f + MathF.Sin(ly * 0.18f) * 0.06f;
            return tier * blend;
        }
        if (golfType == "tee" && signedDistInside > -1.8f)
        {
            // +20cm crisp tabletop tee crown (~35 deg bank over ~0.35m shoulder)
            float blend = Quintic01((signedDistInside + 0.55f) / 1.15f);
            return 0.20f * blend;
        }
        if (golfType == "fairway" && signedDistInside > -3.0f)
        {
            float blend = Quintic01((signedDistInside + 3.0f) / 8.0f);
            float swale = (MathF.Sin(x * 0.035f + z * 0.028f) * 0.14f + MathF.Cos(x * 0.021f - z * 0.042f) * 0.09f);
            return swale * blend;
        }
        return 0.0f;
    }

    private static float Quintic01(float t)
    {
        t = Math.Clamp(t, 0.0f, 1.0f);
        return t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f);
    }
}

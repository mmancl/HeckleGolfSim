using System;
using System.Collections.Generic;
using Godot;

/// <summary>
/// Phase 3 Change 3.1: Automatic 6-Biome Classifier.
/// Classifies every golf course deterministically from latitude, longitude, elevation,
/// coastal proximity, simplified Köppen climate heuristics, and optional OSM landcover tags
/// into one of 6 regional botanical biomes so species, understory, and regional DEM palettes
/// match real-world geography on frame 1.
/// </summary>
public static class BiomeClassifier
{
    public const string TemperateParkland = "temperate_parkland";
    public const string PacificNorthwestAlpine = "pnw_alpine";
    public const string CoastalLinksHeathland = "coastal_links";
    public const string SoutheastSubtropical = "southeast_subtropical";
    public const string DesertCanyon = "desert_canyon";
    public const string BorealNordic = "boreal_nordic";

    public static readonly string[] AllBiomes = new[]
    {
        TemperateParkland,
        PacificNorthwestAlpine,
        CoastalLinksHeathland,
        SoutheastSubtropical,
        DesertCanyon,
        BorealNordic,
    };

    public sealed class BiomeProfile
    {
        public string Id { get; init; } = TemperateParkland;
        public string DisplayName { get; init; } = "Temperate Parkland";
        public string KoppenBand { get; init; } = "Dfb/Cfa";
        public Color DemForestDark { get; init; }
        public Color DemForestMid { get; init; }
        public Color DemMeadow { get; init; }
        public Color DemRockDark { get; init; }
        public Color DemRockLight { get; init; }
        public (string Species, float Weight)[] TreeWeights { get; init; } = Array.Empty<(string, float)>();
        public string[] UnderstoryAssets { get; init; } = Array.Empty<string>();
        public bool AllowWillowsNearWater { get; init; } = true;
    }

    private static readonly Dictionary<string, BiomeProfile> Profiles = new(StringComparer.OrdinalIgnoreCase)
    {
        [TemperateParkland] = new BiomeProfile
        {
            Id = TemperateParkland,
            DisplayName = "Temperate Parkland",
            KoppenBand = "Cfa/Dfa/Dfb",
            DemForestDark = new Color(0.085f, 0.145f, 0.082f),
            DemForestMid = new Color(0.145f, 0.215f, 0.105f),
            DemMeadow = new Color(0.175f, 0.255f, 0.115f),
            DemRockDark = new Color(0.20f, 0.21f, 0.22f),
            DemRockLight = new Color(0.35f, 0.36f, 0.37f),
            TreeWeights = new[]
            {
                ("white_oak", 0.28f),
                ("red_oak", 0.20f),
                ("sugar_maple", 0.18f),
                ("american_beech", 0.14f),
                ("white_pine", 0.14f),
                ("loblolly_pine", 0.06f),
            },
            UnderstoryAssets = new[] { "shrub_01", "shrub_02", "shrub_03", "fern_02" },
            AllowWillowsNearWater = true,
        },
        [PacificNorthwestAlpine] = new BiomeProfile
        {
            Id = PacificNorthwestAlpine,
            DisplayName = "Pacific Northwest / Alpine",
            KoppenBand = "Csb/Dsb/Dfc",
            DemForestDark = new Color(0.062f, 0.112f, 0.070f),
            DemForestMid = new Color(0.108f, 0.168f, 0.088f),
            DemMeadow = new Color(0.155f, 0.220f, 0.108f),
            DemRockDark = new Color(0.17f, 0.18f, 0.20f),
            DemRockLight = new Color(0.34f, 0.35f, 0.38f),
            TreeWeights = new[]
            {
                ("ponderosa_pine", 0.34f),
                ("douglas_fir", 0.30f),
                ("blue_spruce", 0.16f),
                ("quaking_aspen", 0.12f),
                ("paper_birch", 0.08f),
            },
            UnderstoryAssets = new[] { "fern_02", "pine_roots", "tree_stump_01", "rock_moss_set_01", "shrub_02" },
            AllowWillowsNearWater = false,
        },
        [CoastalLinksHeathland] = new BiomeProfile
        {
            Id = CoastalLinksHeathland,
            DisplayName = "Coastal Links / Heathland",
            KoppenBand = "Cfb/Csb",
            DemForestDark = new Color(0.095f, 0.135f, 0.085f),
            DemForestMid = new Color(0.160f, 0.205f, 0.112f),
            DemMeadow = new Color(0.225f, 0.245f, 0.135f),
            DemRockDark = new Color(0.22f, 0.22f, 0.21f),
            DemRockLight = new Color(0.40f, 0.39f, 0.36f),
            TreeWeights = new[]
            {
                ("monterey_cypress", 0.34f),
                ("windswept_scots_pine", 0.30f),
                ("shore_pine", 0.18f),
                ("gorse_bush", 0.12f),
                ("heather_shrub", 0.06f),
            },
            UnderstoryAssets = new[] { "gorse_bush", "heather_shrub", "shrub_03", "shrub_04", "boulder_01" },
            AllowWillowsNearWater = false,
        },
        [SoutheastSubtropical] = new BiomeProfile
        {
            Id = SoutheastSubtropical,
            DisplayName = "Southeast / Subtropical",
            KoppenBand = "Cfa/Aw/Am",
            DemForestDark = new Color(0.072f, 0.140f, 0.068f),
            DemForestMid = new Color(0.135f, 0.225f, 0.095f),
            DemMeadow = new Color(0.175f, 0.265f, 0.110f),
            DemRockDark = new Color(0.25f, 0.24f, 0.22f),
            DemRockLight = new Color(0.42f, 0.40f, 0.35f),
            TreeWeights = new[]
            {
                ("southern_live_oak", 0.32f),
                ("loblolly_pine", 0.30f),
                ("sabal_palm", 0.22f),
                ("saw_palmetto", 0.10f),
                ("azalea_shrub", 0.06f),
            },
            UnderstoryAssets = new[] { "saw_palmetto", "azalea_shrub", "pachira_aquatica_01", "anthurium_botany_01", "fern_02" },
            AllowWillowsNearWater = true,
        },
        [DesertCanyon] = new BiomeProfile
        {
            Id = DesertCanyon,
            DisplayName = "Desert / Canyon",
            KoppenBand = "BWh/BWk/BSh",
            DemForestDark = new Color(0.32f, 0.25f, 0.19f),
            DemForestMid = new Color(0.46f, 0.35f, 0.24f),
            DemMeadow = new Color(0.54f, 0.42f, 0.28f),
            DemRockDark = new Color(0.36f, 0.21f, 0.15f),
            DemRockLight = new Color(0.58f, 0.36f, 0.24f),
            TreeWeights = new[]
            {
                ("palo_verde", 0.28f),
                ("mesquite", 0.26f),
                ("saguaro_cactus", 0.22f),
                ("quiver_tree", 0.12f),
                ("yucca_agave", 0.12f),
            },
            UnderstoryAssets = new[] { "wild_rooibos_bush", "namaqualand_boulder_02", "yucca_agave", "cholla_cactus" },
            AllowWillowsNearWater = false,
        },
        [BorealNordic] = new BiomeProfile
        {
            Id = BorealNordic,
            DisplayName = "Boreal / Nordic",
            KoppenBand = "Dfc/Dfd/ET",
            DemForestDark = new Color(0.055f, 0.102f, 0.068f),
            DemForestMid = new Color(0.098f, 0.158f, 0.088f),
            DemMeadow = new Color(0.165f, 0.205f, 0.115f),
            DemRockDark = new Color(0.20f, 0.21f, 0.23f),
            DemRockLight = new Color(0.38f, 0.39f, 0.41f),
            TreeWeights = new[]
            {
                ("norway_spruce", 0.34f),
                ("scots_pine", 0.32f),
                ("silver_birch", 0.22f),
                ("heather_shrub", 0.12f),
            },
            UnderstoryAssets = new[] { "heather_shrub", "fern_02", "rock_moss_set_01", "tree_stump_02" },
            AllowWillowsNearWater = false,
        },
    };

    public static BiomeProfile GetProfile(string biomeId)
    {
        if (!string.IsNullOrEmpty(biomeId) && Profiles.TryGetValue(biomeId, out var p))
            return p;
        return Profiles[TemperateParkland];
    }

    public static string Classify(
        double lat,
        double lon,
        double elevationMeters = 200.0,
        double coastalDistanceKm = -1.0,
        IEnumerable<string>? osmTags = null,
        string courseTitle = "")
    {
        double absLat = Math.Abs(lat);
        string titleLow = (courseTitle ?? string.Empty).ToLowerInvariant();

        // Explicit OSM tag hints
        int desertTags = 0, coastalTags = 0, alpineTags = 0, tropicalTags = 0;
        if (osmTags != null)
        {
            foreach (var raw in osmTags)
            {
                if (string.IsNullOrEmpty(raw)) continue;
                var t = raw.ToLowerInvariant();
                if (t.Contains("cactus") || t.Contains("desert") || t.Contains("scrub") || t.Contains("badlands") || t.Contains("arroyo")) desertTags++;
                if (t.Contains("dune") || t.Contains("heath") || t.Contains("coast") || t.Contains("links") || t.Contains("beach")) coastalTags++;
                if (t.Contains("glacier") || t.Contains("alpine") || t.Contains("conifer") || t.Contains("needleleaved")) alpineTags++;
                if (t.Contains("palm") || t.Contains("mangrove") || t.Contains("wetland") || t.Contains("swamp")) tropicalTags++;
            }
        }

        if (desertTags >= 2) return DesertCanyon;
        if (coastalTags >= 2 && absLat >= 38.0 && absLat <= 61.0) return CoastalLinksHeathland;
        if (tropicalTags >= 2 && absLat <= 34.5) return SoutheastSubtropical;

        // 1. Desert / Arid Canyon regions (US Southwest, Arabian/Middle East, Outback, North Africa, Atacama/Sonoran)
        bool isUsSouthwestDesert =
            (lat >= 25.0 && lat <= 37.8 && lon >= -119.5 && lon <= -103.5 &&
             !(lat >= 34.0 && lon <= -118.2 && coastalDistanceKm >= 0 && coastalDistanceKm < 22.0)) ||
            (lat >= 35.5 && lat <= 40.5 && lon >= -116.5 && lon <= -108.5 && elevationMeters >= 900.0 && titleLow.Contains("desert"));
        bool isMiddleEastDesert = lat >= 12.0 && lat <= 36.5 && lon >= 34.0 && lon <= 62.0;
        bool isSaharaSahel = lat >= 14.0 && lat <= 32.5 && lon >= -16.0 && lon <= 34.0;
        bool isAusInterior = lat <= -19.0 && lat >= -32.5 && lon >= 115.0 && lon <= 143.0;
        bool isMexicoArid = lat >= 22.0 && lat <= 32.0 && lon >= -116.0 && lon <= -100.0;
        bool isTitleDesert = titleLow.Contains("canyon") || titleLow.Contains("desert") || titleLow.Contains("red rock") || titleLow.Contains("saguaro") || titleLow.Contains("mesa") || titleLow.Contains("dunes of arabia");
        // Guard against coastal/temperate courses that merely use "Links" or "Sand"
        if (isUsSouthwestDesert || isMiddleEastDesert || isSaharaSahel || isAusInterior || isMexicoArid || (isTitleDesert && absLat <= 40.5))
        {
            // Exclude high forested Colorado/Arizona mountain pines (e.g., Flagstaff > 2050m)
            if (!(lat >= 34.5 && lat <= 39.0 && elevationMeters > 1950.0))
                return DesertCanyon;
        }

        // 2. Coastal Links / Heathland (UK/Ireland coast, Pacific NW coast like Bandon Dunes, NZ/Tasmania/Atlantic heathland)
        bool isBritishIsles = lat >= 49.8 && lat <= 60.9 && lon >= -10.8 && lon <= 2.2;
        bool isPacificCoastLinks = lat >= 41.0 && lat <= 49.0 && lon >= -125.0 && lon <= -123.3;
        bool isNorthSeaCoast = lat >= 50.8 && lat <= 57.9 && lon >= 1.5 && lon <= 10.6;
        bool isNearCoast = coastalDistanceKm >= 0.0 ? coastalDistanceKm <= 18.0 : (isPacificCoastLinks || isBritishIsles);
        bool isLinksTitle = titleLow.Contains("links") || titleLow.Contains("bandon") || titleLow.Contains("heath") || titleLow.Contains("st andrews") || titleLow.Contains("pebble beach") || titleLow.Contains("cypress");
        if ((isBritishIsles && (isNearCoast || isLinksTitle || lon <= -1.0 || lat >= 54.0)) ||
            (isPacificCoastLinks && (isNearCoast || isLinksTitle)) ||
            (isNorthSeaCoast && (isNearCoast || isLinksTitle)) ||
            (isLinksTitle && absLat >= 35.0 && absLat <= 61.5))
        {
            return CoastalLinksHeathland;
        }

        // 3. Boreal / Nordic (High latitude northern forests, Scandinavia, Iceland, northern Canada/Alaska)
        bool isNordic = lat >= 57.8 && lon >= 4.0 && lon <= 45.0;
        bool isHighNorthAmerica = lat >= 53.5 && lon >= -168.0 && lon <= -52.0;
        bool isSiberiaBoreal = lat >= 56.0 && lon > 45.0 && lon <= 179.0;
        bool isExtremeSouth = lat <= -50.0;
        if (isNordic || isHighNorthAmerica || isSiberiaBoreal || isExtremeSouth || (absLat >= 60.0))
            return BorealNordic;

        // 4. Pacific Northwest / Alpine (Idaho/Coeur d'Alene, WA/OR inland, BC, Rockies, Alps)
        bool isPnwInland = lat >= 41.5 && lat <= 53.5 && lon >= -124.5 && lon <= -110.5;
        bool isRockies = lat >= 36.5 && lat <= 52.0 && lon >= -114.5 && lon <= -104.5 && elevationMeters >= 1150.0;
        bool isEuropeanAlps = lat >= 43.8 && lat <= 48.3 && lon >= 5.5 && lon <= 16.5 && elevationMeters >= 650.0;
        bool isSierraCascades = lat >= 36.5 && lat <= 43.0 && lon >= -123.5 && lon <= -118.0 && elevationMeters >= 850.0;
        bool isHighMountain = elevationMeters >= 1350.0 && absLat >= 32.0 && absLat <= 57.0;
        if (isPnwInland || isRockies || isEuropeanAlps || isSierraCascades || isHighMountain || alpineTags >= 2)
            return PacificNorthwestAlpine;

        // 5. Southeast / Subtropical (Florida, Gulf Coast, Carolinas/Georgia coastal plain, Hawaii, Caribbean, tropical Asia/Americas)
        bool isUsSoutheast = lat >= 24.0 && lat <= 34.0 && lon >= -97.5 && lon <= -75.0;
        bool isHawaii = lat >= 18.8 && lat <= 22.3 && lon >= -160.5 && lon <= -154.5;
        bool isHumidTropics = absLat <= 25.0;
        bool isSubtropicalAsia = lat >= 18.0 && lat <= 33.5 && lon >= 100.0 && lon <= 142.0;
        if (isUsSoutheast || isHawaii || isHumidTropics || isSubtropicalAsia)
            return SoutheastSubtropical;

        // 6. Default: Temperate Parkland (Midwest, Northeast, Europe, East Asia temperate, Southern temperate)
        return TemperateParkland;
    }

    public static string PickSpecies(string biomeId, double roll01, bool isWaterShoreline = false)
    {
        var profile = GetProfile(biomeId);
        if (isWaterShoreline && profile.AllowWillowsNearWater)
            return "weeping_willow";
        double accum = 0.0;
        double clamped = Math.Clamp(roll01, 0.0, 0.999999);
        for (int i = 0; i < profile.TreeWeights.Length; i++)
        {
            accum += profile.TreeWeights[i].Weight;
            if (clamped < accum)
                return profile.TreeWeights[i].Species;
        }
        return profile.TreeWeights.Length > 0 ? profile.TreeWeights[0].Species : "white_oak";
    }
}

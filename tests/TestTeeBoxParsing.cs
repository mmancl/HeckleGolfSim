using System;
using System.Collections.Generic;
using System.Linq;
using Godot;
using HeckleLinks.Courses;

public partial class TestTeeBoxParsing : Node
{
    public bool Passed { get; private set; } = false;

    public override void _Ready()
    {
        GD.Print("==================================================");
        GD.Print("Running OSM Tee Box & Color Parsing Unit Tests");
        GD.Print("==================================================");

        TestParseHoleRefs();
        TestParseTeeColors();
        TestTeeDistancesAndPlacement();
        TestLegacyTeeFallbacksWithoutDistances();
        TestUncoloredTeesWithDistances();
        TestUncoloredTeesWithoutDistances();
        TestForwardTeeNotStolenByAdjacentHole();
        TestReferencedTeePriorityAndUnmatchedRefFallback();
        TestMissingDistColorPlacedAlongHolePath();

        Passed = true;
        GD.Print("==================================================");
        GD.Print("ALL TEE BOX & COLOR PARSING TESTS PASSED!");
        GD.Print("==================================================");
    }

    private static void TestParseHoleRefs()
    {
        GD.Print("\n--- Test 1: ParseHoleRefs ---");

        var r1 = OsmMapLoader.ParseHoleRefs("1");
        if (r1.Count != 1 || r1[0] != "1")
            throw new Exception($"Expected ['1'], got [{string.Join(", ", r1)}]");

        var r2 = OsmMapLoader.ParseHoleRefs("1;2; 3");
        if (r2.Count != 3 || r2[0] != "1" || r2[1] != "2" || r2[2] != "3")
            throw new Exception($"Expected ['1', '2', '3'], got [{string.Join(", ", r2)}]");

        var r3 = OsmMapLoader.ParseHoleRefs("hole 4/Hole 5");
        if (r3.Count != 2 || r3[0] != "4" || r3[1] != "5")
            throw new Exception($"Expected ['4', '5'], got [{string.Join(", ", r3)}]");

        var r4 = OsmMapLoader.ParseHoleRefs("#9");
        if (r4.Count != 1 || r4[0] != "9")
            throw new Exception($"Expected ['9'], got [{string.Join(", ", r4)}]");

        GD.Print("  PASS: ParseHoleRefs correctly parsed multi-hole and formatted refs.");
    }

    private static void TestParseTeeColors()
    {
        GD.Print("\n--- Test 2: ParseTeeColors ---");

        // Semicolon multi-color tag (like Hilly Haven)
        var tags1 = new Dictionary<string, string> { { "tee", "blue;white" } };
        var c1 = OsmMapLoader.ParseTeeColors(tags1);
        if (c1.Count != 2 || !c1.Contains("Blue") || !c1.Contains("White"))
            throw new Exception($"Expected Blue and White, got [{string.Join(", ", c1)}]");

        // 4 colors semicolon-separated
        var tags2 = new Dictionary<string, string> { { "tee", "blue;white;gold;red" } };
        var c2 = OsmMapLoader.ParseTeeColors(tags2);
        if (c2.Count != 4 || !c2.Contains("Blue") || !c2.Contains("White") || !c2.Contains("Gold") || !c2.Contains("Red"))
            throw new Exception($"Expected Blue, White, Gold, Red, got [{string.Join(", ", c2)}]");

        // colour / color tags
        var tags3 = new Dictionary<string, string> { { "colour", "orange" } };
        var c3 = OsmMapLoader.ParseTeeColors(tags3);
        if (c3.Count != 1 || c3[0] != "Orange")
            throw new Exception($"Expected Orange, got [{string.Join(", ", c3)}]");

        var tags4 = new Dictionary<string, string> { { "tee:color", "green" } };
        var c4 = OsmMapLoader.ParseTeeColors(tags4);
        if (c4.Count != 1 || c4[0] != "Green")
            throw new Exception($"Expected Green, got [{string.Join(", ", c4)}]");

        // tee=yes with role
        var tags5 = new Dictionary<string, string> { { "tee", "yes" } };
        var c5 = OsmMapLoader.ParseTeeColors(tags5, "tee:gold");
        if (c5.Count != 1 || c5[0] != "Gold")
            throw new Exception($"Expected Gold, got [{string.Join(", ", c5)}]");

        // tee=yes with name fallback
        var tags6 = new Dictionary<string, string> { { "tee", "yes" }, { "name", "Black Tee Pad" } };
        var c6 = OsmMapLoader.ParseTeeColors(tags6);
        if (c6.Count != 1 || c6[0] != "Black")
            throw new Exception($"Expected Black, got [{string.Join(", ", c6)}]");

        // No tags fallback
        var tags7 = new Dictionary<string, string>();
        var c7 = OsmMapLoader.ParseTeeColors(tags7);
        if (c7.Count != 1 || c7[0] != "Blue")
            throw new Exception($"Expected fallback Blue, got [{string.Join(", ", c7)}]");

        // ParseExplicitTeeColors returns empty for untagged tees
        var explicitEmpty = OsmMapLoader.ParseExplicitTeeColors(tags7);
        if (explicitEmpty.Count != 0)
            throw new Exception($"Expected 0 explicit colors for untagged tee, got [{string.Join(", ", explicitEmpty)}]");

        // Suffix stripping ("White Tees", "Blue & White") and non-numeric ref ("White")
        var tags8 = new Dictionary<string, string> { { "tee", "White Tees" } };
        var c8 = OsmMapLoader.ParseExplicitTeeColors(tags8);
        if (c8.Count != 1 || c8[0] != "White")
            throw new Exception($"Expected White from 'White Tees', got [{string.Join(", ", c8)}]");

        var tags9 = new Dictionary<string, string> { { "ref", "White" } };
        var c9 = OsmMapLoader.ParseExplicitTeeColors(tags9);
        if (c9.Count != 1 || c9[0] != "White")
            throw new Exception($"Expected White from ref='White', got [{string.Join(", ", c9)}]");

        GD.Print("  PASS: ParseTeeColors correctly extracted single and multi-color tees.");
    }

    private static void TestTeeDistancesAndPlacement()
    {
        GD.Print("\n--- Test 3: Tee distances and placement ---");

        var distances = OsmMapLoader.ParseTeeDistances(new Dictionary<string, string>
        {
            { "dist:blue", "440" },
            { "dist:white", "128 m" }
        });
        if (Math.Abs(distances["Blue"] - 402.336f) > 0.01f)
            throw new Exception($"Unitless dist:blue should parse as 440 yards, got {distances["Blue"]} meters");
        if (Math.Abs(distances["White"] - 128f) > 0.01f)
            throw new Exception($"Explicit meter dist:white should remain 128 meters, got {distances["White"]}");

        var holePath = new List<float[]>
        {
            new[] { 0f, 0f },
            new[] { 0f, 100f },
            new[] { 100f, 100f }
        };
        var target = OsmMapLoader.GetPointAtDistanceFromHoleEnd(holePath, 50f);
        if (target.DistanceTo(new Vector2(50f, 100f)) > 0.01f)
            throw new Exception($"Distance should be measured backward from the hole end, got {target}");

        var teePolygon = new[]
        {
            new Vector2(40f, 90f),
            new Vector2(60f, 90f),
            new Vector2(60f, 110f),
            new Vector2(40f, 110f)
        };
        var closestTeePoint = OsmMapLoader.GetClosestPointInPolygon(new Vector2(20f, 100f), teePolygon);
        if (closestTeePoint.DistanceTo(new Vector2(40f, 100f)) > 0.01f)
            throw new Exception($"Tee placement should project to the closest point inside its color polygon, got {closestTeePoint}");
        if (OsmMapLoader.GetDistanceToTeeCandidate(new Vector2(50f, 100f), new Vector2(0f, 0f), teePolygon) > 0.01f)
            throw new Exception("An unreferenced tee inside an existing tee polygon should match that tee area by proximity.");

        GD.Print("  PASS: dist:* units, backward path measurement, and tee-area projection.");
    }

    private static void TestLegacyTeeFallbacksWithoutDistances()
    {
        GD.Print("\n--- Test 4: Legacy tee fallbacks without distance tags ---");

        var hole = new OsmMapLoader.HoleConfig
        {
            HoleLocation = new[] { 100f, 0f },
            TeeBoxes = new Dictionary<string, float[]>
            {
                { "Gold", new[] { 0f, 0f } },
                { "Orange", new[] { 80f, 0f } }
            }
        };
        OsmMapLoader.ApplyLegacyTeeFallbacks(hole);

        if (hole.TeeBoxes["Blue"][0] != 0f || hole.TeeBoxes["White"][0] != 0f)
            throw new Exception("Without dist:* tags, Blue and White should retain the legacy fallback tee.");
        if (hole.TeeBoxes["Red"][0] != 80f)
            throw new Exception("Without dist:* tags, Red should retain the legacy tee closest to the pin.");

        GD.Print("  PASS: Legacy standard-color tee fallbacks remain active without dist:* tags.");
    }

    private static void TestUncoloredTeesWithDistances()
    {
        GD.Print("\n--- Test 5: Uncolored golf=tee polygons matched to dist:* tags ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "1",
                HoleLocation = new[] { 0f, 400f },
                HolePath = new List<float[]> { new[] { 0f, 0f }, new[] { 0f, 400f } },
                TeeDistancesMeters = new Dictionary<string, float>(StringComparer.OrdinalIgnoreCase)
                {
                    ["Blue"] = 380f,
                    ["White"] = 350f,
                    ["Red"] = 300f
                }
            }
        };

        var unreferenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            new() { Location = new Vector2(0f, 20f) },  // 380m from pin
            new() { Location = new Vector2(0f, 50f) },  // 350m from pin
            new() { Location = new Vector2(0f, 100f) }  // 300m from pin
        };

        OsmMapLoader.ResolveHoleTeeBoxes(holeInfo, new List<OsmMapLoader.TeeCandidateInput>(), unreferenced);
        var tees = holeInfo["Hole 01"].TeeBoxes;

        if (!tees.ContainsKey("Blue") || !tees.ContainsKey("White") || !tees.ContainsKey("Red"))
            throw new Exception($"Expected Blue, White, and Red tees, got [{string.Join(", ", tees.Keys)}]");
        if (Math.Abs(tees["Blue"][1] - 20f) > 0.1f)
            throw new Exception($"Expected Blue at y=20, got y={tees["Blue"][1]}");
        if (Math.Abs(tees["White"][1] - 50f) > 0.1f)
            throw new Exception($"Expected White at y=50, got y={tees["White"][1]}");
        if (Math.Abs(tees["Red"][1] - 100f) > 0.1f)
            throw new Exception($"Expected Red at y=100, got y={tees["Red"][1]}");

        GD.Print("  PASS: Uncolored tee boxes matched accurately to Blue/White/Red distances.");
    }

    private static void TestUncoloredTeesWithoutDistances()
    {
        GD.Print("\n--- Test 6: Multiple uncolored tees without dist:* assigned back-to-front ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "1",
                HoleLocation = new[] { 0f, 400f },
                HolePath = new List<float[]> { new[] { 0f, 0f }, new[] { 0f, 400f } }
            }
        };

        var unreferenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            new() { Location = new Vector2(0f, 100f) }, // front
            new() { Location = new Vector2(0f, 10f) },  // back
            new() { Location = new Vector2(0f, 50f) }   // middle
        };

        OsmMapLoader.ResolveHoleTeeBoxes(holeInfo, new List<OsmMapLoader.TeeCandidateInput>(), unreferenced);
        var tees = holeInfo["Hole 01"].TeeBoxes;

        if (Math.Abs(tees["Blue"][1] - 10f) > 0.1f)
            throw new Exception($"Expected Blue at back tee y=10, got y={tees["Blue"][1]}");
        if (Math.Abs(tees["White"][1] - 50f) > 0.1f)
            throw new Exception($"Expected White at middle tee y=50, got y={tees["White"][1]}");
        if (Math.Abs(tees["Red"][1] - 100f) > 0.1f)
            throw new Exception($"Expected Red at front tee y=100, got y={tees["Red"][1]}");

        GD.Print("  PASS: Distinct uncolored tees assigned to Blue, White, Red back-to-front.");
    }

    private static void TestForwardTeeNotStolenByAdjacentHole()
    {
        GD.Print("\n--- Test 7: Forward White tee stays with its hole instead of adjacent hole ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "1",
                HoleLocation = new[] { 0f, 400f },
                HolePath = new List<float[]> { new[] { 0f, 0f }, new[] { 0f, 400f } }
            },
            ["Hole 10"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "10",
                HoleLocation = new[] { 25f, -350f },
                HolePath = new List<float[]> { new[] { 25f, 40f }, new[] { 25f, -350f } }
            }
        };

        // Hole 1's Blue tee at (0, 0), Hole 1's White tee 40m forward at (0, 40).
        // Note: (0, 40) is only 25m from Hole 10's start (25, 40), vs 40m from Hole 1's start (0, 0)!
        var unreferenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            new() { ExplicitColors = new List<string> { "Blue" }, Location = new Vector2(0f, 0f) },
            new() { ExplicitColors = new List<string> { "White" }, Location = new Vector2(0f, 40f) },
            new() { ExplicitColors = new List<string> { "Blue" }, Location = new Vector2(25f, 40f) },
            new() { ExplicitColors = new List<string> { "White" }, Location = new Vector2(25f, 10f) }
        };

        OsmMapLoader.ResolveHoleTeeBoxes(holeInfo, new List<OsmMapLoader.TeeCandidateInput>(), unreferenced);

        var h1White = holeInfo["Hole 01"].TeeBoxes["White"];
        if (Math.Abs(h1White[0] - 0f) > 0.1f || Math.Abs(h1White[1] - 40f) > 0.1f)
            throw new Exception($"Hole 01 White tee was stolen! Expected (0, 40), got ({h1White[0]}, {h1White[1]})");

        var h10White = holeInfo["Hole 10"].TeeBoxes["White"];
        if (Math.Abs(h10White[0] - 25f) > 0.1f || Math.Abs(h10White[1] - 10f) > 0.1f)
            throw new Exception($"Hole 10 White tee was overwritten! Expected (25, 10), got ({h10White[0]}, {h10White[1]})");

        GD.Print("  PASS: Forward White tee matched along hole corridor and was not stolen by adjacent hole.");
    }

    private static void TestReferencedTeePriorityAndUnmatchedRefFallback()
    {
        GD.Print("\n--- Test 8: Referenced tee priority & non-numeric ref fallback ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "1",
                HoleLocation = new[] { 0f, 350f },
                HolePath = new List<float[]> { new[] { 0f, 0f }, new[] { 0f, 350f } }
            }
        };

        var referenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            // Explicit ref="1" Blue tee at (0, 5)
            new() { HoleNum = "1", ExplicitColors = new List<string> { "Blue" }, Location = new Vector2(0f, 5f), IsReferenced = true },
            // Non-numeric ref="White" that won't match any hole number, should fall back to proximity instead of being dropped!
            new() { HoleNum = "White", ExplicitColors = new List<string> { "White" }, Location = new Vector2(0f, 45f), IsReferenced = true }
        };
        var unreferenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            // Unreferenced Blue tee nearby should NOT overwrite the explicitly referenced Blue tee
            new() { ExplicitColors = new List<string> { "Blue" }, Location = new Vector2(5f, 15f), IsReferenced = false }
        };

        OsmMapLoader.ResolveHoleTeeBoxes(holeInfo, referenced, unreferenced);
        var tees = holeInfo["Hole 01"].TeeBoxes;

        if (Math.Abs(tees["Blue"][1] - 5f) > 0.1f)
            throw new Exception($"Referenced Blue tee should take priority over unreferenced one; expected y=5, got y={tees["Blue"][1]}");
        if (!tees.ContainsKey("White") || Math.Abs(tees["White"][1] - 45f) > 0.1f)
            throw new Exception($"Tee with unmatched ref='White' should fall back to proximity; expected y=45, got {(tees.ContainsKey("White") ? tees["White"][1].ToString() : "MISSING")}");

        GD.Print("  PASS: Referenced tee took priority and unmatched ref fell back to proximity.");
    }

    private static void TestMissingDistColorPlacedAlongHolePath()
    {
        GD.Print("\n--- Test 9: Missing dist:<color> placed along hole path instead of omitted ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                OriginalRef = "1",
                HoleLocation = new[] { 0f, 400f },
                HolePath = new List<float[]> { new[] { 0f, 0f }, new[] { 0f, 400f } },
                TeeDistancesMeters = new Dictionary<string, float>(StringComparer.OrdinalIgnoreCase)
                {
                    ["Blue"] = 390f,
                    ["White"] = 350f
                }
            }
        };

        // Only Blue tee box is mapped in OSM, but dist:white=350m is specified on the hole
        var referenced = new List<OsmMapLoader.TeeCandidateInput>
        {
            new() { HoleNum = "1", ExplicitColors = new List<string> { "Blue" }, Location = new Vector2(0f, 10f), IsReferenced = true }
        };

        OsmMapLoader.ResolveHoleTeeBoxes(holeInfo, referenced, new List<OsmMapLoader.TeeCandidateInput>());
        var tees = holeInfo["Hole 01"].TeeBoxes;

        if (!tees.ContainsKey("White"))
            throw new Exception("White tee specified by dist:white must not be omitted from TeeBoxes!");
        if (Math.Abs(tees["White"][1] - 50f) > 0.1f)
            throw new Exception($"Expected White placed along hole path at y=50, got y={tees["White"][1]}");

        GD.Print("  PASS: Missing dist:white tee placed accurately along hole path.");
    }
}

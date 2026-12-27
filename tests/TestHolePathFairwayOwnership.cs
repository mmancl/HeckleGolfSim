using System;
using System.Collections.Generic;
using Godot;
using HeckleLinks.Courses;

public partial class TestHolePathFairwayOwnership : Node
{
    public override void _Ready()
    {
        GD.Print("==================================================");
        GD.Print("Running Hole Path Fairway Ownership Tests");
        GD.Print("==================================================");

        TestParallelAdjacentHolesDoNotCrossSnap();
        TestOwnFairwayDoglegAndNarrowGuard();
        TestSharedDoubleFairway();
        TestUnownedFairwayFallback();
        TestPar3UnchangedAndDegenerateSafe();

        GD.Print("==================================================");
        GD.Print("ALL HOLE PATH FAIRWAY OWNERSHIP TESTS PASSED!");
        GD.Print("==================================================");
    }

    private static OsmMapLoader.ExclusionPolygon MakeRect(float minX, float minZ, float maxX, float maxZ)
    {
        return new OsmMapLoader.ExclusionPolygon(
            new[]
            {
                new Vector2(minX, minZ),
                new Vector2(maxX, minZ),
                new Vector2(maxX, maxZ),
                new Vector2(minX, maxZ)
            },
            "fairway"
        );
    }

    private static void TestParallelAdjacentHolesDoNotCrossSnap()
    {
        GD.Print("\n--- Test 1: Parallel Adjacent Holes Do Not Cross-Snap (Coeur d'Alene Hole 1 / 18) ---");

        // Modeled directly on Coeur d'Alene Resort Hole 1 and adjacent Hole 18
        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                Par = 5,
                HolePath = new List<float[]>
                {
                    new[] { 0.0f, 0.0f },
                    new[] { -45.7f, -272.2f },
                    new[] { 4.5f, -461.1f }
                }
            },
            ["Hole 18"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]>
                {
                    new[] { 40.2f, -477.4f },
                    new[] { 20.4f, -266.2f },
                    new[] { 43.0f, -63.4f }
                }
            }
        };

        var fwHole1 = MakeRect(-55.0f, -430.0f, -15.0f, -190.0f);
        var fwHole18 = MakeRect(-1.7f, -348.3f, 72.1f, -69.2f);
        var fairways = new List<OsmMapLoader.ExclusionPolygon> { fwHole1, fwHole18 };

        OsmMapLoader.AdjustHolePathsToOwnFairways(holeInfo, fairways);

        var h1 = holeInfo["Hole 01"].HolePath;
        if (h1.Count != 5)
            throw new Exception($"Expected 5 points on Hole 01, got {h1.Count}");

        // Point i=1 is in the rough before Hole 1's fairway starts; it must NOT snap right into Hole 18's fairway (X >= -1.7)
        if (h1[1][0] > -10.0f)
            throw new Exception($"Hole 01 p[1] snapped into Hole 18's fairway: ({h1[1][0]:F1}, {h1[1][1]:F1})");

        // Point i=1 of Hole 18 must NOT snap left into Hole 1's fairway (X <= -15.0)
        var h18 = holeInfo["Hole 18"].HolePath;
        if (h18[1][0] < 10.0f)
            throw new Exception($"Hole 18 p[1] snapped into Hole 1's fairway: ({h18[1][0]:F1}, {h18[1][1]:F1})");

        GD.Print($"  PASS: Hole 01 p[1]=({h1[1][0]:F1}, {h1[1][1]:F1}), Hole 18 p[1]=({h18[1][0]:F1}, {h18[1][1]:F1})");
    }

    private static void TestOwnFairwayDoglegAndNarrowGuard()
    {
        GD.Print("\n--- Test 2: Own Fairway Snap & Narrow Fairway Overshoot Guard ---");

        // Narrow 6m-wide fairway belonging to Hole 01; path clips near its edge at i=1
        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]>
                {
                    new[] { 0.0f, 0.0f },
                    new[] { 0.0f, -200.0f },
                    new[] { 0.0f, -400.0f }
                }
            }
        };

        // Fairway lies at X in [6, 12], overlapping the second half via a bend at Z in [-320, -250]
        var poly = new[]
        {
            new Vector2(6.0f, -80.0f),
            new Vector2(12.0f, -80.0f),
            new Vector2(12.0f, -240.0f),
            new Vector2(5.0f, -260.0f),
            new Vector2(5.0f, -340.0f),
            new Vector2(-5.0f, -340.0f),
            new Vector2(-5.0f, -240.0f),
            new Vector2(6.0f, -230.0f)
        };
        var fairways = new List<OsmMapLoader.ExclusionPolygon>
        {
            new OsmMapLoader.ExclusionPolygon(poly, "fairway")
        };

        OsmMapLoader.AdjustHolePathsToOwnFairways(holeInfo, fairways);

        var p1 = holeInfo["Hole 01"].HolePath[1];
        var p1v = new Vector2(p1[0], p1[1]);
        if (!OsmMapLoader.PointInPolygon(p1v, poly))
            throw new Exception($"Expected Hole 01 p[1] ({p1[0]:F1}, {p1[1]:F1}) to stay inside its narrow fairway without overshooting");

        GD.Print($"  PASS: Narrow own-fairway snap stayed inside polygon at ({p1[0]:F1}, {p1[1]:F1})");
    }

    private static void TestSharedDoubleFairway()
    {
        GD.Print("\n--- Test 3: Shared Double Fairway Preserved For Both Holes ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]> { new[] { -20.0f, 0.0f }, new[] { -20.0f, -400.0f } }
            },
            ["Hole 18"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]> { new[] { 20.0f, -400.0f }, new[] { 20.0f, 0.0f } }
            }
        };

        var sharedFw = MakeRect(-40.0f, -350.0f, 40.0f, -50.0f);
        OsmMapLoader.AdjustHolePathsToOwnFairways(holeInfo, new List<OsmMapLoader.ExclusionPolygon> { sharedFw });

        var h1 = holeInfo["Hole 01"].HolePath;
        var h18 = holeInfo["Hole 18"].HolePath;
        if (Mathf.Abs(h1[1][0] - (-20.0f)) > 0.1f || Mathf.Abs(h18[1][0] - 20.0f) > 0.1f)
            throw new Exception("Shared double fairway altered paths unexpectedly");

        GD.Print("  PASS: Both holes keep clean parallel lines on shared double fairway.");
    }

    private static void TestUnownedFairwayFallback()
    {
        GD.Print("\n--- Test 4: Unowned Fairway Fallback Respects Proximity To Other Holes ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 01"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]> { new[] { 0.0f, 0.0f }, new[] { 0.0f, -400.0f } }
            },
            ["Hole 02"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]> { new[] { 40.0f, 0.0f }, new[] { 40.0f, -400.0f } }
            }
        };

        // Unowned fairway is at X=[26, 38] (closer to Hole 02), plus another unowned fairway far left at X=[-28, -14] (only near Hole 01)
        var fwNearOther = MakeRect(26.0f, -250.0f, 38.0f, -150.0f);
        var fwOnlySelf = MakeRect(-28.0f, -250.0f, -14.0f, -150.0f);
        OsmMapLoader.AdjustHolePathsToOwnFairways(holeInfo, new List<OsmMapLoader.ExclusionPolygon> { fwNearOther, fwOnlySelf });

        var h1p2 = holeInfo["Hole 01"].HolePath[2];
        if (h1p2[0] > 0.0f)
            throw new Exception($"Hole 01 should not snap toward Hole 02's side; got X={h1p2[0]:F1}");
        if (!OsmMapLoader.PointInPolygon(new Vector2(h1p2[0], h1p2[1]), fwOnlySelf.Polygon))
            throw new Exception($"Hole 01 should snap onto its own nearby unowned fairway; got ({h1p2[0]:F1}, {h1p2[1]:F1})");

        GD.Print($"  PASS: Unowned fairway fallback picked only self-side fairway at ({h1p2[0]:F1}, {h1p2[1]:F1})");
    }

    private static void TestPar3UnchangedAndDegenerateSafe()
    {
        GD.Print("\n--- Test 5: Par 3 Unchanged & Zero-Length Path Safe ---");

        var holeInfo = new Dictionary<string, OsmMapLoader.HoleConfig>
        {
            ["Hole 03"] = new OsmMapLoader.HoleConfig
            {
                Par = 3,
                HolePath = new List<float[]> { new[] { 0.0f, 0.0f }, new[] { 0.0f, -150.0f } }
            },
            ["Hole 04"] = new OsmMapLoader.HoleConfig
            {
                Par = 4,
                HolePath = new List<float[]> { new[] { 5.0f, 5.0f }, new[] { 5.0f, 5.0f } }
            }
        };

        var fw = MakeRect(20.0f, -120.0f, 40.0f, -20.0f);
        OsmMapLoader.AdjustHolePathsToOwnFairways(holeInfo, new List<OsmMapLoader.ExclusionPolygon> { fw });

        if (holeInfo["Hole 03"].HolePath.Count != 2)
            throw new Exception("Par 3 HolePath should remain untouched");

        GD.Print("  PASS: Par 3 untouched and zero-length segment handled safely.");
    }
}

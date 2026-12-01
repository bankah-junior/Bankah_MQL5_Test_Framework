//+------------------------------------------------------------------+
//| Test_Coverage.mqh - tests for the coverage tracker itself        |
//+------------------------------------------------------------------+
#include <Bankah/Test/BankahTest.mqh>

void Coverage_PercentIsCoveredPointsOverDefinedPoints()
{
   CCoverageTracker tracker;
   tracker.DefinePoint(0, "A.mqh", "First", COVERAGE_KIND_FUNCTION, 1);
   tracker.DefinePoint(1, "A.mqh", "Second", COVERAGE_KIND_FUNCTION, 5);
   tracker.DefinePoint(2, "A.mqh", "Second", COVERAGE_KIND_BRANCH, 6);
   tracker.DefinePoint(3, "A.mqh", "Second", COVERAGE_KIND_BRANCH, 8);
   tracker.RecordHit(0);
   tracker.RecordHit(2);

   AssertEqualsLong(4, tracker.GetDefinedPointCount(), "defined points");
   AssertEqualsLong(2, tracker.GetCoveredPointCount(), "covered points");
   AssertEqualsDouble(50.0, tracker.GetCoveragePercent(), 0.000001, "overall percent");
}

void Coverage_CountsFunctionsAndBranchesSeparately()
{
   CCoverageTracker tracker;
   tracker.DefinePoint(0, "A.mqh", "First", COVERAGE_KIND_FUNCTION, 1);
   tracker.DefinePoint(1, "A.mqh", "First", COVERAGE_KIND_BRANCH, 2);
   tracker.RecordHit(0);

   AssertEqualsLong(1, tracker.GetPointCountByKind(COVERAGE_KIND_FUNCTION, true), "covered functions");
   AssertEqualsLong(1, tracker.GetPointCountByKind(COVERAGE_KIND_BRANCH, false), "all branches");
   AssertEqualsLong(0, tracker.GetPointCountByKind(COVERAGE_KIND_BRANCH, true), "covered branches");
}

void Coverage_HitRecordedBeforeDefinitionStillCounts()
{
   CCoverageTracker tracker;
   tracker.RecordHit(5);
   tracker.RecordHit(5);
   tracker.DefinePoint(5, "A.mqh", "Late", COVERAGE_KIND_FUNCTION, 10);

   AssertEqualsLong(2, tracker.GetHitCount(5), "hit count");
   AssertEqualsLong(1, tracker.GetDefinedPointCount(), "only the defined point counts");
   AssertEqualsLong(1, tracker.GetCoveredPointCount(), "covered");
}

void Coverage_ResetHitsKeepsDefinitions()
{
   CCoverageTracker tracker;
   tracker.DefinePoint(0, "A.mqh", "First", COVERAGE_KIND_FUNCTION, 1);
   tracker.RecordHit(0);
   tracker.ResetHits();

   AssertEqualsLong(0, tracker.GetHitCount(0), "hits cleared");
   AssertEqualsLong(1, tracker.GetDefinedPointCount(), "definition kept");
}

void Coverage_EmptyTrackerReportsZeroPercent()
{
   CCoverageTracker tracker;
   AssertEqualsDouble(0.0, tracker.GetCoveragePercent(), 0.000001, "no points");
}

void RegisterCoverageTests()
{
   CTestSuite *suite = new CTestSuite("CoverageTracker");
   suite.AddTest("percent is covered points over defined points", Coverage_PercentIsCoveredPointsOverDefinedPoints);
   suite.AddTest("counts functions and branches separately", Coverage_CountsFunctionsAndBranchesSeparately);
   suite.AddTest("hit recorded before definition still counts", Coverage_HitRecordedBeforeDefinitionStillCounts);
   suite.AddTest("reset hits keeps definitions", Coverage_ResetHitsKeepsDefinitions);
   suite.AddTest("empty tracker reports zero percent", Coverage_EmptyTrackerReportsZeroPercent);
   g_testRunner.AddSuite(suite);
}

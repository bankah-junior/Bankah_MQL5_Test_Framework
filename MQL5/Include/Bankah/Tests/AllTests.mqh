//+------------------------------------------------------------------+
//| AllTests.mqh - register every suite here                         |
//+------------------------------------------------------------------+
#include <Bankah/Test/BankahTest.mqh>

// --- one include per test file ---
#include <Bankah/Tests/Test_StopLoss.mqh>
#include <Bankah/Tests/Test_TradeManager.mqh>
#include <Bankah/Tests/Test_Fixtures.mqh>
#include <Bankah/Tests/Test_Coverage.mqh>

// filter                : only run tests whose "Suite.test name" contains this text ("" = all)
// htmlReportFile        : self-contained HTML report ("" = none)
// coverageDataFile      : where to save coverage counters for the report tool ("" = don't save)
// minimumCoveragePercent: fail the run below this coverage (0 = no limit; needs instrumented code)
bool RunAllTests(const string filter = "",
                 const string textReportFile = "",
                 const string junitXmlReportFile = "",
                 const string htmlReportFile = "",
                 const string coverageDataFile = "",
                 const double minimumCoveragePercent = 0.0)
{
   g_testRunner.ClearSuites();
   g_testRunner.SetFilter(filter);
   g_testRunner.SetMinimumCoveragePercent(minimumCoveragePercent);

   // --- one call per test file ---
   RegisterStopLossTests();
   RegisterTradeManagerTests();
   RegisterFixtureTests();
   RegisterCoverageTests();

   bool allPassed = g_testRunner.RunAll();

   if(textReportFile != "")     g_testRunner.WriteTextReport(textReportFile);
   if(junitXmlReportFile != "") g_testRunner.WriteJUnitXmlReport(junitXmlReportFile);
   if(htmlReportFile != "")     g_testRunner.WriteHtmlReport(htmlReportFile);
   if(coverageDataFile != "")   g_testRunner.WriteCoverageData(coverageDataFile);
   return allPassed;
}

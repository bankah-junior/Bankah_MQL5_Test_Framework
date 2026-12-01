//+------------------------------------------------------------------+
//| RunAllTestsEA.mq5 - Strategy Tester regression runner            |
//| OnTester() returns the number of failed tests (0 = all passed).  |
//| In the tester: Optimization = disabled; tests do not depend on   |
//| price data, so any model works.                                  |
//+------------------------------------------------------------------+
#include <Bankah/Tests/AllTests.mqh>

input string InpFilter                = "";                         // Only run tests containing this text
input string InpTextReport            = "bankah_test_report.txt";   // Text report (Common\Files), "" = none
input string InpJUnitXmlReport        = "bankah_test_report.xml";   // JUnit XML (Common\Files), "" = none
input string InpHtmlReport            = "bankah_test_report.html";  // HTML report (Common\Files), "" = none
input string InpCoverageDataFile      = "bankah_coverage.csv";      // Coverage counters (Common\Files), "" = none
input double InpMinimumCoveragePercent = 0.0;                       // Fail below this coverage (0 = off)

bool g_finished = false;

int OnInit()
{
   RunAllTests(InpFilter, InpTextReport, InpJUnitXmlReport, InpHtmlReport, InpCoverageDataFile, InpMinimumCoveragePercent);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   if(g_finished) return;
   g_finished = true;
   ExpertRemove();            // tests already ran in OnInit; end the run
}

double OnTester()
{
   return (double)g_testRunner.FailedCount();
}

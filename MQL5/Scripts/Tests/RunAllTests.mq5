//+------------------------------------------------------------------+
//| RunAllTests.mq5 - run from a chart; results in the Experts tab   |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <Bankah/Tests/AllTests.mqh>

input string InpFilter                = "";                         // Only run tests containing this text
input string InpTextReport            = "bankah_test_report.txt";   // Text report (Common\Files), "" = none
input string InpJUnitXmlReport        = "bankah_test_report.xml";   // JUnit XML (Common\Files), "" = none
input string InpHtmlReport            = "bankah_test_report.html";  // HTML report (Common\Files), "" = none
input string InpCoverageDataFile      = "bankah_coverage.csv";      // Coverage counters (Common\Files), "" = none
input double InpMinimumCoveragePercent = 0.0;                       // Fail below this coverage (0 = off)

void OnStart()
{
   RunAllTests(InpFilter, InpTextReport, InpJUnitXmlReport, InpHtmlReport, InpCoverageDataFile, InpMinimumCoveragePercent);
}

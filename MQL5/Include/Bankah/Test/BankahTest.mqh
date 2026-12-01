//+------------------------------------------------------------------+
//| BankahTest.mqh  -  JUnit-style testing framework for MQL5  v2.2  |
//|                                                                  |
//|  CTestSuite   : groups tests, with BeforeAll/AfterAll and        |
//|                 BeforeEach/AfterEach hooks                       |
//|  CTestRunner  : runs suites, filters, times, reports (text/XML)  |
//|  Assert...()  : global assertion functions (expected, actual)    |
//|  Coverage     : prints/enforces coverage when the code under     |
//|                 test was instrumented by bankah_coverage.py      |
//|                                                                  |
//|  MQL5 has no exceptions, so a failed assertion cannot abort the  |
//|  test. Every assertion returns bool; use                         |
//|      if(!AssertTrue(...)) return;                                |
//|  when later lines depend on it.                                  |
//+------------------------------------------------------------------+
#ifndef BANKAH_TEST_MQH
#define BANKAH_TEST_MQH

#define BANKAH_TEST_VERSION "2.2.0"

#include <Bankah/Test/BankahCoverage.mqh>
#include <Bankah/Test/BankahCoverageManifest.mqh>
#include <Bankah/Test/BankahHtmlReport.mqh>

typedef void (*TestFunction)(void);

enum ENUM_TEST_STATUS
{
   TEST_STATUS_PASSED  = 0,
   TEST_STATUS_FAILED  = 1,
   TEST_STATUS_SKIPPED = 2
};

struct STestResult
{
   string suiteName;
   string testName;
   int    status;
   string message;
   ulong  durationMicros;
};

//+------------------------------------------------------------------+
//| One registered test                                              |
//+------------------------------------------------------------------+
class CTestCase
{
private:
   string       m_name;
   TestFunction m_function;
   bool         m_ignored;
   string       m_ignoreReason;

public:
   CTestCase(const string name, TestFunction testFunction,
             const bool ignored = false, const string ignoreReason = "")
   {
      m_name         = name;
      m_function     = testFunction;
      m_ignored      = ignored;
      m_ignoreReason = ignoreReason;
   }

   string Name() const         { return m_name; }
   bool   IsIgnored() const    { return m_ignored; }
   string IgnoreReason() const { return m_ignoreReason; }
   void   Execute()            { m_function(); }
};

//+------------------------------------------------------------------+
//| A group of tests with shared setup/teardown (like a JUnit class) |
//+------------------------------------------------------------------+
class CTestSuite
{
private:
   string       m_name;
   CTestCase   *m_cases[];
   TestFunction m_beforeAll;
   TestFunction m_afterAll;
   TestFunction m_beforeEach;
   TestFunction m_afterEach;
   bool         m_hasBeforeAll;
   bool         m_hasAfterAll;
   bool         m_hasBeforeEach;
   bool         m_hasAfterEach;

public:
   CTestSuite(const string name)
   {
      m_name          = name;
      m_hasBeforeAll  = false;
      m_hasAfterAll   = false;
      m_hasBeforeEach = false;
      m_hasAfterEach  = false;
   }

   ~CTestSuite()
   {
      for(int i = 0; i < ArraySize(m_cases); i++)
         delete m_cases[i];
   }

   string Name() const { return m_name; }

   //--- configuration (each returns the suite so calls can be chained)
   CTestSuite *BeforeAll(TestFunction hook)  { m_beforeAll  = hook; m_hasBeforeAll  = true; return GetPointer(this); }
   CTestSuite *AfterAll(TestFunction hook)   { m_afterAll   = hook; m_hasAfterAll   = true; return GetPointer(this); }
   CTestSuite *BeforeEach(TestFunction hook) { m_beforeEach = hook; m_hasBeforeEach = true; return GetPointer(this); }
   CTestSuite *AfterEach(TestFunction hook)  { m_afterEach  = hook; m_hasAfterEach  = true; return GetPointer(this); }

   CTestSuite *AddTest(const string testName, TestFunction testFunction)
   {
      int n = ArraySize(m_cases);
      ArrayResize(m_cases, n + 1);
      m_cases[n] = new CTestCase(testName, testFunction);
      return GetPointer(this);
   }

   // Registered but not executed; shows up as SKIPPED with the reason.
   CTestSuite *AddIgnoredTest(const string testName, TestFunction testFunction, const string reason)
   {
      int n = ArraySize(m_cases);
      ArrayResize(m_cases, n + 1);
      m_cases[n] = new CTestCase(testName, testFunction, true, reason);
      return GetPointer(this);
   }

   //--- used by the runner
   int        TestCount() const { return ArraySize(m_cases); }
   CTestCase *TestAt(const int index) { return m_cases[index]; }

   void RunBeforeAll()  { if(m_hasBeforeAll)  m_beforeAll(); }
   void RunAfterAll()   { if(m_hasAfterAll)   m_afterAll(); }
   void RunBeforeEach() { if(m_hasBeforeEach) m_beforeEach(); }
   void RunAfterEach()  { if(m_hasAfterEach)  m_afterEach(); }
};

//+------------------------------------------------------------------+
//| Runs suites, records results, prints and writes reports          |
//+------------------------------------------------------------------+
class CTestRunner
{
private:
   CTestSuite *m_suites[];
   STestResult m_results[];
   string      m_filter;
   ulong       m_totalMicros;
   int         m_assertionCount;
   int         m_assertionsOutsideTests;
   double      m_minimumCoveragePercent;

   // state of the test currently executing
   bool   m_testInProgress;
   string m_currentSuite;
   string m_currentTest;
   string m_currentFailures;
   int    m_currentFailureCount;
   ulong  m_currentStartMicros;

   //--- helpers
   static string XmlEscape(const string value)
   {
      string s = value;
      StringReplace(s, "&", "&amp;");
      StringReplace(s, "<", "&lt;");
      StringReplace(s, ">", "&gt;");
      StringReplace(s, "\"", "&quot;");
      StringReplace(s, "\r", "");
      StringReplace(s, "\n", "&#10;");
      return s;
   }

   static void WriteLine(const int handle, const string text)
   {
      FileWriteString(handle, text + "\r\n");
   }

   static string StatusLabel(const int status)
   {
      if(status == TEST_STATUS_PASSED)  return "PASS";
      if(status == TEST_STATUS_FAILED)  return "FAIL";
      return "SKIP";
   }

   bool MatchesFilter(const string suiteName, const string testName) const
   {
      if(m_filter == "") return true;
      string haystack = suiteName + "." + testName;
      string needle   = m_filter;
      StringToLower(haystack);
      StringToLower(needle);
      return StringFind(haystack, needle) >= 0;
   }

   void AddResult(const string suiteName, const string testName, const int status,
                  const string message, const ulong micros)
   {
      int n = ArraySize(m_results);
      ArrayResize(m_results, n + 1);
      m_results[n].suiteName      = suiteName;
      m_results[n].testName       = testName;
      m_results[n].status         = status;
      m_results[n].message        = message;
      m_results[n].durationMicros = micros;
   }

   void BeginTest(const string suiteName, const string testName)
   {
      m_currentSuite        = suiteName;
      m_currentTest         = testName;
      m_currentFailures     = "";
      m_currentFailureCount = 0;
      m_testInProgress      = true;
      m_currentStartMicros  = GetMicrosecondCount();
   }

   void FinishTest()
   {
      ulong micros = GetMicrosecondCount() - m_currentStartMicros;
      int status = (m_currentFailureCount > 0) ? TEST_STATUS_FAILED : TEST_STATUS_PASSED;
      AddResult(m_currentSuite, m_currentTest, status, m_currentFailures, micros);
      Print(StatusLabel(status), ": ", m_currentSuite, " > ", m_currentTest,
            StringFormat(" (%.2f ms)", micros / 1000.0));
      m_testInProgress = false;
   }

   void RunSuiteHook(CTestSuite *suite, const bool isBeforeAll)
   {
      BeginTest(suite.Name(), isBeforeAll ? "[BeforeAll]" : "[AfterAll]");
      if(isBeforeAll) suite.RunBeforeAll();
      else            suite.RunAfterAll();
      if(m_currentFailureCount > 0) FinishTest();   // a failing hook is reported
      else                          m_testInProgress = false;
   }

   void RunSuite(CTestSuite *suite)
   {
      int count = suite.TestCount();
      bool selected[];
      ArrayResize(selected, count);
      int selectedCount = 0;
      for(int i = 0; i < count; i++)
      {
         selected[i] = MatchesFilter(suite.Name(), suite.TestAt(i).Name());
         if(selected[i]) selectedCount++;
      }
      if(selectedCount == 0) return;

      Print("--- Suite: ", suite.Name(), " ---");
      RunSuiteHook(suite, true);

      for(int i = 0; i < count; i++)
      {
         if(!selected[i]) continue;
         CTestCase *testCase = suite.TestAt(i);

         if(testCase.IsIgnored())
         {
            AddResult(suite.Name(), testCase.Name(), TEST_STATUS_SKIPPED, testCase.IgnoreReason(), 0);
            Print("SKIP: ", suite.Name(), " > ", testCase.Name(), " (", testCase.IgnoreReason(), ")");
            continue;
         }

         BeginTest(suite.Name(), testCase.Name());
         suite.RunBeforeEach();
         testCase.Execute();
         suite.RunAfterEach();
         FinishTest();
      }

      RunSuiteHook(suite, false);
   }

   // Adds a failing result named "Coverage" when overall coverage is below the minimum.
   void CheckMinimumCoverage()
   {
      if(m_minimumCoveragePercent <= 0.0) return;
      if(g_coverage.GetDefinedPointCount() == 0)
      {
         Print("WARNING: a minimum coverage is set but the code is not instrumented; threshold ignored.");
         return;
      }
      double actual = g_coverage.GetCoveragePercent();
      bool   ok     = actual >= m_minimumCoveragePercent;
      string detail = StringFormat("overall coverage %.2f%% (minimum %.2f%%)", actual, m_minimumCoveragePercent);
      AddResult("Coverage", "overall coverage meets minimum", ok ? TEST_STATUS_PASSED : TEST_STATUS_FAILED,
                ok ? "" : detail, 0);
      Print(StatusLabel(ok ? TEST_STATUS_PASSED : TEST_STATUS_FAILED), ": Coverage > ", detail);
   }

public:
   CTestRunner()
   {
      m_filter                 = "";
      m_totalMicros            = 0;
      m_assertionCount         = 0;
      m_assertionsOutsideTests = 0;
      m_minimumCoveragePercent = 0.0;
      m_testInProgress         = false;
      m_currentFailureCount    = 0;
   }

   ~CTestRunner() { ClearSuites(); }

   //--- setup
   void AddSuite(CTestSuite *suite)   // the runner takes ownership
   {
      int n = ArraySize(m_suites);
      ArrayResize(m_suites, n + 1);
      m_suites[n] = suite;
   }

   void ClearSuites()
   {
      for(int i = 0; i < ArraySize(m_suites); i++)
         delete m_suites[i];
      ArrayResize(m_suites, 0);
      ArrayResize(m_results, 0);
   }

   // Only tests whose "Suite.test name" contains this text (case-insensitive) run.
   void SetFilter(const string text) { m_filter = text; }

   // Fails the run when instrumented code is covered less than this (0 = no limit).
   void SetMinimumCoveragePercent(const double percent) { m_minimumCoveragePercent = percent; }

   //--- execution
   bool RunAll()
   {
      ArrayResize(m_results, 0);
      m_assertionCount         = 0;
      m_assertionsOutsideTests = 0;
      ulong started = GetMicrosecondCount();
      BankahCoverageRegisterManifest();   // no-op unless the code was instrumented
      g_coverage.ResetHits();

      Print("Bankah Test Framework v", BANKAH_TEST_VERSION,
            (m_filter == "" ? "" : "  (filter: '" + m_filter + "')"));
      for(int i = 0; i < ArraySize(m_suites); i++)
         RunSuite(m_suites[i]);

      CheckMinimumCoverage();
      m_totalMicros = GetMicrosecondCount() - started;
      PrintSummary();
      g_coverage.PrintSummary();
      return AllPassed();
   }

   // Called by the Assert...() functions.
   bool RecordAssertion(const bool passed, const string failureMessage)
   {
      m_assertionCount++;
      if(passed) return true;

      Print("  ASSERTION FAILED: ", failureMessage);
      if(m_testInProgress)
      {
         m_currentFailureCount++;
         m_currentFailures += (m_currentFailures == "" ? "" : "\n") + failureMessage;
      }
      else
         m_assertionsOutsideTests++;
      return false;
   }

   //--- results
   int TotalCount() const
   {
      return ArraySize(m_results);
   }

   int CountByStatus(const int status) const
   {
      int c = 0;
      for(int i = 0; i < ArraySize(m_results); i++)
         if(m_results[i].status == status) c++;
      return c;
   }

   int  PassedCount() const  { return CountByStatus(TEST_STATUS_PASSED); }
   int  FailedCount() const  { return CountByStatus(TEST_STATUS_FAILED) + m_assertionsOutsideTests; }
   int  SkippedCount() const { return CountByStatus(TEST_STATUS_SKIPPED); }
   bool AllPassed() const    { return FailedCount() == 0; }

   void PrintSummary() const
   {
      Print("========================================");
      Print("BANKAH TEST SUMMARY");
      Print(StringFormat("Tests: %d | Passed: %d | Failed: %d | Skipped: %d | Assertions: %d | %.2f ms",
                         TotalCount(), PassedCount(), FailedCount(), SkippedCount(),
                         m_assertionCount, m_totalMicros / 1000.0));
      for(int i = 0; i < ArraySize(m_results); i++)
      {
         if(m_results[i].status != TEST_STATUS_FAILED) continue;
         Print("  FAILED: ", m_results[i].suiteName, " > ", m_results[i].testName);
         Print("          ", m_results[i].message);
      }
      Print(AllPassed() ? "RESULT: ALL TESTS PASSED" : "RESULT: FAILED");
      Print("========================================");
   }

   //--- reports (written to the terminal's Common\Files folder)
   bool WriteCoverageData(const string fileName) const { return g_coverage.WriteHitData(fileName); }

   bool WriteTextReport(const string fileName) const
   {
      int h = FileOpen(fileName, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(h == INVALID_HANDLE)
      {
         Print("BankahTest: cannot write '", fileName, "', error ", GetLastError());
         return false;
      }
      WriteLine(h, "Bankah Test Report v" + BANKAH_TEST_VERSION + "  " +
                   TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS));
      WriteLine(h, StringFormat("Tests: %d | Passed: %d | Failed: %d | Skipped: %d",
                                TotalCount(), PassedCount(), FailedCount(), SkippedCount()));
      WriteLine(h, "");
      for(int i = 0; i < ArraySize(m_results); i++)
      {
         WriteLine(h, StringFormat("[%s] %s > %s (%.2f ms)", StatusLabel(m_results[i].status),
                                   m_results[i].suiteName, m_results[i].testName,
                                   m_results[i].durationMicros / 1000.0));
         if(m_results[i].message != "")
            WriteLine(h, "       " + m_results[i].message);
      }
      WriteLine(h, "");
      WriteLine(h, AllPassed() ? "RESULT: ALL TESTS PASSED" : "RESULT: FAILED");
      FileClose(h);
      return true;
   }

   // JUnit-compatible XML, readable by CI systems and report viewers.
   bool WriteJUnitXmlReport(const string fileName) const
   {
      int h = FileOpen(fileName, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(h == INVALID_HANDLE)
      {
         Print("BankahTest: cannot write '", fileName, "', error ", GetLastError());
         return false;
      }
      int n = ArraySize(m_results);
      WriteLine(h, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
      WriteLine(h, StringFormat("<testsuites tests=\"%d\" failures=\"%d\" skipped=\"%d\" time=\"%.6f\">",
                                TotalCount(), FailedCount(), SkippedCount(), m_totalMicros / 1000000.0));

      int i = 0;
      while(i < n)
      {
         string suite = m_results[i].suiteName;
         int tests = 0, failures = 0, skipped = 0;
         ulong micros = 0;
         int j = i;
         while(j < n && m_results[j].suiteName == suite)
         {
            tests++;
            if(m_results[j].status == TEST_STATUS_FAILED)  failures++;
            if(m_results[j].status == TEST_STATUS_SKIPPED) skipped++;
            micros += m_results[j].durationMicros;
            j++;
         }

         WriteLine(h, StringFormat("  <testsuite name=\"%s\" tests=\"%d\" failures=\"%d\" skipped=\"%d\" time=\"%.6f\">",
                                   XmlEscape(suite), tests, failures, skipped, micros / 1000000.0));
         for(int k = i; k < j; k++)
         {
            string tag = StringFormat("    <testcase classname=\"%s\" name=\"%s\" time=\"%.6f\"",
                                      XmlEscape(suite), XmlEscape(m_results[k].testName),
                                      m_results[k].durationMicros / 1000000.0);
            if(m_results[k].status == TEST_STATUS_PASSED)
               WriteLine(h, tag + "/>");
            else
            {
               WriteLine(h, tag + ">");
               string element = (m_results[k].status == TEST_STATUS_FAILED) ? "failure" : "skipped";
               WriteLine(h, "      <" + element + " message=\"" + XmlEscape(m_results[k].message) + "\"/>");
               WriteLine(h, "    </testcase>");
            }
         }
         WriteLine(h, "  </testsuite>");
         i = j;
      }
      WriteLine(h, "</testsuites>");
      FileClose(h);
      return true;
   }
   // Self-contained, good-looking HTML report (filter buttons, per-suite sections, coverage panel).
   bool WriteHtmlReport(const string fileName) const
   {
      int    total   = TotalCount();
      int    passed  = PassedCount();
      int    failed  = FailedCount();
      int    skipped = SkippedCount();
      bool   ok      = AllPassed();
      int    n       = ArraySize(m_results);

      int suiteCount = 0;
      for(int i = 0; i < n; i++)
         if(i == 0 || m_results[i].suiteName != m_results[i - 1].suiteName) suiteCount++;

      string page = "";
      StringAdd(page, "<!doctype html><html lang='en'><head><meta charset='utf-8'>");
      StringAdd(page, "<meta name='viewport' content='width=device-width,initial-scale=1'>");
      StringAdd(page, "<title>Bankah Test Report</title><style>" + BankahHtmlStyles() + "</style></head><body><div class='wrap'>");

      StringAdd(page, StringFormat("<div class='hero %s'><h1>%s</h1><p>%d tests in %d suites &middot; %.2f ms &middot; %s &middot; Bankah Test Framework v%s</p></div>",
                ok ? "ok" : "bad",
                ok ? "All tests passed" : StringFormat("%d test%s failed", failed, failed == 1 ? "" : "s"),
                total, suiteCount, m_totalMicros / 1000.0,
                TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS), BANKAH_TEST_VERSION));

      StringAdd(page, "<div class='cards'>");
      StringAdd(page, StringFormat("<div class='card'><b>%d</b><span>Tests</span></div>", total));
      StringAdd(page, StringFormat("<div class='card p'><b>%d</b><span>Passed</span></div>", passed));
      StringAdd(page, StringFormat("<div class='card f'><b>%d</b><span>Failed</span></div>", failed));
      StringAdd(page, StringFormat("<div class='card s'><b>%d</b><span>Skipped</span></div>", skipped));
      StringAdd(page, StringFormat("<div class='card'><b>%d</b><span>Assertions</span></div>", m_assertionCount));
      StringAdd(page, "</div>");

      double scale = (total > 0) ? 100.0 / total : 0.0;
      StringAdd(page, StringFormat("<div class='stack'><i class='p' style='width:%.2f%%'></i><i class='f' style='width:%.2f%%'></i><i class='s' style='width:%.2f%%'></i></div>",
                passed * scale, failed * scale, skipped * scale));

      StringAdd(page, "<div class='toolbar'>");
      StringAdd(page, "<button class='on' onclick=\"setMode('all',this)\">All</button>");
      StringAdd(page, "<button onclick=\"setMode('fail',this)\">Failed</button>");
      StringAdd(page, "<button onclick=\"setMode('pass',this)\">Passed</button>");
      StringAdd(page, "<button onclick=\"setMode('skip',this)\">Skipped</button>");
      StringAdd(page, "<input id='q' type='search' placeholder='Search tests...' oninput='apply()'></div>");

      bool collapsePassing = total > 40;
      int i = 0;
      while(i < n)
      {
         string suite = m_results[i].suiteName;
         int suitePassed = 0, suiteFailed = 0, suiteSkipped = 0;
         ulong micros = 0;
         int j = i;
         while(j < n && m_results[j].suiteName == suite)
         {
            if(m_results[j].status == TEST_STATUS_PASSED)  suitePassed++;
            if(m_results[j].status == TEST_STATUS_FAILED)  suiteFailed++;
            if(m_results[j].status == TEST_STATUS_SKIPPED) suiteSkipped++;
            micros += m_results[j].durationMicros;
            j++;
         }

         bool open = (suiteFailed > 0) || !collapsePassing;
         StringAdd(page, StringFormat("<details class='suite'%s><summary><span>%s</span><span class='grow'></span>",
                   open ? " open" : "", BankahHtmlEscape(suite)));
         if(suitePassed > 0)  StringAdd(page, StringFormat("<span class='badge p'>%d passed</span>", suitePassed));
         if(suiteFailed > 0)  StringAdd(page, StringFormat("<span class='badge f'>%d failed</span>", suiteFailed));
         if(suiteSkipped > 0) StringAdd(page, StringFormat("<span class='badge s'>%d skipped</span>", suiteSkipped));
         StringAdd(page, StringFormat("<span class='muted small'>%.2f ms</span></summary><table>", micros / 1000.0));

         for(int k = i; k < j; k++)
         {
            string key   = (m_results[k].status == TEST_STATUS_PASSED) ? "pass" : (m_results[k].status == TEST_STATUS_FAILED ? "fail" : "skip");
            string badge = (m_results[k].status == TEST_STATUS_PASSED) ? "p" : (m_results[k].status == TEST_STATUS_FAILED ? "f" : "s");
            StringAdd(page, StringFormat("<tr class='t' data-s='%s'><td class='st'><span class='badge %s'>%s</span></td><td>%s</td><td class='time'>%.2f ms</td></tr>",
                      key, badge, StatusLabel(m_results[k].status), BankahHtmlEscape(m_results[k].testName),
                      m_results[k].durationMicros / 1000.0));
            if(m_results[k].message != "")
            {
               string rowClass = (m_results[k].status == TEST_STATUS_FAILED) ? "msg" : "skipmsg";
               StringAdd(page, "<tr class='" + rowClass + "'><td></td><td colspan='2'><pre>" + BankahHtmlEscape(m_results[k].message) + "</pre></td></tr>");
            }
         }
         StringAdd(page, "</table></details>");
         i = j;
      }

      StringAdd(page, BankahBuildCoverageHtmlSection(g_coverage));
      StringAdd(page, "<div class='footer'>Generated by Bankah Test Framework v" + BANKAH_TEST_VERSION + "</div>");
      StringAdd(page, "</div><script>" + BankahHtmlScript() + "</script></body></html>");

      return BankahWriteUtf8File(fileName, page);
   }

};

CTestRunner g_testRunner;   // shared runner used by every test file

//+------------------------------------------------------------------+
//| Assertions  -  argument order follows JUnit: (expected, actual)  |
//+------------------------------------------------------------------+
string BuildAssertionMessage(const string message, const string detail)
{
   return (message == "") ? detail : message + " -> " + detail;
}

void Fail(const string message)
{
   g_testRunner.RecordAssertion(false, BuildAssertionMessage(message, "explicit failure"));
}

bool AssertTrue(const bool condition, const string message = "")
{
   return g_testRunner.RecordAssertion(condition, BuildAssertionMessage(message, "expected TRUE but was FALSE"));
}

bool AssertFalse(const bool condition, const string message = "")
{
   return g_testRunner.RecordAssertion(!condition, BuildAssertionMessage(message, "expected FALSE but was TRUE"));
}

bool AssertEqualsDouble(const double expected, const double actual,
                        const double tolerance = 0.000001, const string message = "")
{
   bool ok = MathAbs(expected - actual) <= tolerance;
   return g_testRunner.RecordAssertion(ok, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> but was <%.8f> (tolerance %.8f)", expected, actual, tolerance)));
}

bool AssertNotEqualsDouble(const double unexpected, const double actual,
                           const double tolerance = 0.000001, const string message = "")
{
   bool ok = MathAbs(unexpected - actual) > tolerance;
   return g_testRunner.RecordAssertion(ok, BuildAssertionMessage(message,
          StringFormat("value <%.8f> was not expected (tolerance %.8f)", actual, tolerance)));
}

// Works for int, long, enum, datetime and bool values.
bool AssertEqualsLong(const long expected, const long actual, const string message = "")
{
   return g_testRunner.RecordAssertion(expected == actual, BuildAssertionMessage(message,
          StringFormat("expected <%I64d> but was <%I64d>", expected, actual)));
}

bool AssertNotEqualsLong(const long unexpected, const long actual, const string message = "")
{
   return g_testRunner.RecordAssertion(unexpected != actual, BuildAssertionMessage(message,
          StringFormat("value <%I64d> was not expected", actual)));
}

bool AssertEqualsString(const string expected, const string actual, const string message = "")
{
   return g_testRunner.RecordAssertion(expected == actual, BuildAssertionMessage(message,
          "expected <" + expected + "> but was <" + actual + ">"));
}

bool AssertNotEqualsString(const string unexpected, const string actual, const string message = "")
{
   return g_testRunner.RecordAssertion(unexpected != actual, BuildAssertionMessage(message,
          "value <" + actual + "> was not expected"));
}

bool AssertStringContains(const string expectedSubstring, const string actual, const string message = "")
{
   return g_testRunner.RecordAssertion(StringFind(actual, expectedSubstring) >= 0,
          BuildAssertionMessage(message, "expected <" + actual + "> to contain <" + expectedSubstring + ">"));
}

bool AssertGreaterThan(const double threshold, const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(actual > threshold, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> to be greater than <%.8f>", actual, threshold)));
}

bool AssertGreaterThanOrEqual(const double threshold, const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(actual >= threshold, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> to be >= <%.8f>", actual, threshold)));
}

bool AssertLessThan(const double threshold, const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(actual < threshold, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> to be less than <%.8f>", actual, threshold)));
}

bool AssertLessThanOrEqual(const double threshold, const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(actual <= threshold, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> to be <= <%.8f>", actual, threshold)));
}

bool AssertInRange(const double minimum, const double maximum, const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(actual >= minimum && actual <= maximum, BuildAssertionMessage(message,
          StringFormat("expected <%.8f> to be within [%.8f, %.8f]", actual, minimum, maximum)));
}

// Fails for NaN and infinity - useful for catching division-by-zero results.
bool AssertIsValidNumber(const double actual, const string message = "")
{
   return g_testRunner.RecordAssertion(MathIsValidNumber(actual),
          BuildAssertionMessage(message, "expected a valid number but was NaN or infinity"));
}

bool AssertArrayEqualsDouble(const double &expected[], const double &actual[],
                             const double tolerance = 0.000001, const string message = "")
{
   int expectedSize = ArraySize(expected);
   int actualSize   = ArraySize(actual);
   if(expectedSize != actualSize)
      return g_testRunner.RecordAssertion(false, BuildAssertionMessage(message,
             StringFormat("array length expected <%d> but was <%d>", expectedSize, actualSize)));

   for(int i = 0; i < expectedSize; i++)
   {
      if(MathAbs(expected[i] - actual[i]) > tolerance)
         return g_testRunner.RecordAssertion(false, BuildAssertionMessage(message,
                StringFormat("element [%d] expected <%.8f> but was <%.8f>", i, expected[i], actual[i])));
   }
   return g_testRunner.RecordAssertion(true, "");
}

// MQL5 replacement for assertThrows: clear the error, run your code, then
//    ResetLastError();  DoSomething();  AssertLastErrorEquals(ERR_X, "...");
bool AssertLastErrorEquals(const int expectedErrorCode, const string message = "")
{
   int actualErrorCode = GetLastError();
   ResetLastError();
   return g_testRunner.RecordAssertion(expectedErrorCode == actualErrorCode, BuildAssertionMessage(message,
          StringFormat("expected error code <%d> but was <%d>", expectedErrorCode, actualErrorCode)));
}

#endif

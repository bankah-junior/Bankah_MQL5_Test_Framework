# Bankah MQL5 Test Framework

A JUnit-style unit-testing framework for MetaTrader 5 (MQL5), with mocks for trading code and
JaCoCo-style code coverage.

> **Status:** written without access to a MetaEditor compiler. The Python tool is unit-tested
> (`tools/test_bankah_coverage.py`), but the MQL5 files have not been compiled yet. Expect to fix
> a typo or two on first compile, and please report anything MetaEditor rejects.

## What you get

| Area | What it does |
|---|---|
| **Suites and tests** | `CTestSuite` groups tests with `BeforeAll` / `AfterAll` / `BeforeEach` / `AfterEach` hooks. Tests are plain functions registered with `AddTest(name, function)`. |
| **Assertions** | `AssertTrue`, `AssertEqualsDouble`, `AssertEqualsLong`, `AssertEqualsString`, `AssertGreaterThan`, `AssertInRange`, `AssertArrayEqualsDouble`, `AssertLastErrorEquals`, and more. Argument order follows JUnit: `(expected, actual)`. |
| **Runner** | Name filter, per-test timing, ignored tests, PASS/FAIL/SKIP output, summary, and a failure count for the Strategy Tester. |
| **Reports** | A self-contained **HTML report** (light/dark, filter buttons, per-suite sections, coverage panel), a text report, and **JUnit XML** for CI tools. |
| **Mocks and fakes** | `ITradeExecutor`, `IMarketData`, `IAccountInfo` interfaces with real MT5 implementations, plus `CMockTradeExecutor`, `CFakeMarketData`, `CFakeAccountInfo`, and candle/tick builders. |
| **Coverage** | `tools/bankah_coverage.py` inserts coverage counters into your code, then produces a designed HTML report, JaCoCo-style XML and text. Supports a minimum-coverage gate and a `doctor` command that explains an empty csv. |
| **Strategy Tester** | `RunAllTestsEA.mq5` runs the suites in the tester; `OnTester()` returns the number of failed tests. |

## Install

1. In MetaTrader 5: **File -> Open Data Folder**.
2. Copy the `MQL5` folder from this package into the data folder (merge when asked).
3. Open `MQL5/Scripts/Tests/RunAllTests.mq5` in MetaEditor and compile (F7).
4. Drag the script onto any chart and read the **Experts** tab.

You should see the suites run and `RESULT: ALL TESTS PASSED`. One test is deliberately *ignored*
(it shows as SKIP) to demonstrate `AddIgnoredTest`.

## Quick example

```mql5
#include <Bankah/Test/BankahTest.mqh>
#include <Bankah/StopLossCalculator.mqh>

void StopLoss_BuyIsBelowEntry()
{
   AssertEqualsDouble(2490.0, CalculateStopLoss(2500.0, 10.0, true), 0.000001, "buy stop loss");
}

void RegisterStopLossTests()
{
   CTestSuite *suite = new CTestSuite("StopLossCalculator");
   suite.AddTest("buy stop loss is below entry", StopLoss_BuyIsBelowEntry);
   g_testRunner.AddSuite(suite);
}
```

Then add `RegisterStopLossTests();` to `Include/Bankah/Tests/AllTests.mqh`.

## Package layout

```
README.md, GUIDE.md
MQL5/
  Include/Bankah/
    Test/
      BankahTest.mqh               framework: suites, runner, assertions, reports
      TestFixtures.mqh             candle/tick builders, fakes, CMockTradeExecutor
      BankahCoverage.mqh           coverage counters (runtime side)
      BankahHtmlReport.mqh         styles and helpers for the HTML report
      BankahCoverageManifest.mqh   stub, replaced by the coverage tool while instrumented
    Trading/
      Abstractions.mqh             ITradeExecutor / IMarketData / IAccountInfo + real MT5 classes
      TradeManager.mqh             example EA logic written against the interfaces
    StopLossCalculator.mqh         example pure functions
    Tests/
      AllTests.mqh                 register every suite here
      Test_*.mqh                   example suites
  Scripts/Tests/RunAllTests.mq5    run from a chart
  Experts/Tests/RunAllTestsEA.mq5  run in the Strategy Tester
tools/
  bankah_coverage.py               coverage instrumenter + report generator (Python 3.8+, no packages)
  test_bankah_coverage.py          tests for the tool
```

## Coverage in 4 commands

```
python tools/bankah_coverage.py instrument --include-dir "<data folder>\MQL5\Include" --exclude "Bankah/Trading/Abstractions.mqh"
   -> compile and run RunAllTests (it writes bankah_coverage.csv to Common\Files)
python tools/bankah_coverage.py report     --include-dir "<data folder>\MQL5\Include" --data "<Common\Files>\bankah_coverage.csv"
python tools/bankah_coverage.py restore    --include-dir "<data folder>\MQL5\Include"
python tools/bankah_coverage.py doctor     --include-dir "<data folder>\MQL5\Include"   (if the csv is empty or missing)
```

**Important:** after `instrument` you must **recompile** `RunAllTests.mq5` (F7) before running it. An old `.ex5` has no coverage calls, which is the usual reason for an empty csv.

Open `coverage_report/index.html`. **Always run `restore` before shipping or committing.**
`python tools/bankah_coverage.py status --include-dir ...` tells you if files are still instrumented.

## Limits you should know about

- **No exceptions in MQL5**, so a failed assertion cannot stop a test. Assertions return `bool`; use
  `if(!AssertTrue(...)) return;` when later lines depend on it. There is no `assertThrows`; use
  `AssertLastErrorEquals` instead.
- **No reflection**, so tests are registered explicitly rather than discovered.
- **Coverage is function + branch level**, not line or condition level. `?:` and `&&`/`||`
  short-circuits are not tracked. It is a regression guard, not a proof of quality.
- Only code that does not need a live terminal (prices, orders, chart objects) can be unit-tested
  directly. Put those calls behind the interfaces in `Trading/Abstractions.mqh`.

See **GUIDE.md** for the full walkthrough.

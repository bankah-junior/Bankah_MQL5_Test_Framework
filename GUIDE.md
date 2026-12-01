# Bankah MQL5 Test Framework - Guide

1. [How it fits together](#1-how-it-fits-together)
2. [Writing testable code](#2-writing-testable-code)
3. [Writing tests](#3-writing-tests)
4. [Assertion reference](#4-assertion-reference)
5. [Suites, hooks, ignored tests, filters](#5-suites-hooks-ignored-tests-filters)
6. [Mocks, fakes and fixtures](#6-mocks-fakes-and-fixtures)
7. [Running tests](#7-running-tests)
8. [Reports](#8-reports)
9. [Code coverage](#9-code-coverage)
10. [Adding your own module](#10-adding-your-own-module-checklist)
11. [Troubleshooting](#11-troubleshooting)

---

## 1. How it fits together

```
your code (.mqh)  <-- tested by -->  Test_*.mqh  --registered in-->  AllTests.mqh
                                                                          |
                              RunAllTests.mq5 (script)  /  RunAllTestsEA.mq5 (Strategy Tester)
                                                                          |
                                                           g_testRunner -> console, text, JUnit XML, coverage csv
```

- `g_testRunner` (a `CTestRunner`) is a global that owns the suites and collects results.
- The `Assert...()` functions are global and report to `g_testRunner`.
- Everything is in `Include/Bankah/...`, so both the script and the EA reuse the same suites.

## 2. Writing testable code

Tests are easy when logic is a **pure function** (inputs in, value out) and hard when it calls
`SymbolInfoDouble`, `iClose`, `OrderSend` or touches chart objects directly.

**Pure function (ideal):**

```mql5
double CalculateRiskVolume(const double riskMoney, const double stopDistance,
                           const double tickValue, const double tickSize, ...);
```

The caller reads `SYMBOL_TRADE_TICK_VALUE` etc. and passes the numbers in. The test passes any
numbers it likes.

**Logic that must talk to the platform:** depend on an interface instead.

```mql5
class CTradeManager
{
   ITradeExecutor *m_executor;   // real: CMt5TradeExecutor, test: CMockTradeExecutor
   IMarketData    *m_market;     // real: CMt5MarketData,    test: CFakeMarketData
   ...
};
```

In the EA: `new CTradeManager(new CMt5TradeExecutor(magic), new CMt5MarketData(_Symbol))`.
In tests: `new CTradeManager(mockExecutor, fakeMarket)`.

## 3. Writing tests

A test is a function with no parameters and no return value. Give it a descriptive name; the
**registered name** is what shows in reports.

```mql5
void RiskVolume_RoundsDownToVolumeStep()
{
   AssertEqualsDouble(0.15, CalculateRiskVolume(159, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0),
                      0.000001, "risk 159");
}
```

Register it in a suite, and register the suite on the runner:

```mql5
void RegisterRiskTests()
{
   CTestSuite *suite = new CTestSuite("RiskVolumeCalculator");
   suite.AddTest("rounds down to volume step", RiskVolume_RoundsDownToVolumeStep);
   g_testRunner.AddSuite(suite);      // the runner owns and deletes the suite
}
```

Add the include and the `RegisterRiskTests();` call to `AllTests.mqh`.

**One behaviour per test, several assertions are fine.** Name tests after the behaviour
("does not trade when risk is below minimum lot"), not the function.

**Stopping early.** MQL5 has no exceptions, so after a failed assertion the test keeps running.
When the next line would crash or be meaningless, bail out:

```mql5
SRecordedTradeCall order;
if(!AssertTrue(executor.GetLastCall(order), "an order was recorded")) return;
AssertEqualsDouble(2490.50, order.stopLoss, 0.000001, "stop loss");
```

**Floating point.** Never compare doubles with `==`; always pass a tolerance to
`AssertEqualsDouble` (default `0.000001`).

## 4. Assertion reference

Argument order is JUnit's: **expected first, actual second**. Every assertion takes an optional
`message` as the last parameter and returns `true` when it passes.

| Function | Passes when |
|---|---|
| `AssertTrue(condition, message)` | condition is true |
| `AssertFalse(condition, message)` | condition is false |
| `AssertEqualsDouble(expected, actual, tolerance, message)` | `|expected - actual| <= tolerance` |
| `AssertNotEqualsDouble(unexpected, actual, tolerance, message)` | difference is larger than tolerance |
| `AssertEqualsLong(expected, actual, message)` | equal; use for int, long, enum, datetime, bool |
| `AssertNotEqualsLong(unexpected, actual, message)` | different |
| `AssertEqualsString(expected, actual, message)` | identical strings |
| `AssertNotEqualsString(unexpected, actual, message)` | different strings |
| `AssertStringContains(expectedSubstring, actual, message)` | substring found |
| `AssertGreaterThan(threshold, actual, message)` | `actual > threshold` |
| `AssertGreaterThanOrEqual(threshold, actual, message)` | `actual >= threshold` |
| `AssertLessThan(threshold, actual, message)` | `actual < threshold` |
| `AssertLessThanOrEqual(threshold, actual, message)` | `actual <= threshold` |
| `AssertInRange(minimum, maximum, actual, message)` | within the closed range |
| `AssertIsValidNumber(actual, message)` | not NaN or infinity (catches divide-by-zero) |
| `AssertArrayEqualsDouble(expected[], actual[], tolerance, message)` | same length and elements |
| `AssertLastErrorEquals(expectedCode, message)` | `GetLastError()` equals the code (then clears it) |
| `Fail(message)` | never (explicit failure) |

**Replacing `assertThrows`:**

```mql5
ResetLastError();
double value = MathLog(-1);                  // some call that sets an error
AssertLastErrorEquals(4000 /* expected code */, "invalid argument is reported");
```

Failure messages look like: `risk 159 -> expected <0.15000000> but was <0.16000000> (tolerance 0.00000100)`.

## 5. Suites, hooks, ignored tests, filters

```mql5
CTestSuite *suite = new CTestSuite("TradeManager");
suite.BeforeAll(OpenSharedResources);     // once before the suite's tests
suite.AfterAll(CloseSharedResources);     // once after
suite.BeforeEach(CreateMocks);            // before EVERY test
suite.AfterEach(DeleteMocks);             // after EVERY test
suite.AddTest("name", TestFunction);
suite.AddIgnoredTest("name", TestFunction, "reason shown as SKIP");
```

- Hooks and tests are `void Name()` functions. Share state through globals, and create fresh
  objects in `BeforeEach` so tests never affect each other (see `Test_TradeManager.mqh`).
- A failing hook is reported as its own failed test (`[BeforeAll]`, `[AfterAll]`). A failing
  `BeforeEach` is attributed to the test it ran for.
- `AddIgnoredTest` is for work-in-progress tests: it appears as SKIP and never runs.
- **Filter:** the script/EA input `InpFilter` runs only tests whose `Suite.test name` contains the
  text (case-insensitive): `TradeManager`, `breakeven`, `RiskVolumeCalculator.rounds`. Suites with
  no matching test are skipped entirely, including their hooks.

## 6. Mocks, fakes and fixtures

All in `Test/TestFixtures.mqh`.

**Candles and ticks**

```mql5
double closes[] = {100.0, 102.0, 101.0};
MqlRates candles[];
BuildCandleSeriesFromCloses(D'2026.10.01 09:00', 300, closes, candles, 0.5);  // M5 candles, 0.5 wicks

MqlRates one = CreateCandle(D'2026.10.01 09:00', 100, 105, 99, 104);
AppendCandle(candles, one);
MqlTick tick = CreateTick(TimeCurrent(), 2500.00, 2500.50);
```

**Fake market and account** (defaults resemble a 2-digit CFD: bid 2500.00, ask 2500.50, tick
0.01 worth 1.0, lots 0.01-50 in 0.01 steps):

```mql5
CFakeMarketData market;
market.SetPrices(2512.00, 2512.50);
market.SetVolumeLimits(0.01, 0.01, 100.0);       // step, min, max
CFakeAccountInfo account;
account.SetBalanceAndEquity(10000, 9800);
```

**Mock trade executor** records every call instead of trading:

```mql5
CMockTradeExecutor executor;
// ... run code that calls executor.OpenBuy(...) ...
AssertEqualsLong(1, executor.CountCallsWithAction(MOCK_ACTION_BUY), "buy calls");

SRecordedTradeCall call;
if(executor.GetLastCall(call))
   AssertEqualsDouble(2490.50, call.stopLoss, 0.000001, "stop loss");

executor.SetAllCallsSucceed(false);   // simulate broker rejection
```

Actions: `MOCK_ACTION_BUY`, `MOCK_ACTION_SELL`, `MOCK_ACTION_MODIFY`, `MOCK_ACTION_CLOSE`.
Other accessors: `GetCallCount()`, `GetCallAt(index, call)`, `ClearRecordedCalls()`.

Need a different test double? Implement the interface yourself:
`class CMyFake : public ITradeExecutor { ... }`.

## 7. Running tests

**From a chart:** compile and drag `Scripts/Tests/RunAllTests.mq5` onto a chart. Inputs: filter,
report file names (empty = skip), coverage file, minimum coverage.

**In the Strategy Tester:** pick `Experts/Tests/RunAllTestsEA.mq5`, any symbol/period, any model
(tests do not read prices), optimization off. The EA runs the suites in `OnInit`, ends the run on
the first tick, and `OnTester()` returns the **number of failed tests** (`0` = pass). Use this to:

- run the same suites against a different terminal build or broker environment,
- automate runs from the command line with a tester `.ini` config and read the XML report.

**Strategy-level regression tests** (a whole EA over history) are a different layer: run your EA
in the tester with fixed settings, save the expected result (trades, profit) and compare after
changes. The suites here protect the *logic units* inside the EA.

## 8. Reports

Written to the terminal's **Common\Files** folder (`File -> Open Data Folder` is a different
folder; use `%APPDATA%\MetaQuotes\Terminal\Common\Files`).

- `bankah_test_report.html` - the designed report: status banner, counters, pass/fail bar, filter buttons and
  search, one collapsible section per suite with failure messages, and a coverage panel when the code is
  instrumented. One self-contained file; open it in any browser.
- `bankah_test_report.txt` - one line per test with timings and failure messages.
- `bankah_test_report.xml` - JUnit XML (`<testsuite>` per suite, `<failure>`/`<skipped>`), accepted
  by CI systems and report viewers.
- `bankah_coverage.csv` - raw coverage counters for the report tool (section 9).

## 9. Code coverage

### What it measures

The tool marks every **function** and every **branch** (`if`, `else`, `for`, `while` bodies, including
one-line bodies without braces) in your production code, and counts how often the tests execute each.

Not measured: `?:`, `&&`/`||` short-circuit sides, `switch` cases, and code excluded below.
Coverage is a hint at untested code, not a quality score.

### How it works

1. `instrument` inserts `BankahCoverageHit(<id>);` calls **inline**, so line numbers do not move
   (except one added `#include` line at the top). It backs up the originals in
   `MQL5/.bankah_coverage/originals` and writes `BankahCoverageManifest.mqh`, which describes every
   point.
2. When your tests run, the runner registers the points, prints a coverage summary, and (if you set
   `InpCoverageDataFile`) saves `bankah_coverage.csv`.
3. `report` combines the csv with the manifest into HTML, JaCoCo-style XML and text.
4. `restore` puts your originals back byte for byte.

### Step by step

```
set INC="C:\Users\you\AppData\Roaming\MetaQuotes\Terminal\<id>\MQL5\Include"

python tools\bankah_coverage.py instrument --include-dir %INC% ^
       --exclude "Bankah/Trading/Abstractions.mqh"

   (MetaEditor: recompile RunAllTests.mq5, run it on a chart or the tester)

python tools\bankah_coverage.py report --include-dir %INC% ^
       --data "C:\Users\you\AppData\Roaming\MetaQuotes\Terminal\Common\Files\bankah_coverage.csv" ^
       --out-dir coverage_report --fail-under 80

python tools\bankah_coverage.py restore --include-dir %INC%
```

Open `coverage_report\index.html`: a summary banner with a coverage ring, counters, and a table of files with
coverage bars. Each file page lists the functions with call counts, a "never executed" panel that links to the
lines, and the source with covered lines green, uncovered red, partly covered yellow and hit counts in the gutter. `jacoco.xml` can be loaded by tools that read JaCoCo reports.

**If the csv is empty or missing, run `doctor`.** It checks each step (instrumented? manifest generated?
test script recompiled after instrumenting? csv present and fresh?) and tells you which one to fix:

```
python tools\bankah_coverage.py doctor --include-dir %INC%
```

Check state any time: `python tools\bankah_coverage.py status --include-dir %INC%` (exit code 3 and a
warning while files are instrumented).

### Options

| Option | Meaning |
|---|---|
| `--source Bankah` | folder or file under the include dir to instrument (repeatable; default `Bankah`) |
| `--exclude "glob"` | skip files matching a glob on the relative path (repeatable). Defaults skip `Bankah/Test/*` and `Bankah/Tests/*` |
| `--no-default-excludes` | also instrument the test folders (rarely wanted) |
| `--out-dir DIR` | write an **overlay** instead of editing in place; originals untouched. Copy it over a *copy* of your Include folder (e.g. a portable terminal) |
| `--manifest-path` | where the manifest header lives (default `Bankah/Test/BankahCoverageManifest.mqh`) |
| `report --format html,xml,text` | which reports to write |
| `report --fail-under N` | exit code 2 when overall coverage is below N% (for scripts/CI) |

### Excluding code

Wrap code in comments to skip it (no points are created inside):

```mql5
// coverage:off
void DebugDump() { ... }
// coverage:on
```

Exclude whole files with `--exclude`. Do that for classes that wrap the platform and cannot run
in a test, such as `CMt5TradeExecutor` in `Abstractions.mqh`.

### Enforcing a minimum

Set the script/EA input `InpMinimumCoveragePercent` (e.g. `80`). If instrumented code is covered
less, the run gets an extra failed result named `Coverage > overall coverage meets minimum`, so the
Strategy Tester `OnTester()` value is non-zero. Without instrumentation the threshold is ignored
with a warning.

### Safety rules

- Instrumented files are **not for production**. Always `restore` before compiling an EA you ship.
- Commit to git before the first `instrument`, so you can always diff.
- Compile errors in instrumented files are one line off (the extra include line).
- Files the tool cannot parse (unbalanced braces) are skipped with a message, not broken.
- It handles UTF-8 and UTF-16 (MetaEditor's older default) files and keeps their encoding and line endings.

## 10. Adding your own module (checklist)

1. Put logic in `Include/Bankah/YourModule.mqh`. Keep decisions in pure functions; route platform
   calls through the interfaces in `Trading/Abstractions.mqh`.
2. Create `Include/Bankah/Tests/Test_YourModule.mqh` with test functions and a
   `RegisterYourModuleTests()` function.
3. In `AllTests.mqh`: add the `#include` and the `RegisterYourModuleTests();` call.
4. Run `RunAllTests.mq5`. Use the filter input while iterating.
5. Optionally `instrument` and check what the tests do **not** execute.

Test ideas for typical trading code:

| Component | Cases worth a test |
|---|---|
| Risk manager | exact lots, rounding down, below min lot, above max lot, zero/negative input |
| Signal / bias logic | bullish, bearish, neutral, too few candles, equal highs/lows |
| Gap/range detectors | valid gap, none, boundary equal to threshold, repeated signal |
| Trade manager | stop moves once, not repeated, partial close, broker rejection |
| Session/time filters | start and end boundary minutes, midnight rollover, DST dates |

## 11. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `'TestFunction' - undeclared identifier` or pointer errors | The framework uses function-pointer typedefs. Update MetaEditor to a recent build. |
| Tests do not show up | Forgot `RegisterXTests();` in `AllTests.mqh`, or the filter input is not empty. |
| `cannot open file` for the report | `FILE_COMMON` writes to the Common folder; check the file name has no path or invalid characters. |
| `maximum number of ... ` / slow tests | Don't run thousands of candles in unit tests; build the minimal fixture. |
| Coverage shows 0 points | Code was not instrumented, or the test EA/script was not recompiled afterwards. |
| Coverage csv missing | `InpCoverageDataFile` is empty, or you are reading the wrong Common\Files folder. Run `doctor`. |
| Coverage csv empty (0 bytes) | The run had no instrumented code: you ran the old compiled script. `instrument`, then **recompile** (F7), then run again. Framework v2.2+ no longer writes an empty file; the Experts tab says why. |
| `already instrumented` | Run `restore` first. |
| Compile error after `instrument` | Run `restore`, and send the offending file; the line number is one higher than in your original. |
| Strategy Tester reports "initialization failed" | A compile error or a crash in a hook; run the script version on a chart for a clearer log. |

## Naming conventions used in this package

Descriptive over short: `AssertEqualsDouble` not `EqD`, `CalculateRiskVolume` not `CalcLot`. Test
functions read `Subject_ExpectedBehaviour`, registered names read as plain sentences.

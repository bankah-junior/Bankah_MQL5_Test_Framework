//+------------------------------------------------------------------+
//| Test_Fixtures.mqh - the fixtures are tested too                  |
//+------------------------------------------------------------------+
#include <Bankah/Test/BankahTest.mqh>
#include <Bankah/Test/TestFixtures.mqh>

void Fixtures_CandleSeriesChainsOpensFromPreviousCloses()
{
   double closes[] = {100.0, 102.0, 101.0};
   MqlRates candles[];
   BuildCandleSeriesFromCloses(D'2026.10.01 09:00', 300, closes, candles, 0.5);

   if(!AssertEqualsLong(3, ArraySize(candles), "candle count")) return;
   AssertEqualsDouble(100.0, candles[1].open, 0.000001, "second open = first close");
   AssertEqualsDouble(102.0, candles[1].close, 0.000001, "second close");
   AssertEqualsDouble(102.5, candles[1].high, 0.000001, "high includes wick");
   AssertEqualsDouble(99.5, candles[1].low, 0.000001, "low includes wick");
   AssertEqualsLong((long)D'2026.10.01 09:10', (long)candles[2].time, "third candle time");
}

void Fixtures_MockExecutorRecordsAndCanBeCleared()
{
   CMockTradeExecutor executor;
   executor.OpenBuy("EURUSD", 0.5, 1.0900, 1.1100, "a");
   executor.ClosePosition(9);
   AssertEqualsLong(2, executor.GetCallCount(), "two calls recorded");
   AssertEqualsLong(1, executor.CountCallsWithAction(MOCK_ACTION_CLOSE), "one close");

   executor.ClearRecordedCalls();
   AssertEqualsLong(0, executor.GetCallCount(), "cleared");
}

void RegisterFixtureTests()
{
   CTestSuite *suite = new CTestSuite("TestFixtures");
   suite.AddTest("candle series chains opens from previous closes", Fixtures_CandleSeriesChainsOpensFromPreviousCloses);
   suite.AddTest("mock executor records and can be cleared", Fixtures_MockExecutorRecordsAndCanBeCleared);
   g_testRunner.AddSuite(suite);
}

//+------------------------------------------------------------------+
//| Test_TradeManager.mqh - EA logic tested with fakes and a mock    |
//+------------------------------------------------------------------+
#include <Bankah/Test/BankahTest.mqh>
#include <Bankah/Test/TestFixtures.mqh>
#include <Bankah/Trading/TradeManager.mqh>

CMockTradeExecutor *g_tmExecutor;
CFakeMarketData    *g_tmMarket;
CTradeManager      *g_tmManager;

//--- hooks: run before / after EVERY test so tests never share state ---------
void TradeManager_SetUp()
{
   g_tmExecutor = new CMockTradeExecutor();
   g_tmMarket   = new CFakeMarketData();       // bid 2500.00, ask 2500.50
   g_tmManager  = new CTradeManager(g_tmExecutor, g_tmMarket);
}

void TradeManager_TearDown()
{
   delete g_tmManager;
   delete g_tmMarket;
   delete g_tmExecutor;
}

//--- opening trades ---------------------------------------------------------
void TradeManager_BuyUsesAskWithRiskSizedVolumeAndRewardTarget()
{
   bool opened = g_tmManager.OpenTradeWithRisk("XAUUSD", true, 100.0, 10.0, 2.0, "test");
   AssertTrue(opened, "order should be accepted");
   AssertEqualsLong(1, g_tmExecutor.CountCallsWithAction(MOCK_ACTION_BUY), "buy calls");

   SRecordedTradeCall order;
   if(!AssertTrue(g_tmExecutor.GetLastCall(order), "an order was recorded")) return;
   AssertEqualsString("XAUUSD", order.symbol, "symbol");
   AssertEqualsDouble(0.10, order.volume, 0.000001, "volume");
   AssertEqualsDouble(2490.50, order.stopLoss, 0.000001, "stop loss from ask");
   AssertEqualsDouble(2520.50, order.takeProfit, 0.000001, "take profit at 1:2");
}

void TradeManager_SellUsesBidWithRiskSizedVolumeAndRewardTarget()
{
   bool opened = g_tmManager.OpenTradeWithRisk("XAUUSD", false, 100.0, 10.0, 2.0);
   AssertTrue(opened, "order should be accepted");

   SRecordedTradeCall order;
   if(!AssertTrue(g_tmExecutor.GetLastCall(order), "an order was recorded")) return;
   AssertEqualsString(MOCK_ACTION_SELL, order.action, "action");
   AssertEqualsDouble(2510.00, order.stopLoss, 0.000001, "stop loss from bid");
   AssertEqualsDouble(2480.00, order.takeProfit, 0.000001, "take profit at 1:2");
}

void TradeManager_DoesNotTradeWhenRiskIsBelowMinimumLot()
{
   bool opened = g_tmManager.OpenTradeWithRisk("XAUUSD", true, 5.0, 10.0, 2.0);
   AssertFalse(opened, "should refuse to trade");
   AssertEqualsLong(0, g_tmExecutor.GetCallCount(), "no orders sent");
}

void TradeManager_DoesNotTradeWithNonPositiveRewardRatio()
{
   AssertFalse(g_tmManager.OpenTradeWithRisk("XAUUSD", true, 100.0, 10.0, 0.0), "zero ratio");
   AssertEqualsLong(0, g_tmExecutor.GetCallCount(), "no orders sent");
}

void TradeManager_ReportsFailureWhenBrokerRejectsOrder()
{
   g_tmExecutor.SetAllCallsSucceed(false);
   AssertFalse(g_tmManager.OpenTradeWithRisk("XAUUSD", true, 100.0, 10.0, 2.0), "rejected order");
   AssertEqualsLong(1, g_tmExecutor.GetCallCount(), "order was attempted once");
}

//--- breakeven ----------------------------------------------------------------
void TradeManager_MovesStopToBreakevenAfterTriggerDistance()
{
   g_tmMarket.SetPrices(2512.00, 2512.50);
   bool moved = g_tmManager.MoveStopToBreakeven(42, true, 2500.0, 2490.0, 2520.0, 10.0);
   AssertTrue(moved, "stop should move");

   SRecordedTradeCall call;
   if(!AssertTrue(g_tmExecutor.GetLastCall(call), "a modify call was recorded")) return;
   AssertEqualsString(MOCK_ACTION_MODIFY, call.action, "action");
   AssertEqualsLong(42, (long)call.ticket, "ticket");
   AssertEqualsDouble(2500.0, call.stopLoss, 0.000001, "new stop at entry");
   AssertEqualsDouble(2520.0, call.takeProfit, 0.000001, "take profit preserved");
}

void TradeManager_LeavesStopAloneBeforeTriggerDistance()
{
   g_tmMarket.SetPrices(2505.00, 2505.50);
   AssertFalse(g_tmManager.MoveStopToBreakeven(42, true, 2500.0, 2490.0, 2520.0, 10.0), "not far enough");
   AssertEqualsLong(0, g_tmExecutor.GetCallCount(), "no modify call");
}

void TradeManager_DoesNotRepeatBreakevenWhenAlreadyProtected()
{
   g_tmMarket.SetPrices(2512.00, 2512.50);
   AssertFalse(g_tmManager.MoveStopToBreakeven(42, true, 2500.0, 2500.0, 2520.0, 10.0), "already at entry");
   AssertEqualsLong(0, g_tmExecutor.GetCallCount(), "no modify call");
}

void TradeManager_MovesSellStopToBreakevenWhenNoStopIsSet()
{
   g_tmMarket.SetPrices(2487.50, 2488.00);
   AssertTrue(g_tmManager.MoveStopToBreakeven(7, false, 2500.0, 0.0, 2480.0, 10.0), "sell with no stop");
}

void RegisterTradeManagerTests()
{
   CTestSuite *suite = new CTestSuite("TradeManager");
   suite.BeforeEach(TradeManager_SetUp);
   suite.AfterEach(TradeManager_TearDown);
   suite.AddTest("buy uses ask with risk-sized volume and reward target", TradeManager_BuyUsesAskWithRiskSizedVolumeAndRewardTarget);
   suite.AddTest("sell uses bid with risk-sized volume and reward target", TradeManager_SellUsesBidWithRiskSizedVolumeAndRewardTarget);
   suite.AddTest("does not trade when risk is below minimum lot", TradeManager_DoesNotTradeWhenRiskIsBelowMinimumLot);
   suite.AddTest("does not trade with non-positive reward ratio", TradeManager_DoesNotTradeWithNonPositiveRewardRatio);
   suite.AddTest("reports failure when broker rejects order", TradeManager_ReportsFailureWhenBrokerRejectsOrder);
   suite.AddTest("moves stop to breakeven after trigger distance", TradeManager_MovesStopToBreakevenAfterTriggerDistance);
   suite.AddTest("leaves stop alone before trigger distance", TradeManager_LeavesStopAloneBeforeTriggerDistance);
   suite.AddTest("does not repeat breakeven when already protected", TradeManager_DoesNotRepeatBreakevenWhenAlreadyProtected);
   suite.AddTest("moves sell stop to breakeven when no stop is set", TradeManager_MovesSellStopToBreakevenWhenNoStopIsSet);
   g_testRunner.AddSuite(suite);
}

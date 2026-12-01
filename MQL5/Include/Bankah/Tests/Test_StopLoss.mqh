//+------------------------------------------------------------------+
//| Test_StopLoss.mqh - tests for StopLossCalculator.mqh             |
//+------------------------------------------------------------------+
#include <Bankah/Test/BankahTest.mqh>
#include <Bankah/StopLossCalculator.mqh>

//--- CalculateStopLoss ----------------------------------------------------
void StopLoss_BuyIsBelowEntry()
{
   AssertEqualsDouble(2490.0, CalculateStopLoss(2500.0, 10.0, true), 0.000001, "buy stop loss");
}

void StopLoss_SellIsAboveEntry()
{
   AssertEqualsDouble(2510.0, CalculateStopLoss(2500.0, 10.0, false), 0.000001, "sell stop loss");
}

void StopLoss_ZeroDistanceReturnsEntry()
{
   AssertEqualsDouble(2500.0, CalculateStopLoss(2500.0, 0.0, true), 0.000001, "zero distance");
}

void StopLoss_NegativeDistanceIsRejected()
{
   Fail("not implemented yet");   // shows an ignored test below; remove the ignore once implemented
}

//--- CalculateTakeProfit --------------------------------------------------
void TakeProfit_BuyIsAboveEntry()
{
   AssertEqualsDouble(2520.0, CalculateTakeProfit(2500.0, 10.0, 2.0, true), 0.000001, "buy take profit at 1:2");
}

void TakeProfit_SellIsBelowEntry()
{
   AssertEqualsDouble(2480.0, CalculateTakeProfit(2500.0, 10.0, 2.0, false), 0.000001, "sell take profit at 1:2");
}

//--- CalculateRiskVolume (distance 10 / tick 0.01 * value 1.0 = 1000 loss per lot) ---
void RiskVolume_BasicSizing()
{
   AssertEqualsDouble(0.10, CalculateRiskVolume(100, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "risk 100");
}

void RiskVolume_RoundsDownToVolumeStep()
{
   AssertEqualsDouble(0.15, CalculateRiskVolume(150, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "risk 150");
   AssertEqualsDouble(0.15, CalculateRiskVolume(159, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "risk 159");
}

void RiskVolume_BelowMinimumReturnsZero()
{
   AssertEqualsDouble(0.0, CalculateRiskVolume(5, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "tiny risk");
}

void RiskVolume_IsCappedAtMaximum()
{
   AssertEqualsDouble(50.0, CalculateRiskVolume(1000000, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "huge risk");
}

void RiskVolume_InvalidInputsReturnZero()
{
   AssertEqualsDouble(0.0, CalculateRiskVolume(0, 10.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "zero risk");
   AssertEqualsDouble(0.0, CalculateRiskVolume(100, 0.0, 1.0, 0.01, 0.01, 0.01, 50.0), 0.000001, "zero stop distance");
   AssertEqualsDouble(0.0, CalculateRiskVolume(100, 10.0, 1.0, 0.0, 0.01, 0.01, 50.0), 0.000001, "zero tick size");
}

void RegisterStopLossTests()
{
   CTestSuite *stopLoss = new CTestSuite("StopLossCalculator");
   stopLoss.AddTest("buy stop loss is below entry", StopLoss_BuyIsBelowEntry);
   stopLoss.AddTest("sell stop loss is above entry", StopLoss_SellIsAboveEntry);
   stopLoss.AddTest("zero distance returns entry", StopLoss_ZeroDistanceReturnsEntry);
   stopLoss.AddIgnoredTest("negative distance is rejected", StopLoss_NegativeDistanceIsRejected,
                           "feature not implemented yet");
   g_testRunner.AddSuite(stopLoss);

   CTestSuite *takeProfit = new CTestSuite("TakeProfitCalculator");
   takeProfit.AddTest("buy take profit is above entry", TakeProfit_BuyIsAboveEntry);
   takeProfit.AddTest("sell take profit is below entry", TakeProfit_SellIsBelowEntry);
   g_testRunner.AddSuite(takeProfit);

   CTestSuite *riskVolume = new CTestSuite("RiskVolumeCalculator");
   riskVolume.AddTest("basic sizing", RiskVolume_BasicSizing);
   riskVolume.AddTest("rounds down to volume step", RiskVolume_RoundsDownToVolumeStep);
   riskVolume.AddTest("below minimum returns zero", RiskVolume_BelowMinimumReturnsZero);
   riskVolume.AddTest("is capped at maximum", RiskVolume_IsCappedAtMaximum);
   riskVolume.AddTest("invalid inputs return zero", RiskVolume_InvalidInputsReturnZero);
   g_testRunner.AddSuite(riskVolume);
}

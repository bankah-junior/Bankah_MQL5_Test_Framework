//+------------------------------------------------------------------+
//| StopLossCalculator.mqh - pure functions (no chart/trade calls)   |
//+------------------------------------------------------------------+
#ifndef BANKAH_STOP_LOSS_CALCULATOR_MQH
#define BANKAH_STOP_LOSS_CALCULATOR_MQH

double CalculateStopLoss(const double entryPrice, const double distance, const bool isBuy)
{
   return isBuy ? entryPrice - distance : entryPrice + distance;
}

// Take profit at rewardToRiskRatio x the stop distance, on the profit side of entry.
double CalculateTakeProfit(const double entryPrice, const double stopDistance,
                           const double rewardToRiskRatio, const bool isBuy)
{
   double rewardDistance = stopDistance * rewardToRiskRatio;
   return isBuy ? entryPrice + rewardDistance : entryPrice - rewardDistance;
}

// Lot size so that hitting the stop loses ~riskMoney. Rounds DOWN to the volume step.
// Returns 0.0 for invalid input or when even the minimum volume would risk too much.
double CalculateRiskVolume(const double riskMoney, const double stopDistance,
                           const double tickValue, const double tickSize,
                           const double volumeStep, const double volumeMin, const double volumeMax)
{
   if(riskMoney <= 0 || stopDistance <= 0 || tickValue <= 0 || tickSize <= 0 || volumeStep <= 0)
      return 0.0;

   double lossPerLot = (stopDistance / tickSize) * tickValue;
   double rawVolume  = riskMoney / lossPerLot;
   double volume     = MathFloor(rawVolume / volumeStep + 1e-9) * volumeStep;   // epsilon guards float error

   if(volume < volumeMin) return 0.0;
   if(volume > volumeMax) volume = volumeMax;
   return NormalizeDouble(volume, 8);
}

#endif

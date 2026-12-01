//+------------------------------------------------------------------+
//| TradeManager.mqh - example EA logic written against interfaces   |
//+------------------------------------------------------------------+
#ifndef BANKAH_TRADE_MANAGER_MQH
#define BANKAH_TRADE_MANAGER_MQH

#include <Bankah/Trading/Abstractions.mqh>
#include <Bankah/StopLossCalculator.mqh>

class CTradeManager
{
private:
   ITradeExecutor *m_executor;   // not owned
   IMarketData    *m_market;     // not owned

public:
   CTradeManager(ITradeExecutor *executor, IMarketData *market)
   {
      m_executor = executor;
      m_market   = market;
   }

   // Sizes the position from risk money, places SL and TP. Returns true only if an order was accepted.
   bool OpenTradeWithRisk(const string symbol, const bool isBuy, const double riskMoney,
                          const double stopDistance, const double rewardToRiskRatio,
                          const string comment = "")
   {
      if(rewardToRiskRatio <= 0.0) return false;

      double volume = CalculateRiskVolume(riskMoney, stopDistance,
                                          m_market.GetTickValue(), m_market.GetTickSize(),
                                          m_market.GetVolumeStep(), m_market.GetVolumeMin(),
                                          m_market.GetVolumeMax());
      if(volume <= 0.0) return false;

      int    digits     = m_market.GetDigits();
      double entryPrice = isBuy ? m_market.GetAsk() : m_market.GetBid();
      double stopLoss   = NormalizeDouble(CalculateStopLoss(entryPrice, stopDistance, isBuy), digits);
      double takeProfit = NormalizeDouble(CalculateTakeProfit(entryPrice, stopDistance, rewardToRiskRatio, isBuy), digits);

      return isBuy ? m_executor.OpenBuy(symbol, volume, stopLoss, takeProfit, comment)
                   : m_executor.OpenSell(symbol, volume, stopLoss, takeProfit, comment);
   }

   // Moves the stop to entry once price has moved triggerDistance in profit. Does nothing if already protected.
   bool MoveStopToBreakeven(const ulong ticket, const bool isBuy, const double entryPrice,
                            const double currentStopLoss, const double takeProfit,
                            const double triggerDistance)
   {
      double currentPrice = isBuy ? m_market.GetBid() : m_market.GetAsk();
      double profitDistance = isBuy ? currentPrice - entryPrice : entryPrice - currentPrice;
      if(profitDistance < triggerDistance) return false;

      bool alreadyProtected = isBuy ? (currentStopLoss >= entryPrice)
                                    : (currentStopLoss > 0.0 && currentStopLoss <= entryPrice);
      if(alreadyProtected) return false;

      return m_executor.ModifyPositionStops(ticket, NormalizeDouble(entryPrice, m_market.GetDigits()), takeProfit);
   }
};

#endif

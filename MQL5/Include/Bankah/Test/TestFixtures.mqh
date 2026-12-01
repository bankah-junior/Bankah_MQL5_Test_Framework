//+------------------------------------------------------------------+
//| TestFixtures.mqh - fake data and test doubles                    |
//|                                                                  |
//|  Candles/ticks : CreateCandle, AppendCandle,                     |
//|                  BuildCandleSeriesFromCloses, CreateTick         |
//|  Fakes         : CFakeMarketData, CFakeAccountInfo               |
//|  Mock          : CMockTradeExecutor (records every call)         |
//+------------------------------------------------------------------+
#ifndef BANKAH_TEST_FIXTURES_MQH
#define BANKAH_TEST_FIXTURES_MQH

#include <Bankah/Trading/Abstractions.mqh>

//--- candles and ticks ---------------------------------------------------
MqlRates CreateCandle(const datetime time, const double open, const double high,
                      const double low, const double close)
{
   MqlRates candle;
   ZeroMemory(candle);
   candle.time        = time;
   candle.open        = open;
   candle.high        = high;
   candle.low         = low;
   candle.close       = close;
   candle.tick_volume = 100;
   return candle;
}

void AppendCandle(MqlRates &candles[], const MqlRates &candle)
{
   int n = ArraySize(candles);
   ArrayResize(candles, n + 1);
   candles[n] = candle;
}

// Builds candles (oldest first) from a list of closes. Each open is the previous close;
// wickSize is added above the high and below the low.
void BuildCandleSeriesFromCloses(const datetime startTime, const int periodSeconds,
                                 const double &closes[], MqlRates &outCandles[],
                                 const double wickSize = 0.0)
{
   int count = ArraySize(closes);
   ArrayResize(outCandles, count);
   for(int i = 0; i < count; i++)
   {
      double open  = (i == 0) ? closes[0] : closes[i - 1];
      double close = closes[i];
      double high  = MathMax(open, close) + wickSize;
      double low   = MathMin(open, close) - wickSize;
      outCandles[i] = CreateCandle(startTime + (datetime)(i * periodSeconds), open, high, low, close);
   }
}

MqlTick CreateTick(const datetime time, const double bid, const double ask)
{
   MqlTick tick;
   ZeroMemory(tick);
   tick.time = time;
   tick.bid  = bid;
   tick.ask  = ask;
   return tick;
}

//--- fake market data (defaults resemble a 2-digit metal/index CFD) --------
class CFakeMarketData : public IMarketData
{
private:
   double m_bid, m_ask, m_point, m_tickSize, m_tickValue, m_volumeStep, m_volumeMin, m_volumeMax;
   int    m_digits;

public:
   CFakeMarketData()
   {
      m_bid = 2500.00;  m_ask = 2500.50;
      m_point = 0.01;   m_digits = 2;
      m_tickSize = 0.01; m_tickValue = 1.0;
      m_volumeStep = 0.01; m_volumeMin = 0.01; m_volumeMax = 50.0;
   }

   void SetPrices(const double bid, const double ask)            { m_bid = bid; m_ask = ask; }
   void SetPointAndDigits(const double point, const int digits)  { m_point = point; m_digits = digits; }
   void SetTickSizeAndValue(const double size, const double value) { m_tickSize = size; m_tickValue = value; }
   void SetVolumeLimits(const double step, const double minimum, const double maximum)
   { m_volumeStep = step; m_volumeMin = minimum; m_volumeMax = maximum; }

   double GetBid()        { return m_bid; }
   double GetAsk()        { return m_ask; }
   double GetPoint()      { return m_point; }
   int    GetDigits()     { return m_digits; }
   double GetTickSize()   { return m_tickSize; }
   double GetTickValue()  { return m_tickValue; }
   double GetVolumeStep() { return m_volumeStep; }
   double GetVolumeMin()  { return m_volumeMin; }
   double GetVolumeMax()  { return m_volumeMax; }
};

class CFakeAccountInfo : public IAccountInfo
{
private:
   double m_balance, m_equity;

public:
   CFakeAccountInfo() { m_balance = 10000.0; m_equity = 10000.0; }
   void SetBalanceAndEquity(const double balance, const double equity) { m_balance = balance; m_equity = equity; }
   double GetBalance() { return m_balance; }
   double GetEquity()  { return m_equity; }
};

//--- mock trade executor ---------------------------------------------------
#define MOCK_ACTION_BUY    "BUY"
#define MOCK_ACTION_SELL   "SELL"
#define MOCK_ACTION_MODIFY "MODIFY"
#define MOCK_ACTION_CLOSE  "CLOSE"

struct SRecordedTradeCall
{
   string action;
   string symbol;
   double volume;
   double stopLoss;
   double takeProfit;
   ulong  ticket;
   string comment;
};

class CMockTradeExecutor : public ITradeExecutor
{
private:
   SRecordedTradeCall m_calls[];
   bool               m_callsSucceed;

   bool Record(const string action, const string symbol, const double volume,
               const double stopLoss, const double takeProfit, const ulong ticket,
               const string comment)
   {
      int n = ArraySize(m_calls);
      ArrayResize(m_calls, n + 1);
      m_calls[n].action     = action;
      m_calls[n].symbol     = symbol;
      m_calls[n].volume     = volume;
      m_calls[n].stopLoss   = stopLoss;
      m_calls[n].takeProfit = takeProfit;
      m_calls[n].ticket     = ticket;
      m_calls[n].comment    = comment;
      return m_callsSucceed;
   }

public:
   CMockTradeExecutor() { m_callsSucceed = true; }

   // Simulate broker rejections: false makes every call return false (it is still recorded).
   void SetAllCallsSucceed(const bool succeed) { m_callsSucceed = succeed; }

   int  GetCallCount() const { return ArraySize(m_calls); }

   int  CountCallsWithAction(const string action) const
   {
      int c = 0;
      for(int i = 0; i < ArraySize(m_calls); i++)
         if(m_calls[i].action == action) c++;
      return c;
   }

   bool GetCallAt(const int index, SRecordedTradeCall &call) const
   {
      if(index < 0 || index >= ArraySize(m_calls)) return false;
      call = m_calls[index];
      return true;
   }

   bool GetLastCall(SRecordedTradeCall &call) const
   {
      return GetCallAt(ArraySize(m_calls) - 1, call);
   }

   void ClearRecordedCalls() { ArrayResize(m_calls, 0); }

   //--- ITradeExecutor
   bool OpenBuy(const string symbol, const double volume, const double stopLoss,
                const double takeProfit, const string comment)
   { return Record(MOCK_ACTION_BUY, symbol, volume, stopLoss, takeProfit, 0, comment); }

   bool OpenSell(const string symbol, const double volume, const double stopLoss,
                 const double takeProfit, const string comment)
   { return Record(MOCK_ACTION_SELL, symbol, volume, stopLoss, takeProfit, 0, comment); }

   bool ModifyPositionStops(const ulong ticket, const double stopLoss, const double takeProfit)
   { return Record(MOCK_ACTION_MODIFY, "", 0.0, stopLoss, takeProfit, ticket, ""); }

   bool ClosePosition(const ulong ticket)
   { return Record(MOCK_ACTION_CLOSE, "", 0.0, 0.0, 0.0, ticket, ""); }
};

#endif

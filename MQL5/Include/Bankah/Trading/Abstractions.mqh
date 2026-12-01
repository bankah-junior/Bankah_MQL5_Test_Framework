//+------------------------------------------------------------------+
//| Abstractions.mqh - interfaces that let EA logic be tested        |
//|                                                                  |
//| Production code depends on these interfaces, never on            |
//| SymbolInfoDouble()/CTrade directly. Pass the real Mt5 classes in |
//| the EA and the fake/mock classes (TestFixtures.mqh) in tests.    |
//+------------------------------------------------------------------+
#ifndef BANKAH_TRADING_ABSTRACTIONS_MQH
#define BANKAH_TRADING_ABSTRACTIONS_MQH

#include <Trade/Trade.mqh>

interface ITradeExecutor
{
   bool OpenBuy(const string symbol, const double volume, const double stopLoss,
                const double takeProfit, const string comment);
   bool OpenSell(const string symbol, const double volume, const double stopLoss,
                 const double takeProfit, const string comment);
   bool ModifyPositionStops(const ulong ticket, const double stopLoss, const double takeProfit);
   bool ClosePosition(const ulong ticket);
};

interface IMarketData
{
   double GetBid();
   double GetAsk();
   double GetPoint();
   int    GetDigits();
   double GetTickSize();
   double GetTickValue();
   double GetVolumeStep();
   double GetVolumeMin();
   double GetVolumeMax();
};

interface IAccountInfo
{
   double GetBalance();
   double GetEquity();
};

//--- real implementations ------------------------------------------------
class CMt5TradeExecutor : public ITradeExecutor
{
private:
   CTrade m_trade;

public:
   CMt5TradeExecutor(const ulong magicNumber = 0)
   {
      if(magicNumber > 0) m_trade.SetExpertMagicNumber(magicNumber);
   }

   bool OpenBuy(const string symbol, const double volume, const double stopLoss,
                const double takeProfit, const string comment)
   { return m_trade.Buy(volume, symbol, 0.0, stopLoss, takeProfit, comment); }

   bool OpenSell(const string symbol, const double volume, const double stopLoss,
                 const double takeProfit, const string comment)
   { return m_trade.Sell(volume, symbol, 0.0, stopLoss, takeProfit, comment); }

   bool ModifyPositionStops(const ulong ticket, const double stopLoss, const double takeProfit)
   { return m_trade.PositionModify(ticket, stopLoss, takeProfit); }

   bool ClosePosition(const ulong ticket)
   { return m_trade.PositionClose(ticket); }
};

class CMt5MarketData : public IMarketData
{
private:
   string m_symbol;

public:
   CMt5MarketData(const string symbol) { m_symbol = symbol; }

   double GetBid()        { return SymbolInfoDouble(m_symbol, SYMBOL_BID); }
   double GetAsk()        { return SymbolInfoDouble(m_symbol, SYMBOL_ASK); }
   double GetPoint()      { return SymbolInfoDouble(m_symbol, SYMBOL_POINT); }
   int    GetDigits()     { return (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS); }
   double GetTickSize()   { return SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE); }
   double GetTickValue()  { return SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE); }
   double GetVolumeStep() { return SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP); }
   double GetVolumeMin()  { return SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN); }
   double GetVolumeMax()  { return SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX); }
};

class CMt5AccountInfo : public IAccountInfo
{
public:
   double GetBalance() { return AccountInfoDouble(ACCOUNT_BALANCE); }
   double GetEquity()  { return AccountInfoDouble(ACCOUNT_EQUITY); }
};

#endif

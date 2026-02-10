//+------------------------------------------------------------------+
//| Bot_Maestro_Final.mq5                                             |
//| EA para MetaTrader 5: tendencia + confirmaciones + gestión riesgo |
//+------------------------------------------------------------------+
#property strict
#property copyright "2026, David & GPT"
#property version   "22.0"
#property description "Bot mejorado para XAUUSD con control de riesgo y filtros de mercado."

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>

//============================ Inputs =================================
input group "Riesgo"
input double Risk_Percent_Of_Capital = 1.0;      // % riesgo por operación
input bool   UseATRForStopLoss       = true;     // SL por ATR
input int    StopLossPoints          = 2000;     // SL fijo en puntos
input int    MinSLPoints             = 300;      // Distancia mínima de SL
input int    ATR_Period              = 14;       // ATR
input double ATR_SL_Multiplier       = 2.0;      // Multiplicador ATR para SL

input group "Take Profit"
input bool   UseDynamicTP            = true;     // TP por estructura
input int    TP_Lookback_Bars        = 120;      // Barras para máximo/mínimo
input int    TP_Offset_Points        = 200;      // Offset desde estructura
input double RiskRewardRatio         = 2.0;      // TP mínimo por RR

input group "Filtros"
input bool   UseADXFilter            = true;
input int    ADX_Period              = 14;
input double ADX_Trend_Threshold     = 20.0;
input bool   UseSessionFilter        = false;
input int    SessionStartHour        = 7;        // Hora servidor
input int    SessionEndHour          = 21;       // Hora servidor
input bool   AllowWeekends           = false;
input int    MaxSpreadPoints         = 400;      // Spread máximo permitido

input group "Señal"
input int    EMA_Fast_Period         = 50;
input int    EMA_Slow_Period         = 200;
input int    Trend_EMA_Period        = 200;
input int    MACD_Fast_Period        = 12;
input int    MACD_Slow_Period        = 26;
input int    MACD_Signal_Period      = 9;
input int    RSI_Period              = 14;
input int    RSI_Overbought_Level    = 70;
input int    RSI_Oversold_Level      = 30;
input int    BOS_Lookback_Bars       = 10;
input int    MinCandleBodyPct        = 50;
input int    MinSignalsRequired      = 2;

input group "Gestión de posición"
input bool   UseBreakEven            = true;
input int    BE_Trigger_Points       = 1000;
input int    BE_Offset_Points        = 100;
input bool   UseTrailingStop         = true;
input int    TrailingStopPoints      = 1200;

input group "Protecciones"
input int    MaxTradesPerDay         = 20;
input bool   UseConsecutiveLossLimit = true;
input int    ConsecutiveLossLimit    = 3;
input bool   UseDailyLossLimit       = true;
input double DailyLossLimitPercent   = 3.0;

input group "General"
input ulong  MagicNumber             = 777;
input bool   DebugMode               = true;

//=========================== Globals =================================
CTrade        trade;
CPositionInfo position;

int      hEmaFast = INVALID_HANDLE;
int      hEmaSlow = INVALID_HANDLE;
int      hTrendEma = INVALID_HANDLE;
int      hAtr = INVALID_HANDLE;
int      hMacd = INVALID_HANDLE;
int      hRsi = INVALID_HANDLE;
int      hAdx = INVALID_HANDLE;

int      tradesToday = 0;
int      consecutiveLosses = 0;
bool     tradingDisabledForDay = false;
datetime lastTradeDay = 0;
datetime lastBarTime = 0;
double   startOfDayBalance = 0.0;
double   currentBalance = 0.0;

struct CandleData
{
   double open[];
   double high[];
   double low[];
   double close[];
};

//======================== Forward declarations =======================
void   MainLogic();
void   ManageOpenPositions();
string CanTradeNow();
bool   IsTradingTime();
bool   CheckSignal(const ENUM_ORDER_TYPE orderType);
bool   EntrySignalBuy();
bool   EntrySignalSell();
void   OpenTrade(const ENUM_ORDER_TYPE orderType, const double atrValue, const double riskPct);
bool   GetATR(double &atrValue);
double CalculateDynamicTP(const ENUM_ORDER_TYPE orderType, const double entryPrice);
double CalculateLotSize(const double stopDistancePoints, const double riskPct);
double AdjustRiskBasedOnPerformance();
bool   IsMyPositionOpen();
double NormalizeToTick(const double price);

//============================ OnInit =================================
int OnInit()
{
   trade.SetExpertMagicNumber(MagicNumber);

   startOfDayBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   currentBalance = startOfDayBalance;

   hEmaFast = iMA(_Symbol, _Period, EMA_Fast_Period, 0, MODE_EMA, PRICE_CLOSE);
   hEmaSlow = iMA(_Symbol, _Period, EMA_Slow_Period, 0, MODE_EMA, PRICE_CLOSE);
   hTrendEma = iMA(_Symbol, _Period, Trend_EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
   hAtr = iATR(_Symbol, _Period, ATR_Period);
   hMacd = iMACD(_Symbol, _Period, MACD_Fast_Period, MACD_Slow_Period, MACD_Signal_Period, PRICE_CLOSE);
   hRsi = iRSI(_Symbol, _Period, RSI_Period, PRICE_CLOSE);
   hAdx = iADX(_Symbol, _Period, ADX_Period);

   if(hEmaFast == INVALID_HANDLE || hEmaSlow == INVALID_HANDLE || hTrendEma == INVALID_HANDLE ||
      hAtr == INVALID_HANDLE || hMacd == INVALID_HANDLE || hRsi == INVALID_HANDLE || hAdx == INVALID_HANDLE)
   {
      Print("Error creando indicadores. Código: ", GetLastError());
      return INIT_FAILED;
   }

   if(DebugMode)
      Print("EA v22.0 iniciado. Balance inicial: ", DoubleToString(startOfDayBalance, 2));

   return INIT_SUCCEEDED;
}

//=========================== OnDeinit ================================
void OnDeinit(const int reason)
{
   if(hEmaFast != INVALID_HANDLE) IndicatorRelease(hEmaFast);
   if(hEmaSlow != INVALID_HANDLE) IndicatorRelease(hEmaSlow);
   if(hTrendEma != INVALID_HANDLE) IndicatorRelease(hTrendEma);
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hMacd != INVALID_HANDLE) IndicatorRelease(hMacd);
   if(hRsi != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);

   if(DebugMode)
      Print("EA detenido. reason=", reason, " balance=", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2));
}

//============================ OnTick =================================
void OnTick()
{
   const datetime currentBar = (datetime)SeriesInfoInteger(_Symbol, _Period, SERIES_LASTBAR_DATE);

   if(currentBar != lastBarTime)
   {
      lastBarTime = currentBar;
      MainLogic();
   }

   ManageOpenPositions();
   currentBalance = AccountInfoDouble(ACCOUNT_BALANCE);
}

//==================== Trade transaction tracking =====================
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   const ulong dealTicket = trans.deal;
   if(!HistoryDealSelect(dealTicket))
      return;

   const long magic = HistoryDealGetInteger(dealTicket, DEAL_MAGIC);
   const long entry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
   if(magic != (long)MagicNumber || entry != DEAL_ENTRY_OUT)
      return;

   const double profit = HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
   if(profit < 0.0)
      consecutiveLosses++;
   else
      consecutiveLosses = 0;

   if(UseConsecutiveLossLimit && consecutiveLosses >= ConsecutiveLossLimit)
   {
      tradingDisabledForDay = true;
      if(DebugMode)
         Print("Límite de pérdidas consecutivas alcanzado. Trading pausado por hoy.");
   }
}

//=========================== Main logic ==============================
void MainLogic()
{
   const string canTrade = CanTradeNow();
   if(canTrade != "OK")
   {
      if(DebugMode) Print("No opera: ", canTrade);
      return;
   }

   double atrValue = 0.0;
   if(!GetATR(atrValue))
      return;

   if(IsMyPositionOpen())
      return;

   double emaFast[1], emaSlow[1];
   if(CopyBuffer(hEmaFast, 0, 0, 1, emaFast) != 1 || CopyBuffer(hEmaSlow, 0, 0, 1, emaSlow) != 1)
      return;

   const double adjustedRisk = AdjustRiskBasedOnPerformance();

   if(emaFast[0] > emaSlow[0] && CheckSignal(ORDER_TYPE_BUY))
      OpenTrade(ORDER_TYPE_BUY, atrValue, adjustedRisk);
   else if(emaFast[0] < emaSlow[0] && CheckSignal(ORDER_TYPE_SELL))
      OpenTrade(ORDER_TYPE_SELL, atrValue, adjustedRisk);
}

//====================== Permissions and filters ======================
string CanTradeNow()
{
   MqlDateTime nowStruct, lastStruct;
   const datetime now = TimeCurrent();
   TimeToStruct(now, nowStruct);
   TimeToStruct(lastTradeDay, lastStruct);

   if(nowStruct.year != lastStruct.year || nowStruct.day_of_year != lastStruct.day_of_year)
   {
      lastTradeDay = now;
      tradesToday = 0;
      consecutiveLosses = 0;
      tradingDisabledForDay = false;
      startOfDayBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   }

   if(tradingDisabledForDay)
      return "cortocircuito de seguridad activado";

   if(!IsTradingTime())
      return "fuera de horario permitido";

   const int spreadPoints = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spreadPoints > MaxSpreadPoints)
      return "spread alto";

   if(UseDailyLossLimit && startOfDayBalance > 0.0)
   {
      const double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      const double lossPct = ((startOfDayBalance - bal) / startOfDayBalance) * 100.0;
      if(lossPct >= DailyLossLimitPercent)
      {
         tradingDisabledForDay = true;
         return "límite de pérdida diaria alcanzado";
      }
   }

   if(tradesToday >= MaxTradesPerDay)
      return "máximo de operaciones diarias alcanzado";

   return "OK";
}

bool IsTradingTime()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);

   if(!AllowWeekends && (t.day_of_week == 0 || t.day_of_week == 6))
      return false;

   if(!UseSessionFilter)
      return true;

   if(SessionStartHour == SessionEndHour)
      return true;

   if(SessionStartHour < SessionEndHour)
      return (t.hour >= SessionStartHour && t.hour < SessionEndHour);

   return (t.hour >= SessionStartHour || t.hour < SessionEndHour);
}

//=========================== Signal ==================================
bool CheckSignal(const ENUM_ORDER_TYPE orderType)
{
   double trendEma[1], macdMain[2], macdSignal[2], rsi[2], adx[2];
   if(CopyBuffer(hTrendEma, 0, 0, 1, trendEma) != 1) return false;
   if(CopyBuffer(hMacd, 0, 0, 2, macdMain) != 2) return false;
   if(CopyBuffer(hMacd, 1, 0, 2, macdSignal) != 2) return false;
   if(CopyBuffer(hRsi, 0, 0, 2, rsi) != 2) return false;
   if(CopyBuffer(hAdx, 0, 0, 2, adx) != 2) return false;

   if(UseADXFilter && adx[1] < ADX_Trend_Threshold)
      return false;

   const double price = iClose(_Symbol, _Period, 1);
   int score = 0;

   const bool pa = (orderType == ORDER_TYPE_BUY) ? EntrySignalBuy() : EntrySignalSell();
   if(pa) score++;

   const bool trend = (orderType == ORDER_TYPE_BUY) ? (price > trendEma[0]) : (price < trendEma[0]);
   if(trend) score++;

   const bool macd = (orderType == ORDER_TYPE_BUY) ? (macdMain[1] > macdSignal[1]) : (macdMain[1] < macdSignal[1]);
   if(macd) score++;

   const bool rsiOk = (orderType == ORDER_TYPE_BUY) ? (rsi[1] < RSI_Overbought_Level) : (rsi[1] > RSI_Oversold_Level);
   if(rsiOk) score++;

   if(DebugMode)
      Print("score=", score, " required=", MinSignalsRequired);

   return score >= MinSignalsRequired;
}

bool EntrySignalBuy()
{
   const int bars = BOS_Lookback_Bars + 2;
   CandleData c;
   ArrayResize(c.open, bars);
   ArrayResize(c.high, bars);
   ArrayResize(c.low, bars);
   ArrayResize(c.close, bars);

   if(CopyOpen(_Symbol, _Period, 1, bars, c.open) != bars) return false;
   if(CopyHigh(_Symbol, _Period, 1, bars, c.high) != bars) return false;
   if(CopyLow(_Symbol, _Period, 1, bars, c.low) != bars) return false;
   if(CopyClose(_Symbol, _Period, 1, bars, c.close) != bars) return false;

   const double body = MathAbs(c.close[0] - c.open[0]);
   const double range = c.high[0] - c.low[0];
   if(range <= 0.0 || (body / range) * 100.0 < MinCandleBodyPct) return false;

   const bool engulfing = (c.close[0] > c.open[0] && c.close[1] < c.open[1] && c.close[0] > c.open[1] && c.open[0] < c.close[1]);
   if(!engulfing) return false;

   double highest = c.high[1];
   for(int i = 2; i < bars; i++)
      if(c.high[i] > highest) highest = c.high[i];

   return (c.close[0] > highest);
}

bool EntrySignalSell()
{
   const int bars = BOS_Lookback_Bars + 2;
   CandleData c;
   ArrayResize(c.open, bars);
   ArrayResize(c.high, bars);
   ArrayResize(c.low, bars);
   ArrayResize(c.close, bars);

   if(CopyOpen(_Symbol, _Period, 1, bars, c.open) != bars) return false;
   if(CopyHigh(_Symbol, _Period, 1, bars, c.high) != bars) return false;
   if(CopyLow(_Symbol, _Period, 1, bars, c.low) != bars) return false;
   if(CopyClose(_Symbol, _Period, 1, bars, c.close) != bars) return false;

   const double body = MathAbs(c.close[0] - c.open[0]);
   const double range = c.high[0] - c.low[0];
   if(range <= 0.0 || (body / range) * 100.0 < MinCandleBodyPct) return false;

   const bool engulfing = (c.close[0] < c.open[0] && c.close[1] > c.open[1] && c.close[0] < c.open[1] && c.open[0] > c.close[1]);
   if(!engulfing) return false;

   double lowest = c.low[1];
   for(int i = 2; i < bars; i++)
      if(c.low[i] < lowest) lowest = c.low[i];

   return (c.close[0] < lowest);
}

//========================= Execution =================================
void OpenTrade(const ENUM_ORDER_TYPE orderType, const double atrValue, const double riskPct)
{
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   const double entryPrice = (orderType == ORDER_TYPE_BUY) ? ask : bid;

   double stopDistance = (UseATRForStopLoss) ? (atrValue * ATR_SL_Multiplier / point) : (double)StopLossPoints;
   if(stopDistance < MinSLPoints)
      stopDistance = MinSLPoints;

   double sl = 0.0;
   if(orderType == ORDER_TYPE_BUY)
      sl = entryPrice - stopDistance * point;
   else
      sl = entryPrice + stopDistance * point;

   double tp = 0.0;
   if(UseDynamicTP)
      tp = CalculateDynamicTP(orderType, entryPrice);

   const double rrDistance = stopDistance * RiskRewardRatio * point;
   if(tp <= 0.0)
      tp = (orderType == ORDER_TYPE_BUY) ? (entryPrice + rrDistance) : (entryPrice - rrDistance);
   else
   {
      if(orderType == ORDER_TYPE_BUY && (tp - entryPrice) < rrDistance)
         tp = entryPrice + rrDistance;
      if(orderType == ORDER_TYPE_SELL && (entryPrice - tp) < rrDistance)
         tp = entryPrice - rrDistance;
   }

   sl = NormalizeDouble(NormalizeToTick(sl), digits);
   tp = NormalizeDouble(NormalizeToTick(tp), digits);

   const double lot = CalculateLotSize(stopDistance, riskPct);
   if(lot <= 0.0)
      return;

   bool sent = false;
   if(orderType == ORDER_TYPE_BUY)
      sent = trade.Buy(lot, _Symbol, entryPrice, sl, tp, "EA BUY");
   else
      sent = trade.Sell(lot, _Symbol, entryPrice, sl, tp, "EA SELL");

   if(sent)
   {
      tradesToday++;
      if(DebugMode)
         Print("Orden abierta. lot=", DoubleToString(lot, 2), " sl=", DoubleToString(sl, digits), " tp=", DoubleToString(tp, digits));
   }
   else if(DebugMode)
   {
      Print("Fallo al abrir orden: ", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
   }
}

double CalculateDynamicTP(const ENUM_ORDER_TYPE orderType, const double entryPrice)
{
   if(TP_Lookback_Bars < 10)
      return 0.0;

   double highs[], lows[];
   ArrayResize(highs, TP_Lookback_Bars);
   ArrayResize(lows, TP_Lookback_Bars);

   if(CopyHigh(_Symbol, _Period, 1, TP_Lookback_Bars, highs) != TP_Lookback_Bars) return 0.0;
   if(CopyLow(_Symbol, _Period, 1, TP_Lookback_Bars, lows) != TP_Lookback_Bars) return 0.0;

   const double offset = TP_Offset_Points * SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   if(orderType == ORDER_TYPE_BUY)
   {
      const int idx = ArrayMaximum(highs, 0, TP_Lookback_Bars);
      const double tp = highs[idx] - offset;
      return (tp > entryPrice) ? tp : 0.0;
   }

   const int idx = ArrayMinimum(lows, 0, TP_Lookback_Bars);
   const double tp = lows[idx] + offset;
   return (tp < entryPrice) ? tp : 0.0;
}

bool GetATR(double &atrValue)
{
   double buffer[1];
   if(CopyBuffer(hAtr, 0, 0, 1, buffer) != 1)
      return false;

   atrValue = buffer[0];
   return (atrValue > 0.0);
}

double CalculateLotSize(const double stopDistancePoints, const double riskPct)
{
   if(stopDistancePoints <= 0.0 || riskPct <= 0.0)
      return 0.0;

   const double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   const double riskMoney = balance * (riskPct / 100.0);

   const double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   if(tickSize <= 0.0 || tickValue <= 0.0 || point <= 0.0)
      return 0.0;

   const double stopPriceDistance = stopDistancePoints * point;
   const double moneyPerLot = (stopPriceDistance / tickSize) * tickValue;
   if(moneyPerLot <= 0.0)
      return 0.0;

   double lots = riskMoney / moneyPerLot;

   const double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   const double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   lots = MathFloor(lots / step) * step;
   if(lots < minLot) lots = minLot;
   if(lots > maxLot) lots = maxLot;

   return lots;
}

void ManageOpenPositions()
{
   if(!UseBreakEven && !UseTrailingStop)
      return;

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!position.SelectByIndex(i))
         continue;

      if(position.Symbol() != _Symbol || position.Magic() != MagicNumber)
         continue;

      const bool isBuy = (position.PositionType() == POSITION_TYPE_BUY);
      const double openPrice = position.PriceOpen();
      const double currentSl = position.StopLoss();
      const double currentTp = position.TakeProfit();

      double newSl = currentSl;

      if(UseBreakEven)
      {
         const double trigger = BE_Trigger_Points * point;
         const double offset = BE_Offset_Points * point;

         if(isBuy && bid >= openPrice + trigger)
         {
            const double be = openPrice + offset;
            if(currentSl < be) newSl = be;
         }
         else if(!isBuy && ask <= openPrice - trigger)
         {
            const double be = openPrice - offset;
            if(currentSl == 0.0 || currentSl > be) newSl = be;
         }
      }

      if(UseTrailingStop)
      {
         const double ts = TrailingStopPoints * point;
         if(isBuy)
         {
            const double tsl = bid - ts;
            if(tsl > newSl && tsl > openPrice) newSl = tsl;
         }
         else
         {
            const double tsl = ask + ts;
            if((newSl == 0.0 || tsl < newSl) && tsl < openPrice) newSl = tsl;
         }
      }

      if(newSl != currentSl)
      {
         newSl = NormalizeToTick(newSl);
         if(!trade.PositionModify(_Symbol, newSl, currentTp) && DebugMode)
            Print("Error modificando SL: ", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
      }
   }
}

double AdjustRiskBasedOnPerformance()
{
   if(startOfDayBalance <= 0.0)
      return Risk_Percent_Of_Capital;

   const double lossPct = ((startOfDayBalance - currentBalance) / startOfDayBalance) * 100.0;
   if(lossPct <= 1.0)
      return Risk_Percent_Of_Capital;

   const double reduced = Risk_Percent_Of_Capital - (lossPct * 0.1);
   return MathMax(0.2, reduced);
}

bool IsMyPositionOpen()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!position.SelectByIndex(i))
         continue;
      if(position.Symbol() == _Symbol && position.Magic() == MagicNumber)
         return true;
   }
   return false;
}

double NormalizeToTick(const double price)
{
   const double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      return price;
   return MathRound(price / tick) * tick;
}
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Bot_Maestro_Final.mq5 (Basado en v20.0)                          |
//+------------------------------------------------------------------+
#property strict
#property copyright "2025, David & ChatGPT & Gemini"
#property version   "21.4"
#property description "VERSIÓN MEJORADA MAESTRA (XAUUSD). Ajuste de SL mínimo y TP."

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>

//--- Parámetros de Entrada
input group "Gestión de Riesgo"
input double   Risk_Percent_Of_Capital = 1.0;        // Porcentaje de riesgo por operación
input bool     UseATRForStopLoss       = true;       // Usar ATR para Stop Loss
input double   ATR_SL_Multiplier       = 20.0;       // Multiplicador de ATR para SL
input int      StopLossPips            = 2000;       // Stop Loss en pips (si no usa ATR)
input int      Min_SL_Pips             = 20;         // Stop Loss mínimo aumentado a 20 pips
input double   Max_Volatility_Threshold = 25.0;      // Umbral de volatilidad ATR

input group "Gestión de Posición"
input bool     UseBreakEven            = true;       // Activar Break Even
input int      BE_Trigger_Pips         = 1000;       // Pips para activar Break Even
input int      BE_Offset_Pips          = 100;        // Offset para Break Even
input bool     UseTrailingStop         = true;       // Activar Trailing Stop
input int      TrailingStopPips        = 1500;       // Trailing Stop en pips

input group "Gestión de Salidas (Take Profit)"
input bool     UseDynamicTP            = true;       // Usar TP dinámico
input int      TP_Lookback_Period      = 500;        // Período de lookback para TP
input int      TP_Offset_Pips          = 20;         // Offset para TP dinámico
input double   RiskRewardRatio         = 3.0;        // Ratio Riesgo/Beneficio

input group "Filtro de Horario de Operativa"
input bool     UseSessionFilter        = false;      // Activar filtro de horario
input bool     AllowWeekends           = true;       // Permitir trading en fines de semana

input group "Filtro de Régimen de Mercado (ADX)"
input bool     UseADXFilter            = true;       // Activar filtro ADX
input int      ADX_Period              = 14;         // Período ADX
input double   ADX_Trend_Threshold     = 25.0;       // Umbral de tendencia ADX

input group "Configuración de la Estrategia"
input ulong    MagicNumber             = 777;        // Magic Number
input int      MaxTradesPerDay         = 30;         // Máximo de operaciones por día
input int      EMA_Fast_Period         = 80;         // Período EMA rápida
input int      EMA_Slow_Period         = 280;        // Período EMA lenta
input int      Trend_EMA_Period        = 200;        // Período EMA de tendencia
input int      ATR_Period              = 14;         // Período ATR

input group "Filtros de Señal de Entrada"
input int      BOS_Lookback_Period     = 10;         // Período de lookback BOS
input int      MinCandleBodyPct        = 50;         // Porcentaje mínimo del cuerpo de vela

input group "Sistema de Confirmación Flexible"
input int      MinSignalsRequired      = 2;          // Señales mínimas requeridas
input int      MACD_Fast_Period        = 12;         // Período rápido MACD
input int      MACD_Slow_Period        = 26;         // Período lento MACD
input int      MACD_Signal_Period      = 9;          // Período señal MACD
input int      RSI_Period              = 14;         // Período RSI
input int      RSI_Overbought_Level    = 70;         // Nivel de sobrecompra RSI
input int      RSI_Oversold_Level      = 30;         // Nivel de sobreventa RSI

input group "Otros"
input bool     DebugMode               = true;       // Modo depuración
input bool     UseConsecutiveLossLimit = true;       // Usar límite de pérdidas consecutivas
input int      ConsecutiveLossLimit    = 3;          // Límite de pérdidas consecutivas
input bool     UseDailyLossLimit       = true;       // Usar límite de pérdida diaria
input double   DailyLossLimitPercent   = 3.0;        // Límite de pérdida diaria reducido (%)

//--- Objetos y variables globales
CTrade        trade;
CPositionInfo pos;
int           emaFastHandle, emaSlowHandle, atrHandle, trendEmaHandle, macdHandle, rsiHandle, adxHandle;
int           tradesToday = 0, consecutiveLosses = 0;
datetime      lastTradeDay = 0;
bool          tradingDisabledForDay = false;
double        startOfDayBalance = 0, currentBalance = 0;
datetime      lastBarTime = 0;
struct BarData { double open[], high[], low[], close[]; };

//+------------------------------------------------------------------+
//| Inicialización del experto                                        |
//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(MagicNumber);
    trade.SetMarginMode();
    tradesToday = 0;
    consecutiveLosses = 0;
    tradingDisabledForDay = false;
    lastTradeDay = 0;
    startOfDayBalance = AccountInfoDouble(ACCOUNT_BALANCE);
    currentBalance = startOfDayBalance;

    // Inicializar indicadores
    emaFastHandle = iMA(_Symbol, _Period, EMA_Fast_Period, 0, MODE_EMA, PRICE_CLOSE);
    emaSlowHandle = iMA(_Symbol, _Period, EMA_Slow_Period, 0, MODE_EMA, PRICE_CLOSE);
    atrHandle = iATR(_Symbol, _Period, ATR_Period);
    trendEmaHandle = iMA(_Symbol, _Period, Trend_EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
    macdHandle = iMACD(_Symbol, _Period, MACD_Fast_Period, MACD_Slow_Period, MACD_Signal_Period, PRICE_CLOSE);
    rsiHandle = iRSI(_Symbol, _Period, RSI_Period, PRICE_CLOSE);
    adxHandle = iADX(_Symbol, _Period, ADX_Period);

    // Verificar handles válidos
    if(emaFastHandle == INVALID_HANDLE || emaSlowHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE || 
       trendEmaHandle == INVALID_HANDLE || macdHandle == INVALID_HANDLE || rsiHandle == INVALID_HANDLE || 
       adxHandle == INVALID_HANDLE)
    {
        Print("Error creando uno de los handles de los indicadores. Código de error: ", GetLastError());
        return(INIT_FAILED);
    }

    if(DebugMode) Print("Bot Maestro (v21.4 XAUUSD) iniciado con balance inicial: ", startOfDayBalance, ". Umbral de volatilidad: ", Max_Volatility_Threshold);
    return(INIT_SUCCEEDED);
}
//+------------------------------------------------------------------+
//| Desinicialización del experto                                     |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    if(DebugMode) Print("Bot Maestro (v21.4 XAUUSD) detenido. Razón: ", reason, " Balance final: ", AccountInfoDouble(ACCOUNT_BALANCE));
    IndicatorRelease(emaFastHandle);
    IndicatorRelease(emaSlowHandle);
    IndicatorRelease(atrHandle);
    IndicatorRelease(trendEmaHandle);
    IndicatorRelease(macdHandle);
    IndicatorRelease(rsiHandle);
    IndicatorRelease(adxHandle);
}
//+------------------------------------------------------------------+
//| Evento OnTick                                                    |
//+------------------------------------------------------------------+
void OnTick()
{
    datetime currentBarTime = (datetime)SeriesInfoInteger(_Symbol, _Period, SERIES_LASTBAR_DATE);
    if(currentBarTime != lastBarTime)
    {
        lastBarTime = currentBarTime;
        MainLogic();
    }
    ManageOpenPositionRisk();
    currentBalance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(DebugMode && (int)TimeCurrent() % 60 == 0) // Imprimir cada minuto
        Print("Balance actual: ", currentBalance, " | Carga del depósito: ", GetMarginLevel());
}
//+------------------------------------------------------------------+
//| Lógica principal del trading                                      |
//+------------------------------------------------------------------+
void MainLogic()
{
    string canTradeReason = CanTradeNow();
    if(canTradeReason != "OK")
    {
        if(DebugMode) 
        {
            static string lastReason = "";
            if(canTradeReason != lastReason) { Print("Motivo de pausa: ", canTradeReason); lastReason = canTradeReason; }
        }
        return;
    }
    
    double atrValue = 0;
    if(!GetATRValue(atrValue) || atrValue > Max_Volatility_Threshold)
    {
        if(DebugMode) Print("Volatilidad excesiva (ATR: ", DoubleToString(atrValue, 5), "). Trading pausado.");
        return;
    }
    
    if(UseADXFilter)
    {
        double adxBuffer[2];
        if(CopyBuffer(adxHandle, 0, 0, 2, adxBuffer) < 2)
        {
            if(DebugMode) Print("Error leyendo buffer ADX.");
            return;
        }
        if(adxBuffer[1] < ADX_Trend_Threshold)
        {
            if(DebugMode) Print(StringFormat("ADX (%.2f) < Umbral (%.1f). Mercado en RANGO. No se buscan operaciones.", adxBuffer[1], ADX_Trend_Threshold));
            return; 
        }
    }

    if(PositionSelect(_Symbol))
    {
        if(DebugMode) Print("Ya existe una posición. No se buscan nuevas señales.");
        return;
    }
    
    double emaFastBuffer[1], emaSlowBuffer[1];
    if(CopyBuffer(emaFastHandle, 0, 0, 1, emaFastBuffer) < 1 || CopyBuffer(emaSlowHandle, 0, 0, 1, emaSlowBuffer) < 1)
    {
        if(DebugMode) Print("Error leyendo buffers de EMA.");
        return;
    }
    double emaFast = emaFastBuffer[0];
    double emaSlow = emaSlowBuffer[0];

    double adjustedRisk = AdjustRiskBasedOnPerformance();
    
    if(emaFast > emaSlow)
    {
        if(CheckSignal(ORDER_TYPE_BUY))
        {
            if(GetATRValue(atrValue))
                OpenTrade(ORDER_TYPE_BUY, atrValue, adjustedRisk);
            else
                if(DebugMode) Print("Error obteniendo valor ATR para operación de compra.");
        }
    }
    else if(emaFast < emaSlow)
    {
        if(CheckSignal(ORDER_TYPE_SELL))
        {
            if(GetATRValue(atrValue))
                OpenTrade(ORDER_TYPE_SELL, atrValue, adjustedRisk);
            else
                if(DebugMode) Print("Error obteniendo valor ATR para operación de venta.");
        }
    }
}
//+------------------------------------------------------------------+
//| Verificar señal de entrada                                       |
//+------------------------------------------------------------------+
bool CheckSignal(ENUM_ORDER_TYPE order_type)
{
    double trendEmaBuffer[1], macdMainBuffer[2], macdSignalBuffer[2], rsiBuffer[2];
    if(CopyBuffer(trendEmaHandle, 0, 0, 1, trendEmaBuffer) < 1 || 
       CopyBuffer(macdHandle, 0, 0, 2, macdMainBuffer) < 2 || 
       CopyBuffer(macdHandle, 1, 0, 2, macdSignalBuffer) < 2 || 
       CopyBuffer(rsiHandle, 0, 0, 2, rsiBuffer) < 2)
    {
        if(DebugMode) Print("Error leyendo buffers de indicadores de filtro.");
        return false;
    }
    
    double price = iClose(_Symbol, _Period, 1);
    int score = 0;
    
    if(DebugMode)
    {
        if(order_type == ORDER_TYPE_BUY)
            Print("\n-> Mercado en TENDENCIA ALCISTA. Analizando vela para COMPRA...");
        else
            Print("\n-> Mercado en TENDENCIA BAJISTA. Analizando vela para VENTA...");
    }
    
    bool priceActionOK = (order_type == ORDER_TYPE_BUY) ? EntrySignalBuy() : EntrySignalSell();
    if(priceActionOK) score++;
    if(DebugMode) Print("   [1/4] Acción del Precio (BOS+Engulfing): ", priceActionOK ? "OK" : "FALLO");
    
    bool trendOK = (order_type == ORDER_TYPE_BUY) ? (price > trendEmaBuffer[0]) : (price < trendEmaBuffer[0]);
    if(trendOK) score++;
    if(DebugMode) Print("   [2/4] Filtro de Tendencia (Precio vs EMA200): ", trendOK ? "OK" : "FALLO");
    
    bool macdOK = (order_type == ORDER_TYPE_BUY) ? (macdMainBuffer[1] > macdSignalBuffer[1]) : (macdMainBuffer[1] < macdSignalBuffer[1]);
    if(macdOK) score++;
    if(DebugMode) Print("   [3/4] Filtro MACD (Línea vs Señal): ", macdOK ? "OK" : "FALLO");
    
    bool rsiOK = (order_type == ORDER_TYPE_BUY) ? (rsiBuffer[1] < RSI_Overbought_Level) : (rsiBuffer[1] > RSI_Oversold_Level);
    if(rsiOK) score++;
    if(DebugMode) Print("   [4/4] Filtro RSI (vs Sobrecompra/venta): ", rsiOK ? "OK" : "FALLO");
    
    if(DebugMode)
    {
        Print("   ----------------------------------------------------");
        Print("   Puntuación Final: ", score, " / ", MinSignalsRequired, " (Requerido).");
    }
    
    if(score >= MinSignalsRequired)
    {
        if(DebugMode) Print("   DECISIÓN: SEÑAL VÁLIDA ENCONTRADA.");
        return true;
    }
    else
    {
        if(DebugMode) Print("   DECISIÓN: SEÑAL INVÁLIDA.");
        return false;
    }
}
//+------------------------------------------------------------------+
//| Abrir una operación                                               |
//+------------------------------------------------------------------+
void OpenTrade(ENUM_ORDER_TYPE order_type, double atr, double riskPercentage)
{
    double price = (order_type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double sl_distance, sl, tp = 0;
    
    if(UseATRForStopLoss)
    {
        sl_distance = atr * ATR_SL_Multiplier * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        double min_sl_distance = Min_SL_Pips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        if(sl_distance < min_sl_distance)
        {
            sl_distance = min_sl_distance;
            if(DebugMode) Print("¡ADVERTENCIA! El SL por ATR (", DoubleToString(atr * ATR_SL_Multiplier * SymbolInfoDouble(_Symbol, SYMBOL_POINT), 2), ") era demasiado pequeño. Usando SL mínimo de ", Min_SL_Pips, " puntos.");
        }
    }
    else
    {
        sl_distance = StopLossPips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    }
    
    if(order_type == ORDER_TYPE_BUY)
        sl = price - sl_distance;
    else
        sl = price + sl_distance;
    
    if(UseDynamicTP)
    {
        tp = CalculateDynamicTP(order_type, price);
        if(tp == 0)
        {
            if(DebugMode) Print("No se pudo calcular un Take Profit dinámico válido. Se cancela la operación.");
            return;
        }
        // Ajustar TP al RiskRewardRatio si es menor
        double required_tp_distance = sl_distance * RiskRewardRatio;
        if(order_type == ORDER_TYPE_BUY && (tp - price) < required_tp_distance)
            tp = price + required_tp_distance;
        else if(order_type == ORDER_TYPE_SELL && (price - tp) < required_tp_distance)
            tp = price - required_tp_distance;
    }
    else
    {
        if(order_type == ORDER_TYPE_BUY)
            tp = price + sl_distance * RiskRewardRatio;
        else
            tp = price - sl_distance * RiskRewardRatio;
    }
    
    if((order_type == ORDER_TYPE_BUY && (tp - price) < sl_distance) || 
       (order_type == ORDER_TYPE_SELL && (price - tp) < sl_distance))
    {
        if(DebugMode) Print("Operación cancelada: El TP dinámico ofrece un mal Ratio Riesgo/Beneficio.");
        return;
    }
    
    double lotSize = CalculateLotSize(sl_distance, riskPercentage);
    if(lotSize <= 0)
    {
        if(DebugMode) Print("Cálculo de lote resultó en 0. Se cancela la operación.");
        return;
    }
    
    string comment = (order_type == ORDER_TYPE_BUY) ? "Buy" : "Sell";
    if(DebugMode) Print("Intento de apertura: Precio=", price, " | SL=", sl, " | TP=", tp, " | Lote=", lotSize);
    if(trade.PositionOpen(_Symbol, order_type, lotSize, price, sl, tp, comment))
    {
        tradesToday++;
        if(DebugMode) 
        {
            Print("ENTRADA ", comment, " ABIERTA. Lote=", lotSize, " | SL=", sl, " | TP=", tp, " | Riesgo ajustado: ", riskPercentage, "%");
            Print("Margen tras apertura: ", GetMarginLevel(), "%");
        }
    }
    else
    {
        if(DebugMode) Print("Error al abrir la operación: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
    }
}
//+------------------------------------------------------------------+
//| Calcular Take Profit dinámico                                    |
//+------------------------------------------------------------------+
double CalculateDynamicTP(ENUM_ORDER_TYPE order_type, double entry_price)
{
    double high_prices[], low_prices[];
    ArrayResize(high_prices, TP_Lookback_Period);
    ArrayResize(low_prices, TP_Lookback_Period);
    
    if(CopyHigh(_Symbol, _Period, 1, TP_Lookback_Period, high_prices) < TP_Lookback_Period || 
       CopyLow(_Symbol, _Period, 1, TP_Lookback_Period, low_prices) < TP_Lookback_Period)
    {
        if(DebugMode) Print("Error al copiar datos históricos para el TP dinámico.");
        return 0;
    }
    
    double dynamic_tp = 0;
    double offset = TP_Offset_Pips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    
    if(order_type == ORDER_TYPE_BUY)
    {
        int max_index = ArrayMaximum(high_prices, 0, TP_Lookback_Period);
        dynamic_tp = high_prices[max_index] - offset;
        if(dynamic_tp <= entry_price) return 0;
    }
    else
    {
        int min_index = ArrayMinimum(low_prices, 0, TP_Lookback_Period);
        dynamic_tp = low_prices[min_index] + offset;
        if(dynamic_tp >= entry_price) return 0;
    }
    
    if(DebugMode) Print("TP dinámico calculado: ", dynamic_tp, " desde precio de entrada ", entry_price);
    return dynamic_tp;
}
//+------------------------------------------------------------------+
//| Gestionar transacciones                                          |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
    if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
    {
        ulong deal_ticket = trans.deal;
        if(HistoryDealSelect(deal_ticket))
        {
            long magic_number = HistoryDealGetInteger(deal_ticket, DEAL_MAGIC);
            long entry_type = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
            if(magic_number == MagicNumber && entry_type == DEAL_ENTRY_OUT)
            {
                double profit = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT);
                if(profit < 0)
                {
                    consecutiveLosses++;
                    if(DebugMode) Print("Operación cerrada con pérdidas. Pérdidas consecutivas: ", consecutiveLosses);
                }
                else
                {
                    if(consecutiveLosses > 0)
                    {
                        if(DebugMode) Print("Racha de pérdidas rota. Reiniciando contador.");
                        consecutiveLosses = 0;
                    }
                }
                
                if(UseConsecutiveLossLimit && consecutiveLosses >= ConsecutiveLossLimit)
                {
                    tradingDisabledForDay = true;
                    if(DebugMode) Print("CORTOCIRCUITO: Límite de ", ConsecutiveLossLimit, " pérdidas consecutivas alcanzado. Se detiene el trading por hoy.");
                }
            }
        }
    }
}
//+------------------------------------------------------------------+
//| Verificar si se puede operar ahora                                |
//+------------------------------------------------------------------+
string CanTradeNow()
{
    datetime now = TimeCurrent();
    MqlDateTime tm_now, tm_last;
    TimeToStruct(now, tm_now);
    TimeToStruct(lastTradeDay, tm_last);
    
    if(tm_now.day_of_year != tm_last.day_of_year || tm_now.year != tm_last.year)
    {
        lastTradeDay = now;
        tradesToday = 0;
        consecutiveLosses = 0;
        tradingDisabledForDay = false;
        startOfDayBalance = AccountInfoDouble(ACCOUNT_BALANCE);
        if(DebugMode) Print("Nuevo día de trading. Contadores y cortocircuitos reseteados. Balance inicial: ", startOfDayBalance);
    }
    
    if(tradingDisabledForDay)
        return "Trading deshabilitado por cortocircuito de seguridad.";
    
    if(UseDailyLossLimit)
    {
        currentBalance = AccountInfoDouble(ACCOUNT_BALANCE);
        if(startOfDayBalance > 0)
        {
            double lossPercent = ((startOfDayBalance - currentBalance) / startOfDayBalance) * 100.0;
            if(lossPercent >= DailyLossLimitPercent)
            {
                tradingDisabledForDay = true;
                return StringFormat("CORTOCIRCUITO: Límite de pérdida diaria del %.2f%% alcanzado.", DailyLossLimitPercent);
            }
        }
    }
    
    if(tradesToday >= MaxTradesPerDay)
        return StringFormat("Límite máximo de operaciones diarias (%d) alcanzado.", MaxTradesPerDay);
    
    return "OK";
}
//+------------------------------------------------------------------+
//| Señal de entrada para compra                                     |
//+------------------------------------------------------------------+
bool EntrySignalBuy()
{
    int bars_to_copy = BOS_Lookback_Period + 2;
    BarData bars;
    ArrayResize(bars.open, bars_to_copy);
    ArrayResize(bars.high, bars_to_copy);
    ArrayResize(bars.low, bars_to_copy);
    ArrayResize(bars.close, bars_to_copy);
    
    if(CopyOpen(_Symbol, _Period, 1, bars_to_copy, bars.open) < bars_to_copy || 
       CopyHigh(_Symbol, _Period, 1, bars_to_copy, bars.high) < bars_to_copy || 
       CopyLow(_Symbol, _Period, 1, bars_to_copy, bars.low) < bars_to_copy || 
       CopyClose(_Symbol, _Period, 1, bars_to_copy, bars.close) < bars_to_copy)
    {
        if(DebugMode) Print("Error copiando datos de velas para señal de compra.");
        return false;
    }
    
    double bodySize = MathAbs(bars.close[0] - bars.open[0]);
    double candleRange = bars.high[0] - bars.low[0];
    if(candleRange == 0 || (bodySize / candleRange * 100) < MinCandleBodyPct)
        return false;
    
    bool isEngulfing = bars.close[0] > bars.open[0] && 
                       bars.close[1] < bars.open[1] && 
                       bars.close[0] > bars.open[1] && 
                       bars.open[0] < bars.close[1];
    if(!isEngulfing)
        return false;
    
    double highestHigh = 0;
    for(int i = 1; i < bars_to_copy; i++)
    {
        if(bars.high[i] > highestHigh)
            highestHigh = bars.high[i];
    }
    
    if(bars.close[0] <= highestHigh)
        return false;
    
    return true;
}
//+------------------------------------------------------------------+
//| Señal de entrada para venta                                      |
//+------------------------------------------------------------------+
bool EntrySignalSell()
{
    int bars_to_copy = BOS_Lookback_Period + 2;
    BarData bars;
    ArrayResize(bars.open, bars_to_copy);
    ArrayResize(bars.high, bars_to_copy);
    ArrayResize(bars.low, bars_to_copy);
    ArrayResize(bars.close, bars_to_copy);
    
    if(CopyOpen(_Symbol, _Period, 1, bars_to_copy, bars.open) < bars_to_copy || 
       CopyHigh(_Symbol, _Period, 1, bars_to_copy, bars.high) < bars_to_copy || 
       CopyLow(_Symbol, _Period, 1, bars_to_copy, bars.low) < bars_to_copy || 
       CopyClose(_Symbol, _Period, 1, bars_to_copy, bars.close) < bars_to_copy)
    {
        if(DebugMode) Print("Error copiando datos de velas para señal de venta.");
        return false;
    }
    
    double bodySize = MathAbs(bars.close[0] - bars.open[0]);
    double candleRange = bars.high[0] - bars.low[0];
    if(candleRange == 0 || (bodySize / candleRange * 100) < MinCandleBodyPct)
        return false;
    
    bool isEngulfing = bars.close[0] < bars.open[0] && 
                       bars.close[1] > bars.open[1] && 
                       bars.close[0] < bars.open[1] && 
                       bars.open[0] > bars.close[1];
    if(!isEngulfing)
        return false;
    
    double lowestLow = 999999;
    for(int i = 1; i < bars_to_copy; i++)
    {
        if(bars.low[i] < lowestLow)
            lowestLow = bars.low[i];
    }
    
    if(bars.close[0] >= lowestLow)
        return false;
    
    return true;
}
//+------------------------------------------------------------------+
//| Gestionar riesgo de posiciones abiertas                          |
//+------------------------------------------------------------------+
void ManageOpenPositionRisk()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(pos.SelectByIndex(i))
        {
            if(pos.Symbol() == _Symbol && pos.Magic() == MagicNumber)
            {
                double open_price = pos.PriceOpen();
                double current_sl = pos.StopLoss();
                double current_tp = pos.TakeProfit();
                
                if(UseBreakEven)
                {
                    double be_trigger_pips = BE_Trigger_Pips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    double be_offset_pips = BE_Offset_Pips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    
                    if(pos.PositionType() == POSITION_TYPE_BUY)
                    {
                        if(SymbolInfoDouble(_Symbol, SYMBOL_BID) >= open_price + be_trigger_pips)
                        {
                            double new_sl = open_price + be_offset_pips;
                            if(current_sl < new_sl)
                            {
                                if(trade.PositionModify(_Symbol, new_sl, current_tp))
                                    if(DebugMode) Print("Break Even activado para la COMPRA #", pos.Ticket());
                            }
                        }
                    }
                    else if(pos.PositionType() == POSITION_TYPE_SELL)
                    {
                        if(SymbolInfoDouble(_Symbol, SYMBOL_ASK) <= open_price - be_trigger_pips)
                        {
                            double new_sl = open_price - be_offset_pips;
                            if(current_sl > new_sl || current_sl == 0)
                            {
                                if(trade.PositionModify(_Symbol, new_sl, current_tp))
                                    if(DebugMode) Print("Break Even activado para la VENTA #", pos.Ticket());
                            }
                        }
                    }
                }
                
                if(UseTrailingStop)
                {
                    double ts_distance_pips = TrailingStopPips * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    
                    if(pos.PositionType() == POSITION_TYPE_BUY)
                    {
                        double new_sl = SymbolInfoDouble(_Symbol, SYMBOL_BID) - ts_distance_pips;
                        if(new_sl > current_sl && new_sl > open_price)
                        {
                            if(trade.PositionModify(_Symbol, new_sl, current_tp))
                                if(DebugMode) Print("Trailing Stop actualizado para la COMPRA #", pos.Ticket(), " a ", new_sl);
                        }
                    }
                    else if(pos.PositionType() == POSITION_TYPE_SELL)
                    {
                        double new_sl = SymbolInfoDouble(_Symbol, SYMBOL_ASK) + ts_distance_pips;
                        if((new_sl < current_sl || current_sl == 0) && new_sl < open_price)
                        {
                            if(trade.PositionModify(_Symbol, new_sl, current_tp))
                                if(DebugMode) Print("Trailing Stop actualizado para la VENTA #", pos.Ticket(), " a ", new_sl);
                        }
                    }
                }
            }
        }
    }
}
//+------------------------------------------------------------------+
//| Calcular tamaño del lote                                         |
//+------------------------------------------------------------------+
double CalculateLotSize(double stopLossDistance, double riskPercentage)
{
    double account_balance = AccountInfoDouble(ACCOUNT_BALANCE);
    double risk_amount = account_balance * (riskPercentage / 100.0);
    double tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double contract_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
    double leverage = (double)AccountInfoInteger(ACCOUNT_LEVERAGE);

    if(stopLossDistance <= 0 || tick_value <= 0 || tick_size <= 0 || contract_size <= 0 || leverage <= 0)
    {
        if(DebugMode) Print("Error en parámetros de cálculo de lote.");
        return 0.0;
    }

    // Cálculo ajustado: lot_size = (risk_amount * leverage) / (stopLossDistance * contract_size * price)
    double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double lot_size = (risk_amount * leverage) / (stopLossDistance * contract_size * price);
    double min_vol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double max_vol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    double step_vol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

    lot_size = MathRound(lot_size / step_vol) * step_vol;
    if(lot_size < min_vol) lot_size = min_vol;
    if(lot_size > max_vol) lot_size = max_vol;
    if(lot_size > 1.0)
    {
        if(DebugMode) Print("Lote ajustado de ", DoubleToString(lot_size, 2), " a 1.0 por límite de seguridad.");
        lot_size = 1.0;
    }

    return lot_size;
}
//+------------------------------------------------------------------+
//| Obtener valor del ATR                                            |
//+------------------------------------------------------------------+
bool GetATRValue(double &result)
{
    double atrBuffer[];
    ArrayResize(atrBuffer, 1);
    ArraySetAsSeries(atrBuffer, true);
    
    if(CopyBuffer(atrHandle, 0, 0, 1, atrBuffer) == 1)
    {
        result = atrBuffer[0];
        if(DebugMode) Print("ATR obtenido: ", DoubleToString(result, 5));
        return true;
    }
    if(DebugMode) Print("Error obteniendo valor ATR.");
    return false;
}
//+------------------------------------------------------------------+
//| Ajustar riesgo basado en el desempeño                            |
//+------------------------------------------------------------------+
double AdjustRiskBasedOnPerformance()
{
    double lossPercent = ((startOfDayBalance - currentBalance) / startOfDayBalance) * 100.0;
    if(lossPercent > 1.0) // Si hay pérdida > 1%, reducir riesgo
        return MathMax(0.5, Risk_Percent_Of_Capital - (lossPercent / 10.0)); // Mínimo 0.5%
    return Risk_Percent_Of_Capital;
}
//+------------------------------------------------------------------+
//| Obtener nivel de margen (carga del depósito)                     |
//+------------------------------------------------------------------+
double GetMarginLevel()
{
    double equity = AccountInfoDouble(ACCOUNT_EQUITY);
    double margin = AccountInfoDouble(ACCOUNT_MARGIN);
    if(margin == 0 && equity > 0 && PositionsTotal() == 0)
        return 100.0; // Sin posiciones, margen predeterminado 100%
    else if(margin == 0) 
    {
        if(DebugMode) Print("Error crítico: Margen cero detectado con balance o posiciones.");
        return 0;
    }
    return (equity / margin) * 100.0;
}
//+------------------------------------------------------------------+
//| Fin del código                                                   |
//+------------------------------------------------------------------+

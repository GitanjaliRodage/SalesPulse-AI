/**
 * Revenue forecasting using a simple, explainable least-squares trend over monthly closed-won revenue.
 * The model is implemented in Apex so the feature remains available even if the external ML service is down.
 * Results are persisted in Sales_Forecast__c with deterministic external IDs for idempotent upserts.
 */
public with sharing class SalesForecastService {
    public class ForecastPoint {
        @AuraEnabled public String period;
        @AuraEnabled public String label;
        @AuraEnabled public Date monthDate;
        @AuraEnabled public Decimal actual;
        @AuraEnabled public Decimal predicted;
        @AuraEnabled public Decimal lowerBound;
        @AuraEnabled public Decimal upperBound;
        @AuraEnabled public Decimal confidence;
        @AuraEnabled public String type;
        @AuraEnabled public Integer opportunityCount;
    }

    public class RepPerformance implements Comparable {
        @AuraEnabled public Id ownerId;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Decimal wonAmount;
        @AuraEnabled public Integer wonCount;

        public Integer compareTo(Object other) {
            RepPerformance that = (RepPerformance) other;
            Decimal thisAmount = this.wonAmount == null ? 0 : this.wonAmount;
            Decimal thatAmount = that.wonAmount == null ? 0 : that.wonAmount;
            if (thisAmount == thatAmount) {
                return 0;
            }
            return thisAmount > thatAmount ? -1 : 1;
        }
    }

    public class ForecastSummary {
        @AuraEnabled public List<ForecastPoint> points = new List<ForecastPoint>();
        @AuraEnabled public List<RepPerformance> topReps = new List<RepPerformance>();
        @AuraEnabled public Decimal pipelineValue = 0;
        @AuraEnabled public Decimal nextMonthForecast = 0;
        @AuraEnabled public Decimal confidence = 0;
        @AuraEnabled public String modelVersion;
        @AuraEnabled public String generatedAt;
        @AuraEnabled public String currencyIsoCode;
        @AuraEnabled public Boolean usingFallback = false;
    }

    @AuraEnabled(cacheable=true)
    public static ForecastSummary getForecastSummary() {
        Date today = Date.today();
        Date currentMonth = Date.newInstance(today.year(), today.month(), 1);
        Integer lookback = SalesPulseConfig.getForecastLookbackMonths();
        Date historyStart = currentMonth.addMonths(-lookback);
        Date historyEnd = currentMonth.addDays(-1);

        Map<String, Decimal> actualByPeriod = new Map<String, Decimal>();
        for (AggregateResult row : [
            SELECT CALENDAR_YEAR(CloseDate) yr, CALENDAR_MONTH(CloseDate) mo, SUM(Amount) total
            FROM Opportunity
            WHERE IsWon = true AND CloseDate >= :historyStart AND CloseDate <= :historyEnd
            WITH SYSTEM_MODE
            GROUP BY CALENDAR_YEAR(CloseDate), CALENDAR_MONTH(CloseDate)
        ]) {
            actualByPeriod.put(periodKey((Integer) row.get('yr'), (Integer) row.get('mo')), toDecimal(row.get('total')));
        }

        List<Decimal> series = new List<Decimal>();
        ForecastSummary summary = new ForecastSummary();
        for (Integer offset = lookback; offset >= 1; offset--) {
            Date monthDate = currentMonth.addMonths(-offset);
            Decimal actual = actualByPeriod.containsKey(periodKey(monthDate)) ? actualByPeriod.get(periodKey(monthDate)) : 0;
            series.add(actual);

            ForecastPoint point = new ForecastPoint();
            point.period = periodKey(monthDate);
            point.label = monthLabel(monthDate);
            point.monthDate = monthDate;
            point.actual = actual;
            point.type = 'Actual';
            summary.points.add(point);
        }

        Trend trend = calculateTrend(series);
        Date pipelineEnd = currentMonth.addMonths(3).addDays(-1);
        Map<String, Integer> openCounts = new Map<String, Integer>();
        Decimal pipelineValue = 0;
        for (AggregateResult row : [
            SELECT CALENDAR_YEAR(CloseDate) yr, CALENDAR_MONTH(CloseDate) mo, COUNT(Id) total, SUM(Amount) amount
            FROM Opportunity
            WHERE IsClosed = false AND CloseDate >= :currentMonth AND CloseDate <= :pipelineEnd
            WITH SYSTEM_MODE
            GROUP BY CALENDAR_YEAR(CloseDate), CALENDAR_MONTH(CloseDate)
        ]) {
            openCounts.put(periodKey((Integer) row.get('yr'), (Integer) row.get('mo')), ((Integer) row.get('total')));
            pipelineValue += toDecimal(row.get('amount'));
        }

        for (Integer step = 0; step < 3; step++) {
            Date monthDate = currentMonth.addMonths(step);
            Decimal predicted = trend.predict(series.size() + step);
            if (predicted < 0) {
                predicted = 0;
            }
            Decimal spread = trend.spread == null ? 0 : trend.spread * (1 + step * 0.25);
            ForecastPoint point = new ForecastPoint();
            point.period = periodKey(monthDate);
            point.label = monthLabel(monthDate);
            point.monthDate = monthDate;
            point.predicted = predicted.setScale(2);
            point.lowerBound = (predicted - spread).setScale(2);
            point.upperBound = (predicted + spread).setScale(2);
            if (point.lowerBound < 0) {
                point.lowerBound = 0;
            }
            point.confidence = trend.confidence;
            point.type = trend.usingFallback ? 'Heuristic Fallback' : 'AI Prediction';
            point.opportunityCount = openCounts.containsKey(periodKey(monthDate)) ? openCounts.get(periodKey(monthDate)) : 0;
            summary.points.add(point);
        }

        summary.pipelineValue = pipelineValue.setScale(2);
        Date nextMonth = currentMonth.addMonths(1);
        for (ForecastPoint point : summary.points) {
            if (point.predicted != null && point.monthDate == nextMonth) {
                summary.nextMonthForecast = point.predicted;
                summary.confidence = point.confidence;
                break;
            }
        }
        summary.topReps = getTopReps(historyStart, historyEnd);
        summary.modelVersion = SalesPulseConstants.MODEL_FORECAST;
        summary.generatedAt = System.now().format('yyyy-MM-dd HH:mm');
        summary.currencyIsoCode = UserInfo.getDefaultCurrency();
        summary.usingFallback = trend.usingFallback;
        return summary;
    }

    /**
     * Persists the next three monthly forecasts. Safe to run repeatedly thanks to the external id.
     */
    @AuraEnabled
    public static Integer generateForecasts() {
        ForecastSummary summary = getForecastSummary();
        List<Sales_Forecast__c> rows = new List<Sales_Forecast__c>();
        for (ForecastPoint point : summary.points) {
            if (point.predicted == null) {
                continue;
            }
            Sales_Forecast__c row = new Sales_Forecast__c();
            row.External_Id__c = 'FORECAST-' + point.period;
            row.Forecast_Month__c = point.monthDate;
            row.Forecast_Type__c = point.type;
            row.Predicted_Revenue__c = point.predicted;
            row.Lower_Bound__c = point.lowerBound;
            row.Upper_Bound__c = point.upperBound;
            row.Confidence__c = point.confidence;
            row.Opportunity_Count__c = point.opportunityCount;
            row.Model_Version__c = summary.modelVersion;
            row.Generated_At__c = System.now();
            row.Notes__c = point.type == 'AI Prediction'
                ? 'Least-squares monthly trend generated by SalesPulse AI.'
                : 'Fallback average model: insufficient history for a reliable trend.';
            rows.add(row);
        }
        if (rows.isEmpty()) {
            return 0;
        }
        Database.upsert(rows, Sales_Forecast__c.External_Id__c, true, AccessLevel.SYSTEM_MODE);
        return rows.size();
    }

    private class Trend {
        private Decimal intercept = 0;
        private Decimal slope = 0;
        private Decimal spread = 0;
        private Decimal confidence = 40;
        private Boolean usingFallback = false;

        private Decimal predict(Integer x) {
            return intercept + (slope * x);
        }
    }

    private static Trend calculateTrend(List<Decimal> series) {
        Trend trend = new Trend();
        Integer n = series.size();
        if (n == 0) {
            trend.usingFallback = true;
            trend.confidence = 25;
            return trend;
        }

        Decimal sumX = 0;
        Decimal sumY = 0;
        Decimal sumXY = 0;
        Decimal sumXX = 0;
        for (Integer i = 0; i < n; i++) {
            sumX += i;
            sumY += series[i];
            sumXY += i * series[i];
            sumXX += i * i;
        }
        Decimal denominator = (n * sumXX) - (sumX * sumX);
        Decimal slope = denominator == 0 ? 0 : ((n * sumXY) - (sumX * sumY)) / denominator;
        Decimal intercept = (sumY - (slope * sumX)) / n;

        Decimal meanY = sumY / n;
        Decimal ssTot = 0;
        Decimal ssRes = 0;
        for (Integer i = 0; i < n; i++) {
            Decimal fitted = intercept + (slope * i);
            Decimal actual = series[i];
            ssTot += (actual - meanY) * (actual - meanY);
            ssRes += (actual - fitted) * (actual - fitted);
        }

        if (n < 3 || ssTot == 0 || denominator == 0) {
            Decimal total = 0;
            Integer count = 0;
            for (Integer i = Math.max(0, n - 3); i < n; i++) {
                total += series[i];
                count++;
            }
            trend.usingFallback = true;
            trend.intercept = count == 0 ? 0 : total / count;
            trend.slope = 0;
            trend.spread = trend.intercept * 0.25;
            trend.confidence = 35;
            return trend;
        }

        Decimal rSquared = 1 - (ssRes / ssTot);
        if (rSquared < 0) {
            rSquared = 0;
        }
        if (rSquared > 1) {
            rSquared = 1;
        }
        Decimal standardDeviation = 0;
        if (ssRes > 0 && n > 1) {
            standardDeviation = Decimal.valueOf(Math.sqrt((ssRes / (n - 1)).doubleValue()));
        }

        trend.intercept = intercept;
        trend.slope = slope;
        trend.spread = standardDeviation == 0 ? (intercept * 0.1) : standardDeviation;
        trend.confidence = SalesPulseConstants.clamp((rSquared * 100), 30, 92);
        trend.usingFallback = false;
        return trend;
    }

    private static List<RepPerformance> getTopReps(Date historyStart, Date historyEnd) {
        Map<Id, RepPerformance> reps = new Map<Id, RepPerformance>();
        for (AggregateResult row : [
            SELECT OwnerId ownerId, SUM(Amount) amount, COUNT(Id) total
            FROM Opportunity
            WHERE IsWon = true AND CloseDate >= :historyStart AND CloseDate <= :historyEnd
            WITH SYSTEM_MODE
            GROUP BY OwnerId
        ]) {
            RepPerformance rep = new RepPerformance();
            rep.ownerId = (Id) row.get('ownerId');
            rep.wonAmount = toDecimal(row.get('amount'));
            rep.wonCount = ((Integer) row.get('total'));
            reps.put(rep.ownerId, rep);
        }
        List<RepPerformance> ranked = new List<RepPerformance>(reps.values());
        ranked.sort();
        List<RepPerformance> top = new List<RepPerformance>();
        for (Integer i = 0; i < ranked.size() && i < 5; i++) {
            top.add(ranked[i]);
        }
        if (!top.isEmpty()) {
            Set<Id> ownerIds = new Set<Id>();
            for (RepPerformance rep : top) {
                ownerIds.add(rep.ownerId);
            }
            Map<Id, User> users = new Map<Id, User>([
                SELECT Id, Name
                FROM User
                WHERE Id IN :ownerIds
                WITH SYSTEM_MODE
            ]);
            for (RepPerformance rep : top) {
                User owner = users.get(rep.ownerId);
                rep.ownerName = owner == null ? 'Unknown user' : owner.Name;
            }
        }
        return top;
    }

    private static String periodKey(Date value) {
        return periodKey(value.year(), value.month());
    }

    private static String periodKey(Integer yearValue, Integer monthValue) {
        return String.valueOf(yearValue) + '-' + (monthValue < 10 ? '0' + monthValue : String.valueOf(monthValue));
    }

    private static String monthLabel(Date value) {
        return DateTime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('MMM yyyy');
    }

    private static Decimal toDecimal(Object value) {
        if (value == null) {
            return 0;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof Integer) {
            return Decimal.valueOf((Integer) value);
        }
        if (value instanceof Long) {
            return Decimal.valueOf((Long) value);
        }
        if (value instanceof Double) {
            return Decimal.valueOf((Double) value);
        }
        return Decimal.valueOf(String.valueOf(value));
    }
}

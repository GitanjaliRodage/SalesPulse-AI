@IsTest
private class SalesForecastServiceTest {
    @IsTest
    static void testForecastSummaryAndPersistence() {
        SalesPulseTestFactory.configureFallback();
        Account account = SalesPulseTestFactory.createAccount('Forecast Co');
        Date currentMonth = Date.today().toStartOfMonth();

        for (Integer i = 1; i <= 6; i++) {
            SalesPulseTestFactory.createWonOpportunity(account.Id, 10000 * i, currentMonth.addMonths(-i));
        }
        SalesPulseTestFactory.createOpportunity(account.Id, 'Proposal/Price Quote', 25000, currentMonth.addMonths(1));

        Test.startTest();
        SalesForecastService.ForecastSummary summary = SalesForecastService.getForecastSummary();
        Integer generated = SalesForecastService.generateForecasts();
        Integer updated = SalesForecastService.generateForecasts();
        Test.stopTest();

        System.assertEquals(15, summary.points.size());
        System.assertEquals(3, generated);
        System.assertEquals(3, updated);
        System.assertEquals(3, [SELECT COUNT() FROM Sales_Forecast__c]);
        System.assert(summary.pipelineValue > 0);
        System.assert(summary.nextMonthForecast >= 0);
        System.assert(summary.topReps.size() >= 1);
        System.assertEquals('apex-trend-v1', summary.modelVersion);

        Integer actualPoints = 0;
        Integer forecastPoints = 0;
        for (SalesForecastService.ForecastPoint point : summary.points) {
            if (point.type == 'Actual') {
                actualPoints++;
            } else {
                forecastPoints++;
                System.assertNotEquals(null, point.predicted);
                System.assertNotEquals(null, point.lowerBound);
                System.assertNotEquals(null, point.upperBound);
            }
        }
        System.assertEquals(12, actualPoints);
        System.assertEquals(3, forecastPoints);

        Sales_Forecast__c stored = [
            SELECT Forecast_Month__c, Predicted_Revenue__c, Forecast_Type__c, External_Id__c, Confidence__c
            FROM Sales_Forecast__c
            ORDER BY Forecast_Month__c ASC
            LIMIT 1
        ];
        System.assertNotEquals(null, stored.Predicted_Revenue__c);
        System.assert(stored.External_Id__c.startsWith('FORECAST-'));
        System.assertNotEquals(null, stored.Confidence__c);
    }

    @IsTest
    static void testForecastFallbackWithoutHistory() {
        SalesPulseTestFactory.configureFallback();

        Test.startTest();
        SalesForecastService.ForecastSummary summary = SalesForecastService.getForecastSummary();
        Integer generated = SalesForecastService.generateForecasts();
        Test.stopTest();

        System.assertEquals(true, summary.usingFallback);
        System.assertEquals(15, summary.points.size());
        System.assertEquals(0, summary.topReps.size());
        System.assertEquals(3, generated);

        Integer fallbackPoints = 0;
        for (SalesForecastService.ForecastPoint point : summary.points) {
            if (point.predicted != null && point.type == 'Heuristic Fallback') {
                fallbackPoints++;
            }
        }
        System.assertEquals(3, fallbackPoints);
    }
}

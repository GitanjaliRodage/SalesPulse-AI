@IsTest
private class AnalyticsControllerTest {
    @IsTest
    static void testDashboardMetricsWithData() {
        SalesPulseTestFactory.configureFallback();
        Lead hotLead = SalesPulseTestFactory.createLead('Qualified');
        Lead warmLead = SalesPulseTestFactory.createLead('Working - Contacted');
        Lead coldLead = SalesPulseTestFactory.createLead('New');
        SalesPulseTestFactory.createLead('Nurturing');

        hotLead.AI_Classification__c = 'Hot';
        hotLead.AI_Score__c = 88;
        warmLead.AI_Classification__c = 'Warm';
        warmLead.AI_Score__c = 55;
        coldLead.AI_Classification__c = 'Cold';
        coldLead.AI_Score__c = 22;
        update new List<Lead>{ hotLead, warmLead, coldLead };

        Account account = SalesPulseTestFactory.createAccount('Analytics Co');
        SalesPulseTestFactory.createWonOpportunity(account.Id, 80000, Date.today().addDays(-10));
        SalesPulseTestFactory.createOpportunity(account.Id, 'Proposal/Price Quote', 45000, Date.today().addDays(20));

        Test.startTest();
        AnalyticsController.DashboardData data = AnalyticsController.getDashboardData();
        Test.stopTest();

        System.assert(data.metrics.totalLeads >= 4);
        System.assert(data.metrics.hotLeads >= 1);
        System.assert(data.metrics.warmLeads >= 1);
        System.assert(data.metrics.coldLeads >= 1);
        System.assert(data.metrics.unscoredLeads >= 1);
        System.assert(data.metrics.totalOpportunities >= 2);
        System.assert(data.metrics.wonOpportunities >= 1);
        System.assert(data.metrics.openOpportunities >= 1);
        System.assert(data.metrics.wonRevenue >= 80000);
        System.assert(data.metrics.pipelineValue >= 45000);
        System.assert(data.metrics.expectedRevenue >= 0);
        System.assert(data.metrics.averageLeadScore > 0);
        System.assert(data.metrics.averageDealSize > 0);
        System.assertNotEquals(null, data.metrics.generatedAt);
        System.assert(data.leadSources.size() >= 1);
        System.assertEquals(6, data.funnel.size());
        System.assertEquals(4, data.classifications.size());
        System.assertNotEquals(null, data.currencyIsoCode);
    }

    @IsTest
    static void testDashboardWithNoData() {
        SalesPulseTestFactory.configureFallback();

        Test.startTest();
        AnalyticsController.DashboardData data = AnalyticsController.getDashboardData();
        Test.stopTest();

        System.assertEquals(0, data.metrics.totalLeads);
        System.assertEquals(0, data.metrics.totalOpportunities);
        System.assertEquals(0, data.metrics.conversionRate);
        System.assertEquals(0, data.metrics.wonRevenue);
        System.assertEquals(0, data.metrics.averageDealSize);
    }
}

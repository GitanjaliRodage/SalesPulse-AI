@IsTest
private class LeadAutomationTest {
    @IsTest
    static void testAutoScoringOnInsert() {
        SalesPulseTestFactory.configureAutoScoring();

        Test.startTest();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');
        Test.stopTest();

        Lead updated = [
            SELECT AI_Score__c, AI_Classification__c, AI_Last_Scored__c, AI_Score_Source__c
            FROM Lead
            WHERE Id = :leadRecord.Id
        ];
        System.assertNotEquals(null, updated.AI_Score__c);
        System.assertNotEquals(null, updated.AI_Classification__c);
        System.assertNotEquals(null, updated.AI_Last_Scored__c);
        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, updated.AI_Score_Source__c);
        System.assertEquals(1, [SELECT COUNT() FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id]);
    }

    @IsTest
    static void testRescoreWhenModelInputChanges() {
        SalesPulseTestFactory.configureAutoScoring();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');

        Test.startTest();
        leadRecord.Website_Visits__c = 25;
        leadRecord.Email_Opens__c = 10;
        update leadRecord;
        Test.stopTest();

        List<Lead_Score__c> scores = [
            SELECT Id, Is_Current__c, Probability__c
            FROM Lead_Score__c
            WHERE Lead__c = :leadRecord.Id
            ORDER BY Scored_At__c DESC
        ];
        System.assert(scores.size() >= 1);
        System.assertEquals(1, [SELECT COUNT() FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id AND Is_Current__c = true]);
    }

    @IsTest
    static void testQualificationCreatesFollowUp() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('Working - Contacted');

        Test.startTest();
        leadRecord.Status = 'Qualified';
        update leadRecord;
        Test.stopTest();

        List<Follow_Up_History__c> pending = [
            SELECT Id, Status__c, Auto_Generated__c, Task_Id__c, Lead__c
            FROM Follow_Up_History__c
            WHERE Lead__c = :leadRecord.Id AND Status__c = 'Pending'
        ];
        System.assertEquals(1, pending.size());
        System.assertEquals(true, pending[0].Auto_Generated__c);
        System.assertNotEquals(null, pending[0].Task_Id__c);

        System.assertEquals(1, [SELECT COUNT() FROM Task WHERE WhoId = :leadRecord.Id AND Status != 'Completed']);

        Lead updated = [SELECT Next_Follow_Up__c FROM Lead WHERE Id = :leadRecord.Id];
        System.assertNotEquals(null, updated.Next_Follow_Up__c);

        List<Follow_Up_History__c> completedAudit = [
            SELECT Id FROM Follow_Up_History__c
            WHERE Lead__c = :leadRecord.Id AND Status__c = 'Completed'
        ];
        System.assertEquals(1, completedAudit.size());
    }

    @IsTest
    static void testTriggerHandlerBypass() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');
        LeadTriggerHandler.bypass = true;
        LeadTriggerHandler.afterInsert(new List<Lead>{ leadRecord });
        LeadTriggerHandler.afterUpdate(
            new List<Lead>{ leadRecord },
            new Map<Id, Lead>{ leadRecord.Id => leadRecord }
        );
        LeadTriggerHandler.bypass = false;
        System.assertEquals(0, [SELECT COUNT() FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id]);
    }

    @IsTest
    static void testOpportunityAiFieldsAndAccountHealth() {
        SalesPulseTestFactory.configureFallback();
        Account account = SalesPulseTestFactory.createAccount('Health Co');
        Date closeDate = Date.today().addDays(30);

        Test.startTest();
        Opportunity opp = SalesPulseTestFactory.createOpportunity(account.Id, 'Prospecting', 50000, closeDate);

        Opportunity saved = [
            SELECT Id, StageName, AI_Win_Probability__c, AI_Forecast_Category__c, AI_Last_Synced__c, AI_Insight__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];
        System.assertNotEquals(null, saved.AI_Win_Probability__c);
        System.assertNotEquals(null, saved.AI_Forecast_Category__c);
        System.assertNotEquals(null, saved.AI_Last_Synced__c);
        System.assertNotEquals(null, saved.AI_Insight__c);

        saved.StageName = 'Negotiation/Review';
        update saved;
        Test.stopTest();

        Opportunity negotiation = [
            SELECT AI_Win_Probability__c, AI_Forecast_Category__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];
        System.assert(negotiation.AI_Win_Probability__c == 75);
        System.assertEquals('Commit', negotiation.AI_Forecast_Category__c);

        Opportunity won = SalesPulseTestFactory.createWonOpportunity(account.Id, 120000, Date.today());
        Opportunity lost = SalesPulseTestFactory.createOpportunity(account.Id, 'Closed Lost', 30000, Date.today());

        System.assert([SELECT AI_Win_Probability__c FROM Opportunity WHERE Id = :won.Id].AI_Win_Probability__c == 100);
        System.assert([SELECT AI_Win_Probability__c FROM Opportunity WHERE Id = :lost.Id].AI_Win_Probability__c == 0);

        Account refreshed = [SELECT Health_Score__c, Last_Interaction__c, Customer_Since__c FROM Account WHERE Id = :account.Id];
        System.assertNotEquals(null, refreshed.Health_Score__c);
        System.assertNotEquals(null, refreshed.Last_Interaction__c);
        System.assertNotEquals(null, refreshed.Customer_Since__c);
    }

    @IsTest
    static void testConfigAndConstants() {
        SalesPulseConfig.overrideSettings = new SalesPulse_Settings__c(
            ML_Service_Enabled__c = false,
            Auto_Scoring_on_Lead_Change__c = false,
            Named_Credential__c = '',
            Request_Timeout_Ms__c = 10,
            Follow_Up_SLA_Hours__c = 0,
            Hot_Lead_Threshold__c = 50,
            Warm_Lead_Threshold__c = 80,
            Forecast_Lookback_Months__c = 1,
            Model_Version__c = ''
        );

        System.assertEquals(false, SalesPulseConfig.isMlEnabled());
        System.assertEquals(false, SalesPulseConfig.isAutoScoringEnabled());
        System.assertEquals('SalesPulse_ML', SalesPulseConfig.getCredentialName());
        System.assertEquals(1000, SalesPulseConfig.getRequestTimeoutMs());
        System.assertEquals(24, SalesPulseConfig.getFollowUpSlaHours());
        System.assert(SalesPulseConfig.getHotThreshold() == 50);
        System.assert(SalesPulseConfig.getWarmThreshold() == 50);
        System.assertEquals(3, SalesPulseConfig.getForecastLookbackMonths());
        System.assertEquals('salespulse-lead-conversion-v1', SalesPulseConfig.getModelVersion());
        System.assertEquals('Hot', SalesPulseConfig.classify(60));

        System.assertEquals('Hot', SalesPulseConstants.classify(70));
        System.assertEquals('Warm', SalesPulseConstants.classify(40));
        System.assertEquals('Cold', SalesPulseConstants.classify(10));
        System.assert(SalesPulseConstants.normaliseProbability(null) == 0);
        System.assert(SalesPulseConstants.normaliseProbability(0.82) == 82);
        System.assert(SalesPulseConstants.normaliseProbability(150) == 100);
        System.assert(SalesPulseConstants.clamp(-5, 0, 10) == 0);
        System.assert(SalesPulseConstants.clamp(20, 0, 10) == 10);

        SalesPulseConfig.overrideSettings.Request_Timeout_Ms__c = 999999;
        SalesPulseConfig.overrideSettings.Forecast_Lookback_Months__c = 30;
        System.assertEquals(120000, SalesPulseConfig.getRequestTimeoutMs());
        System.assertEquals(24, SalesPulseConfig.getForecastLookbackMonths());
    }
}

@IsTest
private class LeadConsoleControllerTest {
    @IsTest
    static void testLeadQueriesFiltersAndDetail() {
        SalesPulseTestFactory.configureFallback();
        Lead hot = SalesPulseTestFactory.createLead('Qualified', 'Referral', 'Technology', 200, 600000, 15, 8);
        Lead cold = SalesPulseTestFactory.createLead('New', 'Cold Call', 'Retail', 5, 20000, 0, 0);
        SalesPulseTestFactory.createLead('Nurturing', 'Web', 'Financial Services', 50, 100000, 3, 1);

        hot.AI_Classification__c = 'Hot';
        hot.AI_Score__c = 91;
        cold.AI_Classification__c = 'Cold';
        cold.AI_Score__c = 12;
        update new List<Lead>{ hot, cold };

        Lead hotOwnerFix = [SELECT Id, OwnerId FROM Lead WHERE Id = :hot.Id];
        hotOwnerFix.OwnerId = UserInfo.getUserId();
        update hotOwnerFix;
        Lead coldOwnerFix = [SELECT Id, OwnerId FROM Lead WHERE Id = :cold.Id];
        coldOwnerFix.OwnerId = UserInfo.getUserId();
        update coldOwnerFix;

        List<Lead> allLeads = LeadConsoleController.getLeads(null, null, null, false);
        System.assertEquals(3, allLeads.size());

        List<Lead> hotLeads = LeadConsoleController.getLeads(null, 'Qualified', 'Hot', true);
        System.assertEquals(1, hotLeads.size());

        List<Lead> unscored = LeadConsoleController.getLeads(null, 'All', 'Unscored', false);
        System.assertEquals(1, unscored.size());

        List<Lead> searched = LeadConsoleController.getLeads('SalesPulse Test Co', null, null, false);
        System.assertEquals(3, searched.size());

        LeadScoringService.ScoringResult result = LeadScoringService.scoreLead(hot.Id);
        System.assertNotEquals(null, result.probability);
        FollowUpService.createFollowUp(hot.Id, 'Call', 'Phone', System.now().addHours(2), 'Console follow-up.');

        LeadConsoleController.LeadDetail detail = LeadConsoleController.getLeadDetail(hot.Id);
        System.assertNotEquals(null, detail.leadRecord);
        System.assertNotEquals(null, detail.currentScore);
        System.assert(detail.scoreHistory.size() >= 1);
        System.assert(detail.followUps.size() >= 1);

        LeadScoringService.ScoringResult rescored = LeadConsoleController.rescoreLead(hot.Id);
        System.assertNotEquals(null, rescored.probability);
    }

    @IsTest
    static void testGlobalSearchAndValidation() {
        SalesPulseTestFactory.configureFallback();
        SalesPulseTestFactory.createLead('New', 'Web', 'Technology', 100, 200000, 5, 2);
        SalesPulseTestFactory.createAccount('Search Account');

        List<LeadConsoleController.SearchResult> emptyResults = LeadConsoleController.globalSearch('');
        System.assertEquals(0, emptyResults.size());

        List<LeadConsoleController.SearchResult> results = LeadConsoleController.globalSearch('SalesPulse');
        System.assertNotEquals(null, results);

        Boolean threw = false;
        try {
            LeadConsoleController.getLeadDetail(null);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assertEquals(true, threw);
    }
}

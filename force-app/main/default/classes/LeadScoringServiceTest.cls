@IsTest
private class LeadScoringServiceTest {
    private class MockHttpResponse implements HttpCalloutMock {
        private Integer statusCode;
        private String body;

        private MockHttpResponse(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }

        public HttpResponse respond(HttpRequest request) {
            System.assert(request.getEndpoint().contains('/predict'), 'Expected the /predict endpoint.');
            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setHeader('Content-Type', 'application/json');
            response.setBody(body);
            return response;
        }
    }

    @IsTest
    static void testHeuristicFallbackPersistsPrediction() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('Qualified', 'Referral', 'Technology', 250, 500000, 12, 6);

        LeadScoringService.ScoringResult result = LeadScoringService.scoreLead(leadRecord.Id);

        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, result.source);
        System.assertEquals('Hot', result.classification);
        System.assert(result.probability >= 90, 'Expected a high heuristic score for the referral lead.');
        System.assertNotEquals(null, result.leadScoreId);
        System.assertEquals(true, result.persisted);
        System.assert(result.reason.contains('heuristic'));

        Lead updatedLead = [
            SELECT AI_Score__c, AI_Classification__c, AI_Score_Source__c, AI_Last_Scored__c, AI_Model_Version__c
            FROM Lead
            WHERE Id = :leadRecord.Id
        ];
        System.assertEquals(result.probability, updatedLead.AI_Score__c);
        System.assertEquals('Hot', updatedLead.AI_Classification__c);
        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, updatedLead.AI_Score_Source__c);
        System.assertNotEquals(null, updatedLead.AI_Last_Scored__c);

        Lead_Score__c score = [
            SELECT Probability__c, Is_Current__c, Score_Source__c, Top_Factors__c, Reason__c
            FROM Lead_Score__c
            WHERE Lead__c = :leadRecord.Id
            LIMIT 1
        ];
        System.assertEquals(true, score.Is_Current__c);
        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, score.Score_Source__c);
        System.assertNotEquals(null, score.Top_Factors__c);

        LeadScoringService.scoreLead(leadRecord.Id);
        List<Lead_Score__c> allScores = [SELECT Is_Current__c FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id];
        Integer currentCount = 0;
        for (Lead_Score__c row : allScores) {
            if (row.Is_Current__c == true) {
                currentCount++;
            }
        }
        System.assertEquals(1, currentCount, 'Only one prediction may be current per lead.');
    }

    @IsTest
    static void testFallbackHandlesSparseLead() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = new Lead(LastName = 'Sparse', Company = 'Sparse Co', Status = 'New');
        insert leadRecord;

        LeadScoringService.ScoringResult result = LeadScoringService.scoreLead(leadRecord.Id);

        System.assert(result.probability >= 2 && result.probability <= 98);
        System.assertNotEquals(null, result.classification);
        System.assert(result.factors.size() > 0);
    }

    @IsTest
    static void testMlServiceSuccess() {
        SalesPulseTestFactory.configureMl();
        Lead leadRecord = new Lead(
            LastName = 'ML Lead',
            Company = 'ML Co',
            Status = 'Working - Contacted',
            LeadSource = 'Referral',
            Rating = 'Hot',
            Title = 'VP Sales',
            Country = 'United States',
            NumberOfEmployees = 250,
            AnnualRevenue = 500000,
            Website_Visits__c = 12,
            Email_Opens__c = 6,
            Days_Since_Last_Activity__c = 2
        );
        LeadScoringService.endpointOverride = 'https://ml.example.com/predict';
        String payload = '{"conversion_probability":82.5,"classification":"Hot","confidence":0.91,' +
            '"model_version":"random-forest-v1","reasons":["Strong engagement and senior buyer"],' +
            '"top_factors":[{"factor":"Lead source = Referral","impact":"positive"},' +
            '{"factor":"Website visits >= 10","impact":"positive"}]}';
        Test.setMock(HttpCalloutMock.class, new MockHttpResponse(200, payload));

        LeadScoringService.ScoringResult result = LeadScoringService.callMlService(leadRecord);

        System.assertEquals(SalesPulseConstants.SOURCE_ML, result.source);
        System.assertEquals(82.5, result.probability);
        System.assert(result.confidence == 91);
        System.assertEquals('Hot', result.classification);
        System.assertEquals('random-forest-v1', result.modelVersion);
        System.assert(result.reason.contains('Strong engagement'));
        System.assertEquals(2, result.factors.size());
    }

    @IsTest
    static void testMlServiceFailureFallsBack() {
        SalesPulseTestFactory.configureMl();
        Lead leadRecord = SalesPulseTestFactory.createLead('Qualified');
        LeadScoringService.endpointOverride = 'https://ml.example.com/predict';
        Test.setMock(HttpCalloutMock.class, new MockHttpResponse(503, '{"detail":"unavailable"}'));

        LeadScoringService.ScoringResult result = LeadScoringService.scoreLead(leadRecord.Id);

        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, result.source);
        System.assertEquals(true, result.persisted);
    }

    @IsTest
    static void testMlMalformedResponseFallsBack() {
        SalesPulseTestFactory.configureMl();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');
        LeadScoringService.endpointOverride = 'https://ml.example.com/predict';
        Test.setMock(HttpCalloutMock.class, new MockHttpResponse(200, 'not-json'));

        LeadScoringService.ScoringResult result = LeadScoringService.scoreLead(leadRecord.Id);

        System.assertEquals(SalesPulseConstants.SOURCE_FALLBACK, result.source);
    }

    @IsTest
    static void testInvalidLeadInput() {
        SalesPulseTestFactory.configureFallback();
        Boolean threw = false;
        try {
            LeadScoringService.scoreLead(null);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assertEquals(true, threw);

        Lead deletedLead = SalesPulseTestFactory.createLead('New');
        Id missingLeadId = deletedLead.Id;
        delete deletedLead;

        Boolean missingThrew = false;
        try {
            LeadScoringService.scoreLead(missingLeadId);
        } catch (AuraHandledException ex) {
            missingThrew = true;
        }
        System.assertEquals(true, missingThrew);
    }

    @IsTest
    static void testQueueableScoring() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');

        Test.startTest();
        LeadScoringQueueable.enqueue(new Set<Id>{ leadRecord.Id });
        Test.stopTest();

        List<Lead_Score__c> scores = [SELECT Id FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id];
        System.assertEquals(1, scores.size());
    }

    @IsTest
    static void testBatchAndSchedulerScoring() {
        SalesPulseTestFactory.configureFallback();
        SalesPulseTestFactory.createLead('New');
        SalesPulseTestFactory.createLead('Working - Contacted');

        Test.startTest();
        Database.executeBatch(new LeadScoringBatch(), 10);
        new LeadScoringScheduler().execute(null);
        Test.stopTest();

        System.assertEquals(2, [SELECT COUNT() FROM Lead_Score__c WHERE Is_Current__c = true]);
    }

    @IsTest
    static void testScoreLeadsSafelyIsolatesFailures() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');
        Lead deletedLead = SalesPulseTestFactory.createLead('New');
        Id missingLeadId = deletedLead.Id;
        delete deletedLead;

        LeadScoringService.scoreLeadsSafely(new List<Id>{ leadRecord.Id, missingLeadId });

        System.assertEquals(1, [SELECT COUNT() FROM Lead_Score__c WHERE Lead__c = :leadRecord.Id]);
    }
}

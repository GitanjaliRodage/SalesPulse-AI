@IsTest
private class FollowUpServiceTest {
    @IsTest
    static void testCreateAndCompleteFollowUp() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('Working - Contacted');

        Test.startTest();
        FollowUpService.FollowUpView view = FollowUpService.createFollowUp(
            leadRecord.Id, 'Call', 'Phone', System.now().addHours(4), 'Discuss pricing and next steps.'
        );
        Integer openBeforeCompletion = FollowUpService.getOpenFollowUps().size();
        Lead leadBeforeCompletion = [SELECT Next_Follow_Up__c FROM Lead WHERE Id = :leadRecord.Id];
        FollowUpService.FollowUpView completed = FollowUpService.completeFollowUp(view.id, 'Connected', 'Great conversation.');
        Test.stopTest();

        System.assertNotEquals(null, view.id);
        System.assertEquals('Pending', view.status);
        System.assertEquals('Phone', view.channel);
        System.assertNotEquals(null, view.leadName);

        System.assertEquals(1, [SELECT COUNT() FROM Task WHERE WhoId = :leadRecord.Id]);
        System.assertNotEquals(null, leadBeforeCompletion.Next_Follow_Up__c);

        System.assert(openBeforeCompletion >= 1);

        System.assertEquals('Completed', completed.status);
        System.assertEquals('Connected', completed.outcome);
        System.assertEquals(1, [SELECT COUNT() FROM Task WHERE WhoId = :leadRecord.Id AND Status = 'Completed']);
    }

    @IsTest
    static void testEnsureFollowUpsIsBulkSafeAndIdempotent() {
        SalesPulseTestFactory.configureFallback();
        Lead first = SalesPulseTestFactory.createLead('Qualified');
        Lead second = SalesPulseTestFactory.createLead('Qualified');
        List<Lead> leads = new List<Lead>{ first, second };

        Test.startTest();
        FollowUpService.ensureFollowUps(
            leads,
            'Automated qualification follow-up',
            'Phone',
            24,
            'Please contact this lead.',
            true
        );
        FollowUpService.ensureFollowUps(
            leads,
            'Duplicate attempt should be ignored',
            'Phone',
            24,
            'Duplicate.',
            true
        );
        FollowUpService.ensureFollowUpForLeadIds(new List<Id>{ first.Id, second.Id });
        Test.stopTest();

        System.assertEquals(1, [SELECT COUNT() FROM Follow_Up_History__c WHERE Lead__c = :first.Id AND Status__c = 'Pending']);
        System.assertEquals(1, [SELECT COUNT() FROM Follow_Up_History__c WHERE Lead__c = :second.Id AND Status__c = 'Pending']);
        System.assertEquals(2, [SELECT COUNT() FROM Task WHERE WhoId IN :new List<Id>{ first.Id, second.Id }]);
    }

    @IsTest
    static void testScheduledReminders() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');
        FollowUpService.FollowUpView view = FollowUpService.createFollowUp(
            leadRecord.Id, 'Email', 'Email', System.now().addHours(-2), 'Overdue by two hours.'
        );

        Test.startTest();
        Integer firstRun = FollowUpService.sendDueReminders();
        Integer secondRun = FollowUpService.sendDueReminders();
        new FollowUpScheduler().execute(null);
        Test.stopTest();

        System.assertEquals(1, firstRun);
        System.assertEquals(0, secondRun);
        Follow_Up_History__c history = [
            SELECT Status__c, Reminder_Count__c, Last_Reminder_Sent__c
            FROM Follow_Up_History__c
            WHERE Id = :view.id
        ];
        System.assertEquals('Overdue', history.Status__c);
        System.assertEquals(1, history.Reminder_Count__c);
        System.assertNotEquals(null, history.Last_Reminder_Sent__c);
        System.assert([SELECT COUNT() FROM Task WHERE WhoId = :leadRecord.Id AND Priority = 'High'] >= 1);
    }

    @IsTest
    static void testNormalisationAndValidation() {
        SalesPulseTestFactory.configureFallback();
        Lead leadRecord = SalesPulseTestFactory.createLead('New');

        FollowUpService.FollowUpView view = FollowUpService.createFollowUp(
            leadRecord.Id, 'Carrier Pigeon', 'Fax', null, 'Validate fallback values.'
        );
        System.assertEquals('Call', view.actionType);
        System.assertEquals('Phone', view.channel);
        System.assertNotEquals(null, view.dueDate);

        Boolean createThrew = false;
        try {
            FollowUpService.createFollowUp(null, 'Call', 'Phone', null, null);
        } catch (AuraHandledException ex) {
            createThrew = true;
        }
        System.assertEquals(true, createThrew);

        Boolean completeThrew = false;
        try {
            FollowUpService.completeFollowUp(null, null, null);
        } catch (AuraHandledException ex) {
            completeThrew = true;
        }
        System.assertEquals(true, completeThrew);
    }
}

@IsTest
private class Customer360ControllerTest {
    @IsTest
    static void testCustomerContext() {
        SalesPulseTestFactory.configureFallback();
        Account account = SalesPulseTestFactory.createAccount('Customer 360 Co');
        Contact contact = SalesPulseTestFactory.createContact(account.Id, 'Buyer');
        Opportunity openOpp = SalesPulseTestFactory.createOpportunity(account.Id, 'Proposal/Price Quote', 60000, Date.today().addDays(15));
        SalesPulseTestFactory.createWonOpportunity(account.Id, 90000, Date.today().addDays(-20));
        SalesPulseTestFactory.createFollowUpHistory(null, account.Id, System.now().addDays(-1));

        Task task = new Task();
        task.Subject = 'Executive check-in';
        task.WhatId = account.Id;
        task.Status = 'Completed';
        task.Priority = 'Normal';
        task.ActivityDate = Date.today();
        insert task;

        Test.startTest();
        Customer360Controller.CustomerContext context = Customer360Controller.getCustomerContext(account.Id);
        Test.stopTest();

        System.assertEquals(account.Id, context.account.Id);
        System.assertEquals(1, context.contacts.size());
        System.assertEquals(contact.Id, context.contacts[0].Id);
        System.assertEquals(2, context.opportunities.size());
        System.assertEquals(1, context.followUps.size());
        System.assertEquals(1, context.tasks.size());
        System.assert(context.openPipeline >= 60000);
        System.assert(context.wonRevenue >= 90000);
        System.assertEquals(1, context.openOpportunityCount);
        System.assertNotEquals(null, context.currencyIsoCode);
    }

    @IsTest
    static void testInvalidAccount() {
        Boolean threw = false;
        try {
            Customer360Controller.getCustomerContext(null);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assertEquals(true, threw);
    }
}

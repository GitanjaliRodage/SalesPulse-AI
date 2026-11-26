@IsTest
public class SalesPulseTestFactory {
    private static Integer sequence = 0;

    static {
        configureFallback();
    }

    public static void configureFallback() {
        SalesPulseConfig.overrideSettings = new SalesPulse_Settings__c(
            ML_Service_Enabled__c = false,
            Auto_Scoring_on_Lead_Change__c = false,
            Named_Credential__c = 'SalesPulse_ML',
            Request_Timeout_Ms__c = 5000,
            Follow_Up_SLA_Hours__c = 24,
            Hot_Lead_Threshold__c = 70,
            Warm_Lead_Threshold__c = 40,
            Forecast_Lookback_Months__c = 12,
            Model_Version__c = 'test-model-v1'
        );
    }

    public static void configureAutoScoring() {
        configureFallback();
        SalesPulseConfig.overrideSettings.Auto_Scoring_on_Lead_Change__c = true;
    }

    public static void configureMl() {
        configureFallback();
        SalesPulseConfig.overrideSettings.ML_Service_Enabled__c = true;
    }

    public static Lead createLead(String status, String source, String industry, Integer employees, Decimal revenue, Integer visits, Integer opens) {
        sequence++;
        Lead leadRecord = new Lead();
        leadRecord.FirstName = 'Test';
        leadRecord.LastName = 'Lead ' + sequence;
        leadRecord.Company = 'SalesPulse Test Co ' + sequence;
        leadRecord.Email = 'lead' + sequence + '@example.com';
        leadRecord.Phone = '555-0100';
        leadRecord.Status = status;
        leadRecord.LeadSource = source;
        leadRecord.Industry = industry;
        leadRecord.Rating = 'Hot';
        leadRecord.Country = 'United States';
        leadRecord.Title = 'VP of Sales';
        leadRecord.NumberOfEmployees = employees;
        leadRecord.AnnualRevenue = revenue;
        leadRecord.Website_Visits__c = visits;
        leadRecord.Email_Opens__c = opens;
        leadRecord.Days_Since_Last_Activity__c = 2;
        insert leadRecord;
        return leadRecord;
    }

    public static Lead createLead(String status) {
        return createLead(status, 'Referral', 'Technology', 250, 500000, 12, 6);
    }

    public static Account createAccount(String name) {
        sequence++;
        Account account = new Account();
        account.Name = name + ' ' + sequence;
        account.Industry = 'Technology';
        account.Type = 'Customer';
        account.Website = 'https://example.com';
        account.BillingCountry = 'United States';
        account.NumberOfEmployees = 300;
        account.AnnualRevenue = 2000000;
        insert account;
        return account;
    }

    public static Contact createContact(Id accountId, String lastName) {
        sequence++;
        Contact contact = new Contact();
        contact.AccountId = accountId;
        contact.FirstName = 'Test';
        contact.LastName = lastName + ' ' + sequence;
        contact.Email = 'contact' + sequence + '@example.com';
        contact.Title = 'Operations Manager';
        insert contact;
        return contact;
    }

    public static Opportunity createOpportunity(Id accountId, String stage, Decimal amount, Date closeDate) {
        sequence++;
        Opportunity opp = new Opportunity();
        opp.AccountId = accountId;
        opp.Name = 'SalesPulse Opportunity ' + sequence;
        opp.StageName = stage;
        opp.Amount = amount;
        opp.CloseDate = closeDate;
        insert opp;
        return opp;
    }

    public static Opportunity createWonOpportunity(Id accountId, Decimal amount, Date closeDate) {
        return createOpportunity(accountId, 'Closed Won', amount, closeDate);
    }

    public static Follow_Up_History__c createFollowUpHistory(Id leadId, Id accountId, DateTime due) {
        Follow_Up_History__c history = new Follow_Up_History__c();
        history.Lead__c = leadId;
        history.Account__c = accountId;
        history.Assigned_To__c = UserInfo.getUserId();
        history.Action_Type__c = 'Call';
        history.Channel__c = 'Phone';
        history.Status__c = 'Pending';
        history.Follow_Up_Date__c = due;
        history.Notes__c = 'Test follow-up';
        history.Auto_Generated__c = true;
        insert history;
        return history;
    }
}

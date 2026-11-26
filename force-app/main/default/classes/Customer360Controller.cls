/**
 * Read-only 360-degree customer view for an Account record page.
 */
public with sharing class Customer360Controller {
    public class CustomerContext {
        @AuraEnabled public Account account;
        @AuraEnabled public List<Contact> contacts = new List<Contact>();
        @AuraEnabled public List<Opportunity> opportunities = new List<Opportunity>();
        @AuraEnabled public List<Follow_Up_History__c> followUps = new List<Follow_Up_History__c>();
        @AuraEnabled public List<Task> tasks = new List<Task>();
        @AuraEnabled public Decimal openPipeline = 0;
        @AuraEnabled public Decimal wonRevenue = 0;
        @AuraEnabled public Integer openOpportunityCount = 0;
        @AuraEnabled public String currencyIsoCode;
    }

    @AuraEnabled(cacheable=true)
    public static CustomerContext getCustomerContext(Id accountId) {
        if (accountId == null) {
            throw new AuraHandledException('An Account Id is required.');
        }
        List<Account> accounts = [
            SELECT Id, Name, Industry, Type, Website, Phone, BillingStreet, BillingCity, BillingState,
                   BillingPostalCode, BillingCountry, AnnualRevenue, NumberOfEmployees, OwnerId, Owner.Name,
                   Health_Score__c, Customer_Since__c, Last_Interaction__c, CreatedDate
            FROM Account
            WHERE Id = :accountId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (accounts.isEmpty()) {
            throw new AuraHandledException('Account not found or you do not have access to it.');
        }

        CustomerContext context = new CustomerContext();
        context.account = accounts[0];
        context.contacts = [
            SELECT Id, Name, Title, Email, Phone, Department
            FROM Contact
            WHERE AccountId = :accountId
            WITH SYSTEM_MODE
            ORDER BY Name
            LIMIT 20
        ];
        context.opportunities = [
            SELECT Id, Name, StageName, Amount, Probability, ExpectedRevenue, CloseDate, IsWon, IsClosed,
                   AI_Win_Probability__c, AI_Forecast_Category__c, OwnerId, Owner.Name
            FROM Opportunity
            WHERE AccountId = :accountId
            WITH SYSTEM_MODE
            ORDER BY CloseDate DESC NULLS LAST
            LIMIT 25
        ];
        context.followUps = [
            SELECT Id, Name, Action_Type__c, Channel__c, Status__c, Outcome__c, Follow_Up_Date__c,
                   Notes__c, Auto_Generated__c, Days_Overdue__c, Assigned_To__r.Name
            FROM Follow_Up_History__c
            WHERE Account__c = :accountId
            WITH SYSTEM_MODE
            ORDER BY Follow_Up_Date__c DESC NULLS LAST
            LIMIT 20
        ];
        context.tasks = [
            SELECT Id, Subject, Status, Priority, ActivityDate, Description
            FROM Task
            WHERE WhatId = :accountId
            WITH SYSTEM_MODE
            ORDER BY ActivityDate DESC NULLS LAST
            LIMIT 20
        ];

        for (Opportunity opp : context.opportunities) {
            if (opp.IsClosed == false) {
                if (opp.Amount != null) {
                    context.openPipeline += opp.Amount;
                }
                context.openOpportunityCount++;
            }
            if (opp.IsWon == true && opp.Amount != null) {
                context.wonRevenue += opp.Amount;
            }
        }
        context.currencyIsoCode = UserInfo.getDefaultCurrency();
        return context;
    }
}

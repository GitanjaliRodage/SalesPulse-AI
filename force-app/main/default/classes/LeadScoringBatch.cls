/**
 * Batch re-scoring of leads that are stale or have never been scored.
 * Schedule from Setup or with:
 *   System.schedule('SalesPulse Nightly Lead Scoring', '0 0 2 * * ?', new LeadScoringScheduler());
 */
public with sharing class LeadScoringBatch implements Database.Batchable<SObject>, Database.AllowsCallouts {
    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator([
            SELECT Id
            FROM Lead
            WHERE IsConverted = false
              AND (AI_Last_Scored__c = null OR AI_Last_Scored__c < LAST_N_DAYS:30)
            WITH SYSTEM_MODE
            ORDER BY CreatedDate ASC
        ]);
    }

    public void execute(Database.BatchableContext context, List<Lead> scope) {
        List<Id> leadIds = new List<Id>();
        for (Lead leadRecord : scope) {
            leadIds.add(leadRecord.Id);
        }
        LeadScoringService.scoreLeadsSafely(leadIds);
    }

    public void finish(Database.BatchableContext context) {
        System.debug(LoggingLevel.INFO, 'SalesPulse AI batch lead scoring completed.');
    }
}

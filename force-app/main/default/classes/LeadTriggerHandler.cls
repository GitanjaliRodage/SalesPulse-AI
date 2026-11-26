/**
 * Lead-side automation:
 *  - Enqueues AI scoring on insert and whenever a model input changes.
 *  - Writes an audit row in Follow-Up History whenever the lead status changes.
 *  - Ensures a follow-up task exists when a lead becomes Qualified.
 */
public with sharing class LeadTriggerHandler {
    @TestVisible
    private static Boolean bypass = false;

    private static final List<SObjectField> MODEL_INPUT_FIELDS = new List<SObjectField>{
        Lead.LeadSource,
        Lead.Industry,
        Lead.Rating,
        Lead.Status,
        Lead.Title,
        Lead.Country,
        Lead.NumberOfEmployees,
        Lead.AnnualRevenue,
        Lead.Website_Visits__c,
        Lead.Email_Opens__c,
        Lead.Days_Since_Last_Activity__c,
        Lead.HasOptedOutOfEmail
    };

    public static void afterInsert(List<Lead> newLeads) {
        if (bypass || !SalesPulseConfig.isAutoScoringEnabled()) {
            return;
        }
        Set<Id> leadIds = new Set<Id>();
        for (Lead leadRecord : newLeads) {
            if (leadRecord.IsConverted != true) {
                leadIds.add(leadRecord.Id);
            }
        }
        LeadScoringQueueable.enqueue(leadIds);
    }

    public static void afterUpdate(List<Lead> newLeads, Map<Id, Lead> oldMap) {
        if (bypass) {
            return;
        }

        List<Lead> statusChanged = new List<Lead>();
        Set<Id> leadsToRescore = new Set<Id>();
        List<Lead> newlyQualified = new List<Lead>();

        for (Lead leadRecord : newLeads) {
            Lead oldLead = oldMap.get(leadRecord.Id);
            if (oldLead == null) {
                continue;
            }

            if (leadRecord.Status != oldLead.Status) {
                statusChanged.add(leadRecord);
                if (leadRecord.Status == 'Qualified' && leadRecord.IsConverted != true) {
                    newlyQualified.add(leadRecord);
                }
            }

            if (SalesPulseConfig.isAutoScoringEnabled() && modelInputsChanged(oldLead, leadRecord)) {
                leadsToRescore.add(leadRecord.Id);
            }
        }

        if (!statusChanged.isEmpty()) {
            logStatusChanges(statusChanged, oldMap);
        }

        if (!newlyQualified.isEmpty()) {
            try {
                FollowUpService.ensureFollowUps(
                    newlyQualified,
                    'Automated follow-up: lead became Qualified',
                    'Phone',
                    SalesPulseConfig.getFollowUpSlaHours(),
                    'SalesPulse AI created this follow-up because the lead reached Qualified status.',
                    true
                );
            } catch (Exception ex) {
                System.debug(LoggingLevel.ERROR, 'SalesPulse could not create qualification follow-ups: ' + ex.getMessage());
            }
        }

        LeadScoringQueueable.enqueue(leadsToRescore);
    }

    private static Boolean modelInputsChanged(Lead oldLead, Lead newLead) {
        for (SObjectField field : MODEL_INPUT_FIELDS) {
            Object oldValue = oldLead.get(field);
            Object newValue = newLead.get(field);
            if (String.valueOf(oldValue) != String.valueOf(newValue)) {
                return true;
            }
        }
        return false;
    }

    private static void logStatusChanges(List<Lead> leads, Map<Id, Lead> oldMap) {
        List<Follow_Up_History__c> historyRows = new List<Follow_Up_History__c>();
        for (Lead leadRecord : leads) {
            Lead oldLead = oldMap.get(leadRecord.Id);
            Follow_Up_History__c row = new Follow_Up_History__c();
            row.Lead__c = leadRecord.Id;
            row.Assigned_To__c = resolveAssignedUser(leadRecord.OwnerId);
            row.Action_Type__c = 'Task';
            row.Channel__c = 'Phone';
            row.Status__c = SalesPulseConstants.STATUS_COMPLETED;
            row.Outcome__c = leadRecord.Status == 'Converted' ? 'Converted' : null;
            row.Follow_Up_Date__c = System.now();
            row.Completed_At__c = System.now();
            row.Auto_Generated__c = true;
            row.Notes__c = 'Lead status changed from "' + oldLead.Status + '" to "' + leadRecord.Status + '".';
            historyRows.add(row);
        }
        if (!historyRows.isEmpty()) {
            Database.insert(historyRows, false, AccessLevel.SYSTEM_MODE);
        }
    }

    private static Id resolveAssignedUser(Id ownerId) {
        if (ownerId == null) {
            return null;
        }
        return ownerId.getSObjectType() == User.SObjectType ? ownerId : null;
    }
}

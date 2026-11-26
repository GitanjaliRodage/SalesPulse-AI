/**
 * Backend for the AI Lead Console LWC.
 * Supports filtered SOQL search and a SOSL-powered global search.
 */
public with sharing class LeadConsoleController {
    public class LeadDetail {
        @AuraEnabled public Lead leadRecord;
        @AuraEnabled public Lead_Score__c currentScore;
        @AuraEnabled public List<Lead_Score__c> scoreHistory = new List<Lead_Score__c>();
        @AuraEnabled public List<Follow_Up_History__c> followUps = new List<Follow_Up_History__c>();
    }

    public class SearchResult {
        @AuraEnabled public String type;
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String subtitle;
        @AuraEnabled public String badge;
        @AuraEnabled public Decimal score;
    }

    @AuraEnabled(cacheable=true)
    public static List<Lead> getLeads(String searchTerm, String statusFilter, String classificationFilter, Boolean onlyMine) {
        String query = 'SELECT Id, Name, FirstName, LastName, Company, Email, Phone, Status, LeadSource, ' +
            'Industry, Rating, IsConverted, AI_Score__c, AI_Conversion_Probability__c, AI_Classification__c, ' +
            'AI_Last_Scored__c, AI_Score_Source__c, OwnerId, Owner.Name, Next_Follow_Up__c, CreatedDate ' +
            'FROM Lead WHERE Id != null';
        String searchPattern = '%' + defaultIfBlank(searchTerm, '') + '%';
        Id currentUserId = UserInfo.getUserId();

        if (String.isNotBlank(searchTerm)) {
            query += ' AND (Name LIKE :searchPattern OR Company LIKE :searchPattern OR Email LIKE :searchPattern)';
        }
        if (String.isNotBlank(statusFilter) && statusFilter != 'All') {
            query += ' AND Status = :statusFilter';
        }
        if (String.isNotBlank(classificationFilter) && classificationFilter != 'All') {
            if (classificationFilter == 'Unscored') {
                query += ' AND AI_Classification__c = null';
            } else {
                query += ' AND AI_Classification__c = :classificationFilter';
            }
        }
        if (onlyMine == true) {
            query += ' AND OwnerId = :currentUserId';
        }
        query += ' WITH SYSTEM_MODE ORDER BY AI_Score__c DESC NULLS LAST, CreatedDate DESC LIMIT 200';
        return Database.query(query);
    }

    @AuraEnabled(cacheable=true)
    public static LeadDetail getLeadDetail(Id leadId) {
        if (leadId == null) {
            throw new AuraHandledException('A Lead Id is required.');
        }
        List<Lead> leads = [
            SELECT Id, Name, FirstName, LastName, Company, Email, Phone, Status, LeadSource, Industry,
                   Rating, Title, Country, State, NumberOfEmployees, AnnualRevenue, Website_Visits__c,
                   Email_Opens__c, Days_Since_Last_Activity__c, HasOptedOutOfEmail, OwnerId, Owner.Name,
                   AI_Score__c, AI_Conversion_Probability__c, AI_Classification__c, AI_Score_Source__c,
                   AI_Last_Scored__c, AI_Score_Reason__c, AI_Model_Version__c, Next_Follow_Up__c, CreatedDate
            FROM Lead
            WHERE Id = :leadId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (leads.isEmpty()) {
            throw new AuraHandledException('Lead not found or you do not have access to it.');
        }

        LeadDetail detail = new LeadDetail();
        detail.leadRecord = leads[0];
        detail.scoreHistory = [
            SELECT Id, Name, Probability__c, Classification__c, Confidence__c, Reason__c, Top_Factors__c,
                   Model_Version__c, Score_Source__c, Scored_At__c, Is_Current__c, Lead_Status_At_Score__c,
                   Scoring_Duration_Ms__c
            FROM Lead_Score__c
            WHERE Lead__c = :leadId
            WITH SYSTEM_MODE
            ORDER BY Scored_At__c DESC
            LIMIT 12
        ];
        for (Lead_Score__c score : detail.scoreHistory) {
            if (score.Is_Current__c == true) {
                detail.currentScore = score;
                break;
            }
        }
        detail.followUps = [
            SELECT Id, Name, Action_Type__c, Channel__c, Status__c, Outcome__c, Follow_Up_Date__c,
                   Completed_At__c, Notes__c, Auto_Generated__c, Days_Overdue__c, Assigned_To__c,
                   Assigned_To__r.Name
            FROM Follow_Up_History__c
            WHERE Lead__c = :leadId
            WITH SYSTEM_MODE
            ORDER BY Follow_Up_Date__c DESC NULLS LAST
            LIMIT 12
        ];
        return detail;
    }

    @AuraEnabled
    public static LeadScoringService.ScoringResult rescoreLead(Id leadId) {
        return LeadScoringService.scoreLead(leadId);
    }

    @AuraEnabled(cacheable=true)
    public static List<SearchResult> globalSearch(String term) {
        List<SearchResult> results = new List<SearchResult>();
        if (String.isBlank(term) || term.trim().length() < 2) {
            return results;
        }
        String searchTerm = String.escapeSingleQuotes(term.trim());
        String sosl = 'FIND \'' + searchTerm + '\' IN ALL FIELDS RETURNING ' +
            'Lead(Id, Name, Company, Email, AI_Classification__c, AI_Score__c LIMIT 10), ' +
            'Account(Id, Name, Industry, Type LIMIT 10), ' +
            'Opportunity(Id, Name, StageName, Amount LIMIT 10)';
        try {
            List<List<SObject>> searchResults = Search.query(sosl);
            if (searchResults.size() > 0) {
                List<Lead> leads = (List<Lead>) Security.stripInaccessible(AccessType.READABLE, searchResults[0]).getRecords();
                for (Lead leadRecord : leads) {
                    SearchResult result = new SearchResult();
                    result.type = 'Lead';
                    result.id = leadRecord.Id;
                    result.title = leadRecord.Name;
                    result.subtitle = leadRecord.Company;
                    result.badge = leadRecord.AI_Classification__c;
                    result.score = leadRecord.AI_Score__c;
                    results.add(result);
                }
            }
            if (searchResults.size() > 1) {
                List<Account> accounts = (List<Account>) Security.stripInaccessible(AccessType.READABLE, searchResults[1]).getRecords();
                for (Account account : accounts) {
                    SearchResult result = new SearchResult();
                    result.type = 'Account';
                    result.id = account.Id;
                    result.title = account.Name;
                    result.subtitle = account.Industry;
                    result.badge = account.Type;
                    results.add(result);
                }
            }
            if (searchResults.size() > 2) {
                List<Opportunity> opportunities = (List<Opportunity>) Security.stripInaccessible(AccessType.READABLE, searchResults[2]).getRecords();
                for (Opportunity opp : opportunities) {
                    SearchResult result = new SearchResult();
                    result.type = 'Opportunity';
                    result.id = opp.Id;
                    result.title = opp.Name;
                    result.subtitle = opp.StageName;
                    result.score = opp.Amount;
                    results.add(result);
                }
            }
        } catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'SalesPulse global search failed: ' + ex.getMessage());
        }
        return results;
    }

    private static String defaultIfBlank(String value, String fallback) {
        return String.isBlank(value) ? fallback : value;
    }
}

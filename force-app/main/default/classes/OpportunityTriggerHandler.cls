/**
 * Keeps AI opportunity health fields and account health scores in sync without recursion.
 * The handler is intentionally idempotent: re-running it with unchanged values does not DML.
 */
public with sharing class OpportunityTriggerHandler {
    private static final Map<String, Decimal> STAGE_PROBABILITY = new Map<String, Decimal>{
        'Prospecting' => 10,
        'Qualification' => 20,
        'Needs Analysis' => 30,
        'Value Proposition' => 40,
        'Id. Decision Makers' => 50,
        'Perception Analysis' => 55,
        'Proposal/Price Quote' => 65,
        'Negotiation/Review' => 75,
        'Closed Won' => 100,
        'Closed Lost' => 0
    };

    public static void handleAfterSave(List<Opportunity> opportunities) {
        Set<Id> accountIds = new Set<Id>();
        List<Opportunity> updates = new List<Opportunity>();

        for (Opportunity opp : opportunities) {
            if (opp.AccountId != null) {
                accountIds.add(opp.AccountId);
            }
            Decimal probability = computeWinProbability(opp);
            String category = computeForecastCategory(opp, probability);
            String insight = buildInsight(opp, probability);

            if (opp.AI_Win_Probability__c != probability ||
                opp.AI_Forecast_Category__c != category ||
                opp.AI_Insight__c != insight) {
                Opportunity updateRow = new Opportunity(Id = opp.Id);
                updateRow.AI_Win_Probability__c = probability;
                updateRow.AI_Forecast_Category__c = category;
                updateRow.AI_Insight__c = truncate(insight, 1000);
                updateRow.AI_Last_Synced__c = System.now();
                updates.add(updateRow);
            }
        }

        if (!updates.isEmpty()) {
            Database.update(updates, false, AccessLevel.SYSTEM_MODE);
        }
        if (!accountIds.isEmpty()) {
            refreshAccountHealth(accountIds);
        }
    }

    private static Decimal computeWinProbability(Opportunity opp) {
        if (opp.IsWon == true) {
            return 100;
        }
        if (opp.IsClosed == true) {
            return 0;
        }
        Decimal probability = STAGE_PROBABILITY.get(opp.StageName);
        if (probability == null) {
            probability = opp.Probability == null ? 25 : opp.Probability;
        }
        if (opp.CreatedDate != null) {
            Integer ageDays = opp.CreatedDate.date().daysBetween(Date.today());
            if (ageDays > 180) {
                probability -= 10;
            } else if (ageDays > 90) {
                probability -= 5;
            }
        }
        return SalesPulseConstants.clamp(probability, 0, 100);
    }

    private static String computeForecastCategory(Opportunity opp, Decimal probability) {
        if (opp.IsWon == true) {
            return 'Commit';
        }
        if (opp.IsClosed == true) {
            return 'Omitted';
        }
        if (probability >= 70) {
            return 'Commit';
        }
        if (probability >= 40) {
            return 'Best Case';
        }
        return 'Pipeline';
    }

    private static String buildInsight(Opportunity opp, Decimal probability) {
        if (opp.IsWon == true) {
            return 'Closed Won. Hand off the customer to success delivery and capture a reference story.';
        }
        if (opp.IsClosed == true) {
            return 'Closed Lost. Log the loss reason and create a nurture follow-up for the account.';
        }
        String timing;
        if (opp.CloseDate == null) {
            timing = 'The close date is missing; set a realistic date.';
        } else {
            Integer daysToClose = Date.today().daysBetween(opp.CloseDate);
            if (daysToClose < 0) {
                timing = 'The close date is overdue by ' + Math.abs(daysToClose) + ' day(s); revise or escalate.';
            } else {
                timing = daysToClose + ' day(s) to close. ';
            }
        }
        String action;
        if (probability >= 70) {
            action = 'Confirm procurement steps and the mutual close plan.';
        } else if (probability >= 40) {
            action = 'Validate decision criteria, budget and the economic buyer.';
        } else {
            action = 'Schedule discovery and identify a compelling business event.';
        }
        return timing + ' ' + action;
    }

    private static void refreshAccountHealth(Set<Id> accountIds) {
        Map<Id, Decimal> openValue = new Map<Id, Decimal>();
        Map<Id, Integer> wonCount = new Map<Id, Integer>();
        Map<Id, Decimal> wonValue = new Map<Id, Decimal>();

        for (AggregateResult row : [
            SELECT AccountId accountId, SUM(Amount) amount, COUNT(Id) total
            FROM Opportunity
            WHERE AccountId IN :accountIds AND IsClosed = false
            WITH SYSTEM_MODE
            GROUP BY AccountId
        ]) {
            openValue.put((Id) row.get('accountId'), (Decimal) row.get('amount'));
        }
        for (AggregateResult row : [
            SELECT AccountId accountId, SUM(Amount) amount, COUNT(Id) total
            FROM Opportunity
            WHERE AccountId IN :accountIds AND IsWon = true
            WITH SYSTEM_MODE
            GROUP BY AccountId
        ]) {
            wonCount.put((Id) row.get('accountId'), (Integer) row.get('total'));
            wonValue.put((Id) row.get('accountId'), (Decimal) row.get('amount'));
        }

        Map<Id, Account> accounts = new Map<Id, Account>([
            SELECT Id, Health_Score__c, Customer_Since__c
            FROM Account
            WHERE Id IN :accountIds
            WITH SYSTEM_MODE
        ]);

        List<Account> updates = new List<Account>();
        for (Id accountId : accounts.keySet()) {
            Account account = accounts.get(accountId);
            Decimal pipeline = openValue.get(accountId) == null ? 0 : openValue.get(accountId);
            Integer wins = wonCount.get(accountId) == null ? 0 : wonCount.get(accountId);
            Decimal won = wonValue.get(accountId) == null ? 0 : wonValue.get(accountId);

            Integer openComponent = Math.min(30, (pipeline / 10000).intValue());
            Integer wonComponent = Math.min(30, wins * 5);
            Integer revenueComponent = Math.min(10, (won / 50000).intValue());
            Integer health = SalesPulseConstants.clamp(35 + openComponent + wonComponent + revenueComponent, 20, 95).intValue();

            Account updateRow = new Account(Id = accountId);
            updateRow.Health_Score__c = health;
            updateRow.Last_Interaction__c = System.now();
            if (account.Customer_Since__c == null && wins > 0) {
                updateRow.Customer_Since__c = Date.today();
            }
            updates.add(updateRow);
        }
        if (!updates.isEmpty()) {
            Database.update(updates, false, AccessLevel.SYSTEM_MODE);
        }
    }

    private static String truncate(String value, Integer maxLength) {
        if (value == null) {
            return null;
        }
        return value.length() <= maxLength ? value : value.substring(0, maxLength);
    }
}

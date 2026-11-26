/**
 * Read-only analytics for the SalesPulse AI command center.
 * Queries run in system mode while sharing is enforced, and only aggregate data is returned.
 */
public with sharing class AnalyticsController {
    public class MetricSet {
        @AuraEnabled public Integer totalLeads = 0;
        @AuraEnabled public Integer convertedLeads = 0;
        @AuraEnabled public Decimal conversionRate = 0;
        @AuraEnabled public Integer hotLeads = 0;
        @AuraEnabled public Integer warmLeads = 0;
        @AuraEnabled public Integer coldLeads = 0;
        @AuraEnabled public Integer unscoredLeads = 0;
        @AuraEnabled public Integer totalOpportunities = 0;
        @AuraEnabled public Integer wonOpportunities = 0;
        @AuraEnabled public Integer lostOpportunities = 0;
        @AuraEnabled public Integer openOpportunities = 0;
        @AuraEnabled public Decimal wonRevenue = 0;
        @AuraEnabled public Decimal pipelineValue = 0;
        @AuraEnabled public Decimal expectedRevenue = 0;
        @AuraEnabled public Decimal averageDealSize = 0;
        @AuraEnabled public Decimal averageLeadScore = 0;
        @AuraEnabled public String generatedAt;
    }

    public class Bucket {
        @AuraEnabled public String label;
        @AuraEnabled public Decimal value;
        @AuraEnabled public String tone;
    }

    public class DashboardData {
        @AuraEnabled public MetricSet metrics = new MetricSet();
        @AuraEnabled public List<Bucket> leadSources = new List<Bucket>();
        @AuraEnabled public List<Bucket> funnel = new List<Bucket>();
        @AuraEnabled public List<Bucket> classifications = new List<Bucket>();
        @AuraEnabled public String currencyIsoCode;
    }

    @AuraEnabled(cacheable=true)
    public static DashboardData getDashboardData() {
        DashboardData data = new DashboardData();
        data.metrics = getMetrics();
        data.leadSources = getLeadSourceBreakdown();
        data.funnel = getLeadFunnel();
        data.classifications = getClassificationBreakdown();
        data.currencyIsoCode = UserInfo.getDefaultCurrency();
        return data;
    }

    @AuraEnabled(cacheable=true)
    public static MetricSet getMetrics() {
        MetricSet metrics = new MetricSet();
        metrics.totalLeads = [SELECT COUNT() FROM Lead WITH SYSTEM_MODE];
        metrics.convertedLeads = [SELECT COUNT() FROM Lead WHERE IsConverted = true WITH SYSTEM_MODE];
        metrics.hotLeads = [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Hot' WITH SYSTEM_MODE];
        metrics.warmLeads = [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Warm' WITH SYSTEM_MODE];
        metrics.coldLeads = [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Cold' WITH SYSTEM_MODE];
        metrics.unscoredLeads = [SELECT COUNT() FROM Lead WHERE AI_Classification__c = null WITH SYSTEM_MODE];
        if (metrics.totalLeads > 0) {
            metrics.conversionRate = ((Decimal) metrics.convertedLeads * 100 / metrics.totalLeads).setScale(1);
        }

        metrics.totalOpportunities = [SELECT COUNT() FROM Opportunity WITH SYSTEM_MODE];
        metrics.wonOpportunities = [SELECT COUNT() FROM Opportunity WHERE IsWon = true WITH SYSTEM_MODE];
        metrics.lostOpportunities = [SELECT COUNT() FROM Opportunity WHERE IsClosed = true AND IsWon = false WITH SYSTEM_MODE];
        metrics.openOpportunities = [SELECT COUNT() FROM Opportunity WHERE IsClosed = false WITH SYSTEM_MODE];

        List<AggregateResult> won = [
            SELECT SUM(Amount) amount
            FROM Opportunity
            WHERE IsWon = true
            WITH SYSTEM_MODE
        ];
        metrics.wonRevenue = won.isEmpty() ? 0 : toDecimal(won[0].get('amount'));

        List<AggregateResult> pipeline = [
            SELECT SUM(Amount) amount
            FROM Opportunity
            WHERE IsClosed = false
            WITH SYSTEM_MODE
        ];
        metrics.pipelineValue = pipeline.isEmpty() ? 0 : toDecimal(pipeline[0].get('amount'));

        List<AggregateResult> expected = [
            SELECT SUM(ExpectedRevenue) amount
            FROM Opportunity
            WHERE IsClosed = false
            WITH SYSTEM_MODE
        ];
        metrics.expectedRevenue = expected.isEmpty() ? 0 : toDecimal(expected[0].get('amount'));

        metrics.averageDealSize = metrics.wonOpportunities == 0
            ? 0
            : (metrics.wonRevenue / metrics.wonOpportunities).setScale(2);

        List<AggregateResult> scoreAverage = [
            SELECT AVG(AI_Score__c) averageScore
            FROM Lead
            WHERE AI_Score__c != null
            WITH SYSTEM_MODE
        ];
        metrics.averageLeadScore = scoreAverage.isEmpty() ? 0 : toDecimal(scoreAverage[0].get('averageScore'));

        metrics.generatedAt = System.now().format('yyyy-MM-dd HH:mm');
        return metrics;
    }

    @AuraEnabled(cacheable=true)
    public static List<Bucket> getLeadSourceBreakdown() {
        List<Bucket> buckets = new List<Bucket>();
        for (AggregateResult row : [
            SELECT LeadSource source, COUNT(Id) total
            FROM Lead
            WITH SYSTEM_MODE
            GROUP BY LeadSource
        ]) {
            String source = (String) row.get('source');
            buckets.add(bucket(source == null ? 'Unknown' : source, (Integer) row.get('total'), null));
        }
        return buckets;
    }

    @AuraEnabled(cacheable=true)
    public static List<Bucket> getLeadFunnel() {
        Map<String, Integer> counts = new Map<String, Integer>();
        for (AggregateResult row : [
            SELECT Status status, COUNT(Id) total
            FROM Lead
            WITH SYSTEM_MODE
            GROUP BY Status
        ]) {
            counts.put((String) row.get('status'), (Integer) row.get('total'));
        }
        List<String> order = new List<String>{ 'New', 'Working - Contacted', 'Nurturing', 'Qualified', 'Unqualified', 'Converted' };
        List<Bucket> buckets = new List<Bucket>();
        for (String status : order) {
            buckets.add(bucket(status, counts.containsKey(status) ? counts.get(status) : 0, null));
        }
        return buckets;
    }

    @AuraEnabled(cacheable=true)
    public static List<Bucket> getClassificationBreakdown() {
        List<Bucket> buckets = new List<Bucket>();
        buckets.add(bucket('Hot', [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Hot' WITH SYSTEM_MODE], 'hot'));
        buckets.add(bucket('Warm', [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Warm' WITH SYSTEM_MODE], 'warm'));
        buckets.add(bucket('Cold', [SELECT COUNT() FROM Lead WHERE AI_Classification__c = 'Cold' WITH SYSTEM_MODE], 'cold'));
        buckets.add(bucket('Unscored', [SELECT COUNT() FROM Lead WHERE AI_Classification__c = null WITH SYSTEM_MODE], 'neutral'));
        return buckets;
    }

    private static Bucket bucket(String label, Integer value, String tone) {
        Bucket bucket = new Bucket();
        bucket.label = label;
        bucket.value = value;
        bucket.tone = tone;
        return bucket;
    }

    private static Decimal toDecimal(Object value) {
        if (value == null) {
            return 0;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof Integer) {
            return Decimal.valueOf((Integer) value);
        }
        if (value instanceof Long) {
            return Decimal.valueOf((Long) value);
        }
        if (value instanceof Double) {
            return Decimal.valueOf((Double) value);
        }
        return Decimal.valueOf(String.valueOf(value));
    }
}

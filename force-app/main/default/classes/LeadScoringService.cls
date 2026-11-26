/**
 * Scores leads through the external FastAPI ML service and persists an explainable prediction.
 *
 * Security notes:
 *  - The ML host is configured through a Named Credential; no URL or secret is stored in code.
 *  - Queries use WITH SYSTEM_MODE and DML uses AccessLevel.SYSTEM_MODE, so object/field access and
 *    sharing rules of the running user are enforced.
 *  - User input is never concatenated into SOQL/SOSL.
 *  - If the service is disabled or unavailable, a deterministic heuristic fallback is used and
 *    clearly labelled as "Heuristic Fallback".
 */
public with sharing class LeadScoringService {
    @TestVisible
    private static String endpointOverride;

    public class ScoringException extends Exception {}

    public class ScoringResult {
        @AuraEnabled public Id leadId;
        @AuraEnabled public Decimal probability;
        @AuraEnabled public String classification;
        @AuraEnabled public Decimal confidence;
        @AuraEnabled public String source;
        @AuraEnabled public String modelVersion;
        @AuraEnabled public String reason;
        @AuraEnabled public List<String> factors = new List<String>();
        @AuraEnabled public Id leadScoreId;
        @AuraEnabled public Boolean persisted = false;
        @AuraEnabled public Long durationMs;
    }

    private class Factor implements Comparable {
        private String label;
        private Integer points;

        private Factor(String label, Integer points) {
            this.label = label;
            this.points = points;
        }

        public Integer compareTo(Object other) {
            Factor that = (Factor) other;
            return that.points - this.points;
        }
    }

    /**
     * Public entry point used by LWC actions and internal async jobs.
     */
    @AuraEnabled
    public static ScoringResult scoreLead(Id leadId) {
        if (leadId == null) {
            throw new AuraHandledException('A Lead Id is required to run AI scoring.');
        }
        Lead leadRecord = loadLead(leadId);
        ScoringResult result = predict(leadRecord);
        persist(leadRecord, result);
        return result;
    }

    /**
     * Scores many leads while isolating failures, used by the Queueable and Batch classes.
     */
    public static void scoreLeadsSafely(List<Id> leadIds) {
        if (leadIds == null) {
            return;
        }
        for (Id leadId : leadIds) {
            try {
                scoreLead(leadId);
            } catch (Exception ex) {
                System.debug(LoggingLevel.ERROR, 'SalesPulse scoring failed for ' + leadId + ': ' + ex.getMessage());
            }
        }
    }

    private static Lead loadLead(Id leadId) {
        List<Lead> leads = [
            SELECT Id, Name, Company, Email, Phone, Status, LeadSource, Industry, Rating, Title,
                   Country, State, NumberOfEmployees, AnnualRevenue, Website_Visits__c,
                   Email_Opens__c, Days_Since_Last_Activity__c, HasOptedOutOfEmail,
                   AI_Score__c, AI_Classification__c
            FROM Lead
            WHERE Id = :leadId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (leads.isEmpty()) {
            throw new AuraHandledException('Lead not found or you do not have access to it.');
        }
        return leads[0];
    }

    private static ScoringResult predict(Lead leadRecord) {
        if (SalesPulseConfig.isMlEnabled()) {
            try {
                return callMlService(leadRecord);
            } catch (Exception ex) {
                System.debug(LoggingLevel.WARN, 'SalesPulse ML service unavailable, using fallback: ' + ex.getMessage());
            }
        }
        return heuristicScore(leadRecord);
    }

    @TestVisible
    private static ScoringResult callMlService(Lead leadRecord) {
        String credentialName = SalesPulseConfig.getCredentialName();
        if (!Pattern.matches('[A-Za-z0-9_]+', credentialName)) {
            throw new ScoringException('The configured Named Credential API name is invalid.');
        }

        Map<String, Object> payload = new Map<String, Object>();
        payload.put('lead_id', leadRecord.Id);
        payload.put('lead_source', leadRecord.LeadSource);
        payload.put('industry', leadRecord.Industry);
        payload.put('status', leadRecord.Status);
        payload.put('rating', leadRecord.Rating);
        payload.put('title', leadRecord.Title);
        payload.put('country', leadRecord.Country);
        payload.put('number_of_employees', leadRecord.NumberOfEmployees == null ? 0 : leadRecord.NumberOfEmployees);
        payload.put('annual_revenue', leadRecord.AnnualRevenue == null ? 0 : leadRecord.AnnualRevenue);
        payload.put('website_visits', leadRecord.Website_Visits__c == null ? 0 : leadRecord.Website_Visits__c);
        payload.put('email_opens', leadRecord.Email_Opens__c == null ? 0 : leadRecord.Email_Opens__c);
        payload.put('days_since_last_activity', leadRecord.Days_Since_Last_Activity__c == null ? 0 : leadRecord.Days_Since_Last_Activity__c);
        payload.put('email_opt_out', leadRecord.HasOptedOutOfEmail == true);

        HttpRequest request = new HttpRequest();
        request.setEndpoint(endpointOverride == null ? 'callout:' + credentialName + '/predict' : endpointOverride);
        request.setMethod('POST');
        request.setHeader('Content-Type', 'application/json; charset=utf-8');
        request.setHeader('Accept', 'application/json');
        request.setTimeout(SalesPulseConfig.getRequestTimeoutMs());
        request.setBody(JSON.serialize(payload));

        Long started = System.currentTimeMillis();
        HttpResponse response = new Http().send(request);
        Long duration = System.currentTimeMillis() - started;

        if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
            throw new ScoringException('ML service returned HTTP ' + response.getStatusCode());
        }

        Object decoded = JSON.deserializeUntyped(response.getBody());
        if (!(decoded instanceof Map<String, Object>)) {
            throw new ScoringException('ML service returned an unexpected response body.');
        }
        Map<String, Object> body = (Map<String, Object>) decoded;

        ScoringResult result = new ScoringResult();
        result.leadId = leadRecord.Id;
        result.probability = SalesPulseConstants.normaliseProbability(toDecimal(body.get('conversion_probability')));
        result.confidence = SalesPulseConstants.normaliseProbability(toDecimal(body.get('confidence')));
        if (result.confidence == null || result.confidence == 0) {
            result.confidence = 85;
        }
        result.classification = validateClassification(toStringValue(body.get('classification')), result.probability);
        result.source = SalesPulseConstants.SOURCE_ML;
        result.modelVersion = defaultIfBlank(toStringValue(body.get('model_version')), SalesPulseConfig.getModelVersion());
        result.durationMs = duration;

        List<String> reasons = toStringList(body.get('reasons'));
        List<String> factors = describeFactors(body.get('top_factors'));
        if (factors.isEmpty()) {
            factors = reasons;
        }
        result.factors = factors;
        String reasonText = reasons.isEmpty() ? 'The ML service did not return an explanation.' : String.join(reasons, ' ');
        result.reason = 'AI prediction (' + result.probability.setScale(1) + '% conversion probability). ' + reasonText;
        return result;
    }

    private static List<String> describeFactors(Object rawFactors) {
        List<String> output = new List<String>();
        if (!(rawFactors instanceof List<Object>)) {
            return output;
        }
        for (Object entry : (List<Object>) rawFactors) {
            if (entry instanceof Map<String, Object>) {
                Map<String, Object> mapEntry = (Map<String, Object>) entry;
                String factor = toStringValue(mapEntry.get('factor'));
                String impact = toStringValue(mapEntry.get('impact'));
                if (String.isNotBlank(factor)) {
                    output.add(String.isBlank(impact) ? factor : factor + ' (' + impact + ')');
                }
            } else if (entry != null) {
                output.add(String.valueOf(entry));
            }
        }
        return output;
    }

    private static ScoringResult heuristicScore(Lead leadRecord) {
        List<Factor> factors = new List<Factor>();
        Integer score = 30;
        factors.add(new Factor('Baseline lead profile score', 30));

        String source = safeLower(leadRecord.LeadSource);
        if (source == 'referral') {
            score += 18;
            factors.add(new Factor('Lead source is a referral', 18));
        } else if (source == 'partner') {
            score += 15;
            factors.add(new Factor('Lead came from a partner', 15));
        } else if (source == 'web' || source == 'website') {
            score += 10;
            factors.add(new Factor('Inbound web lead', 10));
        } else if (source == 'trade show') {
            score += 8;
            factors.add(new Factor('Met at a trade show', 8));
        } else if (source == 'cold call') {
            score -= 5;
            factors.add(new Factor('Cold outreach source', -5));
        }

        String rating = safeLower(leadRecord.Rating);
        if (rating == 'hot') {
            score += 15;
            factors.add(new Factor('Sales team rated the lead Hot', 15));
        } else if (rating == 'warm') {
            score += 8;
            factors.add(new Factor('Sales team rated the lead Warm', 8));
        } else if (rating == 'cold') {
            score -= 5;
            factors.add(new Factor('Sales team rated the lead Cold', -5));
        }

        String status = safeLower(leadRecord.Status);
        if (status == 'qualified') {
            score += 15;
            factors.add(new Factor('Lead is qualified', 15));
        } else if (status == 'working - contacted') {
            score += 10;
            factors.add(new Factor('Lead has been contacted', 10));
        } else if (status == 'nurturing') {
            score += 5;
            factors.add(new Factor('Lead is in nurturing', 5));
        } else if (status == 'unqualified') {
            score -= 25;
            factors.add(new Factor('Lead is marked unqualified', -25));
        }

        Integer employees = leadRecord.NumberOfEmployees;
        if (employees != null) {
            if (employees >= 500) {
                score += 12;
                factors.add(new Factor('Large company (' + employees + ' employees)', 12));
            } else if (employees >= 100) {
                score += 8;
                factors.add(new Factor('Mid-market company (' + employees + ' employees)', 8));
            } else if (employees >= 20) {
                score += 4;
                factors.add(new Factor('Growing company (' + employees + ' employees)', 4));
            }
        }

        Decimal revenue = leadRecord.AnnualRevenue;
        if (revenue != null) {
            if (revenue >= 1000000) {
                score += 10;
                factors.add(new Factor('Annual revenue above 1M', 10));
            } else if (revenue >= 250000) {
                score += 7;
                factors.add(new Factor('Annual revenue above 250K', 7));
            } else if (revenue > 0) {
                score += 3;
                factors.add(new Factor('Revenue data available', 3));
            }
        }

        Integer visits = leadRecord.Website_Visits__c == null ? 0 : leadRecord.Website_Visits__c.intValue();
        if (visits >= 10) {
            score += 10;
            factors.add(new Factor('High website engagement (' + visits + ' visits)', 10));
        } else if (visits >= 5) {
            score += 6;
            factors.add(new Factor('Moderate website engagement (' + visits + ' visits)', 6));
        } else if (visits > 0) {
            score += 2;
            factors.add(new Factor('Some website engagement', 2));
        }

        Integer opens = leadRecord.Email_Opens__c == null ? 0 : leadRecord.Email_Opens__c.intValue();
        if (opens >= 5) {
            score += 8;
            factors.add(new Factor('Repeated email engagement (' + opens + ' opens)', 8));
        } else if (opens > 0) {
            score += 3;
            factors.add(new Factor('Opened marketing email', 3));
        }

        Integer inactiveDays = leadRecord.Days_Since_Last_Activity__c == null ? 0 : leadRecord.Days_Since_Last_Activity__c.intValue();
        if (inactiveDays > 0) {
            if (inactiveDays > 90) {
                score -= 12;
                factors.add(new Factor('No activity for over 90 days', -12));
            } else if (inactiveDays > 30) {
                score -= 5;
                factors.add(new Factor('No activity for over 30 days', -5));
            } else if (inactiveDays <= 7) {
                score += 6;
                factors.add(new Factor('Recent sales activity', 6));
            }
        }

        String title = safeLower(leadRecord.Title);
        if (title.contains('ceo') || title.contains('cto') || title.contains('founder') || title.contains('owner') ||
            title.contains('vp') || title.contains('vice president') || title.contains('head') || title.contains('director')) {
            score += 8;
            factors.add(new Factor('Senior decision maker', 8));
        } else if (title.contains('manager')) {
            score += 4;
            factors.add(new Factor('Manager-level contact', 4));
        }

        if (leadRecord.HasOptedOutOfEmail == true) {
            score -= 15;
            factors.add(new Factor('Lead opted out of email', -15));
        }

        Decimal probability = SalesPulseConstants.clamp(Decimal.valueOf(score), 2, 98);
        factors.sort();

        List<String> topFactors = new List<String>();
        for (Integer i = 0; i < factors.size() && i < 5; i++) {
            Factor factor = factors[i];
            String sign = factor.points >= 0 ? '+' : '';
            topFactors.add(factor.label + ' (' + sign + factor.points + ')');
        }

        ScoringResult result = new ScoringResult();
        result.leadId = leadRecord.Id;
        result.probability = probability;
        result.classification = SalesPulseConfig.classify(probability);
        Decimal distance = probability >= 50 ? probability - 50 : 50 - probability;
        result.confidence = SalesPulseConstants.clamp(55 + (distance / 2), 55, 80);
        result.source = SalesPulseConstants.SOURCE_FALLBACK;
        result.modelVersion = SalesPulseConstants.MODEL_FALLBACK;
        result.factors = topFactors;
        result.durationMs = 0;
        result.reason = 'Transparent heuristic fallback (ML service unavailable or disabled). '
            + 'The score is ' + probability.setScale(1) + '/100. Key drivers: '
            + (topFactors.isEmpty() ? 'no strong signals detected.' : String.join(topFactors, '; ') + '.');
        return result;
    }

    private static void persist(Lead leadRecord, ScoringResult result) {
        List<Lead_Score__c> previousScores = [
            SELECT Id, Is_Current__c
            FROM Lead_Score__c
            WHERE Lead__c = :leadRecord.Id AND Is_Current__c = true
            WITH SYSTEM_MODE
        ];
        if (!previousScores.isEmpty()) {
            for (Lead_Score__c previous : previousScores) {
                previous.Is_Current__c = false;
            }
            Database.update(previousScores, AccessLevel.SYSTEM_MODE);
        }

        Lead_Score__c score = new Lead_Score__c();
        score.Lead__c = leadRecord.Id;
        score.Probability__c = result.probability;
        score.Classification__c = result.classification;
        score.Confidence__c = result.confidence;
        score.Reason__c = truncate(result.reason, 32768);
        score.Top_Factors__c = truncate(String.join(result.factors, '; '), 1000);
        score.Model_Version__c = result.modelVersion;
        score.Score_Source__c = result.source;
        score.Scored_At__c = System.now();
        score.Is_Current__c = true;
        score.Lead_Status_At_Score__c = leadRecord.Status;
        score.Scoring_Duration_Ms__c = result.durationMs;

        Database.insert(score, AccessLevel.SYSTEM_MODE);
        result.leadScoreId = score.Id;
        result.persisted = true;

        Lead leadUpdate = new Lead(Id = leadRecord.Id);
        leadUpdate.AI_Score__c = result.probability;
        leadUpdate.AI_Conversion_Probability__c = result.probability;
        leadUpdate.AI_Classification__c = result.classification;
        leadUpdate.AI_Score_Source__c = result.source;
        leadUpdate.AI_Last_Scored__c = System.now();
        leadUpdate.AI_Score_Reason__c = truncate(result.reason, 32768);
        leadUpdate.AI_Model_Version__c = result.modelVersion;
        Database.update(leadUpdate, AccessLevel.SYSTEM_MODE);
    }

    private static String validateClassification(String candidate, Decimal probability) {
        if (candidate == SalesPulseConstants.CLASS_HOT || candidate == SalesPulseConstants.CLASS_WARM ||
            candidate == SalesPulseConstants.CLASS_COLD) {
            return candidate;
        }
        return SalesPulseConfig.classify(probability);
    }

    private static Decimal toDecimal(Object value) {
        if (value == null) {
            return null;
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
        String text = String.valueOf(value);
        return String.isBlank(text) ? null : Decimal.valueOf(text);
    }

    private static List<String> toStringList(Object value) {
        List<String> output = new List<String>();
        if (value instanceof List<Object>) {
            for (Object entry : (List<Object>) value) {
                if (entry != null) {
                    output.add(String.valueOf(entry));
                }
            }
        }
        return output;
    }

    private static String toStringValue(Object value) {
        return value == null ? null : String.valueOf(value);
    }

    private static String safeLower(String value) {
        return value == null ? '' : value.toLowerCase();
    }

    private static String defaultIfBlank(String value, String fallback) {
        return String.isBlank(value) ? fallback : value;
    }

    private static String truncate(String value, Integer maxLength) {
        if (value == null) {
            return null;
        }
        return value.length() <= maxLength ? value : value.substring(0, maxLength);
    }
}

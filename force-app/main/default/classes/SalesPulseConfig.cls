/**
 * Typed, null-safe access to the SalesPulse hierarchy custom setting.
 * Sensible defaults keep the application usable before an administrator creates a setting record.
 */
public class SalesPulseConfig {
    @TestVisible
    private static SalesPulse_Settings__c overrideSettings;

    public static SalesPulse_Settings__c getSettings() {
        if (overrideSettings != null) {
            return overrideSettings;
        }
        SalesPulse_Settings__c stored = SalesPulse_Settings__c.getInstance();
        return stored == null ? new SalesPulse_Settings__c() : stored;
    }

    public static Boolean isMlEnabled() {
        Boolean value = getSettings().ML_Service_Enabled__c;
        return value == null ? true : value;
    }

    public static Boolean isAutoScoringEnabled() {
        Boolean value = getSettings().Auto_Scoring_on_Lead_Change__c;
        return value == null ? true : value;
    }

    public static String getCredentialName() {
        String value = getSettings().Named_Credential__c;
        return String.isBlank(value) ? 'SalesPulse_ML' : value.trim();
    }

    public static Integer getRequestTimeoutMs() {
        Decimal value = getSettings().Request_Timeout_Ms__c;
        Integer timeout = value == null ? 8000 : Integer.valueOf(value);
        if (timeout < 1000) {
            timeout = 1000;
        }
        if (timeout > 120000) {
            timeout = 120000;
        }
        return timeout;
    }

    public static Integer getFollowUpSlaHours() {
        Decimal value = getSettings().Follow_Up_SLA_Hours__c;
        Integer hours = value == null ? 24 : Integer.valueOf(value);
        return hours < 1 ? 24 : hours;
    }

    public static Decimal getHotThreshold() {
        Decimal value = getSettings().Hot_Lead_Threshold__c;
        return value == null ? SalesPulseConstants.DEFAULT_HOT_THRESHOLD : value;
    }

    public static Decimal getWarmThreshold() {
        Decimal value = getSettings().Warm_Lead_Threshold__c;
        Decimal warm = value == null ? SalesPulseConstants.DEFAULT_WARM_THRESHOLD : value;
        return warm > getHotThreshold() ? getHotThreshold() : warm;
    }

    public static Integer getForecastLookbackMonths() {
        Decimal value = getSettings().Forecast_Lookback_Months__c;
        Integer months = value == null ? 12 : Integer.valueOf(value);
        if (months < 3) {
            return 3;
        }
        if (months > 24) {
            return 24;
        }
        return months;
    }

    public static String getModelVersion() {
        String value = getSettings().Model_Version__c;
        return String.isBlank(value) ? 'salespulse-lead-conversion-v1' : value;
    }

    public static String classify(Decimal probability) {
        return SalesPulseConstants.classify(probability, getHotThreshold(), getWarmThreshold());
    }
}

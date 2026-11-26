/**
 * Shared constants and small pure helpers used across the SalesPulse AI application.
 */
public class SalesPulseConstants {
    public static final String SOURCE_ML = 'ML Service';
    public static final String SOURCE_FALLBACK = 'Heuristic Fallback';

    public static final String CLASS_HOT = 'Hot';
    public static final String CLASS_WARM = 'Warm';
    public static final String CLASS_COLD = 'Cold';

    public static final String MODEL_FALLBACK = 'salespulse-heuristic-v1';
    public static final String MODEL_FORECAST = 'apex-trend-v1';

    public static final Decimal DEFAULT_HOT_THRESHOLD = 70;
    public static final Decimal DEFAULT_WARM_THRESHOLD = 40;

    public static final String STATUS_PENDING = 'Pending';
    public static final String STATUS_OVERDUE = 'Overdue';
    public static final String STATUS_COMPLETED = 'Completed';
    public static final String STATUS_CANCELLED = 'Cancelled';

    /**
     * Converts a 0-100 probability into the business classification used by the UI.
     */
    public static String classify(Decimal probability, Decimal hotThreshold, Decimal warmThreshold) {
        Decimal safeProbability = probability == null ? 0 : probability;
        Decimal hot = hotThreshold == null ? DEFAULT_HOT_THRESHOLD : hotThreshold;
        Decimal warm = warmThreshold == null ? DEFAULT_WARM_THRESHOLD : warmThreshold;
        if (safeProbability >= hot) {
            return CLASS_HOT;
        }
        if (safeProbability >= warm) {
            return CLASS_WARM;
        }
        return CLASS_COLD;
    }

    public static String classify(Decimal probability) {
        return classify(probability, DEFAULT_HOT_THRESHOLD, DEFAULT_WARM_THRESHOLD);
    }

    /**
     * Clamps a decimal between a lower and upper bound without relying on Math overloads.
     */
    public static Decimal clamp(Decimal value, Decimal minValue, Decimal maxValue) {
        Decimal result = value == null ? minValue : value;
        if (result < minValue) {
            result = minValue;
        }
        if (result > maxValue) {
            result = maxValue;
        }
        return result;
    }

    /**
     * Normalises a probability that may arrive either as 0-1 or 0-100.
     */
    public static Decimal normaliseProbability(Decimal value) {
        if (value == null) {
            return 0;
        }
        Decimal probability = value;
        if (probability > 0 && probability <= 1) {
            probability = probability * 100;
        }
        return clamp(probability, 0, 100);
    }
}

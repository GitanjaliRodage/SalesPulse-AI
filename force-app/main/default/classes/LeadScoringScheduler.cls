/**
 * Schedulable wrapper for the nightly lead scoring batch.
 */
public with sharing class LeadScoringScheduler implements Schedulable {
    public void execute(SchedulableContext context) {
        Database.executeBatch(new LeadScoringBatch(), 50);
    }
}

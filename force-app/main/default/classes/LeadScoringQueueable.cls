/**
 * Asynchronous lead scoring so that triggers never attempt a callout in the trigger context.
 */
public with sharing class LeadScoringQueueable implements Queueable, Database.AllowsCallouts {
    private List<Id> leadIds;

    public LeadScoringQueueable(List<Id> leadIds) {
        this.leadIds = leadIds == null ? new List<Id>() : leadIds;
    }

    public static void enqueue(Set<Id> leadIds) {
        if (leadIds == null || leadIds.isEmpty()) {
            return;
        }
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            System.debug(LoggingLevel.WARN, 'SalesPulse AI skipped auto-scoring because the queueable limit was reached.');
            return;
        }
        System.enqueueJob(new LeadScoringQueueable(new List<Id>(leadIds)));
    }

    public void execute(QueueableContext context) {
        LeadScoringService.scoreLeadsSafely(leadIds);
    }
}

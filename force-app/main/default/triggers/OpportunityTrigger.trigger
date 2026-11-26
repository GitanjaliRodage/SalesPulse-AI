trigger OpportunityTrigger on Opportunity (after insert, after update) {
    if (Trigger.isAfter) {
        OpportunityTriggerHandler.handleAfterSave(Trigger.new);
    }
}

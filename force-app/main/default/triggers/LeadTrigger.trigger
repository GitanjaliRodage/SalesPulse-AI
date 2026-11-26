trigger LeadTrigger on Lead (after insert, after update) {
    if (Trigger.isAfter && Trigger.isInsert) {
        LeadTriggerHandler.afterInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        LeadTriggerHandler.afterUpdate(Trigger.new, Trigger.oldMap);
    }
}

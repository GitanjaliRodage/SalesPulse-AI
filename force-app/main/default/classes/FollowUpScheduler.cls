/**
 * Schedule daily:
 *   System.schedule('SalesPulse Follow-Up Reminders', '0 0 8 * * ?', new FollowUpScheduler());
 */
public with sharing class FollowUpScheduler implements Schedulable {
    public void execute(SchedulableContext context) {
        Integer reminders = FollowUpService.sendDueReminders();
        System.debug(LoggingLevel.INFO, 'SalesPulse AI created ' + reminders + ' reminder task(s).');
    }
}

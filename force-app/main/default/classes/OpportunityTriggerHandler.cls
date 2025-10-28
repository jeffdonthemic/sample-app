/**
 * @description Handler for Opportunity trigger logic.
 * Moves validation and stage-change logic out of the trigger into bulkified methods.
 * Behavior preserved from original trigger:
 *  - before insert: if StageName == 'Closed Won' and Amount < 1000 (or null) => addError
 *  - before update: when StageName changes, overwrite Description: 'Stage changed from <old> to <new>'
 *  - after update: when Stage becomes 'Closed Won' from a different stage, create a follow-up Task (bulkified)
 *
 * Design:
 *  - All operations bulkified, no DML/SOQL inside loops.
 *  - Uses user-mode DML where appropriate.
 *  - No hard-coded Ids, no recursion flags needed given current logic.
 */
public with sharing class OpportunityTriggerHandler {

    /**
     * @description Validate records on before insert.
     * @param newList Trigger.new
     */
    public static void beforeInsert(List<Opportunity> newList) {
        if (newList == null || newList.isEmpty()) return;

        for (Opportunity o : newList) {
            // Preserve original behavior
            if (o.StageName == 'Closed Won' && (o.Amount == null || o.Amount < 1000)) {
                o.addError('Closed Won opportunities must have Amount ≥ 1000.');
            }
        }
    }

    /**
     * @description Overwrite Description when StageName changes (before update).
     * @param oldMap Trigger.oldMap
     * @param newList Trigger.new
     */
    public static void beforeUpdate(Map<Id, Opportunity> oldMap, List<Opportunity> newList) {
        if (newList == null || newList.isEmpty()) return;
        if (oldMap == null || oldMap.isEmpty()) return;

        for (Opportunity o : newList) {
            Opportunity oldO = oldMap.get(o.Id);
            if (oldO == null) continue;

            if (o.StageName != oldO.StageName) {
                o.Description = 'Stage changed from ' + oldO.StageName + ' to ' + o.StageName;
            }
        }
    }

    /**
     * @description When Stage becomes Closed Won (from not Closed Won), create a follow-up Task (after update).
     * @param oldMap Trigger.oldMap
     * @param newList Trigger.new
     */
    public static void afterUpdate(Map<Id, Opportunity> oldMap, List<Opportunity> newList) {
        if (newList == null || newList.isEmpty()) return;
        if (oldMap == null || oldMap.isEmpty()) return;

        List<Task> tasksToInsert = new List<Task>();

        for (Opportunity o : newList) {
            Opportunity oldO = oldMap.get(o.Id);
            if (oldO == null) continue;

            // Preserve original logic: only when Stage transitions to Closed Won
            if (o.StageName == 'Closed Won' && oldO.StageName != 'Closed Won') {
                Task t = new Task(
                    WhatId       = o.Id,
                    OwnerId      = o.OwnerId,
                    Subject      = 'Send thank-you',
                    Status       = 'Not Started',
                    Priority     = 'Normal',
                    ActivityDate = Date.today()
                );
                tasksToInsert.add(t);
            }
        }

        if (!tasksToInsert.isEmpty()) {
            // Insert in user mode is not supported for Tasks in triggers across all API versions; use standard insert
            insert tasksToInsert;
        }
    }

    // Stubs for unimplemented contexts for completeness/extendability
    public static void afterInsert(List<Opportunity> newList) { /* no-op, behavior unchanged */ }
    public static void beforeDelete(Map<Id, Opportunity> oldMap) { /* no-op */ }
    public static void afterDelete(Map<Id, Opportunity> oldMap) { /* no-op */ }
    public static void afterUndelete(List<Opportunity> newList) { /* no-op */ }
}

@IsTest
private class OpportunityTriggerHandlerTest {

    @TestSetup
    static void setupData() {
        Account a = new Account(Name = 'Acme');
        insert a;

        // 50 opportunities baseline, all Prospecting with valid amounts
        List<Opportunity> opps = new List<Opportunity>();
        for (Integer i = 0; i < 50; i++) {
            opps.add(new Opportunity(
                Name = 'Opp ' + i,
                AccountId = a.Id,
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(30),
                Amount = 5000
            ));
        }
        insert opps;
    }

    @IsTest
    static void testBeforeInsertPositive() {
        Account a = [SELECT Id FROM Account LIMIT 1];

        // Valid inserts: not Closed Won or adequate Amount
        List<Opportunity> toInsert = new List<Opportunity>{
            new Opportunity(Name='OK 1', AccountId=a.Id, StageName='Prospecting', CloseDate=Date.today().addDays(10), Amount=10),
            new Opportunity(Name='OK 2', AccountId=a.Id, StageName='Closed Won', CloseDate=Date.today().addDays(10), Amount=1000)
        };

        Test.startTest();
        insert toInsert;
        Test.stopTest();

        System.assertEquals(2, [SELECT COUNT() FROM Opportunity WHERE Name IN ('OK 1','OK 2')]);
    }

    @IsTest
    static void testBeforeInsertNegative() {
        Account a = [SELECT Id FROM Account LIMIT 1];

        // Invalid: Closed Won with null/low Amount
        List<Opportunity> bad = new List<Opportunity>{
            new Opportunity(Name='Bad 1', AccountId=a.Id, StageName='Closed Won', CloseDate=Date.today().addDays(5), Amount=null),
            new Opportunity(Name='Bad 2', AccountId=a.Id, StageName='Closed Won', CloseDate=Date.today().addDays(5), Amount=999)
        };

        Test.startTest();
        Boolean gotError = false;
        try {
            insert bad;
        } catch (DmlException e) {
            gotError = true;
            System.assert(e.getMessage().contains('Closed Won opportunities must have Amount'), 'Expected validation error message');
        }
        Test.stopTest();
        System.assertEquals(true, gotError, 'Insert should have failed for invalid Closed Won opps');
    }

    @IsTest
    static void testBeforeUpdateDescriptionOverwritesOnStageChange() {
        // Get two existing opps
        List<Opportunity> opps = [SELECT Id, StageName, Description FROM Opportunity LIMIT 2];
        System.assert(opps.size() == 2);

        // Change stage on both
        for (Opportunity o : opps) {
            o.StageName = 'Qualification';
            o.Description = 'Should be overwritten';
        }

        Test.startTest();
        update opps;
        Test.stopTest();

        // Verify description overwritten
        List<Opportunity> updated = [SELECT Id, StageName, Description FROM Opportunity WHERE Id IN :opps];
        for (Opportunity o : updated) {
            System.assertEquals('Qualification', o.StageName);
            System.assert(o.Description != null && o.Description.startsWith('Stage changed from '), 'Description should indicate stage change');
        }
    }

    @IsTest
    static void testAfterUpdateStageChangeCreatesTasks_BulkHalfQualify() {
        // Fetch 50 baselines
        List<Opportunity> opps = [
            SELECT Id, StageName, OwnerId
            FROM Opportunity
            ORDER BY CreatedDate
            LIMIT 50
        ];
        System.assertEquals(50, opps.size(), 'Expect 50 setup opps');

        // Prepare updates: 25 to Closed Won (qualify), 25 to stay Prospecting (no-op)
        for (Integer i = 0; i < opps.size(); i++) {
            if (Math.mod(i, 2) == 0) {
                opps[i].StageName = 'Closed Won'; // should create task
            } else {
                opps[i].StageName = 'Prospecting'; // unchanged effectively
            }
        }

        Test.startTest();
        update opps;
        Test.stopTest();

        // Count tasks created on the 25 Closed Won transitions
        Set<Id> closedWonOppIds = new Set<Id>();
        for (Integer i = 0; i < opps.size(); i += 2) {
            closedWonOppIds.add(opps[i].Id);
        }

        List<Task> tasks = [
            SELECT Id, WhatId, Subject, Status, Priority
            FROM Task
            WHERE WhatId IN :closedWonOppIds
        ];
        System.assertEquals(25, tasks.size(), 'Expected a task for each Closed Won transition');
        for (Task t : tasks) {
            System.assertEquals('Send thank-you', t.Subject);
            System.assertEquals('Not Started', t.Status);
            System.assertEquals('Normal', t.Priority);
        }

        // Ensure no tasks on the non-qualifying half
        Set<Id> nonQualOppIds = new Set<Id>();
        for (Integer i = 1; i < opps.size(); i += 2) {
            nonQualOppIds.add(opps[i].Id);
        }
        Integer nonQualTaskCount = [
            SELECT COUNT() FROM Task WHERE WhatId IN :nonQualOppIds
        ];
        System.assertEquals(0, nonQualTaskCount, 'No tasks should be created for non-qualifying updates');
    }

    @IsTest
    static void testAfterUpdateNoTaskWhenAlreadyClosedWon() {
        // Create an opp already Closed Won; updating other fields should not create a new task
        Account a = [SELECT Id FROM Account LIMIT 1];
        Opportunity o = new Opportunity(
            Name='Already Won',
            AccountId=a.Id,
            StageName='Closed Won',
            CloseDate=Date.today().addDays(1),
            Amount=5000
        );
        insert o;

        // Update without changing stage away and back
        o.Description = 'Update only';
        Test.startTest();
        update o;
        Test.stopTest();

        Integer cnt = [SELECT COUNT() FROM Task WHERE WhatId = :o.Id];
        System.assertEquals(0, cnt, 'No task should be created when staying Closed Won');
    }
}

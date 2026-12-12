@IsTest
private class ConciergeActionsTests {
    /** Settings that always have free times: every day, all day, no notice. */
    static ConciergeSettings openSettings() {
        ConciergeSettings s = new ConciergeSettings();
        s.businessName = 'Acme Studio';
        s.timeZoneId = 'Europe/London';
        s.meetingDays = 'Mon,Tue,Wed,Thu,Fri,Sat,Sun';
        s.meetingHours = '00:00-24:00';
        s.noticeHours = 1;
        s.daysAhead = 3;
        s.dailyLimit = 5;
        ConciergeSettings.testOverride = s;
        return s;
    }

    static ConciergeLeadAction.Request message(String name, String email, String text) {
        ConciergeLeadAction.Request r = new ConciergeLeadAction.Request();
        r.visitorName = name;
        r.visitorEmail = email;
        r.message = text;
        return r;
    }

    static ConciergeMeetingSlotsAction.Result slots() {
        return ConciergeMeetingSlotsAction.getSlots(new List<ConciergeMeetingSlotsAction.Request>{ new ConciergeMeetingSlotsAction.Request() })[0];
    }

    static ConciergeBookMeetingAction.Result book(ConciergeMeetingSlotsAction.Result offered, Integer option, String email) {
        ConciergeBookMeetingAction.Request r = new ConciergeBookMeetingAction.Request();
        r.slotNumber = option;
        r.offeredSlots = offered.slotIds;
        r.visitorName = 'Ada Lovelace';
        r.visitorEmail = email;
        r.topic = 'Website redesign';
        return ConciergeBookMeetingAction.book(new List<ConciergeBookMeetingAction.Request>{ r })[0];
    }

    /** A user with only the agent permission set, like the real agent user. */
    static User agentUser() {
        User u = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            Username = 'concierge.' + UUID.randomUUID().toString().left(8) + '@example.com',
            Email = 'concierge@example.com',
            LastName = 'Agent',
            Alias = 'cagent',
            TimeZoneSidKey = 'Europe/London',
            LocaleSidKey = 'en_GB',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        // Setup objects in their own context to avoid mixed DML with the test records.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            insert new PermissionSetAssignment(
                AssigneeId = u.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Concierge_Agent_Access'].Id
            );
        }
        return u;
    }

    static ConciergeFaqAction.Result factsAs(User u) {
        ConciergeFaqAction.Result r;
        System.runAs(u) {
            r = ConciergeFaqAction.getFacts(new List<ConciergeFaqAction.Request>{ new ConciergeFaqAction.Request() })[0];
        }
        return r;
    }

    @IsTest
    static void faqsAreGroupedAndOnlyActive() {
        openSettings();
        User u = agentUser();
        insert new List<Concierge_FAQ__c>{
            new Concierge_FAQ__c(Question__c = 'When are you open?', Answer__c = 'Mon-Fri 9-5.', Category__c = 'Hours'),
            new Concierge_FAQ__c(Question__c = 'Old question', Answer__c = 'Old answer', Active__c = false)
        };
        ConciergeFaqAction.Result r = factsAs(u);
        Assert.isTrue(r.found);
        Assert.areEqual('Acme Studio', r.businessName);
        Assert.isTrue(r.facts.contains('## Hours'));
        Assert.isTrue(r.facts.contains('Mon-Fri 9-5.'));
        Assert.isFalse(r.facts.contains('Old answer'), 'Inactive FAQs are hidden');
    }

    @IsTest
    static void noFaqsSaysSo() {
        openSettings();
        ConciergeFaqAction.Result r = factsAs(agentUser());
        Assert.isFalse(r.found);
    }

    @IsTest
    static void messageCreatesLeadThenAppends() {
        openSettings();
        ConciergeLeadAction.Result first = ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Ada Lovelace', 'ada@example.com', 'Do you build Salesforce sites?') })[0];
        ConciergeLeadAction.Result second = ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Ada Lovelace', 'ada@example.com', 'Also, what is your rate?') })[0];
        Assert.isTrue(first.success, first.resultMessage);
        Assert.isTrue(second.success, second.resultMessage);
        List<Lead> leads = [SELECT FirstName, LastName, Company, Description, Concierge_Inquiry__c FROM Lead];
        Assert.areEqual(1, leads.size(), 'Second message is appended, not a new Lead');
        Assert.areEqual('Ada', leads[0].FirstName);
        Assert.areEqual('Not provided', leads[0].Company);
        Assert.isTrue(leads[0].Description.contains('what is your rate'));
        Assert.isTrue(leads[0].Concierge_Inquiry__c);
    }

    @IsTest
    static void messageValidatesInput() {
        openSettings();
        Assert.isFalse(ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Ada', 'not-an-email', 'Hello there') })[0].success);
        Assert.isFalse(ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('', 'ada@example.com', 'Hello there') })[0].success);
        Assert.isFalse(ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Ada', 'ada@example.com', ' ') })[0].success);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);
    }

    @IsTest
    static void dailyLimitStopsNewLeads() {
        ConciergeSettings s = openSettings();
        s.dailyLimit = 1;
        Assert.isTrue(ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Ada Lovelace', 'ada@example.com', 'First message') })[0].success);
        Assert.isFalse(ConciergeLeadAction.save(new List<ConciergeLeadAction.Request>{ message('Alan Turing', 'alan@example.com', 'Second message') })[0].success);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead]);
    }

    @IsTest
    static void mockBookingStoresMeetingAndBlocksDoubleBooking() {
        openSettings();
        ConciergeMeetingSlotsAction.Result offered = slots();
        Assert.isTrue(offered.available, offered.slotsText);
        Assert.isTrue(offered.slotsText.startsWith('Option 1: '), offered.slotsText);

        ConciergeBookMeetingAction.Result booked = book(offered, 1, 'ada@example.com');
        Assert.isTrue(booked.success, booked.resultMessage);
        Lead l = [SELECT Concierge_Meeting_Start__c, Concierge_Meeting_Topic__c FROM Lead];
        Assert.areEqual(ConciergeCalendar.parseIso(offered.slotIds.split(',')[0]), l.Concierge_Meeting_Start__c);
        Assert.areEqual('Website redesign', l.Concierge_Meeting_Topic__c);

        ConciergeBookMeetingAction.Result sameTime = book(offered, 1, 'alan@example.com');
        Assert.isFalse(sameTime.success, 'The mock calendar sees the first booking as busy');
        ConciergeBookMeetingAction.Result again = book(offered, 2, 'ada@example.com');
        Assert.isFalse(again.success, 'One upcoming meeting per visitor');
    }

    @IsTest
    static void bookingRejectsBadOption() {
        openSettings();
        ConciergeMeetingSlotsAction.Result offered = slots();
        Assert.isFalse(book(offered, 99, 'ada@example.com').success);
        Assert.isFalse(book(offered, 0, 'ada@example.com').success);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);
    }

    @IsTest
    static void calendarErrorIsFriendly() {
        ConciergeSettings s = openSettings();
        s.calendarProvider = ConciergeSettings.PROVIDER_GOOGLE;
        Test.setMock(HttpCalloutMock.class, new FailingMock());
        Test.startTest();
        ConciergeMeetingSlotsAction.Result r = slots();
        Test.stopTest();
        Assert.isFalse(r.available);
        Assert.isTrue(r.slotsText.contains('cannot be reached'), r.slotsText);
    }

    @IsTest
    static void settingsLoadFromMetadata() {
        ConciergeSettings s = ConciergeSettings.load();
        Assert.isNotNull(s.businessName);
        Assert.isTrue(s.meetingMinutes > 0);
    }

    class FailingMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(401);
            res.setBody('{}');
            return res;
        }
    }
}

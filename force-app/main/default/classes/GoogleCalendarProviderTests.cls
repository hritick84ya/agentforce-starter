@IsTest
private class GoogleCalendarProviderTests {
    class GoogleMock implements HttpCalloutMock {
        Integer status = 200;
        List<HttpRequest> requests = new List<HttpRequest>();

        public HttpResponse respond(HttpRequest req) {
            requests.add(req);
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            String url = req.getEndpoint();
            if (status != 200) {
                res.setBody('{"error":{"code":' + status + '}}');
            } else if (url.contains('/freeBusy')) {
                res.setBody('{"calendars":{"primary":{"busy":[{"start":"2030-01-08T10:00:00Z","end":"2030-01-08T11:00:00Z"}]}}}');
            } else if (req.getMethod() == 'GET') {
                res.setBody('{"items":[' +
                    '{"summary":"Office hours","start":{"dateTime":"2030-01-09T13:00:00+05:30"},"end":{"dateTime":"2030-01-09T18:00:00+05:30"}},' +
                    '{"summary":"Office hours extra","start":{"dateTime":"2030-01-09T09:00:00Z"},"end":{"dateTime":"2030-01-09T10:00:00Z"}},' +
                    '{"summary":"Office hours","start":{"date":"2030-01-10"},"end":{"date":"2030-01-11"}}]}');
            } else {
                res.setBody('{"htmlLink":"https://calendar.google.com/event?eid=abc"}');
            }
            return res;
        }
    }

    @IsTest
    static void readsBusyTimes() {
        GoogleMock mock = new GoogleMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        List<ConciergeCalendar.Period> busy = new GoogleCalendarProvider()
            .busyTimes(Datetime.newInstanceGmt(2030, 1, 8, 0, 0, 0), Datetime.newInstanceGmt(2030, 1, 9, 0, 0, 0));
        Test.stopTest();
        Assert.areEqual(1, busy.size());
        Assert.areEqual(Datetime.newInstanceGmt(2030, 1, 8, 10, 0, 0), busy[0].startsAt);
        Assert.isTrue(mock.requests[0].getEndpoint().startsWith('callout:Concierge_Google_Calendar/freeBusy'));
    }

    @IsTest
    static void keepsOnlyExactTimedAvailabilityEvents() {
        Test.setMock(HttpCalloutMock.class, new GoogleMock());
        Test.startTest();
        List<ConciergeCalendar.Period> windows = new GoogleCalendarProvider()
            .availabilityWindows('Office hours', Datetime.newInstanceGmt(2030, 1, 8, 0, 0, 0), Datetime.newInstanceGmt(2030, 1, 15, 0, 0, 0));
        Test.stopTest();
        Assert.areEqual(1, windows.size(), 'Other titles and all-day events are skipped');
        Assert.areEqual(Datetime.newInstanceGmt(2030, 1, 9, 7, 30, 0).getTime(), windows[0].startsAt.getTime());
    }

    @IsTest
    static void createsEventWithMeetLink() {
        GoogleMock mock = new GoogleMock();
        Test.setMock(HttpCalloutMock.class, mock);
        ConciergeCalendar.Meeting m = new ConciergeCalendar.Meeting();
        m.startsAt = Datetime.newInstanceGmt(2030, 1, 8, 14, 0, 0);
        m.minutes = 30;
        m.hostName = 'Acme Studio';
        m.visitorName = 'Ada Lovelace';
        m.visitorEmail = 'ada@example.com';
        m.topic = 'Website redesign';
        Test.startTest();
        String link = new GoogleCalendarProvider().createEvent(m);
        Test.stopTest();
        Assert.areEqual('https://calendar.google.com/event?eid=abc', link);
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(mock.requests[0].getBody());
        Assert.isTrue(((String) body.get('description')).contains('Website redesign'));
        Assert.isTrue(mock.requests[0].getEndpoint().contains('sendUpdates=all'));
    }

    @IsTest
    static void errorStatusThrows() {
        GoogleMock mock = new GoogleMock();
        mock.status = 401;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        try {
            new GoogleCalendarProvider().busyTimes(Datetime.now(), Datetime.now().addHours(1));
            Assert.fail('Expected an exception');
        } catch (ConciergeCalendar.CalendarException e) {
            Assert.isTrue(e.getMessage().contains('401'));
        }
        Test.stopTest();
    }
}

/**
 * Calendar provider that needs no setup. Busy times are the meetings already booked through the
 * agent (Leads with Concierge Meeting Start), so double bookings are still prevented.
 * createEvent does not call out; the booking action stores the meeting on the Lead.
 */
public with sharing class MockCalendarProvider implements ConciergeCalendar.Provider {
    private final Integer minutes;

    public MockCalendarProvider(Integer minutes) {
        this.minutes = minutes == null || minutes <= 0 ? 30 : minutes;
    }

    public List<ConciergeCalendar.Period> busyTimes(Datetime fromTime, Datetime toTime) {
        List<ConciergeCalendar.Period> result = new List<ConciergeCalendar.Period>();
        // System mode: the agent user does not need read access to every Lead to see booked times.
        for (Lead l : [
            SELECT Concierge_Meeting_Start__c
            FROM Lead
            WHERE Concierge_Meeting_Start__c > :fromTime.addMinutes(-minutes) AND Concierge_Meeting_Start__c < :toTime
            WITH SYSTEM_MODE
            ORDER BY Concierge_Meeting_Start__c
            LIMIT 500
        ]) {
            result.add(new ConciergeCalendar.Period(l.Concierge_Meeting_Start__c, l.Concierge_Meeting_Start__c.addMinutes(minutes)));
        }
        return result;
    }

    public List<ConciergeCalendar.Period> availabilityWindows(String title, Datetime fromTime, Datetime toTime) {
        return new List<ConciergeCalendar.Period>();
    }

    public String createEvent(ConciergeCalendar.Meeting m) {
        return 'mock-' + UUID.randomUUID().toString();
    }
}

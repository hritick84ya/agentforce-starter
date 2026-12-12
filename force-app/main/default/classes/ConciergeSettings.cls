/**
 * Reads the Concierge Settings custom metadata record named Default. Blank values fall back to
 * the defaults below, so a missing record still gives a working agent.
 */
public with sharing class ConciergeSettings {
    public static final String PROVIDER_MOCK = 'Mock';
    public static final String PROVIDER_GOOGLE = 'Google';

    public String businessName = 'our team';
    public String calendarProvider = PROVIDER_MOCK;
    public String timeZoneId = 'Europe/London';
    public String meetingDays = 'Mon,Tue,Wed,Thu,Fri';
    public String meetingHours = '10:00-17:00';
    public String availabilityTitle;
    public Integer meetingMinutes = 30;
    public Integer noticeHours = 12;
    public Integer daysAhead = 7;
    public Integer dailyLimit = 20;

    @TestVisible
    private static ConciergeSettings testOverride;

    public static ConciergeSettings load() {
        if (testOverride != null) {
            return testOverride;
        }
        ConciergeSettings s = new ConciergeSettings();
        Concierge_Settings__mdt rec = Concierge_Settings__mdt.getInstance('Default');
        if (rec == null) {
            return s;
        }
        s.businessName = String.isBlank(rec.Business_Name__c) ? s.businessName : rec.Business_Name__c.trim();
        s.calendarProvider = rec.Calendar_Provider__c == PROVIDER_GOOGLE ? PROVIDER_GOOGLE : PROVIDER_MOCK;
        s.timeZoneId = String.isBlank(rec.Time_Zone__c) ? s.timeZoneId : rec.Time_Zone__c.trim();
        s.meetingDays = String.isBlank(rec.Meeting_Days__c) ? s.meetingDays : rec.Meeting_Days__c;
        s.meetingHours = String.isBlank(rec.Meeting_Hours__c) ? s.meetingHours : rec.Meeting_Hours__c;
        s.availabilityTitle = String.isBlank(rec.Availability_Event_Title__c) ? null : rec.Availability_Event_Title__c.trim();
        s.meetingMinutes = positive(rec.Meeting_Minutes__c, s.meetingMinutes, 240);
        s.noticeHours = rec.Notice_Hours__c == null ? s.noticeHours : Math.max(0, rec.Notice_Hours__c.intValue());
        s.daysAhead = positive(rec.Days_Ahead__c, s.daysAhead, 30);
        s.dailyLimit = positive(rec.Daily_Limit__c, s.dailyLimit, 500);
        return s;
    }

    private static Integer positive(Decimal value, Integer fallback, Integer max) {
        return value == null || value <= 0 ? fallback : Math.min(value.intValue(), max);
    }
}

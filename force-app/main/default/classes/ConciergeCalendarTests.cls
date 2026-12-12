@IsTest
private class ConciergeCalendarTests {
    // Monday 7 January 2030, 00:00 UTC. Europe/London is on UTC in January.
    static final Datetime MONDAY = Datetime.newInstanceGmt(2030, 1, 7, 0, 0, 0);

    /** Provider double that trims busy periods to the asked range, exactly like Google freeBusy. */
    class FakeProvider implements ConciergeCalendar.Provider {
        List<ConciergeCalendar.Period> windows = new List<ConciergeCalendar.Period>();
        List<ConciergeCalendar.Period> busy = new List<ConciergeCalendar.Period>();
        Integer created = 0;

        public List<ConciergeCalendar.Period> busyTimes(Datetime fromTime, Datetime toTime) {
            List<ConciergeCalendar.Period> result = new List<ConciergeCalendar.Period>();
            for (ConciergeCalendar.Period b : busy) {
                if (b.startsAt < toTime && b.endsAt > fromTime) {
                    result.add(new ConciergeCalendar.Period(
                        b.startsAt < fromTime ? fromTime : b.startsAt,
                        b.endsAt > toTime ? toTime : b.endsAt
                    ));
                }
            }
            return result;
        }

        public List<ConciergeCalendar.Period> availabilityWindows(String title, Datetime fromTime, Datetime toTime) {
            return windows;
        }

        public String createEvent(ConciergeCalendar.Meeting m) {
            created++;
            return 'evt-' + created;
        }
    }

    static ConciergeSettings settings() {
        ConciergeSettings s = new ConciergeSettings();
        s.timeZoneId = 'Europe/London';
        s.meetingDays = 'Mon,Tue,Wed,Thu,Fri';
        s.meetingHours = '10:00-17:00';
        s.meetingMinutes = 30;
        s.noticeHours = 12;
        s.daysAhead = 7;
        return s;
    }

    static Datetime utc(Integer day, Integer hour, Integer minute) {
        return Datetime.newInstanceGmt(2030, 1, day, hour, minute, 0);
    }

    @IsTest
    static void rulesParseSettings() {
        ConciergeSettings s = settings();
        s.meetingDays = 'monday; wednesday';
        s.meetingHours = '09:30-12:00';
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(s);
        Assert.areEqual(new Set<String>{ 'Mon', 'Wed' }, r.days);
        Assert.areEqual(9 * 60 + 30, r.startMinute);
        Assert.areEqual(12 * 60, r.endMinute);
    }

    @IsTest
    static void invalidSettingsFallBackToDefaults() {
        ConciergeSettings s = settings();
        s.timeZoneId = 'Not/AZone';
        s.meetingHours = '17:00-10:00';
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(s);
        Assert.areEqual('Europe/London', r.timeZoneId);
        Assert.areEqual(10 * 60, r.startMinute);
    }

    @IsTest
    static void ruleSlotsRespectNoticeAndDays() {
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(settings());
        List<Datetime> slots = ConciergeCalendar.ruleSlots(r, MONDAY);
        // 12 hours notice: Monday starts at 12:00, so 10 slots; Tue-Fri have 14 each; next Monday 14.
        Assert.areEqual(utc(7, 12, 0), slots[0]);
        Assert.areEqual(10 + 4 * 14 + 14, slots.size());
        for (Datetime s : slots) {
            Assert.isFalse(new Set<String>{ 'Sat', 'Sun' }.contains(s.formatGmt('EEE')), 'No weekend slots');
        }
    }

    @IsTest
    static void busyTimesRemoveOverlappingSlots() {
        FakeProvider p = new FakeProvider();
        p.busy.add(new ConciergeCalendar.Period(utc(7, 12, 15), utc(7, 13, 0)));
        List<Datetime> free = ConciergeCalendar.freeSlots(p, ConciergeCalendar.rulesFor(settings()), MONDAY);
        Set<Long> times = new Set<Long>();
        for (Datetime d : free) {
            times.add(d.getTime());
        }
        Assert.isFalse(times.contains(utc(7, 12, 0).getTime()), '12:00 overlaps 12:15');
        Assert.isFalse(times.contains(utc(7, 12, 30).getTime()), '12:30 overlaps');
        Assert.isTrue(times.contains(utc(7, 13, 0).getTime()), '13:00 is free');
    }

    @IsTest
    static void pickSlotsSpreadsAcrossDays() {
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(settings());
        List<Datetime> picked = ConciergeCalendar.pickSlots(ConciergeCalendar.ruleSlots(r, MONDAY), r);
        Assert.areEqual(ConciergeCalendar.MAX_SLOTS, picked.size());
        Assert.areEqual(utc(7, 12, 0), picked[0]);
        Assert.areEqual(utc(8, 10, 0), picked[3], 'Fourth slot is on the next day');
    }

    /**
     * Regression: an availability event left as Busy. Google trims busy periods to the range asked
     * for, so checking only the 30-minute slot returned a trimmed period that no longer matched the
     * event, and every booking failed with "just taken".
     */
    @IsTest
    static void availabilityEventLeftAsBusyIsStillBookable() {
        ConciergeSettings s = settings();
        s.calendarProvider = ConciergeSettings.PROVIDER_GOOGLE;
        s.availabilityTitle = 'Office hours';
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(s);
        FakeProvider p = new FakeProvider();
        ConciergeCalendar.Period window = new ConciergeCalendar.Period(utc(9, 13, 0), utc(9, 18, 0));
        p.windows.add(window);
        p.busy.add(window);

        List<Datetime> free = ConciergeCalendar.freeSlots(p, r, MONDAY);
        Assert.areEqual(10, free.size(), 'All ten 30-minute slots in 13:00-18:00 are offered');
        Assert.isTrue(ConciergeCalendar.isBookable(p, r, utc(9, 13, 0), MONDAY), 'Offered slot can be booked');
        Assert.isTrue(ConciergeCalendar.isBookable(p, r, utc(9, 15, 30), MONDAY), 'Middle slot can be booked');
    }

    @IsTest
    static void realMeetingInsideAvailabilityEventBlocksSlot() {
        ConciergeSettings s = settings();
        s.calendarProvider = ConciergeSettings.PROVIDER_GOOGLE;
        s.availabilityTitle = 'Office hours';
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(s);
        FakeProvider p = new FakeProvider();
        ConciergeCalendar.Period window = new ConciergeCalendar.Period(utc(9, 13, 0), utc(9, 18, 0));
        p.windows.add(window);
        p.busy.add(window);
        p.busy.add(new ConciergeCalendar.Period(utc(9, 14, 0), utc(9, 15, 0)));

        Assert.isFalse(ConciergeCalendar.isBookable(p, r, utc(9, 14, 0), MONDAY), 'Real meeting blocks 14:00');
        Assert.isTrue(ConciergeCalendar.isBookable(p, r, utc(9, 15, 0), MONDAY), '15:00 is free');
        Assert.areEqual(8, ConciergeCalendar.freeSlots(p, r, MONDAY).size(), 'Two of ten slots are taken');
    }

    @IsTest
    static void slotOutsideRulesIsNotBookable() {
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(settings());
        FakeProvider p = new FakeProvider();
        Assert.isFalse(ConciergeCalendar.isBookable(p, r, utc(12, 12, 0), MONDAY), 'Saturday is not allowed');
        Assert.isFalse(ConciergeCalendar.isBookable(p, r, utc(8, 12, 10), MONDAY), 'Off-grid time is not allowed');
        Assert.isTrue(ConciergeCalendar.isBookable(p, r, utc(8, 12, 0), MONDAY));
    }

    @IsTest
    static void mockProviderIgnoresAvailabilityTitle() {
        ConciergeSettings s = settings();
        s.availabilityTitle = 'Office hours';
        Assert.isNull(ConciergeCalendar.rulesFor(s).availabilityTitle, 'Mock uses fixed rules');
    }

    @IsTest
    static void labelShowsBothTimeZones() {
        ConciergeCalendar.Rules r = ConciergeCalendar.rulesFor(settings());
        String text = ConciergeCalendar.label(utc(8, 14, 0), r, 'Asia/Kolkata');
        Assert.isTrue(text.startsWith('Tue 8 Jan, 14:00–14:30'), text);
        Assert.isTrue(text.contains('(Tue 19:30'), text);
    }

    @IsTest
    static void parseIsoHandlesOffsetsAndJunk() {
        Assert.areEqual(utc(9, 7, 30).getTime(), ConciergeCalendar.parseIso('2030-01-09T13:00:00+05:30').getTime());
        Assert.isNull(ConciergeCalendar.parseIso('not a date'));
        Assert.isNull(ConciergeCalendar.parseIso(''));
    }
}

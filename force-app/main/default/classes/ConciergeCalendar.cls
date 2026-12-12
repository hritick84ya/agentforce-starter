/**
 * Meeting scheduling for the Concierge Agent: turns the settings into bookable slots, removes
 * busy times, and books through a calendar provider.
 *
 * Providers: MockCalendarProvider (default, no setup, bookings are stored on Leads) and
 * GoogleCalendarProvider (Google Calendar through a named credential). Add your own by
 * implementing ConciergeCalendar.Provider.
 *
 * Two ways to define availability:
 *  - Fixed rules: Meeting Days and Meeting Hours in the settings.
 *  - Availability events (Google only): times are offered only inside calendar events whose
 *    title equals Availability Event Title. Those events are often left as Busy by mistake, so a
 *    busy period that is exactly an availability event is ignored. Busy times are always read
 *    across whole availability events, because Google trims busy periods to the range you ask
 *    about and a trimmed period would no longer match its event.
 */
public with sharing class ConciergeCalendar {
    @TestVisible
    private static final Integer MAX_SLOTS = 8;
    @TestVisible
    private static final Integer MAX_PER_DAY = 3;

    public class CalendarException extends Exception {
    }

    /** A calendar provider. Implementations make the callouts; this class holds the rules. */
    public interface Provider {
        /** Busy periods that overlap [fromTime, toTime). */
        List<Period> busyTimes(Datetime fromTime, Datetime toTime);
        /** Timed events titled exactly like title that overlap [fromTime, toTime). */
        List<Period> availabilityWindows(String title, Datetime fromTime, Datetime toTime);
        /** Creates the meeting and returns the provider's id or link for it. */
        String createEvent(Meeting m);
    }

    public class Period {
        public Datetime startsAt;
        public Datetime endsAt;
        public Period(Datetime startsAt, Datetime endsAt) {
            this.startsAt = startsAt;
            this.endsAt = endsAt;
        }
    }

    public class Meeting {
        public Datetime startsAt;
        public Integer minutes;
        public String hostName;
        public String visitorName;
        public String visitorEmail;
        public String topic;
    }

    public class Rules {
        public String timeZoneId = 'Europe/London';
        public Set<String> days = new Set<String>{ 'Mon', 'Tue', 'Wed', 'Thu', 'Fri' };
        public Integer startMinute = 10 * 60;
        public Integer endMinute = 17 * 60;
        public Integer minutes = 30;
        public Integer noticeHours = 12;
        public Integer daysAhead = 7;
        public String availabilityTitle;
    }

    @TestVisible
    private static Provider providerOverride;

    public static Provider providerFor(ConciergeSettings s) {
        if (providerOverride != null) {
            return providerOverride;
        }
        return s.calendarProvider == ConciergeSettings.PROVIDER_GOOGLE
            ? (Provider) new GoogleCalendarProvider()
            : (Provider) new MockCalendarProvider(s.meetingMinutes);
    }

    // ---------------------------------------------------------------- Rules

    public static Rules rulesFor(ConciergeSettings s) {
        Rules r = new Rules();
        if (isValidTimeZone(s.timeZoneId)) {
            r.timeZoneId = s.timeZoneId;
        }
        Set<String> days = new Set<String>();
        for (String d : String.isBlank(s.meetingDays) ? new List<String>() : s.meetingDays.split('[,;\\s]+')) {
            if (d.length() >= 3) {
                days.add(d.substring(0, 1).toUpperCase() + d.substring(1, 3).toLowerCase());
            }
        }
        if (!days.isEmpty()) {
            r.days = days;
        }
        List<String> hours = String.isBlank(s.meetingHours) ? new List<String>() : s.meetingHours.split('-');
        Integer startMinute = hours.size() == 2 ? toMinute(hours[0]) : null;
        Integer endMinute = hours.size() == 2 ? toMinute(hours[1]) : null;
        if (startMinute != null && endMinute != null && endMinute > startMinute) {
            r.startMinute = startMinute;
            r.endMinute = endMinute;
        }
        r.minutes = s.meetingMinutes;
        r.noticeHours = s.noticeHours;
        r.daysAhead = s.daysAhead;
        // Availability events need a real calendar.
        r.availabilityTitle = s.calendarProvider == ConciergeSettings.PROVIDER_GOOGLE ? s.availabilityTitle : null;
        return r;
    }

    // ---------------------------------------------------------------- Slots

    /** Availability events in the booking horizon, or an empty list when fixed rules are used. */
    public static List<Period> windows(Provider p, Rules r, Datetime now) {
        return r.availabilityTitle == null
            ? new List<Period>()
            : p.availabilityWindows(r.availabilityTitle, now, now.addDays(r.daysAhead + 1));
    }

    /** Every slot the rules allow, in time order, as UTC datetimes. */
    public static List<Datetime> candidateSlots(Rules r, List<Period> windows, Datetime now) {
        return r.availabilityTitle == null ? ruleSlots(r, now) : slotsInWindows(windows, r, now);
    }

    /** Slots on the fixed meeting days and hours. */
    public static List<Datetime> ruleSlots(Rules r, Datetime now) {
        List<Datetime> result = new List<Datetime>();
        Timezone tz = Timezone.getTimeZone(r.timeZoneId);
        Datetime earliest = now.addHours(r.noticeHours);
        Date today = Date.valueOf(now.format('yyyy-MM-dd', r.timeZoneId));
        for (Integer i = 0; i <= r.daysAhead; i++) {
            Datetime midnight = Datetime.newInstanceGmt(today.addDays(i), Time.newInstance(0, 0, 0, 0));
            if (!r.days.contains(midnight.addHours(12).formatGmt('EEE'))) {
                continue;
            }
            for (Integer m = r.startMinute; m + r.minutes <= r.endMinute; m += r.minutes) {
                Datetime local = midnight.addMinutes(m);
                Datetime utc = local.addSeconds(-tz.getOffset(local) / 1000);
                if (utc >= earliest) {
                    result.add(utc);
                }
            }
        }
        return result;
    }

    /** Slots that start at a window's start, step by the meeting length and fit inside the window. */
    public static List<Datetime> slotsInWindows(List<Period> windows, Rules r, Datetime now) {
        Set<Long> seen = new Set<Long>();
        List<Datetime> result = new List<Datetime>();
        Datetime earliest = now.addHours(r.noticeHours);
        Datetime latest = now.addDays(r.daysAhead + 1);
        for (Period w : windows) {
            for (Datetime s = w.startsAt; s.addMinutes(r.minutes) <= w.endsAt; s = s.addMinutes(r.minutes)) {
                if (s >= earliest && s < latest && seen.add(s.getTime())) {
                    result.add(s);
                }
            }
        }
        result.sort();
        return result;
    }

    /** Allowed slots that do not overlap a busy period. */
    public static List<Datetime> freeSlots(Provider p, Rules r, Datetime now) {
        List<Period> windows = windows(p, r, now);
        List<Datetime> candidates = candidateSlots(r, windows, now);
        if (candidates.isEmpty()) {
            return candidates;
        }
        Period range = new Period(candidates[0], candidates[candidates.size() - 1].addMinutes(r.minutes));
        for (Period w : windows) {
            range = union(range, w);
        }
        List<Period> busy = withoutWindows(p.busyTimes(range.startsAt, range.endsAt), windows);
        List<Datetime> free = new List<Datetime>();
        for (Datetime s : candidates) {
            if (isFree(s, s.addMinutes(r.minutes), busy)) {
                free.add(s);
            }
        }
        return free;
    }

    /** Up to MAX_SLOTS slots, at most MAX_PER_DAY a day, spread across each day. */
    public static List<Datetime> pickSlots(List<Datetime> free, Rules r) {
        Map<String, List<Datetime>> byDay = new Map<String, List<Datetime>>();
        List<String> dayOrder = new List<String>();
        for (Datetime s : free) {
            String key = s.format('yyyy-MM-dd', r.timeZoneId);
            if (!byDay.containsKey(key)) {
                byDay.put(key, new List<Datetime>());
                dayOrder.add(key);
            }
            byDay.get(key).add(s);
        }
        List<Datetime> picked = new List<Datetime>();
        for (String key : dayOrder) {
            List<Datetime> daySlots = byDay.get(key);
            Integer n = daySlots.size();
            Set<Integer> indexes = n <= MAX_PER_DAY ? null : new Set<Integer>{ 0, n / 2, n - 1 };
            for (Integer i = 0; i < n && picked.size() < MAX_SLOTS; i++) {
                if (indexes == null || indexes.contains(i)) {
                    picked.add(daySlots[i]);
                }
            }
            if (picked.size() >= MAX_SLOTS) {
                break;
            }
        }
        return picked;
    }

    /**
     * True when start is still bookable: allowed by the rules and not overlapping a busy period.
     * Reads busy times across the whole availability event that contains the slot (see class notes).
     */
    public static Boolean isBookable(Provider p, Rules r, Datetime start, Datetime now) {
        List<Period> windows = windows(p, r, now);
        Boolean allowed = false;
        // Compare instants: equal times parsed from "+05:30" and "Z" strings are different Datetime keys.
        for (Datetime s : candidateSlots(r, windows, now)) {
            if (s.getTime() == start.getTime()) {
                allowed = true;
                break;
            }
        }
        if (!allowed) {
            return false;
        }
        Datetime finish = start.addMinutes(r.minutes);
        Period range = new Period(start, finish);
        for (Period w : windows) {
            if (w.startsAt <= start && w.endsAt >= finish) {
                range = union(range, w);
            }
        }
        return isFree(start, finish, withoutWindows(p.busyTimes(range.startsAt, range.endsAt), windows));
    }

    // ---------------------------------------------------------------- Formatting and parsing

    /** "Thu 11 Dec, 14:00–14:30 GMT", plus the visitor's local time when a time zone is given. */
    public static String label(Datetime start, Rules r, String visitorTimeZone) {
        Datetime finish = start.addMinutes(r.minutes);
        String text = start.format('EEE d MMM, HH:mm', r.timeZoneId) + '–' + finish.format('HH:mm', r.timeZoneId) + ' ' +
            start.format('z', r.timeZoneId);
        String visitorTz = visitorTimeZone == null ? null : visitorTimeZone.trim();
        if (String.isNotBlank(visitorTz) && visitorTz != r.timeZoneId && isValidTimeZone(visitorTz)) {
            text += ' (' + start.format('EEE HH:mm', visitorTz) + ' ' + start.format('z', visitorTz) + ')';
        }
        return text;
    }

    public static String iso(Datetime dt) {
        return dt.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
    }

    public static Datetime parseIso(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return (Datetime) JSON.deserialize('"' + value.trim() + '"', Datetime.class);
        } catch (Exception e) {
            return null;
        }
    }

    public static Boolean isValidTimeZone(String id) {
        if (String.isBlank(id)) {
            return false;
        }
        Timezone tz = Timezone.getTimeZone(id.trim());
        return tz != null && (tz.getID() == id.trim() || id.trim() == 'GMT' || id.trim() == 'UTC');
    }

    // ---------------------------------------------------------------- Helpers

    /** Drops busy periods that are exactly an availability window (an event left as Busy). */
    @TestVisible
    private static List<Period> withoutWindows(List<Period> busy, List<Period> windows) {
        if (windows.isEmpty()) {
            return busy;
        }
        Set<String> keys = new Set<String>();
        for (Period w : windows) {
            keys.add(w.startsAt.getTime() + '-' + w.endsAt.getTime());
        }
        List<Period> result = new List<Period>();
        for (Period b : busy) {
            if (!keys.contains(b.startsAt.getTime() + '-' + b.endsAt.getTime())) {
                result.add(b);
            }
        }
        return result;
    }

    private static Period union(Period a, Period b) {
        return new Period(
            a.startsAt < b.startsAt ? a.startsAt : b.startsAt,
            a.endsAt > b.endsAt ? a.endsAt : b.endsAt
        );
    }

    private static Boolean isFree(Datetime startsAt, Datetime endsAt, List<Period> busy) {
        for (Period b : busy) {
            if (b.startsAt < endsAt && b.endsAt > startsAt) {
                return false;
            }
        }
        return true;
    }

    private static Integer toMinute(String hhmm) {
        List<String> parts = hhmm.trim().split(':');
        if (parts.isEmpty() || !parts[0].isNumeric() || (parts.size() > 1 && !parts[1].isNumeric())) {
            return null;
        }
        Integer h = Integer.valueOf(parts[0]);
        Integer m = parts.size() > 1 ? Integer.valueOf(parts[1]) : 0;
        return h >= 0 && h <= 24 && m >= 0 && m < 60 ? h * 60 + m : null;
    }
}

/**
 * Google Calendar provider. Calls the Calendar API through the Concierge_Google_Calendar named
 * credential (see optional/google-calendar and docs/google-setup.md). Reads only free/busy times
 * and the start and end of availability events; event details are never requested.
 */
public with sharing class GoogleCalendarProvider implements ConciergeCalendar.Provider {
    public static final String ENDPOINT = 'callout:Concierge_Google_Calendar';

    public List<ConciergeCalendar.Period> busyTimes(Datetime fromTime, Datetime toTime) {
        Map<String, Object> body = new Map<String, Object>{
            'timeMin' => ConciergeCalendar.iso(fromTime),
            'timeMax' => ConciergeCalendar.iso(toTime),
            'items' => new List<Object>{ new Map<String, Object>{ 'id' => 'primary' } }
        };
        Map<String, Object> res = send('POST', '/freeBusy', body);
        Map<String, Object> calendars = (Map<String, Object>) res.get('calendars');
        Map<String, Object> primary = calendars == null ? null : (Map<String, Object>) calendars.get('primary');
        if (primary == null || primary.get('errors') != null) {
            throw new ConciergeCalendar.CalendarException('The calendar could not be read.');
        }
        List<ConciergeCalendar.Period> result = new List<ConciergeCalendar.Period>();
        for (Object o : (List<Object>) primary.get('busy')) {
            Map<String, Object> b = (Map<String, Object>) o;
            result.add(new ConciergeCalendar.Period(
                ConciergeCalendar.parseIso((String) b.get('start')),
                ConciergeCalendar.parseIso((String) b.get('end'))
            ));
        }
        return result;
    }

    public List<ConciergeCalendar.Period> availabilityWindows(String title, Datetime fromTime, Datetime toTime) {
        String query = 'timeMin=' + EncodingUtil.urlEncode(ConciergeCalendar.iso(fromTime), 'UTF-8') +
            '&timeMax=' + EncodingUtil.urlEncode(ConciergeCalendar.iso(toTime), 'UTF-8') +
            '&singleEvents=true&orderBy=startTime&maxResults=250' +
            '&q=' + EncodingUtil.urlEncode(title, 'UTF-8') +
            '&fields=' + EncodingUtil.urlEncode('items(summary,status,start/dateTime,end/dateTime)', 'UTF-8');
        Map<String, Object> res = send('GET', '/calendars/primary/events?' + query, null);
        List<ConciergeCalendar.Period> windows = new List<ConciergeCalendar.Period>();
        for (Object o : res.get('items') == null ? new List<Object>() : (List<Object>) res.get('items')) {
            Map<String, Object> e = (Map<String, Object>) o;
            String summary = (String) e.get('summary');
            Map<String, Object> s = (Map<String, Object>) e.get('start');
            Map<String, Object> f = (Map<String, Object>) e.get('end');
            // Exact title only; all-day events (no dateTime) and cancelled events are skipped.
            if (summary == null || !summary.trim().equalsIgnoreCase(title) || e.get('status') == 'cancelled' ||
                s == null || f == null || s.get('dateTime') == null || f.get('dateTime') == null) {
                continue;
            }
            windows.add(new ConciergeCalendar.Period(
                ConciergeCalendar.parseIso((String) s.get('dateTime')),
                ConciergeCalendar.parseIso((String) f.get('dateTime'))
            ));
        }
        return windows;
    }

    /** Creates the event with a Google Meet link. sendUpdates=all makes Google email the invitation. */
    public String createEvent(ConciergeCalendar.Meeting m) {
        Map<String, Object> body = new Map<String, Object>{
            'summary' => 'Call: ' + m.visitorName + ' and ' + m.hostName,
            'description' => 'Topic: ' + m.topic + '\n\nBooked by ' + m.visitorName + ' (' + m.visitorEmail +
                ') through the Concierge Agent.',
            'start' => new Map<String, Object>{ 'dateTime' => ConciergeCalendar.iso(m.startsAt) },
            'end' => new Map<String, Object>{ 'dateTime' => ConciergeCalendar.iso(m.startsAt.addMinutes(m.minutes)) },
            'attendees' => new List<Object>{
                new Map<String, Object>{ 'email' => m.visitorEmail, 'displayName' => m.visitorName }
            },
            'conferenceData' => new Map<String, Object>{
                'createRequest' => new Map<String, Object>{
                    'requestId' => UUID.randomUUID().toString(),
                    'conferenceSolutionKey' => new Map<String, Object>{ 'type' => 'hangoutsMeet' }
                }
            },
            'reminders' => new Map<String, Object>{ 'useDefault' => true }
        };
        Map<String, Object> res = send('POST', '/calendars/primary/events?conferenceDataVersion=1&sendUpdates=all', body);
        return (String) res.get('htmlLink');
    }

    private static Map<String, Object> send(String method, String path, Map<String, Object> body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT + path);
        req.setMethod(method);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(20000);
        if (body != null) {
            req.setBody(JSON.serialize(body));
        }
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() > 299) {
            // 401 almost always means the OAuth token expired and could not be refreshed:
            // see docs/google-setup.md (offline access).
            System.debug(LoggingLevel.WARN, 'Google Calendar ' + res.getStatusCode() + ': ' + res.getBody());
            throw new ConciergeCalendar.CalendarException('Google Calendar returned ' + res.getStatusCode() + '.');
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }
}

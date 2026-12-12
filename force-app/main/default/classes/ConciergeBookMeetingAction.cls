/**
 * Agent action: books the option the visitor chose. Checks again that the time is allowed and
 * free just before booking, because the visitor may take minutes to choose.
 */
public with sharing class ConciergeBookMeetingAction {
    public class Request {
        @InvocableVariable(label='Slot Number' description='Option number of the chosen time in the offered list.' required=true)
        public Decimal slotNumber;

        @InvocableVariable(label='Offered Slots' description='The slot ids returned with the offered list.' required=true)
        public String offeredSlots;

        @InvocableVariable(label='Visitor Name' description='Full name of the visitor.' required=true)
        public String visitorName;

        @InvocableVariable(label='Visitor Email' description='Email address for the invitation.' required=true)
        public String visitorEmail;

        @InvocableVariable(label='Meeting Topic' description='What the visitor wants to discuss, in their words.' required=true)
        public String topic;

        @InvocableVariable(label='Visitor Time Zone' description='IANA time zone of the visitor if known, otherwise blank.')
        public String visitorTimeZone;
    }

    public class Result {
        @InvocableVariable(label='Success' description='True when the meeting was booked.')
        public Boolean success = false;

        @InvocableVariable(label='Result Message' description='Confirmation, or why the meeting could not be booked.')
        public String resultMessage;
    }

    @InvocableMethod(label='Book Meeting' description='Books the chosen meeting time and records it on a Lead.')
    public static List<Result> book(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(bookOne(req));
        }
        return results;
    }

    private static Result bookOne(Request req) {
        Result r = new Result();
        ConciergeSettings s = ConciergeSettings.load();
        String name = ConciergeLeads.clean(req.visitorName, 120);
        String email = ConciergeLeads.clean(req.visitorEmail, 80);
        String topic = ConciergeLeads.clean(req.topic, 255);
        if (String.isBlank(name)) {
            r.resultMessage = 'Please share your name first.';
            return r;
        }
        if (!ConciergeLeads.isValidEmail(email)) {
            r.resultMessage = 'Please share a valid email address.';
            return r;
        }
        if (topic.length() < 3) {
            r.resultMessage = 'Please share a short description of what you would like to discuss.';
            return r;
        }
        List<String> offered = String.isBlank(req.offeredSlots) ? new List<String>() : req.offeredSlots.split(',');
        Integer n = req.slotNumber == null ? 0 : req.slotNumber.intValue();
        Datetime start = n >= 1 && n <= offered.size() ? ConciergeCalendar.parseIso(offered[n - 1]) : null;
        if (start == null) {
            r.resultMessage = 'Please choose one of the numbered options.';
            return r;
        }
        Lead recent = ConciergeLeads.recentLead(email);
        if (recent != null && recent.Concierge_Meeting_Start__c != null && recent.Concierge_Meeting_Start__c > Datetime.now()) {
            r.resultMessage = 'A meeting is already booked for ' + email + '. To change it, leave a message for the team.';
            return r;
        }
        if (recent == null && ConciergeLeads.overDailyLimit(s)) {
            r.resultMessage = 'Meetings cannot be booked in this chat right now. Offer to take a message instead.';
            return r;
        }

        ConciergeCalendar.Rules rules = ConciergeCalendar.rulesFor(s);
        String label = ConciergeCalendar.label(start, rules, req.visitorTimeZone);
        String eventRef;
        try {
            ConciergeCalendar.Provider provider = ConciergeCalendar.providerFor(s);
            if (!ConciergeCalendar.isBookable(provider, rules, start, Datetime.now())) {
                r.resultMessage = 'That time is no longer available. Offer to show fresh times.';
                return r;
            }
            ConciergeCalendar.Meeting m = new ConciergeCalendar.Meeting();
            m.startsAt = start;
            m.minutes = rules.minutes;
            m.hostName = s.businessName;
            m.visitorName = name;
            m.visitorEmail = email;
            m.topic = topic;
            eventRef = provider.createEvent(m);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Booking failed: ' + e.getMessage());
            r.resultMessage = 'The meeting could not be booked right now. Offer to take a message instead.';
            return r;
        }

        try {
            ConciergeLeads.save(name, email, null,
                'Meeting booked: ' + label + '\nTopic: ' + topic + '\nCalendar: ' + eventRef + '\n\n(Booked through the Concierge Agent)',
                start, topic);
        } catch (Exception e) {
            // The meeting exists; a missing Lead must not turn the booking into an error for the visitor.
            System.debug(LoggingLevel.WARN, 'Booking saved but Lead failed: ' + e.getMessage());
        }
        r.success = true;
        r.resultMessage = 'Booked: ' + label + ' with ' + s.businessName + '. ' +
            (s.calendarProvider == ConciergeSettings.PROVIDER_GOOGLE
                ? 'A calendar invitation with the video link is on its way to ' + email + '.'
                : 'The team will send the meeting details to ' + email + '.');
        return r;
    }
}

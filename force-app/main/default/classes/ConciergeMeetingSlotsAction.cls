/**
 * Agent action: lists free meeting times as "Option 1: ..." lines. slotIds carries the same times
 * as UTC ids; the agent stores it in a variable and books by option number, so the model never
 * has to repeat a time back (and cannot invent one).
 */
public with sharing class ConciergeMeetingSlotsAction {
    public class Request {
        @InvocableVariable(
            label='Visitor Time Zone'
            description='IANA time zone of the visitor, e.g. America/New_York, if they said where they are. Blank otherwise.'
        )
        public String visitorTimeZone;
    }

    public class Result {
        @InvocableVariable(label='Available' description='True when free times were found.')
        public Boolean available = false;

        @InvocableVariable(label='Slots' description='Free times as Option 1, Option 2 and so on, or why there are none.')
        public String slotsText;

        @InvocableVariable(label='Slot Ids' description='Offered times as UTC ids, comma separated, in list order.')
        public String slotIds = '';
    }

    @InvocableMethod(label='Get Meeting Times' description='Lists free meeting times as a numbered list.')
    public static List<Result> getSlots(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(getOne(req));
        }
        return results;
    }

    private static Result getOne(Request req) {
        Result r = new Result();
        ConciergeSettings s = ConciergeSettings.load();
        ConciergeCalendar.Rules rules = ConciergeCalendar.rulesFor(s);
        List<Datetime> picked;
        try {
            ConciergeCalendar.Provider provider = ConciergeCalendar.providerFor(s);
            picked = ConciergeCalendar.pickSlots(ConciergeCalendar.freeSlots(provider, rules, Datetime.now()), rules);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Free times lookup failed: ' + e.getMessage());
            r.slotsText = 'The calendar cannot be reached right now. Offer to take a message instead.';
            return r;
        }
        if (picked.isEmpty()) {
            r.slotsText = 'There are no free times in the next ' + rules.daysAhead + ' days. Offer to take a message instead.';
            return r;
        }
        List<String> lines = new List<String>();
        List<String> ids = new List<String>();
        for (Integer i = 0; i < picked.size(); i++) {
            // "Option N:" rather than "N." so chat markdown never renumbers or strips the list.
            lines.add('Option ' + (i + 1) + ': ' + ConciergeCalendar.label(picked[i], rules, req.visitorTimeZone));
            ids.add(ConciergeCalendar.iso(picked[i]));
        }
        r.available = true;
        r.slotsText = String.join(lines, '\n') + '\n(' + rules.minutes + '-minute call)';
        r.slotIds = String.join(ids, ',');
        return r;
    }
}

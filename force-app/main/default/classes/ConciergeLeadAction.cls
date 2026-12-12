/**
 * Agent action: saves a visitor's message as a Lead so the team can follow up. The Concierge
 * Lead Notification flow then emails the team (when Notify Email is set).
 */
public with sharing class ConciergeLeadAction {
    public class Request {
        @InvocableVariable(label='Visitor Name' description='Full name of the visitor.' required=true)
        public String visitorName;

        @InvocableVariable(label='Visitor Email' description='Email address to reply to.' required=true)
        public String visitorEmail;

        @InvocableVariable(label='Company' description='Company of the visitor, blank if not given.')
        public String company;

        @InvocableVariable(label='Message' description='The visitor\'s message, in their words.' required=true)
        public String message;
    }

    public class Result {
        @InvocableVariable(label='Success' description='True when the message was saved.')
        public Boolean success = false;

        @InvocableVariable(label='Result Message' description='Confirmation, or why the message could not be saved.')
        public String resultMessage;
    }

    @InvocableMethod(label='Leave Message For Team' description='Saves the visitor\'s message as a Lead.')
    public static List<Result> save(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(saveOne(req));
        }
        return results;
    }

    private static Result saveOne(Request req) {
        Result r = new Result();
        ConciergeSettings s = ConciergeSettings.load();
        String name = ConciergeLeads.clean(req.visitorName, 120);
        String email = ConciergeLeads.clean(req.visitorEmail, 80);
        String message = ConciergeLeads.clean(req.message, 5000);
        if (String.isBlank(name)) {
            r.resultMessage = 'Please share your name first.';
            return r;
        }
        if (!ConciergeLeads.isValidEmail(email)) {
            r.resultMessage = 'Please share a valid email address.';
            return r;
        }
        if (message.length() < 3) {
            r.resultMessage = 'Please share the message you would like to send.';
            return r;
        }
        if (ConciergeLeads.recentLead(email) == null && ConciergeLeads.overDailyLimit(s)) {
            r.resultMessage = 'Messages cannot be taken in this chat right now. Please try again tomorrow.';
            return r;
        }
        try {
            ConciergeLeads.save(name, email, req.company, 'Message: ' + message + '\n\n(Sent through the Concierge Agent)', null, null);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Message could not be saved: ' + e.getMessage());
            r.resultMessage = 'The message could not be saved right now. Please try again later.';
            return r;
        }
        r.success = true;
        r.resultMessage = 'Thanks, ' + name.substringBefore(' ') + '. Your message is with the ' + s.businessName +
            ' team, who will reply to ' + email + '.';
        return r;
    }
}

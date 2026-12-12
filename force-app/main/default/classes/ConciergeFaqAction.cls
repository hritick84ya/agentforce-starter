/**
 * Agent action: returns the active Concierge FAQs as plain-text facts. The agent answers only
 * from these facts, so editing FAQ records changes what the agent knows, with no deploy.
 * Reads in user mode: the agent user needs read access to Concierge FAQ (permission set
 * Concierge_Agent_Access).
 */
public with sharing class ConciergeFaqAction {
    @TestVisible
    private static final Integer MAX_CHARS = 20000;

    public class Request {
        @InvocableVariable(label='Category' description='Optional FAQ category to limit the facts to. Blank returns all.')
        public String category;
    }

    public class Result {
        @InvocableVariable(label='Found' description='True when at least one active FAQ exists.')
        public Boolean found = false;

        @InvocableVariable(label='Business Name' description='Name of the business the agent represents.')
        public String businessName;

        @InvocableVariable(label='Facts' description='Active FAQs as plain text, grouped by category.')
        public String facts;
    }

    @InvocableMethod(label='Get Business Facts' description='Returns the approved FAQs the agent may answer from.')
    public static List<Result> getFacts(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(getOne(req == null ? null : req.category));
        }
        return results;
    }

    private static Result getOne(String category) {
        String wanted = String.isBlank(category) ? null : category.trim();
        Result r = new Result();
        r.businessName = ConciergeSettings.load().businessName;
        List<String> lines = new List<String>();
        String lastCategory;
        for (Concierge_FAQ__c f : [
            SELECT Question__c, Answer__c, Category__c
            FROM Concierge_FAQ__c
            WHERE Active__c = TRUE
            WITH USER_MODE
            ORDER BY Category__c NULLS LAST, Sort_Order__c NULLS LAST, Name
            LIMIT 200
        ]) {
            String fCategory = String.isBlank(f.Category__c) ? 'General' : f.Category__c;
            if (wanted != null && !fCategory.equalsIgnoreCase(wanted)) {
                continue;
            }
            if (fCategory != lastCategory) {
                lines.add('\n## ' + fCategory);
                lastCategory = fCategory;
            }
            lines.add('Q: ' + f.Question__c + '\nA: ' + (f.Answer__c == null ? '' : f.Answer__c.trim()));
        }
        r.found = !lines.isEmpty();
        r.facts = r.found
            ? String.join(lines, '\n').trim().left(MAX_CHARS)
            : 'No FAQs are published yet. Offer to pass the question on to the team.';
        return r;
    }
}

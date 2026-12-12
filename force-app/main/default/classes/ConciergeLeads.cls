/**
 * Saves what the Concierge Agent collects as Leads. Shared by the message and booking actions.
 *
 * Runs in system mode on purpose: the agent user should be able to create inquiries without read
 * access to every Lead. Inputs are trimmed and length-limited, and abuse is limited by
 *  - one Lead per email address per 24 hours (later messages are appended to it), and
 *  - Daily Limit agent-created Leads per 24 hours in total.
 */
public with sharing class ConciergeLeads {
    public static final String EMAIL_PATTERN = '^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$';

    public class LeadException extends Exception {
    }

    public static Boolean isValidEmail(String email) {
        return String.isNotBlank(email) && Pattern.matches(EMAIL_PATTERN, email.trim());
    }

    public static String clean(String value, Integer maxLength) {
        return value == null ? '' : value.trim().left(maxLength);
    }

    /** True when the daily limit of agent-created Leads is reached. */
    public static Boolean overDailyLimit(ConciergeSettings s) {
        Integer recent = [
            SELECT COUNT()
            FROM Lead
            WHERE Concierge_Inquiry__c = TRUE AND CreatedDate >= :Datetime.now().addHours(-24)
            WITH SYSTEM_MODE
        ];
        return recent >= s.dailyLimit;
    }

    /** The visitor's open Lead from the last 24 hours, or null. */
    public static Lead recentLead(String email) {
        List<Lead> leads = [
            SELECT Id, Description, Concierge_Meeting_Start__c
            FROM Lead
            WHERE Email = :email AND Concierge_Inquiry__c = TRUE AND IsConverted = FALSE
                AND CreatedDate >= :Datetime.now().addHours(-24)
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        return leads.isEmpty() ? null : leads[0];
    }

    /**
     * Creates a Lead, or adds the note to the visitor's recent Lead. Meeting values are set only
     * when start is not null. Returns the Lead Id.
     */
    public static Id save(String name, String email, String company, String note, Datetime start, String topic) {
        Lead existing = recentLead(email);
        Lead l = existing == null ? newLead(name, email, company) : new Lead(Id = existing.Id);
        String description = existing == null || String.isBlank(existing.Description)
            ? note
            : existing.Description + '\n\n---\n' + note;
        l.Description = description.left(32000);
        if (start != null) {
            l.Concierge_Meeting_Start__c = start;
            l.Concierge_Meeting_Topic__c = clean(topic, 255);
        }
        Database.DMLOptions options = new Database.DMLOptions();
        // A visitor must never be blocked by a duplicate rule; the owner merges later if needed.
        options.duplicateRuleHeader.allowSave = true;
        options.assignmentRuleHeader.useDefaultRule = existing == null;
        Database.SaveResult result = existing == null
            ? Database.insert(l, options, AccessLevel.SYSTEM_MODE)
            : Database.update(l, options, AccessLevel.SYSTEM_MODE);
        if (!result.isSuccess()) {
            throw new LeadException(result.getErrors()[0].getMessage());
        }
        return result.getId();
    }

    private static Lead newLead(String name, String email, String company) {
        String full = clean(name, 120);
        Integer space = full.lastIndexOf(' ');
        return new Lead(
            FirstName = space > 0 ? full.substring(0, space).left(40) : null,
            LastName = (space > 0 ? full.substring(space + 1) : full).left(80),
            Email = clean(email, 80),
            Company = String.isBlank(company) ? 'Not provided' : clean(company, 255),
            LeadSource = 'Web',
            Concierge_Inquiry__c = true
        );
    }
}

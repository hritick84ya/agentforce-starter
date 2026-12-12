# Agentforce Starter: Website Concierge Agent

A small, production-minded **Agentforce** agent you can deploy to a Developer Edition org in about
15 minutes. It answers visitor questions from approved FAQs, takes messages as Leads, and books
calls through a pluggable calendar: a **mock calendar with no setup**, or **Google Calendar**.

Built with **Agent Script**, invocable **Apex** actions, a record-triggered **Flow**, custom
metadata settings, and **Apex and agent tests**.

> Extracted from a live agent on a public website and made generic. The "Lessons from
> production" section lists the problems that only show up with real visitors.

## What it does

| Visitor says | Agent does | Built with |
|---|---|---|
| "What services do you offer?" | Answers only from active FAQ records | `ConciergeFaqAction` + `Concierge_FAQ__c` |
| "Can you give me a discount?" | Says the FAQs do not cover it, offers to pass it on | Agent instructions |
| "Please pass on a message" | Confirms details, saves a Lead, emails the team | `ConciergeLeadAction` + Flow |
| "Can we book a call?" | Shows numbered free times, confirms, books | `ConciergeMeetingSlotsAction`, `ConciergeBookMeetingAction` |

See [docs/architecture.md](docs/architecture.md) for the diagram and design decisions, and
[docs/agent-script-guide.md](docs/agent-script-guide.md) for a walk-through of the `.agent` file.

## Quick start

**You need:** a Salesforce org with Agentforce (a free
[Agentforce Developer Edition](https://www.salesforce.com/form/developer-signup/?d=pb) works) and
the [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli).

1. **Clone and log in**

   ```bash
   git clone https://github.com/<you>/agentforce-starter.git && cd agentforce-starter
   sf org login web --alias concierge
   ```

2. **Create an agent user.** Setup → Users → New User, with user license **Einstein Agent** and
   profile **Einstein Agent User**. Note the username.

3. **Deploy, assign access, load sample FAQs and run the tests**

   ```bash
   scripts/setup.sh concierge <agent-user-username>
   ```

4. **Try it**

   ```bash
   sf agent preview --target-org concierge --authoring-bundle Concierge_Agent
   ```

   Ask "What does Acme Studio do?", "How much does a project cost?" or "Can we book a call?".

5. **Publish and activate** when you are happy with it:

   ```bash
   sf agent publish authoring-bundle --api-name Concierge_Agent --target-org concierge
   sf agent activate --api-name Concierge_Agent --target-org concierge
   ```

   To put it on a website, add the agent to an Enhanced Chat (Messaging for In-App and Web)
   deployment. See Salesforce Help: *Deploy an Agent to Enhanced Chat*.

## Make it yours

| Change | Where |
|---|---|
| Business name, meeting days and hours, time zone, meeting length, notice, daily limit, notification email | Setup → Custom Metadata Types → **Concierge Settings** → **Default** |
| What the agent knows | **Concierge FAQs** tab (needs the `Concierge_Admin` permission set) |
| Tone and rules | `system.instructions` in `Concierge_Agent.agent` |
| Notification email wording | Flow **Concierge Lead Notification** |
| Real calendar | [docs/google-setup.md](docs/google-setup.md) |
| Another calendar (Outlook, Calendly...) | Implement `ConciergeCalendar.Provider` and return it from `ConciergeCalendar.providerFor` |

## Project structure

```
force-app/main/default/
├── aiAuthoringBundles/Concierge_Agent/   Agent Script: instructions, 4 actions, guard variables
├── classes/
│   ├── ConciergeFaqAction                facts from active FAQs
│   ├── ConciergeLeadAction               message -> Lead
│   ├── ConciergeMeetingSlotsAction       numbered free times
│   ├── ConciergeBookMeetingAction        re-checks and books the chosen time
│   ├── ConciergeCalendar                 slot rules + Provider interface
│   ├── MockCalendarProvider              default, busy = booked Leads
│   ├── GoogleCalendarProvider            Google Calendar API
│   ├── ConciergeLeads, ConciergeSettings shared helpers
│   └── *Tests                            Apex tests, callouts mocked
├── flows/Concierge_Lead_Notification     emails the team, async
├── objects/                              Concierge_FAQ__c, Concierge_Settings__mdt, Lead fields
├── customMetadata/                       Default settings record
└── permissionsets/                       Concierge_Agent_Access, Concierge_Admin
optional/google-calendar/                 External + Named Credential (deploy only for Google)
tests/agent/                              Agentforce test spec
data/sample-faqs.json                     sample FAQs for "Acme Studio"
```

## Testing

**Apex** (run by `setup.sh`, or on their own):

```bash
sf apex run test --target-org concierge --tests ConciergeCalendarTests \
  --tests GoogleCalendarProviderTests --tests ConciergeActionsTests --result-format human --wait 10
```

They cover slot rules across time zones, busy-time filtering, double-booking prevention, input
validation, abuse limits, Google API parsing and error handling.

**Agent tests** check that the right action runs for each kind of question and that guardrails
hold (no invented discounts, no prompt reveal, confirm before saving):

```bash
sf agent test create --spec tests/agent/concierge-agent-tests.yaml --api-name Concierge_Agent_Tests --target-org concierge
sf agent test run --api-name Concierge_Agent_Tests --wait 10 --target-org concierge
```

**CI**: `.github/workflows/ci.yml` checks the metadata on every push. Add an `SFDX_AUTH_URL`
repository secret for a test org to also validate the deploy and run the Apex tests.

## Lessons from production

These came from running the original agent with real visitors:

1. **Let the runtime enforce, not the prompt.** "Only book once" in the instructions was not
   enough. `available when @variables.meeting_booked == False` makes a second booking impossible.
2. **Never let the model repeat ids back.** Times are offered as "Option 1, Option 2" and booked by
   number; the real slot ids stay in a variable the model cannot see (`filter_from_agent`).
3. **Use "Option 1:", not "1."** Chat markdown renumbers and restyles numbered lists, and visitors
   then pick the wrong time.
4. **Check again just before booking.** A visitor can take minutes to choose. The booking action
   re-checks the rules and busy times first.
5. **Google trims busy periods to the range you ask about.** An availability event left as *Busy*
   looked like a real meeting when only a 30-minute slot was checked, so every booking failed.
   Busy times are now read across whole availability events (regression test included).
6. **The built-in Google Auth Provider gives no refresh token.** Connections died after one hour.
   Use Open ID Connect with `access_type=offline&prompt=consent`, and publish the Google app, or
   tokens die after 7 days. Details in [docs/google-setup.md](docs/google-setup.md).
7. **Compare Datetimes by instant.** A time parsed from `+05:30` and the same time parsed from `Z`
   can fail a `Set<Datetime>.contains` check; compare `getTime()`.
8. **Agent users need very little access.** Writes go through one helper in system mode with
   validation and limits, so the agent user needs no Lead permissions at all.

## License

MIT. See [LICENSE](LICENSE).

<div align="center">

<img src="docs/assets/hero.svg" alt="agentforce-starter: a website concierge agent for Salesforce Agentforce" width="100%"/>

[![CI](https://github.com/hritick84ya/agentforce-starter/actions/workflows/ci.yml/badge.svg)](https://github.com/hritick84ya/agentforce-starter/actions/workflows/ci.yml)
![Salesforce API](https://img.shields.io/badge/Salesforce%20API-66.0-00A1E0?logo=salesforce&logoColor=white)
![Agent Script](https://img.shields.io/badge/Agent%20Script-Agentforce-032D60?logo=salesforce&logoColor=white)
![Apex tests](https://img.shields.io/badge/Apex%20tests-24%20passing-2E844A)
![Coverage](https://img.shields.io/badge/coverage-80--98%25-2E844A)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

**Answer questions from approved FAQs · capture Leads · book meetings · without the agent making things up.**

[Quick start](#-quick-start) · [See it in action](#-see-it-in-action) · [Architecture](#-architecture) · [Lessons from production](#-lessons-from-production) · [Google setup](docs/google-setup.md)

</div>

---

## ✨ Why this starter

Most Agentforce samples stop at "hello world". This one is extracted from an agent that talks to real visitors on a public website, then made generic, so it includes the parts that only show up in production:

- 🔒 **Guardrails enforced by the runtime, not just the prompt.** The agent *cannot* book twice or book a time it never offered.
- 🧾 **One source of truth.** Answers come only from FAQ records your team approves. Edit a record and the agent knows, with no deploy.
- 📅 **Pluggable calendar.** Works out of the box with a mock calendar; switch to Google Calendar with one setting. Add Outlook by implementing one interface.
- 🧪 **Tested like real software.** 24 Apex tests (callouts mocked, time zones, double booking, abuse limits) plus an Agentforce test suite for routing and guardrails.
- 🛡️ **Least privilege.** The agent user needs no Lead access at all; writes go through one validated, rate-limited helper.

## 🎬 See it in action

A real preview session against a Developer Edition org (mock calendar):

<div align="center">
<img src="docs/assets/demo-chat.svg" alt="Preview conversation: the agent answers from FAQs, refuses to invent a discount, offers numbered times, confirms, books and blocks a second booking" width="760"/>
</div>

## 🧩 What it does

| Visitor says | Agent does | Under the hood |
|---|---|---|
| *"What services do you offer?"* | Answers only from active FAQs | `ConciergeFaqAction` → `Concierge_FAQ__c` |
| *"Can I get a discount?"* | Says the FAQs don't cover it, offers to pass it on | Agent Script instructions |
| *"Please pass on a message"* | Repeats details, waits for "yes", saves a Lead, emails the team | `ConciergeLeadAction` → Lead → Flow |
| *"Can we book a call?"* | Shows numbered free times in both time zones, confirms, books | `ConciergeMeetingSlotsAction` → `ConciergeBookMeetingAction` |

## 🏗️ Architecture

```mermaid
flowchart LR
    V([Visitor]) -->|chat| A[Concierge_Agent<br/>Agent Script]
    A -->|get_business_facts| F[ConciergeFaqAction]
    A -->|leave_message| L[ConciergeLeadAction]
    A -->|get_meeting_times| S[ConciergeMeetingSlotsAction]
    A -->|book_meeting| B[ConciergeBookMeetingAction]
    F --> FAQ[(Concierge FAQ)]
    L --> LEAD[(Lead)]
    B --> LEAD
    S --> CAL{{ConciergeCalendar<br/>Provider}}
    B --> CAL
    CAL -->|default| M[Mock<br/>busy = booked Leads]
    CAL -->|optional| G[Google Calendar<br/>Named Credential]
    LEAD -->|async| FL[Flow: email the team]
```

More detail, including why each piece is Apex, Flow or metadata: [docs/architecture.md](docs/architecture.md) · How the `.agent` file works: [docs/agent-script-guide.md](docs/agent-script-guide.md)

## 🚀 Quick start

> **You need:** an org with Agentforce (a free [Agentforce Developer Edition](https://www.salesforce.com/form/developer-signup/?d=pb) works) and the [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli).

```bash
# 1. Clone and log in
git clone https://github.com/hritick84ya/agentforce-starter.git && cd agentforce-starter
sf org login web --alias concierge

# 2. Create an agent user in Setup → Users (licence: Einstein Agent, profile: Einstein Agent User)

# 3. Deploy, run tests, assign access, load sample FAQs
scripts/setup.sh concierge <agent-user-username>

# 4. Chat with it
sf agent preview --target-org concierge --authoring-bundle Concierge_Agent
```

Try: *"What does Acme Studio do?"*, *"How much does a project cost?"*, *"Can we book a call?"*

<details>
<summary><b>Publish, activate and put it on a website</b></summary>

```bash
sf agent publish authoring-bundle --api-name Concierge_Agent --target-org concierge
sf agent activate --api-name Concierge_Agent --target-org concierge
```

Then add the agent to an Enhanced Chat (Messaging for In-App and Web) deployment and embed the snippet in your site. See Salesforce Help: *Deploy an Agent to Enhanced Chat*.
</details>

## 🎛️ Make it yours

| I want to change… | Where |
|---|---|
| Business name, meeting days and hours, time zone, length, notice, daily limit, notification email | Setup → Custom Metadata Types → **Concierge Settings → Default** |
| What the agent knows | **Concierge FAQs** tab (permission set `Concierge_Admin`) |
| Tone and rules | `system.instructions` in [`Concierge_Agent.agent`](force-app/main/default/aiAuthoringBundles/Concierge_Agent/Concierge_Agent.agent) |
| Notification email | Flow **Concierge Lead Notification** |
| Use a real calendar | [docs/google-setup.md](docs/google-setup.md) |
| Use another calendar | Implement `ConciergeCalendar.Provider`, return it from `ConciergeCalendar.providerFor` |

## 🧪 Testing

```bash
# Apex: slot rules, time zones, busy filtering, double booking, validation, limits, Google API parsing
sf apex run test --target-org concierge --tests ConciergeCalendarTests \
  --tests GoogleCalendarProviderTests --tests ConciergeActionsTests --result-format human --wait 10

# Agent: right action per question, guardrails hold, confirms before acting
sf agent test create --spec tests/agent/concierge-agent-tests.yaml --api-name Concierge_Agent_Tests --target-org concierge
sf agent test run --api-name Concierge_Agent_Tests --wait 10 --target-org concierge
```

CI checks the metadata on every push. Add an `SFDX_AUTH_URL` repository secret to also validate the deploy and run the Apex tests against a test org.

## 💡 Lessons from production

<table>
<tr><td width="50%" valign="top">

**1. Let the runtime enforce, not the prompt.**<br/>
"Only book once" in instructions wasn't enough. `available when @variables.meeting_booked == False` makes a second booking impossible.

**2. Never let the model repeat ids back.**<br/>
Times are offered as options and booked by number; slot ids stay in a variable the model can't see (`filter_from_agent`).

**3. Write "Option 1:", not "1."**<br/>
Chat markdown renumbers lists, and visitors then pick the wrong time.

**4. Check again just before booking.**<br/>
Visitors take minutes to choose. The booking action re-checks rules and busy times first.

</td><td width="50%" valign="top">

**5. Google trims busy periods to your query.**<br/>
An availability event left as *Busy* looked like a real meeting when only one slot was checked, so every booking failed. Busy times are now read across whole availability events (regression test included).

**6. The built-in Google Auth Provider has no refresh token.**<br/>
Connections died after an hour. Use Open ID Connect with `access_type=offline&prompt=consent`, and publish the Google app, or tokens die after 7 days.

**7. Compare Datetimes by instant.**<br/>
`+05:30` and `Z` versions of the same time can fail `Set<Datetime>.contains`; compare `getTime()`.

**8. Agent users need very little access.**<br/>
One system-mode helper with validation and limits means no Lead permissions for the agent user.

</td></tr>
</table>

<details>
<summary><b>📁 Project structure</b></summary>

```
force-app/main/default/
├── aiAuthoringBundles/Concierge_Agent/   Agent Script: instructions, 4 actions, guard variables
├── classes/
│   ├── ConciergeFaqAction                facts from active FAQs
│   ├── ConciergeLeadAction               message → Lead
│   ├── ConciergeMeetingSlotsAction       numbered free times
│   ├── ConciergeBookMeetingAction        re-checks and books the chosen time
│   ├── ConciergeCalendar                 slot rules + Provider interface
│   ├── MockCalendarProvider              default, busy = booked Leads
│   ├── GoogleCalendarProvider            Google Calendar API
│   ├── ConciergeLeads, ConciergeSettings shared helpers
│   └── *Tests                            24 Apex tests, callouts mocked
├── flows/Concierge_Lead_Notification     emails the team, async
├── objects/                              Concierge_FAQ__c, Concierge_Settings__mdt, Lead fields
├── customMetadata/                       Default settings record
└── permissionsets/                       Concierge_Agent_Access, Concierge_Admin
optional/google-calendar/                 External + Named Credential (Google only)
tests/agent/                              Agentforce test spec
data/sample-faqs.json                     sample FAQs for "Acme Studio"
```
</details>

## 🗺️ Roadmap

- [x] FAQ answers, Lead capture, meeting booking with mock and Google calendars
- [x] Apex tests and agent test spec
- [ ] Data Cloud grounding for FAQs and knowledge articles
- [ ] Outlook / Microsoft 365 calendar provider
- [ ] Step-by-step Enhanced Chat website deployment guide

Ideas and pull requests are welcome.

---

<div align="center">

Built by **Hritick Chourasia**, Salesforce Developer and Agentforce Specialist<br/>
[LinkedIn](https://www.linkedin.com/in/hritick-chourasia/) · [Portfolio (built on Salesforce)](https://orgfarm-47b7ece54f-dev-ed.develop.my.site.com) · [GitHub](https://github.com/hritick84ya)

<sub>MIT licensed. Not affiliated with Salesforce.</sub>

</div>

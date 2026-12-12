# Architecture

```mermaid
flowchart LR
    V[Website visitor] -->|chat| C[Enhanced Chat / Agent preview]
    C --> A[Concierge_Agent<br/>Agent Script]
    A -->|get_business_facts| F[ConciergeFaqAction]
    A -->|leave_message| L[ConciergeLeadAction]
    A -->|get_meeting_times| S[ConciergeMeetingSlotsAction]
    A -->|book_meeting| B[ConciergeBookMeetingAction]
    F --> FAQ[(Concierge_FAQ__c)]
    L --> CL[ConciergeLeads]
    B --> CL
    CL --> LEAD[(Lead)]
    S --> CAL[ConciergeCalendar<br/>rules + slots]
    B --> CAL
    CAL --> P{Provider}
    P -->|default| M[MockCalendarProvider<br/>busy = booked Leads]
    P -->|Calendar Provider = Google| G[GoogleCalendarProvider]
    G -->|Named Credential| GC[(Google Calendar API)]
    M --> LEAD
    LEAD -->|record-triggered, async| FL[Concierge_Lead_Notification flow]
    FL --> E[Email to team]
    SET[(Concierge_Settings__mdt)] -.-> CAL
    SET -.-> FL
```

## Why each piece is built the way it is

| Piece | Built with | Why |
|---|---|---|
| Agent behaviour | Agent Script | Deterministic gates (`available when`) stop double bookings and duplicate messages; the model only decides *what the visitor wants*. |
| Business facts | Custom object + Apex action | Editing an FAQ record changes what the agent knows, with no deploy. One action call returns everything, so the model answers from a single, approved source. |
| Messages | Apex action, Lead | Validation, abuse limits and duplicate-rule handling are easier to test in Apex than in a Flow. Leads plug into the sales tools every org already has. |
| Meeting slots | Apex + provider interface | Time-zone and calendar logic needs unit tests. The interface keeps Google optional and lets you add Outlook or another calendar without touching the actions. |
| Booking by option number | Agent variable | The slot ids never pass through the model, so it cannot invent or mistype a time. |
| Notification email | Record-triggered Flow | Admins can change the wording or recipients without code. Runs async after commit, so an email problem never breaks the chat. |
| Settings | Custom metadata | Deployable with the code, readable from Apex and Flow, no data load needed. |

## Security model

- Actions run as the agent user. `Concierge_Agent_Access` grants only the Apex classes and read access to FAQs.
- Lead writes run in system mode inside `ConciergeLeads`, so the agent user needs no Lead access. Inputs are trimmed and length-limited; one Lead per email per 24 hours and a configurable daily cap limit abuse.
- FAQs are read in user mode, so field-level security applies.
- The Google provider reads only free/busy and the start and end of availability events. Event titles and details are never requested.

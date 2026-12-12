# Switch the calendar to Google Calendar

The starter books into a mock calendar by default. These steps connect a real Google Calendar.
Allow about 20 minutes.

## 1. Google Cloud Console

1. Create a project (or use one) and enable the **Google Calendar API**.
2. **OAuth consent screen / Audience**: user type *External*, add your Google account as a test
   user, then **Publish app** so the status is **In production**.
   > In *Testing* status Google revokes refresh tokens after 7 days, and the calendar stops
   > working every week.
3. **Credentials → Create credentials → OAuth client ID**, type *Web application*. Keep the
   client ID and secret; you add the redirect URI in step 3.

## 2. Salesforce Auth Provider

Setup → **Auth. Providers → New**:

| Field | Value |
|---|---|
| Provider Type | **Open ID Connect** (not *Google*) |
| Name / URL Suffix | `Concierge_Google` |
| Consumer Key / Secret | From step 1.3 |
| Authorize Endpoint URL | `https://accounts.google.com/o/oauth2/v2/auth?access_type=offline&prompt=consent` |
| Token Endpoint URL | `https://oauth2.googleapis.com/token` |
| User Info Endpoint URL | `https://openidconnect.googleapis.com/v1/userinfo` |
| Default Scopes | `openid email https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy` |
| Send access token in header | ✅ |

> **Why Open ID Connect?** The built-in *Google* provider type does not ask for offline access,
> so Google returns no refresh token. Every connection then dies after one hour with
> `401 Unauthorized`. `access_type=offline&prompt=consent` makes Google return a refresh token,
> and Salesforce renews the access token by itself.

Save, copy the **Callback URL**, and add it to the OAuth client's **Authorized redirect URIs**
in Google Cloud Console.

Never commit the Auth Provider metadata: it contains the client secret. `.gitignore` excludes
`authproviders/`.

## 3. Deploy the credentials

```bash
sf project deploy start --target-org <alias> --source-dir optional/google-calendar
```

## 4. Authenticate and grant access

1. Setup → **Named Credentials → External Credentials → Concierge Google → Principals →
   Calendar_Owner → Authenticate**. Sign in with the calendar's Google account and allow access.
2. Edit the **Concierge_Agent_Access** permission set → **External Credential Principal Access**
   → add `Concierge_Google - Calendar_Owner`. Without this the agent user gets an error on every
   callout.

## 5. Turn it on

Setup → **Custom Metadata Types → Concierge Settings → Manage Records → Default → Edit**:
set **Calendar Provider** to `Google`. Optionally set **Availability Event Title** (see below).

Test from the agent preview: ask to book a call.

## Availability events (optional)

Instead of fixed days and hours, set **Availability Event Title**, for example
`Office hours`, and create events with exactly that title in Google Calendar. The agent offers
times only inside those events, minus anything else on the calendar.

Set those events to **Show as: Free**. If one is left as *Busy*, the starter still works: it
ignores a busy period that is exactly an availability event. Busy times are always read across
whole availability events, because Google trims busy periods to the range you ask about, and a
trimmed period would no longer match its event (`ConciergeCalendarTests.availabilityEventLeftAsBusyIsStillBookable`).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Works for an hour after authenticating, then "calendar cannot be reached" | No refresh token | Auth Provider must be Open ID Connect with `access_type=offline&prompt=consent`; authenticate again |
| Stops working after about 7 days | Consent screen in *Testing* | Publish the app (step 1.2) and authenticate again |
| Works in preview as admin, fails for visitors | Agent user lacks principal access | Step 4.2 |
| 403 on calendar calls | Scope missing | Check Default Scopes, authenticate again and tick every box on Google's consent screen |

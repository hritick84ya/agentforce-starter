#!/usr/bin/env bash
# Deploys the starter to an org, gives you admin access, loads sample FAQs and runs the Apex tests.
# Usage: scripts/setup.sh <org-alias> <agent-user-username>
set -euo pipefail

ORG="${1:?Usage: scripts/setup.sh <org-alias> <agent-user-username>}"
AGENT_USER="${2:?Pass the username of your Agentforce agent user (see README, step 2)}"
AGENT_FILE="force-app/main/default/aiAuthoringBundles/Concierge_Agent/Concierge_Agent.agent"

echo "==> Setting the agent user to $AGENT_USER"
sed -i.bak "s|default_agent_user: \".*\"|default_agent_user: \"$AGENT_USER\"|" "$AGENT_FILE" && rm -f "$AGENT_FILE.bak"

echo "==> Deploying and running the Concierge tests"
sf project deploy start --target-org "$ORG" --source-dir force-app --test-level RunSpecifiedTests \
  --tests ConciergeCalendarTests --tests GoogleCalendarProviderTests --tests ConciergeActionsTests --wait 30

echo "==> Assigning permission sets"
sf org assign permset --target-org "$ORG" --name Concierge_Admin
sf org assign permset --target-org "$ORG" --name Concierge_Agent_Access --on-behalf-of "$AGENT_USER"

echo "==> Loading sample FAQs"
sf data import tree --target-org "$ORG" --files data/sample-faqs.json

echo
echo "Done. Next: open the agent in Agentforce Builder and preview it, or run:"
echo "  sf agent preview --target-org $ORG --authoring-bundle Concierge_Agent"

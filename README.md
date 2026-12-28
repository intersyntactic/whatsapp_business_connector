# WhatsApp Business connector

Meta's WhatsApp Business Platform (the Cloud API) for intersyntactic. A
message to a business number, one-to-one or in a group, is recorded in the
logbook with what it means, so it can start or join a conversation with an
agent.

A connector knows one outside platform and is named for it alone. The
WhatsApp Business Platform is its own platform: Meta's official API for a
business number, with its own webhooks, tokens and terms. A personal
WhatsApp account reached as a linked device is a different platform and is
not here; that route lives in intersyntactic/whatsapp_connector.

This one has a relay, which takes Meta's webhooks in, and a posting half,
which draws the agent's posts for the flight director to send. It sends
nothing itself.

## How a message travels

```
Meta ──▶ whatsapp-business-relay ──▶ logbook ──▶ docking station ──▶ trajectory
         (is_whatsapp_business_relay:  (keeps each   (reads what the
          checks and translates)        POST whole)   translator said)
```

## The packages

This repo is a pub workspace: the root `pubspec.yaml` lists the members, and
they resolve together into one `pubspec.lock`.

| Package | Folder | Holds |
|---|---|---|
| `is_whatsapp_business_posting` | `packages/posting` | `whatsAppCloudShape`, WhatsApp's post shape as data for sign-off, and `drawWhatsAppPost`, also run as the `whatsapp-business-post-drawing` program: an approved post drawn into the body of each Cloud API request, or a refusal to draw it. Its `answer-requests` answers the flight director's drawing requests from the logbook. [Its README](packages/posting/README.md). |
| `is_whatsapp_business_relay` | `packages/relay` | The `whatsapp-business-relay` program, the public entry point for Meta's webhooks: each POST's signature and business number checked, its bytes parsed, and `WhatsAppEventTranslator` saying what each message in it is. [Its README](packages/relay/README.md) says how to run it. |
| `is_whatsapp_business_vocabulary` | `packages/vocabulary` | What the relay and the posting half agree on: the ids a post is addressed by, and `whatsAppPostEndpoint`, the values a conversation's posts pin. [Its README](packages/vocabulary/README.md). |

## Terms

This repo is not affiliated with, authorized or endorsed by WhatsApp or
Meta. The Cloud API is governed by Meta's business terms.

## Checking it

```
dart pub get
dart analyze --fatal-infos
(cd packages/relay && dart test && dart run tool/mutate.dart)
(cd packages/posting && dart test && dart run tool/mutate.dart)
(cd packages/vocabulary && dart test)
```

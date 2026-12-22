# WhatsApp Business connector

Meta's WhatsApp Business Platform (the Cloud API) for intersyntactic. A
message to a business number, one-to-one or in a group, is recorded in the
logbook with what it means, so it can start or join a conversation with an
agent.

A connector knows one outside platform and is named for it alone. The
WhatsApp Business Platform is its own platform: Meta's official API for a
business number, with its own webhooks, tokens and terms. A personal
WhatsApp account reached as a linked device is a different platform and is
not here; that route lives with enspyrco/whatsapp_client.

This one has a relay so far. Its posting half, which will draw the agent's
posts for the flight director, is still to be built.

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
| `is_whatsapp_business_relay` | `packages/relay` | The `whatsapp-business-relay` program, the public entry point for Meta's webhooks: each POST's signature and business number checked, its bytes parsed, and `WhatsAppEventTranslator` saying what each message in it is. [Its README](packages/relay/README.md) says how to run it. |

This repo is not affiliated with, authorized or endorsed by WhatsApp or
Meta. The Cloud API is governed by Meta's business terms.

## Checking it

```
dart pub get
dart analyze --fatal-infos
(cd packages/relay && dart test && dart run tool/mutate.dart)
```

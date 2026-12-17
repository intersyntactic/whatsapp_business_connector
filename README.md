# WhatsApp's connector

WhatsApp for intersyntactic. A message to the business number on Meta's
Cloud API, one-to-one or in a group, is recorded in the logbook with what it
means, so it can start or join a conversation with an agent.

A connector knows one outside platform and is named for it alone. This one
has a relay so far. Its posting half, which will draw the agent's posts for
the flight director, and its linked-device route are still to be built; both
were taken out in the move onto is_relay and can be read at the tag
`is_whatsapp_connector-v0.8.0`.

## How a message travels

```
Meta ──▶ whatsapp-relay ──▶ logbook ──▶ docking station ──▶ trajectory
         (is_whatsapp_relay: (keeps each   (reads what the
          checks and          POST whole)   translator said)
          translates)
```

## The packages

This repo is a pub workspace: the root `pubspec.yaml` lists the members, and
they resolve together into one `pubspec.lock`.

| Package | Folder | Holds |
|---|---|---|
| `is_whatsapp_relay` | `packages/relay` | The `whatsapp-relay` program, the public entry point for Meta's webhooks: each POST's signature and business number checked, its bytes parsed, and `WhatsAppEventTranslator` saying what each message in it is. [Its README](packages/relay/README.md) says how to run it. |

## The linked-device route can get a WhatsApp account banned

This repo is not affiliated with, authorized or endorsed by WhatsApp or
Meta. The linked-device route, when it is built, runs an unofficial WhatsApp
client. WhatsApp's Terms of Service say that if you use the service by
automated or other means in the ways they list, WhatsApp "may take action
with respect to your account, including disabling or suspending your
account". Use only a number you can afford to lose. The Cloud API is Meta's
official Business API, governed by Meta's business terms instead.

## Checking it

```
dart pub get
dart analyze --fatal-infos
(cd packages/relay && dart test && dart run tool/mutate.dart)
```

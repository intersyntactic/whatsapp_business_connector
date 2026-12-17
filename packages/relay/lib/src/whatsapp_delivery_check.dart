/// Meta's check of a Cloud API webhook POST, for an is_relay [RelayServer]:
/// `X-Hub-Signature-256` over the body as sent, then the business number.
/// And the sign-up handshake, Meta's `GET`, which the relay program answers
/// before a request reaches the [RelayServer], since it takes only `POST`.
///
/// There is no replay cache. Every authentic POST is recorded whole, and the
/// docking station decides each message once by its event key, Meta's own
/// message id.
library;

import 'dart:async';
import 'dart:io'
    show ContentType, HttpRequest, HttpServer, HttpStatus, IOException, stderr;
import 'dart:typed_data';

import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;

import 'meta_secrets.dart';
import 'whatsapp_delivery.dart';
import 'whatsapp_event_translator.dart';
import 'whatsapp_ids.dart';

/// The source Cloud API deliveries are recorded as: kind `whatsapp-event`.
final whatsAppEventSource = RelayedEventSource.parse('whatsapp')!;

/// The path the number's `override_callback_uri` names.
final whatsAppRelayPath = RelayPath.parse('/whatsapp/webhook')!;

/// A whole request's time, well inside the time Meta waits for an answer.
const whatsAppRelayBudget = Duration(seconds: 5);

/// Meta's webhook bodies can reach 3 MB; this leaves room above that.
const whatsAppMaxBodyBytes = 4 * 1024 * 1024;

/// The WhatsApp relay: [check] on [whatsAppRelayPath],
/// [WhatsAppEventTranslator] translating each POST it records, within
/// [whatsAppRelayBudget], taking bodies up to [whatsAppMaxBodyBytes], and
/// writes bounded at 600 a minute with a burst of 100. The bin and the tests
/// both build it here, so neither can leave a setting out.
RelayServer<MetaSignature> whatsAppRelayServer({
  required WhatsAppDeliveryCheck check,
  required LogbookSocket logbook,
  DateTime Function() now = DateTime.now,
  void Function(String line) log = writeLineToStderr,
}) => RelayServer(
  check: check,
  translator: const WhatsAppEventTranslator(),
  logbook: logbook,
  path: whatsAppRelayPath,
  budget: whatsAppRelayBudget,
  rate: WriteRateBound(perMinute: 600, burst: 100),
  maxBodyBytes: whatsAppMaxBodyBytes,
  now: now,
  log: log,
);

/// [line] on stderr, as is_relay logs by default.
void writeLineToStderr(String line) => stderr.writeln(line);

/// The `X-Hub-Signature-256` header a POST came with, held until its body is
/// read and checked against it.
final class MetaSignature {
  const MetaSignature._(this._header);

  final String _header;
}

final class WhatsAppDeliveryCheck implements ChecksDeliveries<MetaSignature> {
  WhatsAppDeliveryCheck({
    required this.secret,
    required this.phoneNumberId,
    this.log = writeLineToStderr,
  });

  final MetaAppSecret secret;

  /// The one business number this relay takes. Meta's app serves the
  /// account's other numbers too, and a signature proves only the app.
  final PhoneNumberId phoneNumberId;

  /// Where a POST for another number is reported: only a callback set
  /// wrongly sends one here.
  final void Function(String line) log;

  @override
  RelayedEventSource get source => whatsAppEventSource;

  @override
  HeaderCheck<MetaSignature> checkHeaders(
    DeliveryHeaders headers,
    DateTime now,
  ) {
    final presented = headers['x-hub-signature-256'];
    if (presented == null || !presented.startsWith('sha256=')) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'no sha256= x-hub-signature-256',
      );
    }
    return HeadersVouch(MetaSignature._(presented));
  }

  @override
  BodyVerdict checkBody(MetaSignature vouched, Uint8List body) {
    if (!secret.signed(body, vouched._header)) {
      return const Refuse(RefusalStatus.unauthorized, 'signature mismatch');
    }
    final delivery = WhatsAppDelivery.parse(body);
    if (delivery == null) {
      return const Refuse(
        RefusalStatus.badRequest,
        'signed, but not a webhook body',
      );
    }
    final others = delivery.phoneNumberIds.difference({phoneNumberId});
    if (others.isNotEmpty) {
      log(
        'alarm: whatsapp relay: a POST for phone number ${others.join(',')}, '
        'not $phoneNumberId: check the number\'s override_callback_uri',
      );
      return const Refuse(RefusalStatus.forbidden, 'not this relay\'s number');
    }
    return const Record();
  }
}

/// What to answer Meta's `GET ?hub.mode=subscribe&hub.verify_token=…
/// &hub.challenge=…`.
sealed class HandshakeAnswer {
  const HandshakeAnswer();
}

/// The token matched: answer 200 with [challenge] as plain text.
final class HandshakeAccepted extends HandshakeAnswer {
  const HandshakeAccepted(this.challenge);
  final String challenge;
}

/// Answer 403, with nothing that says why.
final class HandshakeRefused extends HandshakeAnswer {
  const HandshakeRefused();
}

/// The handshake, from the request's decoded [query]. A challenge echoes
/// only when [token] matches, since an endpoint that echoes any challenge
/// can be signed up to someone else's app. The challenge must be a short
/// plain word: Meta's is a number, and nothing else is echoed back.
HandshakeAnswer answerHandshake({
  required Map<String, String> query,
  required WebhookVerifyToken token,
}) {
  // wire-ok: Meta's handshake mode, checked once at the wire.
  final subscribing = query['hub.mode'] == 'subscribe';
  final challenge = query['hub.challenge'] ?? '';
  final tokenMatches = token.matches(query['hub.verify_token']);
  if (subscribing && tokenMatches && _challenge.hasMatch(challenge)) {
    return HandshakeAccepted(challenge);
  }
  return const HandshakeRefused();
}

final _challenge = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

/// Serves [server]: Meta's handshake answered here under [token], every
/// other request handed to [relay].
Future<void> serveWhatsAppRelay(
  HttpServer server,
  RelayServer<MetaSignature> relay,
  WebhookVerifyToken token,
) async {
  await for (final req in server) {
    unawaited(
      isHandshake(req.method, req.uri.path)
          ? answerHandshakeRequest(req, token)
          : relay.handle(req),
    );
  }
}

/// Whether a request with [method] on [path] is Meta's handshake, which the
/// relay program answers itself: every other request goes to the
/// [RelayServer].
bool isHandshake(String method, String path) =>
    // wire-ok: the HTTP method and path, checked once at the wire.
    method == 'GET' && path == whatsAppRelayPath.value;

/// Answers the handshake [req] under [token]: 200 with the challenge as
/// plain text, or a bare 403.
Future<void> answerHandshakeRequest(
  HttpRequest req,
  WebhookVerifyToken token,
) async {
  final response = req.response;
  try {
    switch (answerHandshake(query: req.uri.queryParameters, token: token)) {
      case HandshakeAccepted(:final challenge):
        response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.text
          ..write(challenge);
      case HandshakeRefused():
        response.statusCode = HttpStatus.forbidden;
    }
    await response.close();
  } on IOException catch (e) {
    stderr.writeln(
      'whatsapp relay: handshake answer not sent: ${e.runtimeType}',
    );
  }
}

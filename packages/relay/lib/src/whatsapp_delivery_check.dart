/// Meta's check of a Cloud API webhook POST, for an is_relay [RelayServer]:
/// `X-Hub-Signature-256` over the body as sent, then the business number.
/// And the sign-up handshake, Meta's `GET`, which the relay program answers
/// before a request reaches the [RelayServer], since it takes only `POST`.
///
/// There is no replay cache. An authentic POST sent again writes the same
/// entries, and the docking station decides each message once by its
/// address and its event key, Meta's own message id.
library;

import 'dart:async';
import 'dart:io' show HttpRequest, HttpServer, IOException, Socket, stderr;
import 'dart:typed_data';

import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';

import 'meta_secrets.dart';
import 'whatsapp_delivery.dart';
import 'whatsapp_event_translator.dart';

/// The source Cloud API deliveries are recorded as, the platform's own
/// name: kind `whatsapp-business-event`.
final whatsAppEventSource = RelayedEventSource.of(whatsAppPlatform);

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
  required KeepsRawDeliveries rawDeliveries,
  required LogbookSocket logbook,
  DateTime Function() now = DateTime.now,
  void Function(String line) log = writeLineToStderr,
}) => RelayServer(
  check: check,
  translator: const WhatsAppEventTranslator(),
  rawDeliveries: rawDeliveries,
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

  /// Where a POST with a change for another number, or for none, is
  /// reported: only a callback set wrongly sends one here.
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
    final named = delivery.numbersNamed;
    if (named.isEmpty) {
      return const Refuse(RefusalStatus.badRequest, 'signed, but no changes');
    }
    // Recorded only when every change names this number: a change that
    // names another, or none, may be another number's traffic.
    final notOurs = [
      for (final n in named)
        if (n != phoneNumberId) n?.toString() ?? 'none',
    ];
    if (notOurs.isNotEmpty) {
      log(
        'alarm: whatsapp relay: a POST with changes for phone number '
        '${notOurs.toSet().join(',')}, not $phoneNumberId: check the '
        'number\'s override_callback_uri',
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
/// other request handed to [relay]. Handshakes are answered unread, and at
/// most [maxHandshakesInFlight] at once; one past that is dropped. Each
/// handshake's answer, or its drop, is one line to [log].
Future<void> serveWhatsAppRelay(
  HttpServer server,
  RelayServer<MetaSignature> relay,
  WebhookVerifyToken token, {
  int maxHandshakesInFlight = 8,
  void Function(String line) log = writeLineToStderr,
}) async {
  var handshakesInFlight = 0;
  await for (final req in server) {
    if (!isHandshake(req.method, req.uri.path)) {
      unawaited(relay.handle(req));
    } else if (handshakesInFlight >= maxHandshakesInFlight) {
      log(
        'whatsapp relay: handshake dropped, $maxHandshakesInFlight '
        'already in flight',
      );
      unawaited(_drop(req));
    } else {
      handshakesInFlight++;
      unawaited(
        answerHandshakeRequest(
          req,
          token,
          log: log,
        ).whenComplete(() => handshakesInFlight--),
      );
    }
  }
}

Future<void> _drop(HttpRequest req) async {
  try {
    (await req.response.detachSocket(writeHeaders: false)).destroy();
  } on IOException {
    // Already gone.
  }
}

/// Whether a request with [method] on [path] is Meta's handshake, which the
/// relay program answers itself: every other request goes to the
/// [RelayServer].
bool isHandshake(String method, String path) =>
    // wire-ok: the HTTP method and path, checked once at the wire.
    method == 'GET' && path == whatsAppRelayPath.value;

/// Answers the handshake [req] under [token] without reading its body: 200
/// with the challenge as plain text, or a bare 403. A query that doesn't
/// decode is refused. The answer is written straight to the socket, which
/// closes once it is flushed or after [flushWithin], so a sender that
/// never reads can't hold it open. The status alone goes to [log]: never
/// the query, which holds the token and the challenge.
Future<void> answerHandshakeRequest(
  HttpRequest req,
  WebhookVerifyToken token, {
  Duration flushWithin = const Duration(seconds: 2),
  void Function(String line) log = writeLineToStderr,
}) async {
  final HandshakeAnswer answer;
  try {
    answer = answerHandshake(query: req.uri.queryParameters, token: token);
  } on FormatException {
    log('whatsapp relay: handshake 403');
    return _answerRaw(req, '403 Forbidden', '', flushWithin);
  }
  log(switch (answer) {
    HandshakeAccepted() => 'whatsapp relay: handshake 200',
    HandshakeRefused() => 'whatsapp relay: handshake 403',
  });
  return switch (answer) {
    HandshakeAccepted(:final challenge) => _answerRaw(
      req,
      '200 OK',
      challenge,
      flushWithin,
    ),
    HandshakeRefused() => _answerRaw(req, '403 Forbidden', '', flushWithin),
  };
}

/// [status] with [body], plain ASCII text, written to [req]'s socket and the
/// socket closed.
Future<void> _answerRaw(
  HttpRequest req,
  String status,
  String body,
  Duration flushWithin,
) async {
  final Socket socket;
  try {
    socket = await req.response.detachSocket(writeHeaders: false);
  } on IOException {
    return;
  }
  try {
    socket.write(
      'HTTP/1.1 $status\r\n'
      'content-type: text/plain; charset=utf-8\r\n'
      'content-length: ${body.length}\r\n'
      'connection: close\r\n\r\n'
      '$body',
    );
    await socket.flush().timeout(flushWithin);
  } on TimeoutException {
    // The sender isn't reading; it gets no answer.
  } on IOException {
    // The sender went away.
  } finally {
    socket.destroy();
  }
}

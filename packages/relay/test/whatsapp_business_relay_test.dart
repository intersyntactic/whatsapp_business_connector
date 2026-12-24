import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_whatsapp_business_relay/is_whatsapp_business_relay.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

/// A logbook writer on a Unix socket that takes every request: the request
/// `<kind>\n<previous>\n<body>` to the end of the stream, then `ok <hash>`.
final class _Logbook {
  _Logbook._(this._server, this.socket, this._dir);

  static Future<_Logbook> start() async {
    final dir = await Directory.systemTemp.createTemp(
      'whatsapp-business-relay',
    );
    final path = '${dir.path}/w.sock';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final logbook = _Logbook._(server, LogbookSocket.parse(path)!, dir);
    server.listen(logbook._serve);
    return logbook;
  }

  final ServerSocket _server;
  final Directory _dir;
  final LogbookSocket socket;

  /// Each entry written, as its kind and body.
  final entries = <(Kind, Uint8List)>[];

  Future<void> _serve(Socket s) async {
    final b = BytesBuilder();
    await s.forEach(b.add);
    final request = b.takeBytes();
    final first = request.indexOf(0x0a);
    final second = request.indexOf(0x0a, first + 1);
    entries.add((
      Kind.read(utf8.decode(request.sublist(0, first)))!,
      Uint8List.sublistView(request, second + 1),
    ));
    s.write('ok ${ObjectId.of(request).hex}\n');
    await s.close();
  }

  Future<void> stop() async {
    await _server.close();
    await _dir.delete(recursive: true);
  }
}

void main() {
  final token = WebhookVerifyToken.parse('the-verify-token')!;
  late _Logbook logbook;
  late HttpServer server;
  late Uri webhook;
  late List<String> logged;

  setUp(() async {
    logbook = await _Logbook.start();
    logged = [];
    final relay = whatsAppRelayServer(
      check: WhatsAppDeliveryCheck(
        secret: MetaAppSecret.parse(testSecret)!,
        phoneNumberId: PhoneNumberId.parse(ourPhoneId)!,
        log: logged.add,
      ),
      logbook: logbook.socket,
      log: logged.add,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    webhook = Uri.parse('http://127.0.0.1:${server.port}/whatsapp/webhook');
    unawaited(serveWhatsAppRelay(server, relay, token, log: logged.add));
  });

  tearDown(() async {
    await server.close(force: true);
    await logbook.stop();
  });

  Future<(int, String)> send(
    Future<HttpClientRequest> Function(HttpClient) open, {
    List<int>? body,
    String? signature,
  }) async {
    final client = HttpClient();
    try {
      final req = await open(client);
      if (signature != null) req.headers.set('x-hub-signature-256', signature);
      if (body != null) req.add(body);
      final res = await req.close();
      return (res.statusCode, await utf8.decodeStream(res));
    } finally {
      client.close(force: true);
    }
  }

  Future<(int, String)> post(List<int> body, {String? signature}) => send(
    (c) => c.postUrl(webhook),
    body: body,
    signature: signature ?? metaSignature(body),
  );

  test('records a signed POST once, Meta\'s bytes untouched, one translation '
      'per item', () async {
    final body = webhookBody([
      textMessageChange(id: 'wamid.A', text: 'first'),
      statusChange(),
      textMessageChange(id: 'wamid.B', text: 'second'),
    ]);
    final (status, _) = await post(body);
    expect(status, 200);
    final (kind, entry) = logbook.entries.single;
    expect(kind, Kind.read('whatsapp-business-event'));
    final delivery = switch (RelayedDelivery.read(
      ObjectId.of(Uint8List(1)),
      kind,
      entry,
    )) {
      EntryRead(:final value) => value,
      final other => fail('entry did not read: $other'),
    };
    expect(delivery.event.source, whatsAppEventSource);
    expect(delivery.event.bytes, body);
    expect(delivery.translation.translations.items, hasLength(3));
  });

  for (final MapEntry(key: name, value: written)
      in charactersNoJsonObjectMayHold.entries) {
    test('records a signed POST whose text holds $name, its bytes '
        'untouched', () async {
      final body = bodyWithTextHolding(written);
      final (status, _) = await post(body);
      expect(status, 200);
      final (_, entry) = logbook.entries.single;
      final delivery = switch (RelayedDelivery.read(
        ObjectId.of(Uint8List(1)),
        Kind.read('whatsapp-event')!,
        entry,
      )) {
        EntryRead(:final value) => value,
        final other => fail('entry did not read: $other'),
      };
      expect(delivery.event.bytes, body);
    });
  }

  test('refuses an unsigned POST and records nothing', () async {
    final body = webhookBody([textMessageChange()]);
    final (status, _) = await post(body, signature: 'sha256=${'0' * 64}');
    expect(status, 401);
    expect(logbook.entries, isEmpty);
  });

  test('refuses a POST for another number, records nothing, and raises the '
      'alarm', () async {
    final body = webhookBody([textMessageChange(phoneId: otherPhoneId)]);
    final (status, _) = await post(body);
    expect(status, 403);
    expect(logbook.entries, isEmpty);
    expect(logged.where((l) => l.startsWith('alarm: ')), hasLength(1));
  });

  test('answers the handshake with the bare challenge', () async {
    final (status, text) = await send(
      (c) => c.getUrl(
        webhook.replace(
          queryParameters: {
            'hub.mode': 'subscribe',
            'hub.verify_token': 'the-verify-token',
            'hub.challenge': '1158201444',
          },
        ),
      ),
    );
    expect(status, 200);
    expect(text, '1158201444');
    expect(logbook.entries, isEmpty);
    expect(logged, ['whatsapp relay: handshake 200']);
  });

  test('refuses a handshake with the wrong token', () async {
    final (status, text) = await send(
      (c) => c.getUrl(
        webhook.replace(
          queryParameters: {
            'hub.mode': 'subscribe',
            'hub.verify_token': 'not-it',
            'hub.challenge': '1158201444',
          },
        ),
      ),
    );
    expect(status, 403);
    expect(text, isEmpty);
    expect(logged, ['whatsapp relay: handshake 403']);
  });

  test('refuses a handshake whose query doesn\'t decode, and keeps '
      'serving', () async {
    final (status, _) = await send(
      (c) => c.getUrl(Uri.parse('$webhook?hub.mode=%ff')),
    );
    expect(status, 403);
    expect(logged, ['whatsapp relay: handshake 403']);
    final body = webhookBody([textMessageChange()]);
    expect((await post(body)).$1, 200);
  });

  test('answers a handshake without waiting for a body it claims', () async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    try {
      socket.write(
        'GET /whatsapp/webhook?hub.mode=subscribe HTTP/1.1\r\n'
        'host: 127.0.0.1\r\n'
        'content-length: 1000000000\r\n\r\n',
      );
      final answer = await utf8.decoder
          .bind(socket)
          .join()
          .timeout(const Duration(seconds: 5));
      expect(answer, startsWith('HTTP/1.1 403'));
    } finally {
      socket.destroy();
    }
  });
}

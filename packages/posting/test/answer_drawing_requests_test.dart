import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

import '../bin/whatsapp_business_post_drawing.dart' as program;

final trajectory = TrajectoryId.parse('a' * 64)!;
final to = whatsAppPostEndpoint(
  PhoneNumberId.parse('1279664105233186')!,
  ToPerson(WhatsAppPhoneNumber.parse('61400000000')!),
);

/// The request to draw [text], for the proposal [n].
DrawingRequest requestFor(
  String text, {
  int n = 1,
  PostShape? shape,
  ApprovedText? content,
}) => DrawingRequest.of(
  proposal: EntryId.parse('$n'.padLeft(64, '0'))!,
  trajectory: trajectory,
  shape: shape ?? whatsAppCloudShape,
  to: to,
  content: content ?? PostContent(text: PostText.parse(text)!),
)!;

/// An approval card's shape on WhatsApp's platform, which the connector has
/// none of.
PostShape cardShape() {
  Object slot(String source) => {
    'text': {
      'escape': 'none',
      'maxLength': 4096,
      'nonEmpty': true,
      'source': source,
    },
  };
  return PostShape.fromJson(
    JsonValue.parse(
      {
        ...whatsAppCloudShapeJson(),
        'maxRequestsPerPost': 1,
        'templates': {
          'message': {
            'object': {
              'recipient_type': {'pinned': 'recipient_type'},
              'to': {'pinned': 'to'},
              'what': slot('whatItDoes'),
              'change': slot('change'),
              'approve': {'cardSecret': 'approve'},
              'refuse': {'cardSecret': 'refuse'},
            },
          },
        },
      }..remove('footerJoin'),
    ),
  );
}

/// The logbook service itself, run as its own program.
final class _Service {
  _Service._(this._process);
  final Process _process;

  static Future<_Service> start(Directory dir, String senders) async {
    final folder = Directory('${dir.path}/logbook')..createSync();
    File('${dir.path}/senders').writeAsStringSync(senders);
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['run', 'is_logbook_service:service'],
      environment: {
        'LOGBOOK_DIR': folder.path,
        'LOGBOOK_SOCKET': '${dir.path}/w.sock',
        'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
        'LOGBOOK_SENDERS': '${dir.path}/senders',
      },
    );
    final said = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(said.write);
    final listening = Completer<void>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line.startsWith('code ') && !listening.isCompleted) {
              listening.complete();
            }
          },
          onDone: () {
            if (!listening.isCompleted) {
              listening.completeError(StateError('no logbook: $said'));
            }
          },
        );
    await listening.future.timeout(const Duration(seconds: 60));
    return _Service._(process);
  }

  Future<void> stop() async {
    _process.kill();
    await _process.exitCode;
  }
}

void main() {
  final me = Process.runSync('id', ['-un']).stdout.toString().trim();
  const request = 'drawing-request.whatsapp-business';
  const answer = 'answer-to-drawing-request.whatsapp-business';
  // One user is the flight director and the drawing program here.
  const extendsLines = 'extends: $request -\nextends: $answer $request\n';
  final table = '$me $request $answer\n${extendsLines}reads: $me *\n';

  test('the kinds are the ones the sender table names', () {
    expect(whatsAppDrawingRequestKind.name, request);
    expect(whatsAppDrawingAnswerKind.name, answer);
  });

  group('with the logbook service', () {
    late Directory dir;
    late _Service service;
    late LogbookWriter writer;
    late LogbookReader reader;
    late List<String> logged;

    Future<void> serve(String senders) async =>
        service = await _Service.start(dir, senders);

    setUp(() {
      // Unix socket paths are short, about 104 bytes on macOS.
      dir = Directory('/tmp').createTempSync('wd');
      writer = LogbookWriter('${dir.path}/w.sock');
      reader = LogbookReader('${dir.path}/r.sock');
      logged = [];
    });
    tearDown(() async {
      await service.stop();
      dir.deleteSync(recursive: true);
    });

    Future<ObjectId> ask(DrawingRequest r) async =>
        switch (await writer.write(r.kind, r.toEntryBody())) {
          Written(:final entry) => entry,
          final other => fail('not written: $other'),
        };

    /// Runs the loop until [answers] answers are in the logbook, and gives
    /// every answer in it, by the request it extends.
    Future<Map<ObjectId, AnswerToDrawingRequest>> answersOnce(
      int answers, {
      Future<void> Function()? meanwhile,
    }) async {
      final subscription = StreamController<Subscribed>();
      final entries = reader
          .subscribe(
            kinds: {whatsAppDrawingRequestKind, whatsAppDrawingAnswerKind},
          )
          .listen(subscription.add, onError: subscription.addError);
      final running = answerDrawingRequests(
        subscribe: (_) => subscription.stream,
        write: writer.write,
        log: logged.add,
      );
      final got = <ObjectId, AnswerToDrawingRequest>{};
      final enough = Completer<void>();
      final watching = reader
          .subscribe(kinds: {whatsAppDrawingAnswerKind})
          .listen((item) {
            if (item is! Entry) return;
            expect(got, isNot(contains(item.previous)));
            got[item.previous!] = AnswerToDrawingRequest.fromJson(
              JsonValue.decode(utf8.decode(item.body)),
            );
            if (got.length == answers) enough.complete();
          });
      await meanwhile?.call();
      await enough.future.timeout(const Duration(seconds: 20));
      await entries.cancel();
      await subscription.close();
      await running;
      await watching.cancel();
      return got;
    }

    test('answers a waiting request and a new one, each as the flight '
        'director would grant', () async {
      await serve(table);
      final waiting = requestFor('waiting');
      final fresh = requestFor('fresh', n: 2);
      final first = await ask(waiting);
      late final ObjectId second;
      final got = await answersOnce(
        2,
        meanwhile: () async => second = await ask(fresh),
      );
      expect(got.keys, [first, second]);
      for (final (id, asked) in [(first, waiting), (second, fresh)]) {
        final drawn = got[id];
        expect(drawn?.drawingRequest.hex, id.hex);
        expect(
          GrantToPost.of(
            shape: asked.shape,
            to: asked.to,
            asAccount: Account.parse('enspyr')!,
            trajectory: asked.trajectory,
            content: asked.content,
            drawn: drawn! as DrawnPost, // cast-ok: a refusal fails the test
          ),
          isNotNull,
        );
      }
    });

    test('started again, answers only what has no answer', () async {
      await serve(table);
      await ask(requestFor('one'));
      await answersOnce(1);
      logged.clear();
      await ask(requestFor('two', n: 2));
      final got = await answersOnce(2);
      expect(got, hasLength(2));
      expect(logged.first, 'caught up: 1 drawing requests to answer');
    });

    test('passes over a request that doesn\'t read, and answers the '
        'next', () async {
      await serve(table);
      await writer.write(whatsAppDrawingRequestKind, utf8.encode('{}\n'));
      final next = await ask(requestFor('next'));
      expect((await answersOnce(1)).keys, [next]);
      expect(logged, contains(contains('does not read')));
    });

    test('refuses a post too long, and an approval card', () async {
      await serve(table);
      PostText text(String s) => PostText.parse(s)!;
      final long = await ask(requestFor('a' * 50000));
      final card = await ask(
        requestFor(
          '',
          n: 2,
          shape: cardShape(),
          content: ApprovalCardContent.showing(
            why: text('why'),
            whatItDoes: text('what'),
            change: text('change'),
          ),
        ),
      );
      final got = await answersOnce(2);
      WhyNotDrawn? why(ObjectId id) => switch (got[id]) {
        RefusedToDraw(:final why) => why,
        _ => null,
      };
      expect(why(long), WhyNotDrawn.tooLong);
      expect(why(card), WhyNotDrawn.unknownShape);
    });

    test('logs no post\'s text', () async {
      await serve(table);
      await ask(requestFor('a secret plan'));
      await answersOnce(1);
      expect(logged.join('\n'), isNot(contains('secret')));
    });

    Future<(int, String)> runProgram() async {
      final err = StringBuffer();
      final code = await program
          .run(
            ['answer-requests'],
            environment: {
              'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
              'LOGBOOK_WRITE_SOCKET': '${dir.path}/w.sock',
            },
            input: const Stream.empty(),
            out: StringBuffer(),
            err: err,
          )
          .timeout(const Duration(seconds: 20));
      return (code, err.toString());
    }

    test('exits 78 when the sender table lets it write no answer', () async {
      await serve('$me $request\n${extendsLines}reads: $me *\n');
      await ask(requestFor('hi'));
      final (code, err) = await runProgram();
      expect(code, 78);
      expect(err, contains(answer));
    });

    test('exits 78 when an answer may not follow a request', () async {
      await serve('$me $request $answer\nextends: $request -\nreads: $me *\n');
      await ask(requestFor('hi'));
      expect((await runProgram()).$1, 78);
    });

    test('exits 78 when it may not read the requests', () async {
      await serve('$me $request $answer\n${extendsLines}reads: $me $answer\n');
      expect((await runProgram()).$1, 78);
    });
  });

  group('when the logbook answers otherwise', () {
    /// Runs the loop over two requests, the logbook answering the first
    /// [first] and the second written; gives how many were tried.
    Future<(int, List<String>)> twoRequests(
      WriteResult first, {
      AnswerToDrawingRequest Function(DrawingRequest, EntryId) draw = answerTo,
    }) async {
      Entry entry(int n) {
        final r = requestFor('hi', n: n);
        final recorded = utf8.encode(
          '${r.kind}\n-\n${utf8.decode(r.toEntryBody())}',
        );
        final id = ObjectId.of(recorded);
        return Entry(
          id: id,
          kind: r.kind,
          previous: null,
          trajectory: null,
          recorded: recorded,
        );
      }

      var tried = 0;
      final logged = <String>[];
      await answerDrawingRequests(
        subscribe: (_) =>
            Stream.fromIterable([entry(1), const CaughtUp(null), entry(2)]),
        write: (kind, body, {previous}) async =>
            tried++ == 0 ? first : Written(ObjectId.of(utf8.encode('1'))),
        log: logged.add,
        draw: draw,
      );
      return (tried, logged);
    }

    final entry = ObjectId.of(utf8.encode('2'));

    test('a request already answered is passed over', () async {
      final (tried, logged) = await twoRequests(NotTip(entry));
      expect(tried, 2);
      expect(logged, contains(contains('already answered')));
    });

    test('a bug drawing one post costs only that post, and its message, '
        'which could hold the text, is not logged', () async {
      var drawn = 0;
      final (tried, logged) = await twoRequests(
        Written(entry),
        draw: (request, id) => drawn++ == 0
            ? throw StateError('a secret plan')
            : answerTo(request, id),
      );
      expect((drawn, tried), (2, 1));
      expect(logged, contains(contains('StateError drawing it')));
      expect(logged.join(), isNot(contains('secret')));
    });

    for (final (name, refusal) in <(String, WriteRefusal)>[
      ('a closed trajectory', RefusedTrajectoryClosed(entry)),
      ('a chain another user owns', _notOwner),
      ('a hole in the chain', RefusedHole(entry)),
    ]) {
      test('$name costs only its own post', () async {
        final (tried, logged) = await twoRequests(WriteResult.refused(refusal));
        expect(tried, 2);
        expect(logged, contains(contains('the answer was refused')));
      });
    }

    for (final unsure in const <WriteResult>[
      WriteFailed('disk'),
      Unanswered('silence'),
    ]) {
      test('${unsure.runtimeType} stops it, to be started again', () async {
        await expectLater(
          twoRequests(unsure),
          throwsA(isA<AnswerMayOrMayNotBeIn>()),
        );
      });
    }
  });

  test('exits 78 without an absolute path for each socket', () async {
    for (final environment in const [
      <String, String>{},
      {'LOGBOOK_READ_SOCKET': '/r', 'LOGBOOK_WRITE_SOCKET': 'w'},
    ]) {
      final code = await program.run(
        ['answer-requests'],
        environment: environment,
        input: const Stream.empty(),
        out: StringBuffer(),
        err: StringBuffer(),
      );
      expect(code, 78);
    }
  });

  test('exits 1 when the logbook isn\'t there', () async {
    final code = await program.run(
      ['answer-requests'],
      environment: const {
        'LOGBOOK_READ_SOCKET': '/tmp/no-such-logbook-r',
        'LOGBOOK_WRITE_SOCKET': '/tmp/no-such-logbook-w',
      },
      input: const Stream.empty(),
      out: StringBuffer(),
      err: StringBuffer(),
    );
    expect(code, 1);
  });
}

const _notOwner = RefusedWithoutDetail(RefusalWithoutDetail.notOwner);

/// Answering the flight director's requests to draw a WhatsApp post: reading
/// each from the logbook, drawing it, and writing the one answer back.
library;

import 'dart:convert' show jsonEncode, utf8;

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        ApprovalCardContent,
        DrawnPost,
        PostContent,
        RefusedToDraw,
        WhyNotDrawn;
import 'package:is_flight_director_entries/is_flight_director_entries.dart'
    show DrawingRequest;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show
        Kind,
        RefusalWithoutDetail,
        RefusedKindForUser,
        RefusedWithoutDetail,
        SenderWritableKind;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show EntryId;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show whatsAppPlatform;

import 'whatsapp_post_drawing.dart';

/// The kind WhatsApp's drawing requests come under, which the logbook must
/// let this program read.
final whatsAppDrawingRequestKind = DrawingRequest.kindFor(whatsAppPlatform);

/// The kind this program answers under, which the logbook must let it write
/// and read.
final whatsAppDrawingAnswerKind = DrawingRequest.answerKindFor(
  whatsAppPlatform,
);

/// Why [answerDrawingRequests] stopped, when starting it again would stop it
/// the same way: the logbook's sender table doesn't let it answer.
final class SenderTableRefusesAnswers implements Exception {
  const SenderTableRefusesAnswers(this.why);

  final String why;

  @override
  String toString() => 'SenderTableRefusesAnswers: $why';
}

/// Why [answerDrawingRequests] stopped, when starting it again is the way
/// on: an answer may or may not be in the logbook, and reading it back tells.
final class AnswerMayOrMayNotBeIn implements Exception {
  const AnswerMayOrMayNotBeIn(this.drawingRequest, this.why);

  final ObjectId drawingRequest;
  final String why;

  @override
  String toString() => 'AnswerMayOrMayNotBeIn: ${drawingRequest.hex}: $why';
}

/// Answers each WhatsApp drawing request in the logbook, until [subscribe]'s
/// stream ends, which it never should: the caller treats a return as the
/// logbook going away.
///
/// It reads the requests and its own answers from the logbook's start. Once
/// caught up it answers each request that has none, in order, then each new
/// one as it comes. An answer names its request as previous, so the logbook
/// takes one for each.
///
/// Trouble with one request never holds up the others: a request that
/// doesn't read or can't be drawn, or an answer the logbook won't take on
/// that chain, is given to [log] and passed over, and the flight director
/// denies the post when no answer comes. Two things stop it: a sender table
/// that doesn't let it answer ([SenderTableRefusesAnswers]), and an answer
/// that may or may not be in ([AnswerMayOrMayNotBeIn]).
///
/// [draw] answers one request. [log] is never given a post's text.
Future<void> answerDrawingRequests({
  required Stream<Subscribed> Function(Set<Kind> kinds) subscribe,
  required Future<WriteResult> Function(
    SenderWritableKind kind,
    List<int> body, {
    ObjectId? previous,
  })
  write,
  required void Function(String line) log,
  AnswerToDrawingRequest Function(DrawingRequest request, EntryId id) draw =
      answerTo,
}) async {
  // The backlog's requests with no answer yet, in the logbook's order.
  final unanswered = <ObjectId, Entry>{};
  var caughtUp = false;

  Future<void> answer(Entry entry) async {
    final id = entry.id.hex;
    final AnswerToDrawingRequest answer;
    try {
      answer = draw(DrawingRequest.fromEntryBody(entry.body), entry.entryId);
    } on FormatException {
      log('ERROR: drawing request $id does not read: not answered');
      return;
    } on Object catch (e) {
      // An Error too: stopping would meet this request again at every start,
      // and no other post would be drawn. Its message could hold the text.
      log('ERROR: drawing request $id: ${e.runtimeType} drawing it');
      return;
    }
    final result = await write(
      whatsAppDrawingAnswerKind,
      utf8.encode('${jsonEncode(answer.toJson())}\n'),
      previous: entry.id,
    );
    switch (result) {
      case Written() || AlreadyRecorded():
        log(switch (answer) {
          DrawnPost(:final bodies) =>
            'drawing request $id: drawn as ${bodies.length}',
          RefusedToDraw(:final why) =>
            'drawing request $id: refused, ${why.wire}',
        });
      case NotTip():
        log('drawing request $id: already answered');
      case WriteRefused(
        refusal: RefusedKindForUser() ||
            RefusedWithoutDetail(reason: RefusalWithoutDetail.kindMayNotFollow),
        :final why,
      ):
        throw SenderTableRefusesAnswers(why);
      case WriteRefused(:final why):
        log('ERROR: drawing request $id: the answer was refused: $why');
      case WriteFailed(:final why) || Unanswered(:final why):
        throw AnswerMayOrMayNotBeIn(entry.id, why);
    }
  }

  await for (final item in subscribe({
    whatsAppDrawingRequestKind,
    whatsAppDrawingAnswerKind,
  })) {
    switch (item) {
      case Entry(:final kind, :final previous)
          when kind == whatsAppDrawingAnswerKind:
        unanswered.remove(previous);
      case final Entry request when caughtUp:
        await answer(request);
      case final Entry request:
        unanswered[request.id] = request;
      case CaughtUp():
        caughtUp = true;
        log('caught up: ${unanswered.length} drawing requests to answer');
        for (final request in unanswered.values) {
          await answer(request);
        }
        unanswered.clear();
    }
  }
}

/// The answer to [request], the logbook's entry [id]. WhatsApp has no
/// approval card, so a request for one is refused.
AnswerToDrawingRequest answerTo(DrawingRequest request, EntryId id) =>
    switch (request.content) {
      final PostContent content => drawWhatsAppPost(
        shape: request.shape,
        to: request.to,
        trajectory: request.trajectory,
        drawingRequest: id,
        content: content,
      ),
      ApprovalCardContent() => RefusedToDraw(
        trajectory: request.trajectory,
        drawingRequest: id,
        why: WhyNotDrawn.unknownShape,
      ),
    };

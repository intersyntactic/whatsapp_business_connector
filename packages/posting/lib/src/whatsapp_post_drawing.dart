/// How a granted WhatsApp post is drawn into the bodies of the Cloud API
/// requests that send it: generic over the post shape the grant carries,
/// so a variant signed off after this was built draws all the same.
library;

import 'package:characters/characters.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToPostGrant,
        BodyNode,
        DrawnPost,
        EscapeTable,
        ObjectNode,
        PostContent,
        PostEndpoint,
        PostShape,
        PostText,
        RefusedToDraw,
        TemplateName,
        TemplateNode,
        TextNode,
        WhyNotDrawn,
        drawFromShape,
        withLineFeeds;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show whatsAppPlatform;

/// The answer to the post granted at [post] in [trajectory]: [content]
/// drawn into one body per message under [shape], to [to], or a refusal.
///
/// This program only cuts the text into pieces; [drawFromShape] fills each
/// body from the shape's data (its literals, each pinned value from [to],
/// which is the relay's and never this program's, the trajectory's id, and
/// the piece in the text slot, escaped by the slot's table). The text and
/// the footer are cut separately, after each `\r\n` and lone `\r` becomes
/// `\n`, so every slot is a contiguous run of one of them, as the flight
/// director checks. The footer is always messages of its own: a slot
/// joining it to the text would straddle the two, which the check refuses.
///
/// A piece is at most the slot's `maxLength` UTF-16 code units, escaped. A
/// long text is cut only between grapheme clusters, at the last whitespace
/// past halfway when there is one; a cluster longer than a whole message,
/// the one thing cut inside a character, is cut between code points.
/// Whitespace at a cut is dropped, and a piece left blank is not sent.
///
/// [WhyNotDrawn.unknownShape] when [shape] isn't WhatsApp's, its body
/// reaches other than exactly one text slot, or [drawFromShape] can't fill
/// it (a list, a template that holds itself, or [to] not an endpoint the
/// shape takes). [WhyNotDrawn.tooLong] when the post needs more messages
/// than [PostShape.maxRequestsPerPost], or one code point escapes longer
/// than a message.
AnswerToPostGrant drawWhatsAppPost({
  required PostShape shape,
  required PostEndpoint to,
  required TrajectoryId trajectory,
  required EntryId post,
  required PostContent content,
}) {
  RefusedToDraw refuse(WhyNotDrawn why) =>
      RefusedToDraw(trajectory: trajectory, post: post, why: why);

  final slot = switch (_textSlots(shape, TemplateNode(shape.body), {})) {
    [final only] => only,
    _ => null,
  };
  if (shape.platform != whatsAppPlatform || slot == null) {
    return refuse(WhyNotDrawn.unknownShape);
  }
  final table = _escaper(shape.escapeTables[slot.escape]!); // resolved by of
  final pieces = <String>[];
  for (final source in [content.text, ?content.footer]) {
    final cut = _cut(withLineFeeds(source.value), slot.maxLength, table);
    if (cut == null) return refuse(WhyNotDrawn.tooLong);
    pieces.addAll(cut);
  }
  if (pieces.length > shape.maxRequestsPerPost) {
    return refuse(WhyNotDrawn.tooLong);
  }
  final bodies = [
    for (final piece in pieces)
      drawFromShape(
        shape: shape,
        to: to,
        trajectory: trajectory,
        // _cut keeps only pieces PostText.parse takes.
        text: PostText.parse(piece)!,
      ),
  ];
  // Every piece fits the slot, so a null is the shape or the endpoint.
  if (bodies.contains(null)) return refuse(WhyNotDrawn.unknownShape);
  // The text is never blank, so there is at least one piece.
  return DrawnPost.of(
    trajectory: trajectory,
    post: post,
    bodies: bodies.nonNulls.toList(),
  )!;
}

/// The text slots [node] reaches through objects and templates, entering
/// each template once, [inside] being the templates already entered. Every
/// other node holds no slot this program fills: [drawFromShape] refuses a
/// list or a template that holds itself, so neither is looked into here.
List<TextNode> _textSlots(
  PostShape shape,
  BodyNode node,
  Set<TemplateName> inside,
) {
  if (node case TextNode()) return [node];
  if (node case ObjectNode(:final fields)) {
    return [
      for (final field in fields.values) ..._textSlots(shape, field, inside),
    ];
  }
  if (node case TemplateNode(:final name) when !inside.contains(name)) {
    return _textSlots(shape, shape.templates[name]!, {...inside, name});
  }
  return [];
}

/// An escape table's escaped length of each code point.
typedef _Escaper = ({int Function(int) size});

_Escaper _escaper(EscapeTable table) =>
    (size: (rune) => table.escape(String.fromCharCode(rune)).text.length);

/// [s] cut into pieces whose escaped form is at most [max] code units, as
/// [drawWhatsAppPost] describes; null when one code point alone escapes
/// longer than [max]. Blank [s] gives no pieces.
List<String>? _cut(String s, int max, _Escaper table) {
  int sizeOf(String cluster) =>
      cluster.runes.fold(0, (n, r) => n + table.size(r));
  final clusters = s.characters.toList();
  final pieces = <String>[];
  var start = 0;
  while (true) {
    while (start < clusters.length && _isGap(clusters[start])) {
      start++;
    }
    if (start == clusters.length) return pieces;
    if (sizeOf(clusters[start]) > max) {
      final runs = _cutBetweenCodePoints(clusters[start], max, table);
      if (runs == null) return null;
      pieces.addAll(runs);
      start++;
      continue;
    }
    var end = start;
    var size = 0;
    int? gapPastHalfway;
    while (end < clusters.length) {
      if (size > max ~/ 2 && _isGap(clusters[end])) gapPastHalfway = end;
      final next = size + sizeOf(clusters[end]);
      if (next > max) break;
      size = next;
      end++;
    }
    if (end < clusters.length && gapPastHalfway != null) end = gapPastHalfway;
    // clusters[start] is not a gap, so this stops before reaching it.
    var last = end;
    while (_isGap(clusters[last - 1])) {
      last--;
    }
    final piece = clusters.sublist(start, last).join();
    if (PostText.parse(piece) != null) pieces.add(piece);
    start = end;
  }
}

/// [cluster], longer than one message, cut into runs of whole code points
/// of at most [max] escaped code units, leaving out any run that is blank;
/// null when one code point alone is longer.
List<String>? _cutBetweenCodePoints(String cluster, int max, _Escaper table) {
  final runs = <String>[];
  final run = StringBuffer();
  var size = 0;
  void flush() {
    if (PostText.parse(run.toString()) != null) runs.add(run.toString());
    run.clear();
    size = 0;
  }

  for (final rune in cluster.runes) {
    final n = table.size(rune);
    if (n > max) return null;
    if (size + n > max) flush();
    run.writeCharCode(rune);
    size += n;
  }
  flush();
  return runs;
}

/// Whether [cluster] is whitespace that post text also calls blank, so a
/// cut may drop it.
bool _isGap(String cluster) =>
    cluster.trim().isEmpty && PostText.parse(cluster) == null;

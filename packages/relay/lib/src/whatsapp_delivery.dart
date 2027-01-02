/// Meta's account of one webhook POST: the changes it carries, read from
/// the bytes the signature covered. The relay's check and its translator
/// read the same bytes with this one parser, so the two never disagree
/// about a body.
///
/// One POST can carry several entries, each several changes, each several
/// messages or statuses. A part this can't read is left out and the rest
/// is kept; the POST's bytes go to the raw store whole either way.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';

import 'whatsapp_ids.dart';

final class WhatsAppDelivery {
  const WhatsAppDelivery._(this.changes, this.numbersNamed);

  final List<WhatsAppChange> changes;

  /// The business number each change in the body names, one per change and
  /// in the body's order, whether or not the change itself could be read:
  /// null for a change, or an entry's changes, that names none readable.
  /// The check holds every one of these to its own number, so a part the
  /// parse leaves out can't carry another number's traffic past it.
  final List<PhoneNumberId?> numbersNamed;

  /// Every message in every `messages` change, in the body's order.
  Iterable<InboundMessage> get messages => [
    for (final c in changes)
      if (c case MessagesChange(:final messages)) ...messages,
  ];

  /// Whether any `messages` change held a message this couldn't read.
  bool get leftOutAMessage =>
      changes.any((c) => c is MessagesChange && c.leftOutAMessage);

  /// Every status in every `messages` change, in the body's order.
  Iterable<DeliveryStatus> get statuses => [
    for (final c in changes)
      if (c case MessagesChange(:final statuses)) ...statuses,
  ];

  /// [bytes] as a delivery; null unless they are a JSON object whose
  /// `object` is `whatsapp_business_account` and whose `entry` is a list.
  /// A noncharacter or lone surrogate in a string reads as U+FFFD, so a
  /// message that holds one is still recorded.
  static WhatsAppDelivery? parse(List<int> bytes) {
    final JsonObject root;
    try {
      root = JsonObject.decodeReplacingNonInterchangeCharacters(
        utf8.decode(bytes),
      );
    } on FormatException {
      return null;
    }
    // wire-ok: Meta's object kind, checked once at the wire.
    if (root.raw('object') != 'whatsapp_business_account') return null;
    final List<JsonObject> entries;
    try {
      entries = root.objects('entry');
    } on FormatException {
      return null;
    }
    final changes = <WhatsAppChange>[];
    final numbersNamed = <PhoneNumberId?>[];
    for (final entry in entries) {
      final List<JsonObject> listed;
      try {
        listed = entry.objects('changes');
      } on FormatException {
        numbersNamed.add(null);
        continue;
      }
      for (final change in listed) {
        numbersNamed.add(_numberNamedBy(change));
        if (WhatsAppChange._read(change) case final read?) changes.add(read);
      }
    }
    return WhatsAppDelivery._(
      List.unmodifiable(changes),
      List.unmodifiable(numbersNamed),
    );
  }
}

/// The number [change] names in `value.metadata.phone_number_id`, whatever
/// its field; null when it names none that reads as one.
PhoneNumberId? _numberNamedBy(JsonObject change) {
  try {
    return PhoneNumberId.parse(
      change.object('value').object('metadata').string('phone_number_id'),
    );
  } on FormatException {
    return null;
  }
}

/// One `{"field", "value"}` change.
sealed class WhatsAppChange {
  const WhatsAppChange();

  static WhatsAppChange? _read(JsonObject change) {
    try {
      final field = WebhookField.parse(change.string('field'));
      final value = change.object('value');
      return switch (field) {
        WebhookField.messages => MessagesChange._read(value),
        null => null,
        (WebhookField.groupLifecycleUpdate ||
                WebhookField.groupParticipantsUpdate ||
                WebhookField.groupSettingsUpdate ||
                WebhookField.groupStatusUpdate) &&
            final WebhookField group =>
          GroupChange._(group, value),
      };
    } on FormatException {
      return null;
    }
  }
}

/// The webhook fields this connector subscribes to. Groups' four have fields
/// of their own; a group's messages and statuses come in `messages`.
enum WebhookField {
  messages('messages'),
  groupLifecycleUpdate('group_lifecycle_update'),
  groupParticipantsUpdate('group_participants_update'),
  groupSettingsUpdate('group_settings_update'),
  groupStatusUpdate('group_status_update');

  const WebhookField(this.wire);

  final String wire;

  static WebhookField? parse(String s) {
    for (final f in values) {
      if (f.wire == s) return f;
    }
    return null;
  }
}

/// A `messages` change: what people sent the number, and what became of
/// what it sent.
final class MessagesChange extends WhatsAppChange {
  const MessagesChange._({
    required this.phoneNumberId,
    required this.messages,
    required this.leftOutAMessage,
    required this.statuses,
  });

  /// The business number it is for, from `metadata.phone_number_id`.
  final PhoneNumberId phoneNumberId;

  final List<InboundMessage> messages;

  /// Whether `messages` held something this couldn't read as a message,
  /// such as one whose id or group id is malformed, and so left out of
  /// [messages].
  final bool leftOutAMessage;

  final List<DeliveryStatus> statuses;

  /// Null without a phone number id: a change that can't say which number
  /// it is for is one the relay can't hold to its own.
  static MessagesChange? _read(JsonObject value) {
    final id = PhoneNumberId.parse(
      value.object('metadata').string('phone_number_id'),
    );
    if (id == null) return null;
    final (messages, leftOutAMessage) = _readMessages(value);
    return MessagesChange._(
      phoneNumberId: id,
      messages: messages,
      leftOutAMessage: leftOutAMessage,
      statuses: List.unmodifiable([
        for (final s in _orEmpty(() => value.objectsOrNull('statuses') ?? []))
          ?DeliveryStatus._read(s),
      ]),
    );
  }

  /// The messages [value] holds that read as one, and whether it held any
  /// that didn't.
  static (List<InboundMessage>, bool) _readMessages(JsonObject value) {
    final List<JsonObject> listed;
    try {
      listed = value.objectsOrNull('messages') ?? const [];
    } on FormatException {
      return (const [], true);
    }
    final read = [for (final m in listed) ?InboundMessage._read(m)];
    return (List.unmodifiable(read), read.length < listed.length);
  }
}

/// A change in one of the four group fields, kept as Meta sent it until a
/// reading needs more of it.
final class GroupChange extends WhatsAppChange {
  const GroupChange._(this.field, this.value);

  final WebhookField field;
  final JsonObject value;
}

/// A message someone sent: in a group when [group] is set.
final class InboundMessage {
  const InboundMessage._({
    required this.id,
    required this.from,
    required this.fromPhone,
    required this.group,
    required this.sentAt,
    required this.text,
    required this.replyTo,
  });

  final WhatsAppMessageId id;

  /// The sender's business-scoped user id, `from_user_id`. Meta sends it
  /// even when it withholds the phone number.
  final WhatsAppUserId? from;

  /// The sender's phone number, `from`, when Meta gives one that is digits
  /// only. Meta withholds it for a user with a username, and anything else
  /// there is read as none, since a post to one person goes to it.
  final WhatsAppPhoneNumber? fromPhone;

  final GroupId? group;

  /// When they sent it, by Meta's `timestamp` in seconds.
  final DateTime? sentAt;

  /// What they wrote, when it is a text message.
  final String? text;

  /// The message it replies to, from `context.id`.
  final WhatsAppMessageId? replyTo;

  static InboundMessage? _read(JsonObject m) {
    try {
      final id = WhatsAppMessageId.parse(m.string('id'));
      if (id == null) return null;
      return InboundMessage._(
        id: id,
        from: switch (m.stringOrNull('from_user_id')) {
          final s? => WhatsAppUserId.parse(s),
          null => null,
        },
        // A group id present but malformed refuses the message: read as
        // absent, a group's message would become a chat with its sender.
        fromPhone: switch (m.raw('from')) {
          // wire-ok: Meta's sender phone, read once here; not digits is none.
          final String s => WhatsAppPhoneNumber.parse(s),
          _ => null,
        },
        group: switch (m.stringOrNull('group_id')) {
          final s? =>
            GroupId.parse(s) ??
                (throw const FormatException('group_id: not a group id')),
          null => null,
        },
        sentAt: _seconds(m.stringOrNull('timestamp')),
        // wire-ok: Meta's message type, checked once at the wire.
        text: m.raw('type') == 'text'
            ? m.objectOrNull('text')?.stringOrNull('body')
            : null,
        // A quoted id present but malformed refuses the message: read as
        // absent, a reply would reach the agent as a message quoting nothing.
        replyTo: switch (m.objectOrNull('context')?.stringOrNull('id')) {
          final s? =>
            WhatsAppMessageId.parse(s) ??
                (throw const FormatException('context.id: not a message id')),
          null => null,
        },
      );
    } on FormatException {
      return null;
    }
  }
}

/// Where a message the business sent has got to. Accepted is not
/// delivered: the send endpoint's 200 says only that Meta took it, and
/// these say what happened next.
enum DeliveryState {
  sent('sent'),
  delivered('delivered'),
  read('read'),
  failed('failed');

  const DeliveryState(this.wire);

  final String wire;

  static DeliveryState? parse(String s) {
    for (final v in values) {
      if (v.wire == s) return v;
    }
    return null;
  }
}

/// One status of [message]. In a group, `delivered` and `read` come once
/// per participant, named by [participant].
final class DeliveryStatus {
  const DeliveryStatus._({
    required this.message,
    required this.state,
    required this.participant,
    required this.group,
    required this.errorCodes,
    required this.stateAsSent,
  });

  final WhatsAppMessageId message;

  /// Null for a state this connector doesn't know, which is kept all the same.
  final DeliveryState? state;

  final WhatsAppUserId? participant;

  /// The group it was sent to, when `recipient_type` is `group`.
  final GroupId? group;

  /// Meta's codes for why it failed, such as 131047 for a message outside
  /// the 24-hour window.
  final List<int> errorCodes;

  /// The state as Meta wrote it, so two states this connector doesn't know
  /// are still told apart.
  final String stateAsSent;

  static DeliveryStatus? _read(JsonObject s) {
    try {
      final id = WhatsAppMessageId.parse(s.string('id'));
      if (id == null) return null;
      final stateWire = s.string('status');
      return DeliveryStatus._(
        stateAsSent: stateWire,
        message: id,
        state: DeliveryState.parse(stateWire),
        participant: switch (s.stringOrNull('recipient_participant_user_id')) {
          final p? => WhatsAppUserId.parse(p),
          null => null,
        },
        // wire-ok: Meta's recipient kind, checked once at the wire.
        group: s.raw('recipient_type') == 'group'
            ? GroupId.parse(s.string('recipient_id')) ??
                  (throw const FormatException('recipient_id: not a group id'))
            : null,
        errorCodes: List.unmodifiable([
          for (final e in _orEmpty(() => s.objectsOrNull('errors') ?? []))
            if (e.raw('code') case final int code) code,
        ]),
      );
    } on FormatException {
      return null;
    }
  }
}

/// [s] as a time in seconds, or null when it isn't one a [DateTime] holds
/// (within 8.64e12 seconds of the epoch), so a wild value can't throw.
DateTime? _seconds(String? s) => switch (int.tryParse(s ?? '')) {
  final n? when n >= -_secondsADateHolds && n <= _secondsADateHolds =>
    DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true),
  _ => null,
};

const _secondsADateHolds = 8640000000000;

List<JsonObject> _orEmpty(List<JsonObject> Function() read) {
  try {
    return read();
  } on FormatException {
    return const [];
  }
}

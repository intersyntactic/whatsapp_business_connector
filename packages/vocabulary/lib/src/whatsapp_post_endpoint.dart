/// Where a post to one Cloud API conversation goes: the values its relay
/// vouches for, under the names every WhatsApp post shape pins them by.
library;

import 'package:is_conversation_vocabulary/post_endpoint.dart'
    show PinName, PostEndpoint;

import 'whatsapp_ids.dart';
import 'whatsapp_platform.dart';

/// The values a WhatsApp Cloud post endpoint pins, by the name a post
/// shape places each one under.
enum WhatsAppPin {
  /// The business number a post is sent from, in the address
  /// `/v27.0/<phone_number_id>/messages`.
  phoneNumberId('phone_number_id'),

  /// `individual` for one person, `group` for a group.
  recipientType('recipient_type'),

  /// The person's digits-only phone number, or the group's id.
  to('to');

  const WhatsAppPin(this.wire);

  /// The pin's name as a shape and an endpoint write it.
  final String wire;

  /// The pin's name as a [PinName].
  PinName get name => PinName.parse(wire)!; // each wire name fits PinName
}

/// Who a post goes to: one person, by phone number, or a group. Never a
/// user id: there is no recipient for one, since Meta reads `to` as digits
/// and would send to the number the id's digits spell.
sealed class WhatsAppRecipient {
  const WhatsAppRecipient();
}

/// One person, by a [WhatsAppPhoneNumber], the only way to name them.
final class ToPerson extends WhatsAppRecipient {
  const ToPerson(this.number);
  final WhatsAppPhoneNumber number;
}

/// A group, by its [GroupId], which Meta checks exists.
final class ToGroup extends WhatsAppRecipient {
  const ToGroup(this.group);
  final GroupId group;
}

/// Posts from [from] to [recipient]: platform `whatsapp-business`, pinning
/// `phone_number_id`, `recipient_type` and `to`. The relay builds it from a
/// delivery whose signature it checked, so a drawing program never names
/// where a post goes.
PostEndpoint whatsAppPostEndpoint(
  PhoneNumberId from,
  WhatsAppRecipient recipient,
) {
  final (kind, to) = switch (recipient) {
    ToPerson(:final number) => ('individual', number.value),
    ToGroup(:final group) => ('group', group.value),
  };
  return PostEndpoint.of(whatsAppPlatform, {
    WhatsAppPin.phoneNumberId.name: from.value,
    WhatsAppPin.recipientType.name: kind,
    WhatsAppPin.to.name: to,
  })!; // three pins, each ASCII, so the endpoint always builds
}

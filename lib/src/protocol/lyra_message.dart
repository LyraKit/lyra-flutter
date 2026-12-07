import 'dart:convert';

/// The version of the Lyra WebView protocol this package speaks.
const int lyraProtocolVersion = 1;

/// One message of the Lyra WebView protocol: a request, a reply or an event. Every message is one JSON object with
/// `"v": 1`, sent as a string.
sealed class LyraMessage {
  /// A message (only the subclasses are made).
  const LyraMessage();

  /// The message as a JSON object.
  Map<String, Object?> toJson();

  /// The message as the JSON string sent over the channel.
  String encode() => jsonEncode(toJson());
}

/// A request: a [method] with [params], answered by a [LyraReply] with the same [id].
final class LyraRequest extends LyraMessage {
  /// A request; [id] is a string of 1–64 characters or a whole number.
  const LyraRequest({required this.id, required this.method, this.params = const {}});

  /// The id its reply brings back.
  final Object id;

  /// The method's name, such as `setData`.
  final String method;

  /// The method's parameters (a JSON object).
  final Map<String, Object?> params;

  @override
  Map<String, Object?> toJson() => {'v': lyraProtocolVersion, 'type': 'request', 'id': id, 'method': method, 'params': params};
}

/// The error of a failed reply: a [code] and a [message] for developers.
final class LyraErrorInfo {
  /// An error with a [code] (1–64 characters) and a [message] (at most 1000 characters).
  const LyraErrorInfo(this.code, this.message);

  /// The error code, such as `invalidParams`.
  final String code;

  /// What went wrong, for developers.
  final String message;

  /// The error as a JSON object.
  Map<String, Object?> toJson() => {'code': code, 'message': message};
}

/// A reply to the request with the same [id]: [ok] with a [result], or failed with an [error].
final class LyraReply extends LyraMessage {
  /// A successful reply carrying [result] (any JSON value, null included).
  const LyraReply.success(this.id, this.result)
      : ok = true,
        error = null;

  /// A failed reply carrying [error].
  const LyraReply.failure(this.id, LyraErrorInfo this.error)
      : ok = false,
        result = null;

  /// The id of the request it answers.
  final Object id;

  /// Whether the request succeeded.
  final bool ok;

  /// The result of a successful request (null for a failed one).
  final Object? result;

  /// The error of a failed request (null for a successful one).
  final LyraErrorInfo? error;

  @override
  Map<String, Object?> toJson() => ok
      ? {'v': lyraProtocolVersion, 'type': 'reply', 'id': id, 'ok': true, 'result': result}
      : {'v': lyraProtocolVersion, 'type': 'reply', 'id': id, 'ok': false, 'error': error!.toJson()};
}

/// An event from the page: [event] is its name (`ready`, `change`, `commandState`, `focus`, `height`, `caret`,
/// `error`) and [data] what it carries. Events have no id and get no reply.
final class LyraEvent extends LyraMessage {
  /// An event named [event] carrying [data].
  const LyraEvent(this.event, this.data);

  /// The event's name.
  final String event;

  /// What the event carries (any JSON value).
  final Object? data;

  @override
  Map<String, Object?> toJson() => {'v': lyraProtocolVersion, 'type': 'event', 'event': event, 'data': data};
}

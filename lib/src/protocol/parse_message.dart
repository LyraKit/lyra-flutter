import 'dart:convert';

import 'lyra_bridge_error.dart';
import 'lyra_limits.dart';
import 'lyra_message.dart';

/// Keys never accepted anywhere in a message (they mean something to JavaScript objects; refused here as the page
/// refuses them, so both sides accept the same messages).
const Set<String> _forbiddenKeys = {'__proto__', 'constructor', 'prototype'};

/// A method or event name: a letter, then letters, digits, `.`, `_` or `-`; at most 64 characters.
final RegExp _name = RegExp(r'^[A-Za-z][\w.-]{0,63}$');

/// The largest whole number JavaScript represents exactly (`Number.MAX_SAFE_INTEGER`).
const int _maxSafeInteger = 9007199254740991;

/// Reads one message from the page, strictly: a JSON string within the length and depth limits, with protocol
/// version 1, a known `type`, a valid id, method or event name, and no keys the protocol doesn't know. Throws a
/// [LyraBridgeError]; its `id` is set when the message was a request whose id could be read, so the error can be
/// answered. Nothing in the message is ever run.
LyraMessage parseLyraMessage(String raw, [LyraLimits limits = LyraLimits.standard]) {
  if (raw.length > limits.maxMessageLength) {
    throw LyraBridgeError(LyraErrorCode.tooLarge, 'The message is longer than ${limits.maxMessageLength} characters');
  }
  final Object? value;
  try {
    value = jsonDecode(raw);
  } on FormatException {
    throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'The message is not valid JSON');
  }
  if (value is! Map<String, Object?>) {
    throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A message is a JSON object');
  }
  // The id first, so that the errors below can be answered.
  final id = value['type'] == 'request' ? _readId(value['id']) : null;
  LyraBridgeError fail(LyraBridgeError error) => error.withId(id);
  try {
    _checkTree(value, limits.maxDepth);
  } on LyraBridgeError catch (error) {
    throw fail(error);
  }
  if (value['v'] != lyraProtocolVersion) {
    throw fail(const LyraBridgeError(LyraErrorCode.unsupportedVersion, 'Only protocol version $lyraProtocolVersion is understood'));
  }
  switch (value['type']) {
    case 'request':
      try {
        _onlyKeys(value, const {'v', 'type', 'id', 'method', 'params'});
      } on LyraBridgeError catch (error) {
        throw fail(error);
      }
      if (id == null) {
        throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A request needs an id: a string of 1–64 characters or a whole number');
      }
      final method = value['method'];
      if (method is! String || !_name.hasMatch(method)) {
        throw fail(const LyraBridgeError(LyraErrorCode.invalidMessage, 'A request needs a method name'));
      }
      final params = value['params'] ?? const <String, Object?>{};
      if (params is! Map<String, Object?>) {
        throw fail(const LyraBridgeError(LyraErrorCode.invalidMessage, "A request's params are an object"));
      }
      return LyraRequest(id: id, method: method, params: params);
    case 'reply':
      _onlyKeys(value, const {'v', 'type', 'id', 'ok', 'result', 'error'});
      final replyId = _readId(value['id']);
      if (replyId == null) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A reply needs the id of its request');
      final ok = value['ok'];
      if (ok is! bool) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A reply needs ok: true or false');
      if (ok) {
        if (value.containsKey('error')) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A successful reply has no error');
        return LyraReply.success(replyId, value['result']);
      }
      if (value.containsKey('result')) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A failed reply has no result');
      return LyraReply.failure(replyId, _readError(value['error']));
    case 'event':
      _onlyKeys(value, const {'v', 'type', 'event', 'data'});
      final event = value['event'];
      if (event is! String || !_name.hasMatch(event)) {
        throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'An event needs a name');
      }
      return LyraEvent(event, value['data']);
    default:
      throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A message\'s type is "request", "reply" or "event"');
  }
}

/// A valid id (a string of 1–64 characters or a whole number JavaScript represents exactly), else null.
Object? _readId(Object? value) {
  if (value is String && value.isNotEmpty && value.length <= 64) return value;
  if (value is int && value.abs() <= _maxSafeInteger) return value;
  // JSON numbers such as 1e3 decode as doubles; JavaScript reads them as whole numbers.
  if (value is double && value.isFinite && value == value.truncateToDouble() && value.abs() <= _maxSafeInteger) {
    return value.toInt();
  }
  return null;
}

/// Refuses keys of [value] that are not in [allowed].
void _onlyKeys(Map<String, Object?> value, Set<String> allowed) {
  for (final key in value.keys) {
    if (!allowed.contains(key)) throw LyraBridgeError(LyraErrorCode.invalidMessage, 'The key "$key" is not part of the protocol');
  }
}

/// A failed reply's error: `{ code, message }`, short strings; anything else is refused.
LyraErrorInfo _readError(Object? value) {
  if (value is! Map<String, Object?>) throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'A failed reply needs an error object');
  _onlyKeys(value, const {'code', 'message'});
  final code = value['code'];
  final message = value['message'];
  if (code is! String || code.isEmpty || code.length > 64) {
    throw const LyraBridgeError(LyraErrorCode.invalidMessage, 'An error needs a code of 1–64 characters');
  }
  // Present means a string: JSON null is refused, as the page refuses it.
  if (value.containsKey('message') && (message is! String || message.length > 1000)) {
    throw const LyraBridgeError(LyraErrorCode.invalidMessage, "An error's message is a string of at most 1000 characters");
  }
  return LyraErrorInfo(code, (message as String?) ?? '');
}

/// Walks the decoded value without recursion: refuses nesting deeper than [maxDepth] and prototype keys.
void _checkTree(Object? root, int maxDepth) {
  final stack = <(Object?, int)>[(root, 1)];
  while (stack.isNotEmpty) {
    final (value, depth) = stack.removeLast();
    if (value is List<Object?>) {
      if (depth > maxDepth) throw LyraBridgeError(LyraErrorCode.tooDeep, 'The message is nested deeper than $maxDepth levels');
      for (final item in value) {
        stack.add((item, depth + 1));
      }
    } else if (value is Map<String, Object?>) {
      if (depth > maxDepth) throw LyraBridgeError(LyraErrorCode.tooDeep, 'The message is nested deeper than $maxDepth levels');
      for (final MapEntry(:key, value: item) in value.entries) {
        if (_forbiddenKeys.contains(key)) throw LyraBridgeError(LyraErrorCode.invalidMessage, 'The key "$key" is not allowed');
        stack.add((item, depth + 1));
      }
    }
  }
}

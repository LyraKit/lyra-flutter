/// The error codes of the Lyra WebView protocol (version 1), the same on both sides.
abstract final class LyraErrorCode {
  /// The message is not JSON, has unknown keys or a wrong shape.
  static const invalidMessage = 'invalidMessage';

  /// The message is longer than the limit.
  static const tooLarge = 'tooLarge';

  /// The message is nested deeper than the limit.
  static const tooDeep = 'tooDeep';

  /// The message has another protocol version.
  static const unsupportedVersion = 'unsupportedVersion';

  /// No one answers this method.
  static const unknownMethod = 'unknownMethod';

  /// The editor has no such command.
  static const unknownCommand = 'unknownCommand';

  /// The request's params are wrong.
  static const invalidParams = 'invalidParams';

  /// The page is not ready yet.
  static const notReady = 'notReady';

  /// The request was understood but failed.
  static const failed = 'failed';

  /// No reply came in time.
  static const timeout = 'timeout';

  /// The editor (or the widget) was destroyed before the reply.
  static const destroyed = 'destroyed';
}

/// An error of the Lyra WebView protocol: a refused message, a failed request, a timeout. [id] is the id of the
/// request it answers, when there is one, so the error can be sent back as a reply.
class LyraBridgeError implements Exception {
  /// An error with a [code] from [LyraErrorCode] (or one the page sent) and a [message] for developers.
  const LyraBridgeError(this.code, this.message, {this.id});

  /// The error code, such as `invalidParams`.
  final String code;

  /// What went wrong, in English, for developers (never shown to users as it is).
  final String message;

  /// The id of the request this error answers, or null.
  final Object? id;

  /// The same error answering the request [id].
  LyraBridgeError withId(Object? id) => LyraBridgeError(code, message, id: id);

  @override
  String toString() => 'LyraBridgeError($code): $message';
}

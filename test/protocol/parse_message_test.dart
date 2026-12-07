import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyra_editor/lyra_editor.dart';

/// Expects [raw] to be refused with [code], answering the request [id] when given.
void expectRefused(String raw, String code, {Object? id, LyraLimits limits = LyraLimits.standard}) {
  expect(
    () => parseLyraMessage(raw, limits),
    throwsA(isA<LyraBridgeError>().having((e) => e.code, 'code', code).having((e) => e.id, 'id', id)),
  );
}

void main() {
  group('parseLyraMessage reads', () {
    test('a request', () {
      final message = parseLyraMessage('{"v":1,"type":"request","id":7,"method":"pickImage","params":{"multiple":true}}');
      expect(message, isA<LyraRequest>());
      final request = message as LyraRequest;
      expect(request.id, 7);
      expect(request.method, 'pickImage');
      expect(request.params, {'multiple': true});
    });

    test('a request without params as empty params', () {
      final request = parseLyraMessage('{"v":1,"type":"request","id":"p1","method":"resolveAsset"}') as LyraRequest;
      expect(request.params, isEmpty);
    });

    test('a successful reply, its result null included', () {
      final reply = parseLyraMessage('{"v":1,"type":"reply","id":"n1","ok":true,"result":{"done":true}}') as LyraReply;
      expect(reply.ok, isTrue);
      expect(reply.result, {'done': true});
      final empty = parseLyraMessage('{"v":1,"type":"reply","id":"n2","ok":true}') as LyraReply;
      expect(empty.result, isNull);
    });

    test('a failed reply, with or without a message', () {
      final reply = parseLyraMessage('{"v":1,"type":"reply","id":"n1","ok":false,"error":{"code":"invalidParams","message":"no"}}') as LyraReply;
      expect(reply.ok, isFalse);
      expect(reply.error!.code, 'invalidParams');
      expect(reply.error!.message, 'no');
      final bare = parseLyraMessage('{"v":1,"type":"reply","id":"n1","ok":false,"error":{"code":"failed"}}') as LyraReply;
      expect(bare.error!.message, '');
    });

    test('an event', () {
      final event = parseLyraMessage('{"v":1,"type":"event","event":"change","data":{"source":"input","empty":false}}') as LyraEvent;
      expect(event.event, 'change');
      expect(event.data, {'source': 'input', 'empty': false});
    });

    test('a whole number written with an exponent as an id', () {
      final request = parseLyraMessage('{"v":1,"type":"request","id":1e3,"method":"upload"}') as LyraRequest;
      expect(request.id, 1000);
    });

    test('nesting up to the limit', () {
      const limits = LyraLimits(maxDepth: 4);
      // The message object is level 1, data 2, its array 3, the inner object 4.
      expect(parseLyraMessage('{"v":1,"type":"event","event":"x","data":{"a":[{}]}}', limits), isA<LyraEvent>());
    });
  });

  group('parseLyraMessage refuses', () {
    test('what is not JSON or not an object', () {
      expectRefused('{', LyraErrorCode.invalidMessage);
      expectRefused('[1]', LyraErrorCode.invalidMessage);
      expectRefused('"text"', LyraErrorCode.invalidMessage);
      expectRefused('null', LyraErrorCode.invalidMessage);
    });

    test('a message over the length limit', () {
      expectRefused('{"v":1,"type":"event","event":"x","data":"${'a' * 50}"}', LyraErrorCode.tooLarge, limits: const LyraLimits(maxMessageLength: 40));
    });

    test('nesting deeper than the limit, answering the request', () {
      const limits = LyraLimits(maxDepth: 3);
      expectRefused('{"v":1,"type":"request","id":"r","method":"m","params":{"a":{"b":{}}}}', LyraErrorCode.tooDeep, id: 'r', limits: limits);
      expectRefused('{"v":1,"type":"event","event":"x","data":[[[1]]]}', LyraErrorCode.tooDeep, limits: limits);
    });

    test('deep nesting without overflowing the stack', () {
      final deep = '${'[' * 5000}${']' * 5000}';
      expectRefused('{"v":1,"type":"event","event":"x","data":$deep}', LyraErrorCode.tooDeep);
    });

    test('prototype keys anywhere', () {
      for (final key in ['__proto__', 'constructor', 'prototype']) {
        expectRefused('{"v":1,"type":"request","id":1,"method":"m","params":{"a":[{"$key":1}]}}', LyraErrorCode.invalidMessage, id: 1);
      }
    });

    test('another protocol version', () {
      expectRefused('{"v":2,"type":"event","event":"x"}', LyraErrorCode.unsupportedVersion);
      expectRefused('{"type":"request","id":"a","method":"m"}', LyraErrorCode.unsupportedVersion, id: 'a');
      expectRefused('{"v":"1","type":"event","event":"x"}', LyraErrorCode.unsupportedVersion);
    });

    test('an unknown type', () {
      expectRefused('{"v":1,"type":"notice"}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1}', LyraErrorCode.invalidMessage);
    });

    test('unknown keys in a request, answering it', () {
      expectRefused('{"v":1,"type":"request","id":"a","method":"m","extra":1}', LyraErrorCode.invalidMessage, id: 'a');
    });

    test('requests with a bad id', () {
      for (final id in ['""', '"${'x' * 65}"', '1.5', '9007199254740992', 'true', 'null', '{}']) {
        expectRefused('{"v":1,"type":"request","id":$id,"method":"m"}', LyraErrorCode.invalidMessage);
      }
    });

    test('requests with a bad method or params, answering them', () {
      for (final method in ['""', '"1abc"', '"a b"', '"${'a' * 65}"', '7']) {
        expectRefused('{"v":1,"type":"request","id":"a","method":$method}', LyraErrorCode.invalidMessage, id: 'a');
      }
      expectRefused('{"v":1,"type":"request","id":"a","method":"m","params":[]}', LyraErrorCode.invalidMessage, id: 'a');
      expectRefused('{"v":1,"type":"request","id":"a","method":"m","params":"x"}', LyraErrorCode.invalidMessage, id: 'a');
    });

    test('malformed replies', () {
      expectRefused('{"v":1,"type":"reply","ok":true}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"reply","id":"a","ok":"yes"}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"reply","id":"a","ok":true,"error":{"code":"x"}}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"reply","id":"a","ok":false,"result":1,"error":{"code":"x"}}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"reply","id":"a","ok":false}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"reply","id":"a","ok":true,"more":1}', LyraErrorCode.invalidMessage);
    });

    test('malformed errors', () {
      for (final error in ['{"code":""}', '{"code":"${'c' * 65}"}', '{"code":1}', '{"code":"x","message":2}', '{"code":"x","message":"${'m' * 1001}"}', '{"code":"x","stack":"s"}', '{"code":"x","message":null}', '"failed"']) {
        expectRefused('{"v":1,"type":"reply","id":"a","ok":false,"error":$error}', LyraErrorCode.invalidMessage);
      }
    });

    test('malformed events', () {
      expectRefused('{"v":1,"type":"event","data":1}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"event","event":"no way"}', LyraErrorCode.invalidMessage);
      expectRefused('{"v":1,"type":"event","event":"x","id":1}', LyraErrorCode.invalidMessage);
    });
  });

  group('encode', () {
    test('writes each message as the page reads it', () {
      expect(jsonDecode(const LyraRequest(id: 'n1', method: 'setData', params: {'data': '<p>Hi</p>', 'format': 'html'}).encode()), {
        'v': 1, 'type': 'request', 'id': 'n1', 'method': 'setData', 'params': {'data': '<p>Hi</p>', 'format': 'html'},
      });
      expect(jsonDecode(const LyraReply.success(3, null).encode()), {'v': 1, 'type': 'reply', 'id': 3, 'ok': true, 'result': null});
      expect(jsonDecode(const LyraReply.failure('p', LyraErrorInfo('failed', 'no picker')).encode()), {
        'v': 1, 'type': 'reply', 'id': 'p', 'ok': false, 'error': {'code': 'failed', 'message': 'no picker'},
      });
    });

    test('round-trips through the parser', () {
      const messages = <LyraMessage>[
        LyraRequest(id: 'n1', method: 'execute', params: {'command': 'bold'}),
        LyraReply.success('n1', {'done': true}),
        LyraReply.failure(4, LyraErrorInfo('timeout', 'late')),
        LyraEvent('focus', {'focused': true}),
      ];
      for (final message in messages) {
        expect(parseLyraMessage(message.encode()).toJson(), message.toJson());
      }
    });
  });
}

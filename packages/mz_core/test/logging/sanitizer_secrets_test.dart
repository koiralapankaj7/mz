// Which names are secret, and which text beside them is masked.
import 'dart:convert';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _sanitizer = LogSanitizer();
const _mask = '********';

const _secretKeys = [
  'password', 'Password', 'PASSWORD', 'pAsSwOrD', 'passwords', 'passwordHash',
  'DBPASSWORD', 'PGPASSWORD', 'userpassword', 'pass', 'DB_PASS', 'passphrase',
  'passcode', 'passwd', 'dbpwd', 'token', 'tokens', 'tokenValue',
  'accesstoken', 'access_token', 'refresh-token', 'refreshToken', 'authtoken',
  'csrftoken', 'X-CSRF-Token', 'secret', 'secrets', 'clientsecret',
  'client.secret', 'apiKey', 'apikey', 'X-Api-Key', 'stripeKey', 'licenseKey',
  'encryption_key', 'commonkey', 'commonKey', 'republicKey', 'signing key',
  'key', 'keys', 'credentials', 'Credential', 'cookie', 'cookies',
  'Set-Cookie', 'session', 'sessionId', 'PHPSESSID', 'connect.sid',
  'Authorization', 'proxy-authorization', 'X-Auth', 'oauth2', 'private',
  'signature', 'X-Amz-Signature', 'sig', 'userPin', 'otp', 'user[password]',
  // A harmless name never hides the secret beside it.
  'keyboardPassword', 'keyboardpassword', 'primaryKeyPassword',
  'monkeyToken', 'monkeyKey', 'tokenCountSecret', 'publicKeyToken',
  'passengerPassword', 'primaryKeyKey', //
];

const _harmlessKeys = [
  'user', 'name', 'id', 'status', 'keyboard', 'keyboardHeight',
  'KEYBOARD_HEIGHT', 'keyboardheight', 'monkey', 'monkeys', 'turkey',
  'primaryKey', 'primary_key', 'foreignKey', 'publicKey', 'sortKey',
  'tokenCount', 'token_count', 'maxTokens', 'keyword', 'keyCode', 'keyframe',
  'passed', 'passengers', 'compass', 'secretary', 'shipping', 'side',
  'insideWidth', 'design', 'className', 'author', 'debugKey', '', '---', //
];

const _harmlessTexts = [
  '',
  'Pressed key: Enter',
  'User pressed key: Enter',
  'keyboardHeight: 200, monkey: banana',
  '{keyboardHeight: 200, tokenCount: 5, user: bob}',
  '{"user":"bob","tokenCount":5,"ok":true}',
  'GET https://example.com/items?page=2&sort=name 200 in 12ms',
  'Tests passed: 12, failed: 0',
  'Token refreshed at 10:41:07 by bob',
  'Session expires 2026-01-01T10:41:00.000Z',
  'Opened the session with http://localhost:8080/app',
  'mailto:bob@example.com wrote to ann@example.com',
  'https://medium.com/@bob and https://example.com:443/@bob',
  'package:mz_core/src/a.dart 12:7 new A',
  'the password was wrong',
  'a = b; c = d',
  '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----',
  '--verbose yes --count 3',
  ':::===&&&,,,',
];

/// Text around `SECRET`, and what must be left of it.
const _texts = {
  'password: SECRET': 'password: $_mask',
  'password=SECRET': 'password=$_mask',
  'password : SECRET': 'password : $_mask',
  'password:\n  SECRET\nuser: bob': 'password:\n  $_mask\nuser: bob',
  'password:\r\nSECRET\r\nok': 'password:\r\n$_mask\r\nok',
  'Login failed: password: SECRET': 'Login failed: password: $_mask',
  '10:41:07 password: SECRET': '10:41:07 password: $_mask',
  'a: 1\npassword: SECRET\nb: 2': 'a: 1\npassword: $_mask\nb: 2',
  'password for bob: SECRET': 'password for bob: $_mask',
  'Password for "bob": SECRET': 'Password for "bob": $_mask',
  'Your api key = SECRET': 'Your api key = $_mask',
  'password: "SECRET" ok': 'password: "$_mask" ok',
  "password='SECRET' ok": "password='$_mask' ok",
  'password="a SECRET b" ok': 'password="$_mask" ok',
  r'password="a\"SECRET\\" ok': 'password="$_mask" ok',
  "password='a''SECRET'": 'password=$_mask',
  'password="SECRET': 'password="$_mask"',
  'password: a, b: SECRET': 'password: $_mask',
  '{"user":"bob","password":"SECRET","n":1}':
      '{"user":"bob","password":"$_mask","n":1}',
  '{"password": 1234, "n": 1}': '{"password": "$_mask", "n": 1}',
  '{"credentials":{"a":["}","SECRET"]},"n":1}':
      '{"credentials":"$_mask","n":1}',
  '{"tokens":["SECRET","x"],"n":1}': '{"tokens":"$_mask","n":1}',
  '{"pass,word":"SECRET"}': '{"pass,word":"$_mask"}',
  '{\n  "password":\n    "SECRET"\n}': '{\n  "password":\n    "$_mask"\n}',
  "{'password': 'SECRET', 'n': 1}": "{'password': '$_mask', 'n': 1}",
  r'"{\"password\":\"a\\\"SECRET\",\"n\":1}"':
      '"{\\"password\\":\\"$_mask\\",\\"n\\":1}"',
  '{user: bob, password: SECRET}': '{user: bob, password: $_mask',
  '{tokens: [a, SECRET], n: 1}': '{tokens: $_mask',
  'GET https://a.b/c?token=SECRET&page=2 200':
      'GET https://a.b/c?token=$_mask&page=2 200',
  'https://a.b/c?page=2&access_token=SECRET#top':
      'https://a.b/c?page=2&access_token=$_mask#top',
  'https://a.b/?next=https%3A%2F%2Fc.d%3Ftoken%3DSECRET&n=1':
      'https://a.b/?next=https%3A%2F%2Fc.d%3Ftoken%3D$_mask&n=1',
  'postgres://bob:SECRET@db:5432/app': 'postgres://$_mask@db:5432/app',
  'postgres://bob:x/SECRET@db/app': 'postgres://$_mask@db/app',
  'https://bob:a@SECRET@db/app': 'https://$_mask@db/app',
  'https://SECRET@github.com/a': 'https://$_mask@github.com/a',
  'connect 1001:9SECRET@db': 'connect 1001:$_mask@db',
  'POST /login Authorization: Bearer SECRET x':
      'POST /login Authorization: $_mask',
  'Authorization: Digest username="bob", response="SECRET"':
      'Authorization: $_mask',
  'Cookie: a=1; b=SECRET; c=3\nHost: a.b': 'Cookie: $_mask\nHost: a.b',
  'Set-Cookie: sid=SECRET; Path=/': 'Set-Cookie: $_mask',
  'GET https://a.b/c cookie: sid=SECRET': 'GET https://a.b/c cookie: $_mask',
  'sent Bearer SECRET to bob': 'sent Bearer $_mask to bob',
  'login --password SECRET --user bob': 'login --password $_mask --user bob',
  '-----BEGIN PRIVATE KEY-----\nSECRET\n-----END PRIVATE KEY-----\nok':
      '-----BEGIN PRIVATE KEY-----$_mask-----END PRIVATE KEY-----\nok',
  'private_key: -----BEGIN PRIVATE KEY-----\nSECRET\n'
          '-----END PRIVATE KEY-----\nok':
      'private_key: $_mask\nok',
  '-----BEGIN NOTE password: SECRET': '-----BEGIN NOTE password: $_mask',
  'token:': 'token:$_mask',
};

class _Console extends ConsoleOutput {
  _Console(this.lines) : super(sanitizer: _sanitizer);
  final List<String> lines;
  @override
  void Function(String) get writeMessage => lines.add;
}

/// Everything the package can produce from [text] and [metadata].
Iterable<String> _outputs(String text, Map<String, dynamic> metadata) sync* {
  final entry = LogEntry(
    name: text,
    id: text,
    message: text,
    level: LogLevel.error,
    timestamp: DateTime.utc(2026),
    metadata: metadata,
  );
  final group = LogGroup(id: text, title: text, description: text);
  yield _sanitizer.sanitizeText(text);
  yield jsonEncode(_sanitizer.sanitizeJson(metadata));
  yield jsonEncode(_sanitizer.sanitizeEntry(entry).toJson());
  final safe = _sanitizer.sanitizeGroup(group);
  yield '${safe.id}${safe.title}${safe.description}';

  final lines = <String>[];
  for (final output in [
    _Console(lines),
    for (final pretty in [true, false])
      JsonOutput(
        prettyPrint: pretty,
        sanitizer: _sanitizer,
        writer: lines.add,
      ),
  ]) {
    MZLogger(output: output, onError: (error, _) => fail('$error'))
      ..logEntry(entry)
      ..startGroup(group)
      ..logEntry(entry, groupId: group.id)
      ..completeGroup(group.id)
      ..dispose();
  }
  expect(lines, hasLength(6));
  yield* lines;
}

void main() {
  group('secret names', () {
    for (final key in _secretKeys) {
      test('"$key" is masked as a field and in text', () {
        expect(_sanitizer.sanitizeJson({key: 'hunter2'}), {key: _mask});
        for (final text in ['$key: hunter2', 'x; $key=hunter2']) {
          expect(_sanitizer.sanitizeText(text), endsWith(_mask));
          expect(_sanitizer.sanitizeText(text), isNot(contains('hunter2')));
        }
      });
    }
  });

  group('harmless names', () {
    for (final key in _harmlessKeys) {
      test('"$key" is kept as a field and in text', () {
        expect(_sanitizer.sanitizeJson({key: 'banana'}), {key: 'banana'});
        for (final text in ['$key: banana', 'x; $key=banana']) {
          expect(_sanitizer.sanitizeText(text), text);
        }
      });
    }
  });

  group('text', () {
    for (final MapEntry(key: source, value: expected) in _texts.entries) {
      test('masks ${jsonEncode(source)}', () {
        final masked = _sanitizer.sanitizeText(
          source.replaceAll('SECRET', 'hunter2'),
        );
        expect(masked, expected);
        expect(_sanitizer.sanitizeText(masked), masked, reason: 'twice');
      });
    }

    for (final text in _harmlessTexts) {
      test('keeps ${jsonEncode(text)}', () {
        expect(_sanitizer.sanitizeText(text), text);
      });
    }

    test('masked JSON stays JSON', () {
      final masked = _sanitizer.sanitizeText(
        jsonEncode({
          'password': r'a"b\',
          'pin': -1.5e3,
          'tokens': ['}', null],
          'secret': null,
          'user': 'bob',
        }),
      );
      expect(jsonDecode(masked), {
        'password': _mask,
        'pin': _mask,
        'tokens': _mask,
        'secret': _mask,
        'user': 'bob',
      });
    });

    test('the mask does not reveal the length of the value', () {
      for (final form in ['pin: S', 'pin=S', '{"pin":"S"}', 'a://S@b']) {
        final masked = {
          for (final secret in ['x', 'x' * 500])
            _sanitizer.sanitizeText(form.replaceAll('S', secret)),
        };
        expect(masked, hasLength(1), reason: form);
      }
    });
  });

  test('a secret inside a map key is masked', () {
    expect(
      _sanitizer.sanitizeJson({
        'https://a.b/?token=hunter2': 1,
        'password=hunter2': 1,
      }),
      {'https://a.b/?token=$_mask': _mask, 'password=$_mask': _mask},
    );
  });

  test('entries stay apart when their keys are the same once masked', () {
    final once = _sanitizer.sanitizeJson({
      'https://a.b/?token=one': {'a?pin=1': 1, 'a?pin=2': 2},
      'GET a?token=one': 1,
      'GET a?token=$_mask (4)': 2,
      'GET a?token=two': 3,
      'n': [
        {'a?id=1&pin=1': 1, 'a?id=1&pin=2': 2},
      ],
    });
    expect(once, {
      'https://a.b/?token=$_mask': _mask,
      'GET a?token=$_mask': _mask,
      'GET a?token=$_mask (4)': _mask,
      'GET a?token=$_mask (5)': _mask,
      'n': [
        {'a?id=1&pin=$_mask': _mask, 'a?id=1&pin=$_mask (2)': _mask},
      ],
    });
    expect(_sanitizer.sanitizeJson(once), once);
  });

  group('configured names', () {
    test('replace the defaults', () {
      const sanitizer = LogSanitizer(sensitiveFields: {'Home Address'});
      expect(
        sanitizer.sanitizeJson({'user.home_address': 'x', 'password': 'y'}),
        {'user.home_address': _mask, 'password': 'y'},
      );
      expect(sanitizer.sanitizeText('homeAddress: x'), 'homeAddress: $_mask');
      expect(sanitizer.sanitizeText('password: y'), 'password: y');
    });
    test('extend the defaults, harmless names included', () {
      const sanitizer = LogSanitizer(
        sensitiveFields: {
          ...LogSanitizer.defaultSensitiveFields,
          'salary',
          'monkey',
        },
      );
      expect(
        sanitizer.sanitizeJson({
          'baseSalary': 1,
          'monkey': 1,
          'apiKey': 1,
          'primaryKey': 1,
        }),
        {
          'baseSalary': _mask,
          'monkey': _mask,
          'apiKey': _mask,
          'primaryKey': 1,
        },
      );
    });
    test('without a letter or digit are rejected', () {
      const sanitizer = LogSanitizer(sensitiveFields: {'--'});
      expect(() => sanitizer.sanitizeText('a: b'), throwsArgumentError);
    });
  });

  test('work grows with the length of the text only', () {
    const sanitizer = LogSanitizer(
      maxStringCodeUnits: 2000000,
      maxTotalCodeUnits: 2000000,
    );
    int micros(String part, int length) {
      final text = 'x:${part * (length ~/ part.length)}: "password": {';
      final watch = Stopwatch()..start();
      sanitizer.sanitizeText(text);
      return watch.elapsedMicroseconds;
    }

    for (final part in [
      'a', ' ', 'a:', '":', "'\":", '":a\':', ':', '=', 'a@', '@a:', 'a:b@ ',
      '-----BEGIN ', '{', '"', r'\', r'\":', 'a://', 'x://u:', '%3D', '--key ',
      'bearer ', 'key ', '1:', 'aA', '?token=a&', 'password=a\n', '"key":1,',
      '"key":[],', 'primary_key_', '\n', //
    ]) {
      // Sixteen times the text: linear work takes about 16 times as long and
      // quadratic work 256 times. Noise only ever adds time, so retry.
      var ratio = double.infinity;
      for (var attempt = 0; attempt < 5 && ratio > 64; attempt++) {
        micros(part, 62500);
        ratio = min(
          ratio,
          micros(part, 1000000) / max(1, micros(part, 62500)),
        );
      }
      expect(ratio, lessThan(64), reason: jsonEncode(part));
    }
  });

  test('a secret never survives random surroundings', () {
    // Both ends of a secret are searched for: a value cut short leaks its tail.
    const head = 'zQ7hunter';
    const tail = 'hunter2Zq';
    const noise = [
      'user: bob', 'n=1', 'GET https://a.b/c?x=1', '{', '}', '[', ']', '"',
      "'", r'\', ',', ';', '&', '?', ':', '=', '@', ' ', '\n', '10:41:07',
      'Pressed key: Enter', 'monkey', 'a@b.c', '://', '--', '%3D', '`', //
    ];
    for (final seed in fuzzSeeds(3000)) {
      final random = Random(seed);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      String some(List<String> parts, String between) => [
        for (var i = random.nextInt(6); i > 0; i--) pick(parts),
      ].join(between);

      final key = pick(_secretKeys);
      final middle = some(r''' ,;:="'{}[]&?@\/#%$`-'''.split(''), '');
      final secret = '$head$middle$tail';
      final encoded = Uri.encodeComponent(secret);
      final json = {
        'user': 'bob',
        key: pick<Object?>([
          secret,
          'x"y $secret',
          [secret],
          {'a': secret},
        ]),
        'n': random.nextInt(9),
      };
      final pair = pick([
        '$key: $secret',
        '$key=$secret',
        '$key = a b $secret',
        '$key: a, b: $secret',
        '$key: ${jsonEncode(secret)}',
        jsonEncode(json),
        jsonEncode(jsonEncode(json)),
        const JsonEncoder.withIndent('  ').convert(json),
        '$json',
        'https://a.b/c?x=1&${Uri.encodeComponent(key)}=$encoded&y=2',
        'db://bob:$encoded@host/x',
        'Authorization: Basic $secret',
        'Cookie: a=b; c=$secret',
      ]);
      final text = [
        some(noise, ' '),
        pair,
        some(noise, ' '),
      ].join(pick([' ', '\n']));
      for (final output in _outputs(text, {
        'note': text,
        'list': [
          text,
          {key: secret},
        ],
        ...json,
      })) {
        expect(
          output,
          isNot(anyOf(contains(head), contains(tail))),
          reason: 'seed $seed, text ${jsonEncode(text)}',
        );
      }
    }
  });
}

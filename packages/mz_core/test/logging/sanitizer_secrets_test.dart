// Which names are secret, and which text beside them is masked.
import 'dart:convert';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';
import '../_growth/growth.dart';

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
  'Token refreshed at 9:41:07.250 by bob',
  'Session lasted 0:12:33.000125, then 10:41:07.',
  'Password changed 2026-01-01 10:41 and 2026-01-01T10:41:07+02:00',
  'Session http://token-service:65535/a and "https://[::1]:80".',
  'mailto:bob@example.com wrote to ann@example.com',
  'https://medium.com/@bob and https://example.com:443/@bob',
  'package:mz_core/src/a.dart 12:7 new A',
  'Opened the session at http://[fe80::1]/x and http://[2001:db8::1]:443.',
  'Session on http://[1:2:3:4:5:6:7:8]',
  '#0 Token.parse (package:app/auth/token.dart:12:5)',
  '#1 main (file:///srv/session/main.dart:12:5)',
  'at login (http://localhost:80/session.js:10:5)\nat key.js:1:2',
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
  'ann@a.b,https://SECRET@db': 'ann@a.b,https://$_mask@db',
  'mailto:ann@a.b,https://SECRET@db': 'mailto:ann@a.b,https://$_mask@db',
  'https://a.b/@ann;db://bob:SECRET@db': 'https://a.b/@ann;db://$_mask@db',
  'http://a.b/x;bob:SECRET@db': 'http://a.b/x;bob:$_mask@db',
  'a?token=x;pin="y SECRET";n=1': 'a?token=$_mask"$_mask";n=1',
  'a?token=x;pin: y SECRET': 'a?token=$_mask $_mask',
  'a?token=x;pin y: SECRET': 'a?token=$_mask y: $_mask',
  'a?token=x;--pin SECRET b': 'a?token=$_mask $_mask b',
  'https://a.b,pin:1@2 SECRET': 'https://$_mask',
  'bob:a@b;pin:c@d SECRET': 'bob:$_mask',
  'password://SECRET': 'password:$_mask',
  'url%3Dhttps://SECRET@db/a': 'url%3Dhttps://$_mask@db/a',
  'Session at https://SECRET:x@db/a': 'Session at https://$_mask@db/a',
  '{"url":"a?token=SECRET==","n":1}': '{"url":"a?token=$_mask","n":1}',
  'connect 1001:9SECRET@db': 'connect 1001:$_mask@db',
  // A digit after a colon makes neither a port nor a time.
  'password 1:7654321': 'password 1:$_mask',
  'password 2T1:7654321': 'password 2T1:$_mask',
  'pin 10:41': 'pin 10:$_mask',
  'pin 10:41:07': 'pin 10:$_mask',
  'pin for bob 10:41': 'pin for bob 10:$_mask',
  'pin for bob 10:4107': 'pin for bob 10:$_mask',
  'pin for bob 10:41:0733': 'pin for bob 10:$_mask',
  'pin for bob 10:61:07': 'pin for bob 10:$_mask',
  'pin - "10:41:07"': 'pin - "10:$_mask',
  'key at 10:41:07:aa:bb': 'key at 10:$_mask',
  'pin 1://SECRET': 'pin 1:$_mask',
  'url=https://a.b/x,password:7654321': 'url=https://a.b/x,password:$_mask',
  'https://a.b/login;password:7654321': 'https://a.b/login;password:$_mask',
  'https://a.b,password:4321': 'https://a.b,password:$_mask',
  'http://a.b/token:4321': 'http://a.b/token:$_mask',
  'http://a.b:80/token:4321': 'http://a.b:80/token:$_mask',
  'http://token:7654321': 'http://token:$_mask',
  'http://token:65536/': 'http://token:$_mask',
  'https://bob:7654321/x@db/app': 'https://$_mask@db/app',
  'https://bob:65536/x@db/app': 'https://$_mask@db/app',
  'https://bob:SECRET@token-db:80/a': 'https://$_mask@token-db:80/a',
  // What follows a value belongs to it unless its syntax says otherwise.
  '{"password":"a" "SECRET"}': '{"password":"$_mask"',
  '{"password":"a" SECRET}': '{"password":"$_mask"',
  '{"password":12 SECRET}': '{"password":"$_mask"',
  '{"password": 1,234,567}': '{"password": "$_mask"',
  '{"password": "SECRET" , "n":1}': '{"password": "$_mask" , "n":1}',
  'password: "a" "SECRET"': 'password: $_mask',
  'passwords: "a", "SECRET"': 'passwords: $_mask',
  'password: "SECRET", user: bob': 'password: "$_mask", user: bob',
  'password: "SECRET",\nuser: bob': 'password: "$_mask",\nuser: bob',
  'login (user=bob,--password SECRET x)':
      'login (user=bob,--password $_mask x)',
  'login --password "SECRET" "bob"': 'login --password "$_mask" "bob"',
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
  '-----BEGIN KEY\nSECRET': '-----BEGIN KEY\n$_mask',
  '-----BEGIN key=SECRET-----\na\n-----END KEY-----\nok':
      '-----BEGIN $_mask-----END KEY-----\nok',
  'token:': 'token:$_mask',
  // An option in a printed list, whose value ends at the next comma.
  'run args: [login, --user, bob, --password, SECRET, --verbose]':
      'run args: [login, --user, bob, --password, $_mask, --verbose]',
  '[--password, my SECRET phrase, -v]': '[--password, $_mask, -v]',
  '[login, --password, SECRET]': '[login, --password, $_mask',
  '["--password","SECRET","-v"]': '["--password","$_mask","-v"]',
  "['--password', 'a, SECRET', 'x']": "['--password', '$_mask', 'x']",
  r'{"a":"[\"--password\",\"SECRET\",\"-v\"]"}':
      r'{"a":"[\"--password\",\"'
      '$_mask'
      r'\",\"-v\"]"}',
  '--password; SECRET': '--password; $_mask',
  '--password? SECRET': '--password? $_mask',
  '--password& SECRET x': '--password& $_mask x',
  '--password} SECRET': '--password} $_mask',
  '--password,SECRET': '--password,$_mask',
  '"--password" "SECRET" x': '"--password" "$_mask" x',
  '["--password" , "SECRET" , "-v"]': '["--password" , "$_mask" , "-v"]',
  "['--password' ,'SECRET','-v']": "['--password' ,'$_mask','-v']",
  '[--password , my SECRET phrase, -v]': '[--password , $_mask, -v]',
  '--password ,SECRET x': '--password $_mask x',
  // A value that only ends at a blank can be the name of the next one.
  'Bearer token: SECRET': 'Bearer $_mask $_mask',
  'Bearer token = SECRET': 'Bearer $_mask = $_mask',
  'Bearer token for bob: SECRET': 'Bearer $_mask for bob: $_mask',
  'Bearer bob: SECRET': 'Bearer $_mask $_mask',
  '--password bob : SECRET': '--password $_mask : $_mask',
  'Bearer\ntoken: SECRET': 'Bearer\n$_mask $_mask',
  'password: a, token: \n  SECRET': 'password: $_mask\n  $_mask',
  '--token = SECRET': '--token = $_mask',
  '--token : SECRET x': '--token : $_mask',
  '--password --token SECRET x': '--password $_mask $_mask x',
  'token%3Dpassword: SECRET': 'token%3D$_mask $_mask',
  '?auth=Bearer SECRET x': '?auth=$_mask $_mask x',
  'sent Bearer SECRET to bob at 10:41': 'sent Bearer $_mask to bob at 10:41',
  // A line break or tab in a JSON string, or what looks like one.
  r'{"msg":"login ok\npin: SECRET"}':
      r'{"msg":"login ok\npin: '
      '$_mask',
  r'"{\"msg\":\"a\\r\\n\\tsid=SECRET\"}"':
      r'"{\"msg\":\"a\\r\\n\\tsid='
      '$_mask',
  r'{"msg":"a\n--password SECRET -v"}':
      r'{"msg":"a\n--password '
      '$_mask -v"}',
  r'{"msg":"--password\n\"a SECRET\" -v"}':
      r'{"msg":"--password\n\"'
      '$_mask'
      r'\" -v"}',
  r'{"msg":"Bearer\nSECRET ok"}':
      r'{"msg":"Bearer\n'
      '$_mask ok"}',
  r'C:\token: SECRET':
      r'C:\token: '
      '$_mask',
  // An option with something before it can be a part of a longer name.
  r'a\n--password for bob: SECRET':
      r'a\n--password '
      '$_mask bob: $_mask',
  '(--password for bob): SECRET': '(--password $_mask bob): $_mask',
  // Delimiters and brackets that belong to a name.
  'DB_PASSWORD ?= SECRET': 'DB_PASSWORD ?= $_mask',
  'password?: SECRET': 'password?: $_mask',
  '{{password}}: SECRET': '{{password}}: $_mask',
  r'${password}: SECRET': '\${password}: $_mask',
  'password (bob, admin): SECRET': 'password (bob, admin): $_mask',
  'password ((a, b), {c}) = SECRET': 'password ((a, b), {c}) = $_mask',
  // When only "user" names the value, that is itself a part of a name.
  '(token, user)="password" for bob: SECRET':
      '(token, user)="$_mask" for bob: $_mask',
  // Not the harmless "public key".
  '(public, key): SECRET': '(public, key): $_mask',
  // Values of several parts or lines.
  'password = "abc" + "SECRET"': 'password = $_mask',
  r'--password a\ SECRET b': '--password $_mask b',
  '--password \\\n  SECRET b': '--password $_mask b',
  'password: |\n  a\n\n  SECRET\nuser: bob': 'password: $_mask\nuser: bob',
  'db:\n  password: >-\n    a: 1\n    SECRET\n  user: bob':
      'db:\n  password: $_mask\n  user: bob',
  'passwords:\n  - a\n  - SECRET\nuser: bob': 'passwords:\n  $_mask\nuser: bob',
  'passwords:\n- a\n- SECRET\nuser: bob': 'passwords:\n$_mask\nuser: bob',
  'passwords:\n- a: 1\n  b: SECRET\n\n-\n  SECRET\nuser: bob':
      'passwords:\n$_mask\nuser: bob',
  'passwords: # both\n- a\n- SECRET\nuser: bob': 'passwords: $_mask\nuser: bob',
  'password: |  # for: bob\n  a\n  SECRET\nuser: bob':
      'password: $_mask\nuser: bob',
  'password: # none\nuser: bob': 'password: $_mask\nuser: bob',
  'passwords:\n# both\n- a\n\n# last\n- SECRET\n# user\nuser: bob':
      'passwords:\n$_mask\n# user\nuser: bob',
  'password:\n#SECRET\nuser: bob': 'password:\n$_mask\nuser: bob',
  'password: |\n  #SECRET\nuser: bob': 'password: $_mask\nuser: bob',
  '- password: |\n    a\n    # SECRET\n  user: bob':
      '- password: $_mask\n  user: bob',
  'passwords: !!seq\n- a\n- SECRET\nuser: bob': 'passwords: $_mask\nuser: bob',
  'password: !vault |\n  a\n  SECRET\nuser: bob': 'password: $_mask\nuser: bob',
  'password: &a !b # c\n  SECRET\nuser: bob': 'password: $_mask\nuser: bob',
  // A name in a comment between the lines can have more of them.
  'password: # c\n# token:\n    a\n- SECRET\nuser: bob':
      'password: $_mask\nuser: bob',
  '  passwords:\n# token:\n    - a\n  SECRET\nuser: bob':
      '  passwords:\n$_mask\nuser: bob',
  // A tag or an anchor before a value of several lines that has an end.
  'password: !!str "a\n  SECRET"\nuser: bob': 'password: "$_mask"\nuser: bob',
  'password: !x "a" SECRET\nuser: bob': 'password: $_mask\nuser: bob',
  'password: &x "a", SECRET': 'password: $_mask',
  "password: &a !!str 'a\n\n  SECRET'\nuser: bob":
      "password: '$_mask'\nuser: bob",
  'secrets: !vault {a: b,\n  c: SECRET}\nuser: bob':
      'secrets: $_mask\nuser: bob',
  'secrets: &c [\n  SECRET\n]\nuser: bob': 'secrets: $_mask\nuser: bob',
  'password: !!str\n  "SECRET"\nuser: bob': 'password: $_mask\nuser: bob',
  // The line behind a tagged value can hold a further name.
  'password: !x "a", private_key: -----BEGIN KEY-----\nSECRET\n'
          '-----END KEY-----\nuser: bob':
      'password: $_mask\nuser: bob',
  'password: &x "a", token: "b\n  SECRET"\nuser: bob':
      'password: $_mask\nuser: bob',
  "password: !!str 'a' --token 'b\n SECRET'\nuser: bob":
      'password: $_mask\nuser: bob',
  'password: !x "a" token=\$(cat <<A\nSECRET\nA\n)\nuser: bob':
      'password: $_mask\nuser: bob',
  // Commands in a shell script, with here-documents in them.
  'PASSWORD=\$(\n  echo SECRET\n)\nuser=bob': 'PASSWORD=$_mask\nuser=bob',
  'token:\n  \$(cat <<EOF\nSECRET\nEOF\n)\nuser: bob':
      'token:\n  $_mask\nuser: bob',
  'token:\n  a\n  apiKey=\$(cat <<EOF\nSECRET\nEOF\n)\nuser: bob':
      'token:\n  $_mask\nuser: bob',
  'token: |\n  a \$(b)\n  SECRET\nuser: bob': 'token: $_mask\nuser: bob',
  'PASSWORD="\$(cat <<EOF\na "b" c\nSECRET\nEOF\n)"\nuser=bob':
      'PASSWORD="$_mask"\nuser=bob',
  'PASSWORD="\$(cat <<EOF\na "\nSECRET\nEOF\n)"\nuser=bob':
      'PASSWORD="$_mask"\nuser=bob',
  'mysql --password "\$(cat <<EOF\na "b" c\nSECRET\nEOF\n)" -v':
      'mysql --password "$_mask" -v',
  'mysql --password=\$(cat <<EOF\na)\nSECRET\nEOF\n)\nuser=bob':
      'mysql --password=$_mask\nuser=bob',
  'mysql --password a\$(cat <<EOF\nSECRET\nEOF\n)b -v':
      'mysql --password $_mask -v',
  'PASSWORD=\$(cat <<A - <<B\na\nA\nSECRET\nB\n)\nuser=bob':
      'PASSWORD=$_mask\nuser=bob',
  'PASSWORD=\$(cat <<"END OF"\nEND\nSECRET\nEND OF\n)\nuser=bob':
      'PASSWORD=$_mask\nuser=bob',
  "PASSWORD=\$(cat <<'A'\\!\nA\nSECRET\nA!\n)\nuser=bob":
      'PASSWORD=$_mask\nuser=bob',
  'PASSWORD=\$(cat <<-EOF-1\n\tEOF)\n\tSECRET\n\tEOF-1\n)\nuser=bob':
      'PASSWORD=$_mask\nuser=bob',
  'run: |\n  TOKEN=\$(cat <<EOF\n  a)\n  SECRET\n  EOF\n  )\n  user=bob':
      'run: |\n  TOKEN=$_mask\n  user=bob',
  'PASSWORD=\$(cat <<<")" # )\necho SECRET)\nuser=bob':
      'PASSWORD=$_mask\nuser=bob',
  "PASSWORD=\$(echo ')' `echo ')'` \\) (a)\necho SECRET)\nuser=bob":
      'PASSWORD=$_mask\nuser=bob',
  'PIN=\$((1 << 2))\nuser=bob': 'PIN=$_mask\nuser=bob',
  'PASSWORD="a\$(echo "b" "\$(c)")SECRET"\nuser=bob':
      'PASSWORD="$_mask"\nuser=bob',
  'PASSWORD=\$(cat <<EOF\nSECRET\nuser=bob': 'PASSWORD=$_mask',
  'token = " cookie: <(cat <<EOF\na "b" "\nSECRET\nEOF\n)\nuser=bob':
      'token = $_mask\nuser=bob',
  'mysql --password=<(cat <<EOF\nSECRET\nEOF\n)\nuser=bob':
      'mysql --password=$_mask\nuser=bob',
  // An option that reads the value from the input.
  'login --password-stdin <<EOF\nSECRET\nEOF\nuser=bob':
      'login --password-stdin $_mask\nuser=bob',
  "login --password-stdin <<-'E F'\n\tSECRET\n\tE F\nuser=bob":
      'login --password-stdin $_mask\nuser=bob',
  'login --password-stdin <<EOF\nSECRET\nuser=bob':
      'login --password-stdin $_mask',
  'login --password-stdin <<< "a SECRET" && whoami':
      'login --password-stdin <<< "$_mask" && whoami',
  'login --password-stdin <<<SECRET && whoami':
      'login --password-stdin <<<$_mask && whoami',
  // Strings without anything between them are one.
  "password: 'it''s\n  SECRET'\nuser: bob": 'password: $_mask\nuser: bob',
  "password: !x 'it''s\n  SECRET'\nuser: bob": 'password: $_mask\nuser: bob',
  "password='a'\"'\"'b\nSECRET'\nuser=bob": 'password=$_mask\nuser=bob',
  "run 'password: 'SECRET'' as bob\nuser: bob":
      "run 'password: $_mask\nuser: bob",
  // The quote that ends a string can begin the one of a name in it.
  "session: ' token: '''\nSECRET'''\nuser: bob": 'session: $_mask\nuser: bob',
  "session: ' token: \"a'\"\"\nSECRET\"\nuser: bob":
      'session: $_mask\nuser: bob',
  // What only looks like the start of a heredoc or a stack trace.
  'secrets:\n  - cat <<EOF\n    a\n    EOF\n  - SECRET\nuser: bob':
      'secrets:\n  $_mask\nuser: bob',
  'password:\n  at SECRET app.js:1:1\nuser: bob':
      'password:\n  $_mask\nuser: bob',
  'token: <<YOUR_TOKEN>>\nuser: bob': 'token: $_mask\nuser: bob',
  '--token <<YOUR_TOKEN>>\nuser: bob': '--token $_mask\nuser: bob',
  'key: 1 << shift\nuser: bob': 'key: $_mask\nuser: bob',
  'password: """a\nSECRET': 'password: "$_mask"',
  '- token: |2\n     a\n    SECRET\n  user: bob':
      '- token: $_mask\n  user: bob',
  '- password:\n  - a\n  SECRET\n- user: bob':
      '- password:\n  $_mask\n- user: bob',
  '- password:\n a\n - SECRET\n- user: bob':
      '- password:\n $_mask\n- user: bob',
  'password:\nSECRET\n- user: bob': 'password:\n$_mask\n- user: bob',
  // The other items of its own list do not belong to an empty value.
  '- token:\n- host: a\n- port: 80': '- token:\n$_mask\n- port: 80',
  '  - token: |\n  - host: a\n': '  - token: $_mask\n  - host: a\n',
  // What a line that ends with a colon has below it.
  'token at 10:41:07:\n  a\n  SECRET\nuser: bob':
      'token at 10:$_mask\n  $_mask\nuser: bob',
  'Session token 10:41: \r\n\r\nSECRET\r\nok':
      'Session token 10:$_mask\r\n\r\n$_mask\r\nok',
  'token 2026-01-01T10:41:07Z:\npin 1:2:\nSECRET\nok':
      'token 2026-01-01T10:$_mask\n$_mask\n$_mask\nok',
  'session https://a.b:443:\n"SECRET"': 'session https://a.b:$_mask\n"$_mask"',
  'token.dart:12:5:\n  SECRET': 'token.dart:$_mask\n  $_mask',
  'token 10:41:\n"password" for bob: SECRET':
      'token 10:$_mask\n"$_mask" for bob: $_mask',
  'Authorization: Basic SECRET=\nHost: a.b': 'Authorization: $_mask\nHost: a.b',
  'password: |\n  a:\nuser: bob': 'password: $_mask\nuser: bob',
  'password = """\na "b" SECRET\nSECRET"""\nuser = 1':
      'password = "$_mask"\nuser = 1',
  "password = '''\nit's\nSECRET\n'''\nuser = 1":
      "password = '$_mask'\nuser = 1",
  r'"password = \"\"\"\"a\"\nSECRET\"\"\", user = 1"':
      r'"password = \"'
      '$_mask'
      r'\", user = 1"',
  'password: "", user: bob': 'password: "$_mask", user: bob',
  // A sensitive name before a position or address does not hide it, but what
  // follows is a value.
  'token.dart:12:5: SECRET': 'token.dart:$_mask',
  'pin http://[4711:0815]/': 'pin http://[4711:$_mask',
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

    test('masks the value only in JSON inside JSON strings', () {
      for (final value in [
        'a"b, c',
        -12,
        null,
        [1, 'x'],
        <String, int>{},
      ]) {
        Object? json = {
          'user': 'bob',
          'password': value,
          'status': 500,
          'message': 'disk full',
        };
        Object? masked = {...json as Map, 'password': _mask};
        for (final indent in [null, '  ', '\t', '  ']) {
          final encoder = JsonEncoder.withIndent(indent);
          json = {'body': encoder.convert(json), 'n': 1};
          masked = {'body': encoder.convert(masked), 'n': 1};
          final text = encoder.convert(json);
          expect(_sanitizer.sanitizeText(text), encoder.convert(masked));
        }
      }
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

  test('entries with the same masked key do not slow each other down', () {
    Map<String, dynamic> json(int entries) => {
      // Takes the positions that the later keys would get.
      for (var i = 0; i < entries; i++) 'a?pin=$_mask (${entries + 1 + i})': 1,
      for (var i = 0; i < entries; i++) 'a?pin=$i': 1,
    };
    final whole = json(4000);
    final piece = json(4000 ~/ 200);
    expect(_sanitizer.sanitizeJson(whole), hasLength(8000));
    expectLinear(
      inOnePiece: () => _sanitizer.sanitizeJson(whole),
      inSmallPieces: () {
        for (var i = 0; i < 200; i++) {
          _sanitizer.sanitizeJson(piece);
        }
      },
    );
  });

  group('work grows with the length of the text only', () {
    const length = 80000;
    const sanitizer = LogSanitizer(maxStringCodeUnits: 1 << 20);
    String textOf(String part, int length) =>
        'x:${part * (length ~/ part.length)}: "password": {';

    void expectLinearText(
      String Function(int length) textOf,
      int length, {
      int pieces = 200,
    }) {
      final whole = textOf(length);
      final piece = textOf(length ~/ pieces);
      expectLinear(
        inOnePiece: () => sanitizer.sanitizeText(whole),
        inSmallPieces: () {
          for (var i = 0; i < pieces; i++) {
            sanitizer.sanitizeText(piece);
          }
        },
      );
    }

    for (final part in [
      'a', ' ', 'a:', '":', "'\":", '":a\':', ':', '=', 'a@', '@a:', 'a:b@ ',
      '-----BEGIN ', '{', '"', r'\', r'\":', 'a://', 'x://u:', '%3D', '--key ',
      'bearer ', 'key ', '1:', 'aA', '?token=a&', 'password=a\n', '"key":1,',
      '"key":[],', 'primary_key_', '\n', 'at 10:41:07 ', 'key 10:41:07 ',
      '- 10:41:07 ', 'a://b@c:80/', 'a://b:c', 'mailto:@', '?key=;', ';key=',
      '?key=a;key="b"', '"key":"a" ', 'key="a", ', '(--key ', '1,',
      '10:41:07"', '"10:41:07"|', '10:41:07|', '1:23:45,', '--key,', '--key,"',
      '--key;', '(,key)={', '(,key)=-----BEGIN ------', '"=?', '(key)=', '(=',
      '"(key)":', "key='(", r'key=\"', 'key:\n ', 'key:|\n  a\n', '[::1]',
      'http://[::1]', '.dart:1:2', 'package:a.', 'Bearer key ', 'key%3D', //
      'key a:\n', r'\n', r'\npin: ', r'--key\n', 'key:\n#a\n', '# key:\n',
      '#key=\n', 'key: !a\n', 'key: &a ', '!a ', ' # key:\n', 'key:!',
      'key:\n # a\n# b\n', ' key:\n# key:\n  a\n', r'key=$(', r'key="$(',
      r'key=$() ', r'key="$()" ', r'key=a key="$()" ', r'--key $() ',
      r'key=$(<<A <<"', r'key=$( #', 'key=\$()\n', 'key=\$(<<A\n',
      'key: !key: ', '&key: "', "key='a'", "key='a''", "key=''", "'key='''",
      '--key <<A\n', '--key <<A\nA\n', '--key <<<', 'key=<(', //
    ]) {
      test(jsonEncode(part), () {
        expectLinearText((length) => textOf(part, length), length);
        // Each of them can ask for the same long line behind them.
        for (final run in ['a', ' ']) {
          expectLinearText(
            (length) => '${textOf(part, length)}${run * length}a',
            length ~/ 2,
          );
        }
      });
    }

    for (final (name, textOf, length) in <(String, String Function(int), int)>[
      (
        'quotes behind long escapes',
        (n) => '"key":"a",${r'\' * n}"${r'\' * n}\'${'a' * n}',
        4 * length,
      ),
      (
        'containers with one end before a long line',
        (n) => '${'"key":{' * n}${'}' * n}${' ' * n}a',
        length ~/ 4,
      ),
      ('names in one command', (n) => r'$((Bearer ))' * n, length ~/ 8),
      ('names in commands', (n) => r'$(?token=Bearer ))' * n, length ~/ 8),
      ('options in commands', (n) => r'$())$(--password ' * n, length ~/ 8),
      (
        'names in a comment above a long line',
        (n) => '${'key: #' * n}\n${'a' * n}',
        length ~/ 8,
      ),
    ]) {
      test(name, () => expectLinearText(textOf, length));
    }

    test('names below each other', () {
      String textOf(int depth) =>
          [for (var i = 0; i < depth; i++) '${' ' * i}key:\n'].join();
      final whole = textOf(800);
      final piece = textOf(20);
      expectLinear(
        inOnePiece: () => sanitizer.sanitizeText(whole),
        inSmallPieces: () {
          for (var i = 0; i < whole.length ~/ piece.length; i++) {
            sanitizer.sanitizeText(piece);
          }
        },
      );
    });

    // One long run after, before and everywhere inside of what ends a value.
    for (final ending in [
      '"key":"a","b":1',
      r'\"key\":\"a\",\"b\"',
      '"key":12,"b":true',
      '"key":{"a":[1]},"b"',
      'key: [a], b',
      'key="a", "b" x',
      "key='a' + 'b'",
      'key=a, b: c',
      'key (a, b) "c": d',
      '--key "a" b',
      '["--key","a" , "b"]',
      '[--key, a, b]',
      'Bearer a: b',
      '?a=1&key=b&c',
      'key: |\n  a\nb',
      'key: # a\n- b\n- c\nd',
      '- key:\n- a\n  b',
      'key: !a &b\n- a\n# c\n- d\ne',
      'key 10:41:07:\n  a\nb',
      r'"a\nkey: b\n--key c d',
      'key="""a""" b',
      'key: -----BEGIN KEY-----\na\n-----END KEY-----\nb',
      'x://a:b@c:80/d',
      'key 10:41:07, a: b',
      'package:a/key.dart:1:2 b',
    ]) {
      for (final run in [' ', '\t', '1', 'a', '"', "'", r'\', '-', '\n']) {
        String textOf(int length) => [
          for (var i = 0; i <= ending.length; i++)
            ending.replaceRange(i, i, run * length),
        ].join('\n');

        test('${jsonEncode(ending)} with a run of ${jsonEncode(run)}', () {
          // The short one first, as the time can grow with a higher power.
          for (final length in [1000, 10000]) {
            expectLinearText(textOf, length, pieces: 100);
          }
        });
      }
    }
  });

  test('a secret never survives random surroundings', () {
    const noise = [
      'user: bob', 'n=1', 'GET https://a.b/c?x=1', '{', '}', '[', ']', '"',
      "'", r'\', ',', ';', '&', '?', ':', '=', '@', ' ', '\n', '10:41:07',
      'Pressed key: Enter', 'monkey', 'a@b.c', '://', '--', '%3D', '`',
      'Session at 10:41:07', 'expires 2026-01-01T10:41Z', 'http://token:80/a',
      '12:5', 'https://a.b:443', //
    ];
    for (final seed in fuzzSeeds(6000)) {
      final random = Random(seed);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      String some(List<String> parts, String between) => [
        for (var i = random.nextInt(6); i > 0; i--) pick(parts),
      ].join(between);

      // No part of a secret occurs in the text around it, so every part that is
      // found has leaked: a value can be cut short at either end.
      final digits = random.nextBool();
      final parts = <String>[];
      String secret(List<String> between) {
        String part() => [
          for (var i = 4 + random.nextInt(4); i > 0; i--)
            pick((digits ? '3789' : '3789zQqZ').split('')),
        ].join();
        final made = [for (var i = 1 + random.nextInt(3); i > 0; i--) part()];
        parts.addAll(made);
        return made.reduce((a, b) => '$a${pick(between)}$b');
      }

      final key = pick(_secretKeys);
      final raw = secret(r''' ,;:="'{}[]&?@\/#%$`-.'''.split(''));
      final word = secret(['', ':', '-', '.', '/', '_', '+', '=']);
      final number = secret([' ', ',', ', ', '.', ':', '-']);
      final encoded = Uri.encodeComponent(raw);
      // Words and digits between the name and its separator.
      final name =
          key +
          pick([
            '', '', ' 1', ' 2T1', ' for bob', ' (2)', '[0]', ' #3', ' at 10',
            ' for bob 10', ' v1.2', ' T1', ' 10:41', //
          ]);
      final option = key.replaceAll(' ', '-');
      final sign = pick([':', '=', ': ', ' = ', ' : ', ':  ']);
      final json = {
        'user': 'bob',
        key: pick<Object?>([
          raw,
          'x"y $raw',
          [raw],
          {'a': raw},
          int.tryParse(word) ?? word,
        ]),
        'n': random.nextInt(9),
      };
      final pair = pick([
        '$name$sign$raw',
        '$name$sign$word',
        '$name$sign$number',
        '$name${sign}a b $raw',
        '$name${sign}a, b: $raw',
        '$name$sign${jsonEncode(raw)}',
        '$name$sign"a" ${jsonEncode(raw)}',
        '$name$sign"a", ${jsonEncode(raw)}',
        '$name$sign${[1, word]}',
        '"$key": $number',
        '{"$key":"a" ${jsonEncode(raw)}}',
        '{"$key":"a" $word}',
        jsonEncode(json),
        jsonEncode(jsonEncode(json)),
        const JsonEncoder.withIndent('  ').convert(json),
        '$json',
        for (final url in [
          'https://a.b/', 'https://a.b/x,', 'https://a.b/x;', 'https://a.b,',
          'https://a.b:80/', 'https://a.b/?x=1;', 'https://a.b/?x=1,',
          'https://a.b/#', 'https://a.b/10:41/', //
        ]) ...[
          '$url$name$sign$word',
          '$url$name$sign$raw',
        ],
        for (final before in ['?', '?x=1&', ':80/c?'])
          'https://a.b$before${Uri.encodeComponent(key)}=$encoded&y=2',
        '${Uri.encodeComponent(key)}${pick(['%3D', '%3A', '%3d'])}$encoded',
        'db://bob:$encoded@host/x',
        'db://bob:$encoded@token:80/x',
        'https://$encoded@host/x',
        'bob:$encoded@host',
        '--password $encoded --user bob',
        'sent Bearer $encoded to bob',
        // The value of an option in a printed list of arguments.
        '[login, --$option, $word, -v]',
        '[login, --$option, a b $word, -v]',
        jsonEncode(['login', '--$option', raw, '-v']),
        jsonEncode(jsonEncode(['login', '--$option', raw, '-v'])),
        '--$option${pick([',', ';', '?', '&', '}', ')', ']'])} $word',
        '["--$option" , ${jsonEncode(word)} , "-v"]',
        // Values of several lines.
        for (final list in ['\n- ', '\n  - ', '\n\n  '])
          '\n$key:${pick([
            ' ', '', ' # a: b', ' >- # a', '\n# a: b', ' !a', ' &a !b |', //
          ])}$list$word${pick(['', '\n# a: b', '\n    # $word'])}$list$raw',
        for (final time in ['10:41:07', '10:41', '2026-01-01T10:41:07.123Z'])
          '$key ${pick(['', 'at ', '('])}$time${pick([':', ' :', '):'])}\n$raw',
        for (final blank in [r'\n', r'\r\n', r'\t', r'\\n']) ...[
          'ok$blank$key$sign$raw',
          'ok$blank--$option $encoded x',
        ],
        for (final tag in ['!a', '&a', '!!str &a'])
          '\n$key: $tag "${pick([
            '$word\n  ',
            'a"${pick([',', ''])} $key: "$word\n  ', //
          ])}${jsonEncode(raw).substring(1)}',
        for (final assign in [
          '$name=', '$name: ', '--$option ', '--$option=',
          '$key:\n  $name=', //
        ])
          for (final (open, close) in [
            (r'$(cat <<EOF', 'EOF\n)'),
            ('<(cat <<EOF', 'EOF\n)'),
            ('\$(\n  cat <<"A B" | a', 'A B\n)'),
            ('a\$(\n  cat <<-\\A!', '\tA!\n)'),
          ])
            [
              '$assign$open',
              ...pick([
                <String>[],
                ["it's )"],
                ['a "b" "'],
              ]),
              raw,
              raw,
              close,
            ].join('\n'),
        '--$option <<EOF\n$raw\n$raw\nEOF',
        '--$option <<<${pick(['', ' '])}$encoded x',
        "$key: ${pick(['', '!a '])}'a''$word\n  $word''$word'",
        for (final quotes in ['"""', "'''"])
          '$key$sign$quotes${pick(['', '\n', "it's "])}$raw\n$raw$quotes',
        // A name that could be the value before it as well.
        for (final before in [
          'Bearer ', '--$option ', '--$option=', '?token=', 'token%3D', //
        ]) ...[
          '$before$name$sign$word',
          '$before$name$sign$raw',
        ],
        'Authorization: Basic $raw',
        'Cookie: a=b; c=$raw',
      ]);
      final text = [
        some(noise, ' '),
        pair,
        some(noise, ' '),
      ].join(pick([' ', ' ', '\n', '\t', ' (', ', ', ';']));
      final metadata = {
        'note': text,
        'list': [
          text,
          {key: raw},
          {'$name=$raw': 1, '$name=a$word': 2, '$name=b$number': 3},
        ],
        ...json,
      };
      String reason() => 'seed $seed, text ${jsonEncode(text)}';
      for (final output in _outputs(text, metadata)) {
        for (final part in parts) {
          expect(output, isNot(contains(part)), reason: reason());
        }
      }
      final safe = _sanitizer.sanitizeJson(metadata);
      expect(safe, hasLength(metadata.length), reason: reason());
      expect((safe['list'] as List)[2], hasLength(3), reason: reason());

      // In JSON nothing but the value is masked, also inside a JSON string.
      final encoder = JsonEncoder.withIndent(pick([null, '  ', '\t']));
      final levels = random.nextInt(3);
      String encode(Object? json) {
        var text = encoder.convert(json);
        for (var i = 0; i < levels; i++) {
          text = encoder.convert(text);
        }
        return text;
      }

      expect(
        _sanitizer.sanitizeText(encode(json)),
        encode({...json, key: _mask}),
        reason: 'seed $seed, ${encode(json)}',
      );
    }
  });
}

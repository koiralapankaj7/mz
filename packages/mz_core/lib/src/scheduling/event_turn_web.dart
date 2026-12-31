import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('MessageChannel')
extension type _MessageChannel._(JSObject _) implements JSObject {
  external factory _MessageChannel();
  external _MessagePort get port1;
  external _MessagePort get port2;
}

extension type _MessagePort._(JSObject _) implements JSObject {
  external JSFunction? get onmessage;
  external set onmessage(JSFunction callback);
  external void postMessage(JSAny? value);
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

final _pending = <int, void Function()>{};
var _nextId = 0;
_MessageChannel? _channel;
bool _channelChecked = false;

_MessageChannel? _ensureChannel() {
  if (_channelChecked) return _channel;
  _channelChecked = true;
  if (!globalContext.has('MessageChannel')) return null;
  try {
    final channel = _MessageChannel();
    channel.port1.onmessage = ((_MessageEvent event) {
      final id = (event.data! as JSNumber).toDartInt;
      _pending.remove(id)?.call();
    }).toJS;
    _channel = channel;
  } on Object {
    _channel = null;
  }
  return _channel;
}

/// Schedules [callback] on a future browser event-loop turn using
/// `MessageChannel` to avoid nested timer clamping, returning an idempotent
/// cancellation callback.
///
/// Falls back to a zero-duration [Timer] when `MessageChannel` is unavailable.
/// Calling the returned canceller removes callback ownership before the posted
/// message arrives.
void Function() scheduleEventTurn(void Function() callback) {
  final channel = _ensureChannel();
  if (channel == null) {
    return Timer(Duration.zero, callback).cancel;
  }
  var id = _nextId;
  _nextId = (_nextId + 1) & 0x1FFFFFFF;
  while (_pending.containsKey(id)) {
    id = _nextId;
    _nextId = (_nextId + 1) & 0x1FFFFFFF;
  }
  var active = true;
  final bound = Zone.current.bindCallbackGuarded(callback);
  _pending[id] = () {
    active = false;
    bound();
  };
  try {
    channel.port2.postMessage(id.toJS);
  } on Object {
    active = false;
    _pending.remove(id);
    rethrow;
  }
  return () {
    if (!active) return;
    active = false;
    _pending.remove(id);
  };
}

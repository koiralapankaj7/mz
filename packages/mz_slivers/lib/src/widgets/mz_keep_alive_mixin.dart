import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

/// KeepAliveNotification handler mixed into row [RenderObjectElement]s,
/// avoiding separate `AutomaticKeepAlive`, `KeepAlive`, and
/// `NotificationListener` wrapper elements per row.
@internal
mixin MzKeepAliveElementMixin on RenderObjectElement
    implements NotifiableElementMixin {
  Map<Listenable, VoidCallback>? _handles;
  bool _keepingAlive = false;
  bool _isActive = false;

  /// Whether this row honours descendant [KeepAliveNotification]s.
  bool get honoursKeepAlive;

  void _applyKeepAlive({required bool value}) {
    if (renderObject.parentData case final KeepAliveParentDataMixin pd) {
      if (pd.keepAlive == value) return;
      pd.keepAlive = value;
      if (value || !_isActive) return;
      final p = renderObject.parent;
      p is RenderMzSliver ? p.requestKeepAliveCleanup() : p?.markNeedsLayout();
    }
  }

  /// Releases all registered keep-alive handles, optionally clearing parent
  /// data immediately.
  void clearKeepAliveHandles({bool apply = true}) {
    if (_handles case final handles?) {
      for (final e in handles.entries) {
        e.key.removeListener(e.value);
      }
      _handles = null;
    }
    if (_keepingAlive) {
      _keepingAlive = false;
      if (apply) _applyKeepAlive(value: false);
    }
  }

  @override
  bool onNotification(Notification notification) {
    if (!honoursKeepAlive || notification is! KeepAliveNotification) {
      return false;
    }
    final handle = notification.handle;
    final handles = _handles ??= <Listenable, VoidCallback>{};
    assert(
      !handles.containsKey(handle),
      'KeepAliveNotification handle was registered more than once.',
    );
    void onTrigger() {
      handle.removeListener(onTrigger);
      _handles?.remove(handle);
      if (_handles?.isEmpty ?? true) {
        _keepingAlive = false;
        if (mounted) _applyKeepAlive(value: false);
      }
    }

    handles[handle] = onTrigger;
    handle.addListener(onTrigger);
    if (!_keepingAlive) {
      _keepingAlive = true;
      _applyKeepAlive(value: true);
    }
    return true;
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    _isActive = true;
    super.mount(parent, newSlot);
  }

  @override
  void activate() {
    _isActive = true;
    super.activate();
  }

  @override
  void deactivate() {
    _isActive = false;
    super.deactivate();
  }

  @override
  void attachRenderObject(Object? newSlot) {
    super.attachRenderObject(newSlot);
    if (_keepingAlive) _applyKeepAlive(value: true);
  }

  @override
  void unmount() {
    _isActive = false;
    clearKeepAliveHandles(apply: false);
    super.unmount();
  }
}

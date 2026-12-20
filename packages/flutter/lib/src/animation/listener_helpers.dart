// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:collection' show HashMap;

import 'package:flutter/foundation.dart';

import 'animation.dart';

export 'dart:ui' show VoidCallback;

export 'animation.dart' show AnimationStatus, AnimationStatusListener;

/// A mixin that helps listen to another object only when this object has registered listeners.
///
/// This mixin provides implementations of [didRegisterListener] and [didUnregisterListener],
/// and therefore can be used in conjunction with mixins that require these methods,
/// [AnimationLocalListenersMixin] and [AnimationLocalStatusListenersMixin].
mixin AnimationLazyListenerMixin {
  int _listenerCounter = 0;

  /// Calls [didStartListening] every time a registration of a listener causes
  /// an empty list of listeners to become non-empty.
  ///
  /// See also:
  ///
  ///  * [didUnregisterListener], which may cause the listener list to
  ///    become empty again, and in turn cause this method to call
  ///    [didStartListening] again.
  @protected
  void didRegisterListener() {
    assert(_listenerCounter >= 0);
    if (_listenerCounter == 0) {
      didStartListening();
    }
    _listenerCounter += 1;
  }

  /// Calls [didStopListening] when an only remaining listener is unregistered,
  /// thus making the list empty.
  ///
  /// See also:
  ///
  ///  * [didRegisterListener], which causes the listener list to become non-empty.
  @protected
  void didUnregisterListener() {
    assert(_listenerCounter >= 1);
    _listenerCounter -= 1;
    if (_listenerCounter == 0) {
      didStopListening();
    }
  }

  /// Called when the number of listeners changes from zero to one.
  @protected
  void didStartListening();

  /// Called when the number of listeners changes from one to zero.
  @protected
  void didStopListening();

  /// Whether there are any listeners.
  bool get isListening => _listenerCounter > 0;
}

/// A mixin that replaces the [didRegisterListener]/[didUnregisterListener] contract
/// with a dispose contract.
///
/// This mixin provides implementations of [didRegisterListener] and [didUnregisterListener],
/// and therefore can be used in conjunction with mixins that require these methods,
/// [AnimationLocalListenersMixin] and [AnimationLocalStatusListenersMixin].
mixin AnimationEagerListenerMixin {
  /// This implementation ignores listener registrations.
  @protected
  void didRegisterListener() {}

  /// This implementation ignores listener registrations.
  @protected
  void didUnregisterListener() {}

  /// Release the resources used by this object. The object is no longer usable
  /// after this method is called.
  @mustCallSuper
  void dispose() {}
}

/// A mixin that implements the [addListener]/[removeListener] protocol and notifies
/// all the registered listeners when [notifyListeners] is called.
///
/// This mixin requires that the mixing class provide methods [didRegisterListener]
/// and [didUnregisterListener]. Implementations of these methods can be obtained
/// by mixing in another mixin from this library, such as [AnimationLazyListenerMixin].
mixin AnimationLocalListenersMixin {
  static final List<VoidCallback?> _emptyListeners = List<VoidCallback?>.filled(0, null);
  static const int _kHashThreshold = 8;

  List<VoidCallback?> _listeners = _emptyListeners;
  // Lazily allocated only when the same listener is added more than once,
  // preserving HashedObserverList's ref-counted unique-iteration semantics.
  List<int>? _refCounts;
  // Lazily promoted when live listeners exceed _kHashThreshold so add/remove
  // stay O(1) under large listener sets and re-entrant churn.
  HashMap<VoidCallback, int>? _indexMap;
  int _count = 0;
  int _notificationCallStackDepth = 0;
  int _reentrantlyRemovedListeners = 0;

  /// Called immediately before a listener is added via [addListener].
  ///
  /// At the time this method is called the registered listener is not yet
  /// notified by [notifyListeners].
  @protected
  void didRegisterListener();

  /// Called immediately after a listener is removed via [removeListener].
  ///
  /// At the time this method is called the removed listener is no longer
  /// notified by [notifyListeners].
  @protected
  void didUnregisterListener();

  void _grow() {
    final int newCap = _listeners.length * 2;
    final newListeners = List<VoidCallback?>.filled(newCap, null);
    for (var i = 0; i < _count; i += 1) {
      newListeners[i] = _listeners[i];
    }
    _listeners = newListeners;
    final List<int>? oldCounts = _refCounts;
    if (oldCounts != null) {
      final newCounts = List<int>.filled(newCap, 1);
      for (var i = 0; i < _count; i += 1) {
        newCounts[i] = oldCounts[i];
      }
      _refCounts = newCounts;
    }
  }

  void _promoteToHashMap() {
    final map = HashMap<VoidCallback, int>();
    for (var i = 0; i < _count; i += 1) {
      final VoidCallback? listener = _listeners[i];
      if (listener != null) {
        map[listener] = i;
      }
    }
    _indexMap = map;
  }

  void _compact() {
    final int newLength = _count - _reentrantlyRemovedListeners;
    if (newLength == 0) {
      _listeners = _emptyListeners;
      _refCounts = null;
      _indexMap = null;
      _count = 0;
      _reentrantlyRemovedListeners = 0;
      return;
    }
    final List<int>? oldCounts = _refCounts;
    final HashMap<VoidCallback, int>? indexMap = _indexMap;
    final bool shouldShrink = _listeners.length > 16 && newLength * 4 <= _listeners.length;
    var hasDuplicates = false;
    if (shouldShrink) {
      final int newCap = newLength * 2 < 16 ? 16 : newLength * 2;
      final newListeners = List<VoidCallback?>.filled(newCap, null);
      final List<int>? newCounts = oldCounts == null ? null : List<int>.filled(newCap, 1);
      var newIndex = 0;
      for (var i = 0; i < _count; i += 1) {
        final VoidCallback? listener = _listeners[i];
        if (listener != null) {
          newListeners[newIndex] = listener;
          if (indexMap != null) {
            indexMap[listener] = newIndex;
          }
          if (newCounts != null) {
            final int count = oldCounts![i];
            newCounts[newIndex] = count;
            if (count > 1) {
              hasDuplicates = true;
            }
          }
          newIndex += 1;
        }
      }
      _listeners = newListeners;
      _refCounts = hasDuplicates ? newCounts : null;
    } else {
      var newIndex = 0;
      for (var i = 0; i < _count; i += 1) {
        final VoidCallback? listener = _listeners[i];
        if (listener != null) {
          if (newIndex != i) {
            _listeners[newIndex] = listener;
            if (indexMap != null) {
              indexMap[listener] = newIndex;
            }
          }
          if (oldCounts != null) {
            final int count = oldCounts[i];
            if (newIndex != i) {
              oldCounts[newIndex] = count;
            }
            if (count > 1) {
              hasDuplicates = true;
            }
          }
          newIndex += 1;
        }
      }
      for (var i = newIndex; i < _count; i += 1) {
        _listeners[i] = null;
        if (hasDuplicates) {
          oldCounts![i] = 1;
        }
      }
      if (!hasDuplicates) {
        _refCounts = null;
      }
    }
    _count = newLength;
    _reentrantlyRemovedListeners = 0;
  }

  /// Calls the listener every time the value of the animation changes.
  ///
  /// Listeners can be removed with [removeListener].
  void addListener(VoidCallback listener) {
    didRegisterListener();
    final HashMap<VoidCallback, int>? indexMap = _indexMap;
    if (indexMap != null) {
      final int? existingIndex = indexMap[listener];
      if (existingIndex != null) {
        final List<int> counts = _refCounts ??= List<int>.filled(_listeners.length, 1);
        counts[existingIndex] += 1;
        return;
      }
      if (_count == _listeners.length) {
        if (_notificationCallStackDepth == 0 && _reentrantlyRemovedListeners > 0) {
          _compact();
        }
        if (_count == _listeners.length) {
          _grow();
        }
      }
      _listeners[_count] = listener;
      _refCounts?[_count] = 1;
      indexMap[listener] = _count;
      _count += 1;
      return;
    }
    for (var i = 0; i < _count; i += 1) {
      if (_listeners[i] == listener) {
        final List<int> counts = _refCounts ??= List<int>.filled(_listeners.length, 1);
        counts[i] += 1;
        return;
      }
    }
    if (_count == _listeners.length) {
      if (_count == 0) {
        _listeners = List<VoidCallback?>.filled(1, null);
      } else {
        if (_notificationCallStackDepth == 0 && _reentrantlyRemovedListeners > 0) {
          _compact();
        }
        if (_count == _listeners.length) {
          _grow();
        }
      }
    }
    _listeners[_count] = listener;
    _refCounts?[_count] = 1;
    _count += 1;
    if (_count - _reentrantlyRemovedListeners > _kHashThreshold) {
      _promoteToHashMap();
    }
  }

  void _removeAt(int index) {
    _count -= 1;
    if (_count == 0) {
      _listeners = _emptyListeners;
      _refCounts = null;
      _reentrantlyRemovedListeners = 0;
      return;
    }
    final List<int>? counts = _refCounts;
    for (var i = index; i < _count; i += 1) {
      _listeners[i] = _listeners[i + 1];
      if (counts != null) {
        counts[i] = counts[i + 1];
      }
    }
    _listeners[_count] = null;
    if (counts != null) {
      counts[_count] = 1;
    }
  }

  /// Stop calling the listener every time the value of the animation changes.
  ///
  /// Listeners can be added with [addListener].
  void removeListener(VoidCallback listener) {
    final HashMap<VoidCallback, int>? indexMap = _indexMap;
    if (indexMap != null) {
      final List<int>? counts = _refCounts;
      if (counts == null) {
        final int? index = indexMap.remove(listener);
        if (index == null) {
          return;
        }
        _listeners[index] = null;
        _reentrantlyRemovedListeners += 1;
      } else {
        final int? index = indexMap[listener];
        if (index == null) {
          return;
        }
        final int remaining = counts[index] - 1;
        if (remaining > 0) {
          counts[index] = remaining;
          didUnregisterListener();
          return;
        }
        indexMap.remove(listener);
        _listeners[index] = null;
        counts[index] = 1;
        _reentrantlyRemovedListeners += 1;
      }
      if (_notificationCallStackDepth == 0 && _reentrantlyRemovedListeners * 2 >= _count) {
        _compact();
      }
      didUnregisterListener();
      return;
    }
    for (var i = 0; i < _count; i += 1) {
      if (_listeners[i] == listener) {
        final List<int>? counts = _refCounts;
        if (counts != null && counts[i] > 1) {
          counts[i] -= 1;
          didUnregisterListener();
          return;
        }
        if (_notificationCallStackDepth > 0) {
          _listeners[i] = null;
          counts?[i] = 1;
          _reentrantlyRemovedListeners += 1;
        } else {
          _removeAt(i);
        }
        didUnregisterListener();
        return;
      }
    }
  }

  /// Removes all listeners added with [addListener].
  ///
  /// This method is typically called from the `dispose` method of the class
  /// using this mixin if the class also uses the [AnimationEagerListenerMixin].
  ///
  /// Calling this method will not trigger [didUnregisterListener].
  @protected
  void clearListeners() {
    if (_notificationCallStackDepth > 0) {
      for (var i = 0; i < _count; i += 1) {
        _listeners[i] = null;
      }
      _refCounts = null;
      _indexMap?.clear();
      _reentrantlyRemovedListeners = _count;
    } else {
      _listeners = _emptyListeners;
      _refCounts = null;
      _indexMap = null;
      _count = 0;
      _reentrantlyRemovedListeners = 0;
    }
  }

  /// Calls all the listeners.
  ///
  /// If listeners are added or removed during this function, the modifications
  /// will not change which listeners are called during this iteration.
  @protected
  @pragma('vm:notify-debugger-on-exception')
  void notifyListeners() {
    if (_count == 0) {
      return;
    }
    final int end = _count;
    _notificationCallStackDepth += 1;
    try {
      for (var i = 0; i < end; i += 1) {
        final VoidCallback? listener = _listeners[i];
        if (listener != null) {
          try {
            listener();
          } catch (exception, stack) {
            InformationCollector? collector;
            assert(() {
              collector = () => <DiagnosticsNode>[
                DiagnosticsProperty<AnimationLocalListenersMixin>(
                  'The $runtimeType notifying listeners was',
                  this,
                  style: DiagnosticsTreeStyle.errorProperty,
                ),
              ];
              return true;
            }());
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: exception,
                stack: stack,
                library: 'animation library',
                context: ErrorDescription('while notifying listeners for $runtimeType'),
                informationCollector: collector,
              ),
            );
          }
        }
      }
    } finally {
      _notificationCallStackDepth -= 1;
      if (_notificationCallStackDepth == 0 && _reentrantlyRemovedListeners > 0) {
        _compact();
      }
    }
  }
}

/// A mixin that implements the addStatusListener/removeStatusListener protocol
/// and notifies all the registered listeners when notifyStatusListeners is
/// called.
///
/// This mixin requires that the mixing class provide methods [didRegisterListener]
/// and [didUnregisterListener]. Implementations of these methods can be obtained
/// by mixing in another mixin from this library, such as [AnimationLazyListenerMixin].
mixin AnimationLocalStatusListenersMixin {
  final ObserverList<AnimationStatusListener> _statusListeners =
      ObserverList<AnimationStatusListener>();

  /// Called immediately before a status listener is added via [addStatusListener].
  ///
  /// At the time this method is called the registered listener is not yet
  /// notified by [notifyStatusListeners].
  @protected
  void didRegisterListener();

  /// Called immediately after a status listener is removed via [removeStatusListener].
  ///
  /// At the time this method is called the removed listener is no longer
  /// notified by [notifyStatusListeners].
  @protected
  void didUnregisterListener();

  /// Calls listener every time the status of the animation changes.
  ///
  /// Listeners can be removed with [removeStatusListener].
  void addStatusListener(AnimationStatusListener listener) {
    didRegisterListener();
    _statusListeners.add(listener);
  }

  /// Stops calling the listener every time the status of the animation changes.
  ///
  /// Listeners can be added with [addStatusListener].
  void removeStatusListener(AnimationStatusListener listener) {
    final bool removed = _statusListeners.remove(listener);
    if (removed) {
      didUnregisterListener();
    }
  }

  /// Removes all listeners added with [addStatusListener].
  ///
  /// This method is typically called from the `dispose` method of the class
  /// using this mixin if the class also uses the [AnimationEagerListenerMixin].
  ///
  /// Calling this method will not trigger [didUnregisterListener].
  @protected
  void clearStatusListeners() {
    _statusListeners.clear();
  }

  /// Calls all the status listeners.
  ///
  /// If listeners are added or removed during this function, the modifications
  /// will not change which listeners are called during this iteration.
  @protected
  @pragma('vm:notify-debugger-on-exception')
  void notifyStatusListeners(AnimationStatus status) {
    final List<AnimationStatusListener> localListeners = _statusListeners.toList(growable: false);
    for (final listener in localListeners) {
      try {
        if (_statusListeners.contains(listener)) {
          listener(status);
        }
      } catch (exception, stack) {
        InformationCollector? collector;
        assert(() {
          collector = () => <DiagnosticsNode>[
            DiagnosticsProperty<AnimationLocalStatusListenersMixin>(
              'The $runtimeType notifying status listeners was',
              this,
              style: DiagnosticsTreeStyle.errorProperty,
            ),
          ];
          return true;
        }());
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: exception,
            stack: stack,
            library: 'animation library',
            context: ErrorDescription('while notifying status listeners for $runtimeType'),
            informationCollector: collector,
          ),
        );
      }
    }
  }
}

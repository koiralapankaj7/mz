import 'package:analyzer/dart/element/type.dart';

/// The objects an expression can stand for: more than one after a `??` or a
/// branch, and none for `null`.
typedef TrackedObjects = List<TrackedObject>;

/// The values passed to a function; `null` stands for one nothing is known of.
typedef TrackedArguments = ({
  List<TrackedObjects?> positional,
  Map<String, TrackedObjects?> named,
});

/// One object a class works with, whatever expression it is reached by.
///
/// A field, a local, a getter and a helper parameter that all hold the same
/// controller lead to the same [TrackedObject].
class TrackedObject {
  /// Creates an object the class is given, unless [isCreated] is set.
  TrackedObject({
    this.isCreated = false,
    this.isInherited = false,
    this.createdType,
    this.owner,
    this.handedAs,
    this.holder,
    this.invoke,
    this.method,
    this.endsLife = false,
    this.sources = const [],
    this.oneOf = const [],
  }) : birth = owner?.birth ?? (isCreated || invoke != null ? ++_count : 0);

  /// How many objects the walks have met that were not there before.
  static int get count => _count;
  static int _count = 0;

  /// The part name of the elements of a list, set or map.
  static const elementsPart = '[]';

  /// The part name of the keys of a map, a collection of their own.
  static const keysPart = 'keys';

  /// Which one of [count] this is, 0 for one that was always there.
  ///
  /// What is read from an object is as old as the object, however late the walk
  /// comes to it.
  final int birth;

  /// Whether the class makes this object itself.
  final bool isCreated;

  /// Whether this object belongs to a member declared in a supertype.
  final bool isInherited;

  /// The static type of a created object.
  final DartType? createdType;

  /// The object this one was read from, such as `widget` for `widget.focus`.
  final TrackedObject? owner;

  /// The type of a callback parameter and the path read from it.
  ///
  /// Two callbacks of one class, such as `onAttach` and `onDetach`, are handed
  /// the same object under parameters of their own.
  final String? handedAs;

  /// The first field that keeps this object.
  String? holder;

  /// Runs this object when it is a closure or a tear-off.
  final TrackedObjects? Function(TrackedArguments arguments)? invoke;

  /// The name of the method of the class this is a tear-off of.
  final String? method;

  /// Whether this is a tear-off such as `_controller.dispose`.
  final bool endsLife;

  /// The listenables this one only passes listeners on to, such as the parent
  /// of a `CurvedAnimation`.
  final TrackedObjects sources;

  /// The elements a constant index can name.
  final TrackedObjects oneOf;

  /// What stood at the same place before; it can still be the same object.
  final Set<TrackedObject> predecessors = {};

  /// The objects this one was put into.
  final Set<TrackedObject> keepers = {};

  /// Functions the class handed to this object, to be run when it ends.
  final TrackedObjects handedOver = [];

  final Map<String, TrackedObjects> _parts = {};

  /// Whether the class made this object or declares the field that holds it.
  bool get isOwn => isCreated || holder != null;

  /// The elements of this list or set, or the values of this map.
  TrackedObjects get elements => part(elementsPart);

  /// This object and the elements it is known to hold.
  Set<TrackedObject> get withElements =>
      _reach((o) => o._parts[elementsPart] ?? const []);

  /// This object and everything it can be the same as or passes listeners to.
  Set<TrackedObject> get candidates =>
      _reach((o) => [...o.predecessors, ...o.oneOf, ...o.sources]);

  /// This object and everything a listener added to it ends up on.
  Set<TrackedObject> get listenedTo =>
      _reach((o) => [...o.oneOf, ...o.sources]);

  /// This object and everything that stood at its place before.
  Set<TrackedObject> get history => _reach((o) => o.predecessors);

  /// Whether this can be the same object as [other].
  bool isMaybe(TrackedObject other) =>
      candidates.contains(other) || other.candidates.contains(this);

  Set<TrackedObject> _reach(
    Iterable<TrackedObject> Function(TrackedObject object) next,
  ) {
    final reached = <TrackedObject>{};
    final pending = [this];
    while (pending.isNotEmpty) {
      final object = pending.removeLast();
      if (reached.add(object)) pending.addAll(next(object));
    }
    return reached;
  }

  /// The object behind [name], such as `focus` of `widget.focus`.
  TrackedObjects part(String name) {
    final known = _parts[name];
    if (known != null) return known;
    if (isCreated && name == elementsPart) return _parts[name] = [];
    final handedAs = this.handedAs;
    final part = TrackedObject(
      isCreated: isCreated && name == keysPart,
      owner: this,
      handedAs: handedAs == null ? null : '$handedAs.$name',
    );
    final parts = _parts[name] = [part];
    for (final predecessor in predecessors) {
      part.predecessors.addAll(predecessor.part(name));
    }
    part.predecessors.remove(part);
    return parts;
  }

  /// The element at the constant [index].
  TrackedObjects elementAt(String index) =>
      _parts['[$index]'] ??= [TrackedObject(owner: this, oneOf: elements)];

  /// Puts [objects] behind [name], beside what is there, and returns whether
  /// any of them is new there.
  bool addPart(String name, TrackedObjects objects) {
    final known = _parts[name] ?? (isCreated ? const [] : part(name));
    final parts = _parts[name] = {...known, ...objects}.toList();
    for (final object in objects) {
      object.keepers.add(this);
    }
    return parts.length != known.length;
  }

  /// Whether this object is over once every object in [ended] is.
  bool isEndedBy(Set<TrackedObject> ended) =>
      ended.contains(this) ||
      oneOf.any(ended.contains) ||
      (owner?.isEndedBy(ended) ?? false) ||
      (sources.isNotEmpty && sources.every((s) => s.isEndedBy(ended)));
}

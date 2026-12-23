import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Returns whether [node] declares a class extending Flutter's `State`.
bool isStateClass(ClassDeclaration node) {
  final element = node.extendsClause?.superclass.element;
  return element != null && extendsState(element);
}

/// Returns whether [node] declares a mixin constrained on Flutter's `State`.
bool isStateMixin(MixinDeclaration node) {
  final constraints = node.onClause?.superclassConstraints;
  if (constraints == null) return false;
  for (final constraint in constraints) {
    final element = constraint.element;
    if (element != null && extendsState(element)) return true;
  }
  return false;
}

/// Recursively checks whether [element] is or extends Flutter's `State`.
bool extendsState(Element element, [Set<Element>? seen]) {
  if (element is! InterfaceElement) return false;
  final visited = seen ?? <Element>{};
  if (!visited.add(element)) return false;

  if (element.name == 'State') {
    final library = element.library;
    final libraryName = library.name;
    if (libraryName != null && libraryName.startsWith('flutter.')) {
      return true;
    }
    if (library.identifier.contains('flutter')) {
      return true;
    }
  }

  final supertype = element.supertype;
  if (supertype != null && extendsState(supertype.element, visited)) {
    return true;
  }

  return false;
}

const _flutterDisposableTypes = <String>{
  'ChangeNotifier',
  'AnimationController',
  'TextEditingController',
  'ScrollController',
  'FocusNode',
  'FocusScopeNode',
  'TabController',
  'PageController',
  'ValueNotifier',
  'RestorableChangeNotifier',
};

const _packageDisposableTypes = <String, Set<String>>{
  'mz_core': {'Controller'},
  'mz_collection': {'CollectionController', 'ChangeListenable'},
  'mz_table': {'MzTableController', 'MzTimelineController'},
  'mz_hierarchy': {'MzHierarchyController'},
  'collection_view': {
    'CVController',
    'CVTableController',
    'CVTimelineController',
  },
};

/// Returns whether [type] is a disposable Flutter or `mz_*`/`collection_view`
/// notifier/controller type that requires `dispose()`.
bool isDisposableNotifierType(DartType type) {
  if (type is! InterfaceType) return false;
  return _isDisposableInterface(type.element, <InterfaceElement>{});
}

bool _isDisposableInterface(
  InterfaceElement element,
  Set<InterfaceElement> visited,
) {
  if (!visited.add(element)) return false;

  final name = element.name;
  if (name != null) {
    final libraryId = element.library.identifier;
    if (_flutterDisposableTypes.contains(name) &&
        (libraryId.contains('flutter') ||
            libraryId.contains('foundation') ||
            libraryId.contains('animation') ||
            libraryId.contains('widgets') ||
            libraryId.contains('material') ||
            libraryId.contains('cupertino') ||
            libraryId.contains('services'))) {
      return true;
    }

    for (final entry in _packageDisposableTypes.entries) {
      if (libraryId.contains(entry.key) && entry.value.contains(name)) {
        return true;
      }
    }
  }

  final supertype = element.supertype;
  if (supertype != null && _isDisposableInterface(supertype.element, visited)) {
    return true;
  }

  for (final mixin in element.mixins) {
    if (_isDisposableInterface(mixin.element, visited)) return true;
  }

  for (final iface in element.interfaces) {
    if (_isDisposableInterface(iface.element, visited)) return true;
  }

  return false;
}

/// Returns whether [type] is the class [name] of the SDK or of Flutter, or one
/// of its subtypes.
bool isNamed(DartType? type, String name) =>
    type is InterfaceType &&
    (type.element.name == name ||
        type.element.allSupertypes.any((s) => s.element.name == name));

/// Returns whether [type] is a list, a set, a map or another iterable.
bool isCollection(DartType? type) =>
    isNamed(type, 'Iterable') || isNamed(type, 'Map');

/// Returns whether [type] is an `Animation`.
bool isAnimation(DartType? type) => isNamed(type, 'Animation');

/// Returns whether listeners can be added to [type].
bool isListenable(DartType? type) => isNamed(type, 'Listenable');

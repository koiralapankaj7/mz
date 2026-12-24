import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

/// Checks a rule on the members of a `State` class.
///
/// The widget has the given controllers `a`, `b` and `c`, the animation `anim`
/// and the list `many`. What a rule has to report stands between `[!` and `!]`.
abstract class StateClassTest extends AnalysisRuleTest {
  @override
  void setUp() {
    newPackage('flutter').addFile('lib/widgets.dart', _widgets);
    newPackage('mz_collection').addFile('lib/mz_collection.dart', _collection);
    super.setUp();
  }

  Future<void> expectIn(
    String members, {
    String mixins = '',
    String others = '',
    String file = 'state',
  }) => _expectInFile(
    '$testPackageLibPath/$file.dart',
    stateClass(members, mixins: mixins, others: others),
  );

  /// The library with the `State` class of [members].
  String stateClass(
    String members, {
    String mixins = '',
    String others = '',
  }) =>
      '''
import 'package:flutter/widgets.dart';
${members.contains('LinkManager') ? _importCollection : ''}
class W extends StatefulWidget {
  const W(this.a, this.b, this.c, this.anim, this.many);
  final ScrollController a;
  final ScrollController b;
  final ScrollController? c;
  final Animation<double> anim;
  final List<ScrollController> many;
}
$others
class S extends State<W> $mixins {
$members
  void _f() {}
}
''';

  Future<void> _expectInFile(String path, String marked) {
    final code = StringBuffer();
    final expected = [lint(0, 0)]..clear();
    for (final (index, part) in marked.split(RegExp(r'\[!|!\]')).indexed) {
      final start = code.length;
      code.write(part);
      if (index.isOdd) expected.add(lint(start, part.length));
    }
    newFile(path, code.toString());
    return assertDiagnosticsInFile(path, expected);
  }
}

const _importCollection =
    "import 'package:mz_collection/mz_collection.dart';\n";

const _widgets = '''
library flutter.widgets;

typedef VoidCallback = void Function();

abstract class Listenable {
  const Listenable();
  factory Listenable.merge(Iterable<Listenable?> listenables) = _Merged;
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

class _Merged extends Listenable {
  _Merged(Iterable<Listenable?> listenables);
  void addListener(VoidCallback listener) {}
  void removeListener(VoidCallback listener) {}
}

mixin class ChangeNotifier implements Listenable {
  void addListener(VoidCallback listener) {}
  void removeListener(VoidCallback listener) {}
  void dispose() {}
}

class ScrollController extends ChangeNotifier {
  ScrollController({this.onAttach, this.onDetach});
  final void Function(ScrollPosition position)? onAttach;
  final void Function(ScrollPosition position)? onDetach;
}

class ScrollPosition extends ChangeNotifier {
  final ChangeNotifier isScrolling = ChangeNotifier();
}

class FocusNode extends ChangeNotifier {}

abstract class Animation<T> extends Listenable {
  const Animation();
  void addStatusListener(void Function(Object status) listener);
  void removeStatusListener(void Function(Object status) listener);
  Animation<U> drive<U>(Tween<U> child) => throw '';
}

class Tween<T> {
  Animation<T> animate(Animation<double> parent) => throw '';
}

class AnimationController extends Animation<double> {
  void addListener(VoidCallback listener) {}
  void removeListener(VoidCallback listener) {}
  void addStatusListener(void Function(Object status) listener) {}
  void removeStatusListener(void Function(Object status) listener) {}
  void dispose() {}
}

class CurvedAnimation extends AnimationController {
  CurvedAnimation({required this.parent});
  final Animation<double> parent;
}

class TabController extends ChangeNotifier {
  Animation<double>? get animation => null;
}

class BuildContext {}

abstract class Widget {
  const Widget();
}

class Text extends Widget {
  const Text(Object? data);
}

abstract class StatefulWidget extends Widget {
  const StatefulWidget();
}

abstract class State<T extends StatefulWidget> {
  T get widget => throw '';
  BuildContext get context => throw '';
  void initState() {}
  void didChangeDependencies() {}
  void didUpdateWidget(covariant T old) {}
  void setState(VoidCallback fn) {}
  void deactivate() {}
  void activate() {}
  void dispose() {}
}

class PrimaryScrollController {
  static ScrollController of(BuildContext context) => throw '';
}

class Disposers {
  void add(VoidCallback disposer) {}
  void dispose() {}
}

mixin DisposersMixin<T extends StatefulWidget> on State<T> {
  Disposers get disposers => throw '';
  final List<ChangeNotifier> disposables = [];
}

class Ref {
  void onDispose(VoidCallback callback) {}
}
''';

const _collection = '''
library mz_collection;

import 'package:flutter/widgets.dart' show Listenable;

mixin ChangeListenable implements Listenable {
  void addListener(void Function() listener) {}
  void removeListener(void Function() listener) {}
  void dispose() {}
  void close() {}
}

class LinkManager with ChangeListenable {}
''';

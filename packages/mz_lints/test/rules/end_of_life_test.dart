// The method names say what the class does, as the reflective tests need.
// ignore_for_file: non_constant_identifier_names

import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import '../support/state_class.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(RemoveListenerAcrossMovesTest);
    defineReflectiveTests(DuplicateListenerAcrossMovesTest);
    defineReflectiveTests(DisposeByTheSupertypeTest);
  });
}

@reflectiveTest
class RemoveListenerAcrossMovesTest extends StateClassTest {
  @override
  void setUp() {
    rule = RemoveListener();
    super.setUp();
  }

  Future<void> test_a_state_is_deactivated_before_its_end() => expectIn('''
  void initState() {
    widget.a.addListener(_f);
    [!widget.b.addListener(_f)!];
  }
  void deactivate() {
    widget.a.removeListener(_f);
    super.deactivate();
  }
''');

  Future<void> test_a_state_can_be_activated_again() => expectIn('''
  void activate() {
    super.activate();
    widget.a.addListener(_f);
    [!widget.b.addListener(_f)!];
  }
  void deactivate() {
    widget.a.removeListener(_f);
    super.deactivate();
  }
''');
}

@reflectiveTest
class DuplicateListenerAcrossMovesTest extends StateClassTest {
  @override
  void setUp() {
    rule = DuplicateListener();
    super.setUp();
  }

  Future<void> test_a_state_is_deactivated_before_it_is_activated() =>
      expectIn('''
  void initState() {
    widget.a.addListener(_f);
    widget.b.addListener(_f);
  }
  void deactivate() {
    widget.a.removeListener(_f);
    super.deactivate();
  }
  void activate() {
    super.activate();
    widget.a.addListener(_f);
    [!widget.b.addListener(_f)!];
  }
''');
}

@reflectiveTest
class DisposeByTheSupertypeTest extends StateClassTest {
  @override
  void setUp() {
    rule = DisposeNotifier();
    super.setUp();
  }

  Future<void> test_an_inherited_list_is_disposed_by_its_owner() => expectIn(
    mixins: 'with DisposersMixin',
    '''
  final _a = ScrollController();
  final _b = ScrollController();
  final [!_c = ScrollController()!];
  final _own = <ChangeNotifier>[];
  void initState() {
    disposables.add(_a);
    this.disposables.addAll([_b]);
    _own.add(_c);
  }
  Widget build(BuildContext context) => Text([_a, _b, _c]);
''',
  );
}

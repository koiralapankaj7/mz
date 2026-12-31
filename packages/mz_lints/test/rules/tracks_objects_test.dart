// The method names say what the rule has to know, as the reflective tests need.
// ignore_for_file: non_constant_identifier_names

import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import '../support/state_class.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(DisposesWhatItMadeTest);
    defineReflectiveTests(LetsGoOfWhatItListensToTest);
    defineReflectiveTests(ListensOnceTest);
  });
}

@reflectiveTest
class DisposesWhatItMadeTest extends StateClassTest {
  @override
  void setUp() {
    rule = DisposeNotifier();
    super.setUp();
  }

  Future<void> test_closed_no_lint() => expectIn('''
  final _links = LinkManager();
  @override
  void dispose() {
    _links.close();
    super.dispose();
  }
  Widget build(BuildContext context) => Text(_links);
''');

  Future<void> test_ended_by_a_helper_for_each_no_lint() => expectIn('''
  late final _nodes = [for (var i = 0; i < 3; i++) FocusNode()];
  final _byName = <String, FocusNode>{};
  FocusNode node(String name) => _byName.putIfAbsent(name, FocusNode.new);
  @override
  void dispose() {
    _nodes.forEach(_kill);
    _byName.values.forEach(_kill);
    super.dispose();
  }
  void _kill(FocusNode node) => node.dispose();
  Widget build(BuildContext context) => Text(_nodes);
''');

  Future<void> test_ended_under_another_name_no_lint() => expectIn('''
  FocusNode? _node;
  final _other = FocusNode();
  FocusNode get _focus => _node ??= FocusNode();
  @override
  void dispose() {
    _focus.dispose();
    final other = _other;
    other.dispose();
    super.dispose();
  }
  Widget build(BuildContext context) => Text([_node, _other]);
''');

  Future<void> test_tear_off_given_to_who_runs_it_no_lint() => expectIn(
    '''
  final _cleanUp = <VoidCallback>[];
  final _a = FocusNode();
  final _b = FocusNode();
  final _c = LinkManager();
  final _d = FocusNode();
  void start(Ref ref) {
    _cleanUp.add(_a.dispose);
    disposers..add(_b.dispose)..add(() => _d.dispose());
    ref.onDispose(_c.close);
  }
  @override
  void dispose() {
    for (final end in _cleanUp) {
      end();
    }
    super.dispose();
  }
  Widget build(BuildContext context) => Text([_a, _b, _c, _d]);
''',
    mixins: 'with DisposersMixin',
  );

  Future<void> test_tear_off_nobody_runs_reports_lint() => expectIn('''
  final _cleanUp = <VoidCallback>[];
  final [!_a = FocusNode()!];
  @override
  void initState() {
    super.initState();
    _cleanUp.add(_a.dispose);
  }
  Widget build(BuildContext context) => Text(_a);
''');

  Future<void> test_own_beside_a_given_one() => expectIn('''
  ScrollController? _own;
  ScrollController get _c => widget.c ?? (_own ??= ScrollController());
  late final _d = widget.c ?? ScrollController();
  @override
  void dispose() {
    _own?.dispose();
    if (widget.c == null) _d.dispose();
    super.dispose();
  }
  Widget build(BuildContext context) => Text([_c, _d]);
''');

  Future<void> test_own_beside_a_given_one_kept_reports_lint() => expectIn('''
  late final ScrollController [!_c = widget.c ?? ScrollController()!];
  late final [!_d = switch (widget.c) {
    final c? => c,
    _ => ScrollController(),
  }!];
  Widget build(BuildContext context) => Text([_c, _d]);
''');

  Future<void> test_kept_in_a_collection_reports_lint() => expectIn('''
  final [!_byName = <String, FocusNode>{}!];
  final [!_nodes = <FocusNode>[]!];
  @override
  void initState() {
    super.initState();
    _byName['a'] = FocusNode();
    _nodes.add(FocusNode());
  }
  Widget build(BuildContext context) => Text([_byName, _nodes]);
''');

  Future<void> test_only_the_other_one_made_by_a_helper_reports_lint() =>
      expectIn('''
  late final _a = _make();
  late final [!_b = _make()!];
  FocusNode _make() => FocusNode();
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }
  Widget build(BuildContext context) => Text([_a, _b]);
''');
}

@reflectiveTest
class LetsGoOfWhatItListensToTest extends StateClassTest {
  @override
  void setUp() {
    rule = RemoveListener();
    super.setUp();
  }

  Future<void> test_own_animation_no_lint() => expectIn('''
  final _c = AnimationController();
  final _tabs = TabController();
  late final CurvedAnimation _curve;
  late final Animation<double> _size;
  late final Animation<double> _color;
  late final Listenable _both;
  @override
  void initState() {
    super.initState();
    _curve = CurvedAnimation(parent: _c)..addListener(() {});
    _size = _c.drive(Tween<double>())..addListener(_f);
    _color = Tween<double>().animate(_curve)..addStatusListener((_) {});
    _both = Listenable.merge([_c, _tabs])..addListener(_f);
    _tabs.animation!.addListener(_f);
  }
  @override
  void dispose() {
    _c.dispose();
    _tabs.dispose();
    super.dispose();
  }
  Object get all => [_size, _color, _both];
''');

  Future<void> test_animation_of_a_given_one_reports_lint() => expectIn('''
  final _c = AnimationController();
  late final Animation<double> _size;
  late final Listenable _both;
  @override
  void initState() {
    super.initState();
    _size = widget.anim.drive(Tween<double>())[!..addListener(_f)!];
    _both = Listenable.merge([_c, widget.anim])[!..addListener(_f)!];
  }
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }
  Object get all => [_size, _both];
''');

  Future<void> test_own_or_given_through_a_getter_no_lint() => expectIn('''
  ScrollController? _own;
  ScrollController get _c => widget.c ?? (_own ??= ScrollController());
  @override
  void initState() {
    super.initState();
    _c.addListener(_f);
  }
  @override
  void dispose() {
    widget.c?.removeListener(_f);
    _own?.dispose();
    super.dispose();
  }
''');

  Future<void> test_given_one_left_with_the_listener_reports_lint() =>
      expectIn('''
  late final _c = widget.c ?? ScrollController();
  ScrollController? _own;
  @override
  void initState() {
    super.initState();
    [!_c.addListener(_f)!];
    [!(widget.c ?? (_own ??= ScrollController())).addListener(_f)!];
  }
  @override
  void dispose() {
    if (widget.c == null) _c.dispose();
    _own?.dispose();
    super.dispose();
  }
''');

  Future<void> test_callbacks_of_one_controller_no_lint() => expectIn('''
  late final _c = ScrollController(
    onAttach: (position) => position.isScrolling.addListener(_f),
    onDetach: (position) => position.isScrolling.removeListener(_f),
  );
  @override
  void initState() {
    super.initState();
    _c.toString();
  }
''');

  Future<void> test_made_here_and_kept_elsewhere_no_lint() => expectIn(
    '''
  final _tuples = <int, Tuple>{};
  late final List<AnimationController> _faders;
  @override
  void initState() {
    super.initState();
    _start(1);
    _start(2);
    _faders = [1, 2].map((_) => _fader()).toList();
  }
  void _start(int key) {
    final controller = AnimationController();
    controller.addListener(_f);
    _tuples[key] = Tuple(controller);
  }
  AnimationController _fader() {
    final controller = AnimationController();
    controller.addStatusListener((_) {});
    return controller;
  }
  @override
  void dispose() {
    for (final key in [1, 2]) {
      _tuples[key]!.dispose();
    }
    for (final fader in _faders) {
      fader.dispose();
    }
    super.dispose();
  }
''',
    others: '''
class Tuple {
  Tuple(this.controller);
  final AnimationController controller;
  void dispose() => controller.dispose();
}
''',
  );

  Future<void> test_named_by_a_pattern_no_lint() => expectIn('''
  @override
  void initState() {
    super.initState();
    if (widget.c case final c?) c.addListener(_f);
  }
  @override
  void dispose() {
    if (widget.c case final given?) given.removeListener(_f);
    super.dispose();
  }
''');

  Future<void> test_field_with_the_name_of_a_local_reports_lint() => expectIn(
    '''
  final c = ScrollController();
  @override
  void initState() {
    super.initState();
    final c = widget.a;
    [!c.addListener(_f)!];
  }
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }
''',
  );

  Future<void> test_closure_reports_lint() => expectIn('''
  @override
  void initState() {
    super.initState();
    [!widget.a.addListener(() => setState(() {}))!];
  }
  @override
  void dispose() {
    widget.a.removeListener(() => setState(() {}));
    super.dispose();
  }
''');
}

@reflectiveTest
class ListensOnceTest extends StateClassTest {
  @override
  void setUp() {
    rule = DuplicateListener();
    super.setUp();
  }

  Future<void> test_old_left_through_the_getter_no_lint() => expectIn('''
  ScrollController? _own;
  ScrollController get _c => widget.c ?? (_own ??= ScrollController());
  @override
  void initState() {
    super.initState();
    _c.addListener(_f);
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    if (old.c != widget.c) {
      (old.c ?? _own)?.removeListener(_f);
      _c.addListener(_f);
    }
  }
''');

  Future<void> test_new_one_first_no_lint() => expectIn('''
  late ScrollController _b;
  @override
  void initState() {
    super.initState();
    widget.a.addListener(_f);
    _b = widget.b;
    _b.addListener(_f);
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    if (old.a != widget.a) {
      widget.a.addListener(_f);
      old.a.removeListener(_f);
    }
    final before = _b;
    _b = widget.b;
    _b.addListener(_f);
    before.removeListener(_f);
  }
''');

  Future<void> test_left_when_there_is_one_no_lint() => expectIn('''
  ScrollController? _c;
  bool get _hasOne => _c != null;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    _follow();
  }
  void _follow() {
    final next = widget.c ?? PrimaryScrollController.of(context);
    if (next == _c) return;
    if (_hasOne) {
      _c!.removeListener(_f);
    }
    _c = next;
    _c!.addListener(_f);
  }
''');

  Future<void> test_each_of_a_list_no_lint() => expectIn('''
  var _all = <ScrollController>[];
  void _attach() {
    _all = List.of(widget.many);
    for (final c in _all) {
      c.addListener(_f);
    }
  }
  void _detach() {
    for (var i = 0; i < _all.length; i++) {
      _all[i].removeListener(_f);
    }
  }
  @override
  void initState() {
    super.initState();
    _attach();
    final two = [FocusNode(), FocusNode()];
    two[0].addListener(_f);
    two[1].addListener(_f);
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    _detach();
    _attach();
  }
''');

  Future<void> test_made_anew_no_lint() => expectIn('''
  late ScrollController _store;
  void _create() {
    _store = ScrollController()..addListener(_f);
    final local = FocusNode();
    local.addListener(_f);
  }
  @override
  void initState() {
    super.initState();
    _create();
  }
  void renew() {
    _store.dispose();
    _create();
  }
''');

  Future<void> test_every_rebuild_reports_lint() => expectIn('''
  final _own = ScrollController();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    [!_own.addListener(_f)!];
    if (widget.c != null) {
      [!widget.c!.addListener(_f)!];
    }
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    [!widget.a.addListener(_f)!];
  }
  Widget build(BuildContext context) {
    [!widget.b.addListener(_f)!];
    return const Text('');
  }
''');

  Future<void> test_first_time_only_no_lint() => expectIn('''
  ScrollController? _c;
  var _isReady = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c == null) {
      _c = PrimaryScrollController.of(context);
      _c!.addListener(_f);
    }
    if (_isReady) return;
    _isReady = true;
    widget.a.addListener(_f);
  }
''');

  Future<void> test_one_way_out_keeps_the_old_one_reports_lint() => expectIn('''
  ScrollController? _own;
  ScrollController get _c => widget.c ?? (_own ??= ScrollController());
  @override
  void initState() {
    super.initState();
    _c.addListener(_f);
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    if (old.c == null && widget.c != null) {
      _own?.dispose();
      _own = null;
    } else if (old.c != null && widget.c == null) {
      old.c!.removeListener(_f);
    }
    [!_c.addListener(_f)!];
  }
''');

  Future<void> test_same_one_under_two_names_reports_lint() => expectIn('''
  final _own = ScrollController();
  ScrollController get _c => _own;
  @override
  void initState() {
    super.initState();
    final local = _own;
    local.addListener(_f);
    [!_c.addListener(_f)!];
  }
''');

  Future<void> test_animation_derived_again_reports_lint() => expectIn('''
  final _c = AnimationController();
  @override
  void initState() {
    super.initState();
    _derive();
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    _derive();
  }
  void _derive() {
    final size = _c.drive(Tween<double>());
    [!size.addListener(_f)!];
  }
''');
}

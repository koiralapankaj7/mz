import 'dart:ui' show SemanticsHitTestBehavior, SemanticsInputType;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

Set<String> _liveIdentifiers(WidgetTester tester) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final ids = <String>{};
  void walk(SemanticsNode node) {
    if (node.identifier.isNotEmpty) ids.add(node.identifier);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  return ids;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Localizations(
    locale: const Locale('en'),
    delegates: const [DefaultWidgetsLocalizations.delegate],
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 600)),
      child: child,
    ),
  ),
);

void _noop() {}
void _noop2() {}
void _noopSelection(TextSelection _) {}
void _noopSelection2(TextSelection _) {}
void _noopText(String _) {}
void _noopText2(String _) {}
void _noopCursor(bool _) {}
void _noopCursor2(bool _) {}

const _actionA = CustomSemanticsAction(label: 'Action A');
const _actionB = CustomSemanticsAction(label: 'Action B');
const _actionC = CustomSemanticsAction(label: 'Action C');

SemanticsProperties _allPlainBase() => SemanticsProperties(
  enabled: true,
  checked: true,
  mixed: false,
  expanded: true,
  selected: false,
  toggled: true,
  button: true,
  link: true,
  linkUrl: Uri.parse('https://example.com/base'),
  header: true,
  headingLevel: 2,
  textField: true,
  slider: false,
  keyboardKey: false,
  readOnly: false,
  focused: true,
  accessibilityFocusBlockType: AccessibilityFocusBlockType.blockNode,
  inMutuallyExclusiveGroup: true,
  hidden: false,
  obscured: false,
  multiline: true,
  scopesRoute: true,
  namesRoute: true,
  image: false,
  liveRegion: true,
  isRequired: true,
  maxValueLength: 100,
  currentValueLength: 10,
  identifier: 'base.id',
  traversalParentIdentifier: 'base.parent',
  traversalChildIdentifier: 'base.child',
  label: 'Base label',
  value: 'Base value',
  increasedValue: 'Base inc',
  decreasedValue: 'Base dec',
  hint: 'Base hint',
  tooltip: 'Base tip',
  hintOverrides: const SemanticsHintOverrides(
    onTapHint: 'base tap',
    onLongPressHint: 'base press',
  ),
  textDirection: TextDirection.ltr,
  sortKey: const OrdinalSortKey(1),
  tagForChildren: const SemanticsTag('base.tag'),
  role: SemanticsRole.dialog,
  controlsNodes: const {'base.ctrl'},
  inputType: SemanticsInputType.email,
  validationResult: SemanticsValidationResult.invalid,
  hitTestBehavior: SemanticsHitTestBehavior.opaque,
  minValue: '0',
  maxValue: '100',
  onTap: _noop,
  onLongPress: _noop,
  onScrollLeft: _noop,
  onScrollRight: _noop,
  onScrollUp: _noop,
  onScrollDown: _noop,
  onIncrease: _noop,
  onDecrease: _noop,
  onCopy: _noop,
  onCut: _noop,
  onPaste: _noop,
  onMoveCursorForwardByCharacter: _noopCursor,
  onMoveCursorBackwardByCharacter: _noopCursor,
  onMoveCursorForwardByWord: _noopCursor,
  onMoveCursorBackwardByWord: _noopCursor,
  onSetSelection: _noopSelection,
  onSetText: _noopText,
  onDidGainAccessibilityFocus: _noop,
  onDidLoseAccessibilityFocus: _noop,
  onFocus: _noop,
  onDismiss: _noop,
  onExpand: _noop,
  onCollapse: _noop,
  customSemanticsActions: {_actionA: _noop, _actionB: _noop},
);

SemanticsProperties _allPlainOverride() => SemanticsProperties(
  enabled: false,
  checked: false,
  mixed: true,
  expanded: false,
  selected: true,
  toggled: false,
  button: false,
  link: true,
  linkUrl: Uri.parse('https://example.com/override'),
  header: false,
  headingLevel: 4,
  textField: false,
  slider: true,
  keyboardKey: true,
  readOnly: true,
  focused: false,
  accessibilityFocusBlockType: AccessibilityFocusBlockType.blockSubtree,
  inMutuallyExclusiveGroup: false,
  hidden: true,
  obscured: true,
  multiline: false,
  scopesRoute: false,
  namesRoute: false,
  image: true,
  liveRegion: false,
  isRequired: false,
  maxValueLength: 250,
  currentValueLength: 42,
  identifier: 'override.id',
  traversalParentIdentifier: 'override.parent',
  traversalChildIdentifier: 'override.child',
  label: 'Override label',
  value: 'Override value',
  increasedValue: 'Override inc',
  decreasedValue: 'Override dec',
  hint: 'Override hint',
  tooltip: 'Override tip',
  hintOverrides: const SemanticsHintOverrides(
    onTapHint: 'override tap',
    onLongPressHint: 'override press',
  ),
  textDirection: TextDirection.rtl,
  sortKey: const OrdinalSortKey(9),
  tagForChildren: const SemanticsTag('override.tag'),
  role: SemanticsRole.status,
  controlsNodes: const {'override.ctrl'},
  inputType: SemanticsInputType.phone,
  validationResult: SemanticsValidationResult.valid,
  hitTestBehavior: SemanticsHitTestBehavior.transparent,
  minValue: '10',
  maxValue: '500',
  onTap: _noop2,
  onLongPress: _noop2,
  onScrollLeft: _noop2,
  onScrollRight: _noop2,
  onScrollUp: _noop2,
  onScrollDown: _noop2,
  onIncrease: _noop2,
  onDecrease: _noop2,
  onCopy: _noop2,
  onCut: _noop2,
  onPaste: _noop2,
  onMoveCursorForwardByCharacter: _noopCursor2,
  onMoveCursorBackwardByCharacter: _noopCursor2,
  onMoveCursorForwardByWord: _noopCursor2,
  onMoveCursorBackwardByWord: _noopCursor2,
  onSetSelection: _noopSelection2,
  onSetText: _noopText2,
  onDidGainAccessibilityFocus: _noop2,
  onDidLoseAccessibilityFocus: _noop2,
  onFocus: _noop2,
  onDismiss: _noop2,
  onExpand: _noop2,
  onCollapse: _noop2,
  customSemanticsActions: {_actionB: _noop2, _actionC: _noop2},
);

final class _CustomIdentifierBridgeResolver
    extends MzSemanticsResolver<String> {
  _CustomIdentifierBridgeResolver(this._prefix, this._onApply)
    : super.identifiers((t) => '$_prefix.$t');

  final String _prefix;
  final VoidCallback _onApply;

  @override
  bool get isIdentifierOnly => true;

  @override
  bool applyTo(
    SemanticsConfiguration config,
    String target, {
    TextDirection? textDirection,
    bool preserveRole = false,
    bool preserveBoundary = false,
  }) {
    _onApply();
    config.identifier = '$_prefix.$target';
    if (!preserveBoundary) config.isSemanticBoundary = true;
    return true;
  }
}

void main() {
  group('mzMergeSemanticsProperties full 77-field coverage', () {
    test('empty override inherits every non-deprecated field from base', () {
      final base = _allPlainBase();
      final merged = mzMergeSemanticsProperties(
        base,
        const SemanticsProperties(),
      );

      expect(merged.enabled, base.enabled);
      expect(merged.checked, base.checked);
      expect(merged.mixed, base.mixed);
      expect(merged.expanded, base.expanded);
      expect(merged.selected, base.selected);
      expect(merged.toggled, base.toggled);
      expect(merged.button, base.button);
      expect(merged.link, base.link);
      expect(merged.linkUrl, base.linkUrl);
      expect(merged.header, base.header);
      expect(merged.headingLevel, base.headingLevel);
      expect(merged.textField, base.textField);
      expect(merged.slider, base.slider);
      expect(merged.keyboardKey, base.keyboardKey);
      expect(merged.readOnly, base.readOnly);
      expect(merged.focused, base.focused);
      expect(
        merged.accessibilityFocusBlockType,
        base.accessibilityFocusBlockType,
      );
      expect(merged.inMutuallyExclusiveGroup, base.inMutuallyExclusiveGroup);
      expect(merged.hidden, base.hidden);
      expect(merged.obscured, base.obscured);
      expect(merged.multiline, base.multiline);
      expect(merged.scopesRoute, base.scopesRoute);
      expect(merged.namesRoute, base.namesRoute);
      expect(merged.image, base.image);
      expect(merged.liveRegion, base.liveRegion);
      expect(merged.isRequired, base.isRequired);
      expect(merged.maxValueLength, base.maxValueLength);
      expect(merged.currentValueLength, base.currentValueLength);
      expect(merged.identifier, base.identifier);
      expect(merged.traversalParentIdentifier, base.traversalParentIdentifier);
      expect(merged.traversalChildIdentifier, base.traversalChildIdentifier);
      expect(merged.label, base.label);
      expect(merged.value, base.value);
      expect(merged.increasedValue, base.increasedValue);
      expect(merged.decreasedValue, base.decreasedValue);
      expect(merged.hint, base.hint);
      expect(merged.tooltip, base.tooltip);
      expect(merged.hintOverrides, base.hintOverrides);
      expect(merged.textDirection, base.textDirection);
      expect(merged.sortKey, base.sortKey);
      expect(merged.tagForChildren, base.tagForChildren);
      expect(merged.role, base.role);
      expect(merged.controlsNodes, base.controlsNodes);
      expect(merged.inputType, base.inputType);
      expect(merged.validationResult, base.validationResult);
      expect(merged.hitTestBehavior, base.hitTestBehavior);
      expect(merged.minValue, base.minValue);
      expect(merged.maxValue, base.maxValue);
      expect(merged.onTap, same(base.onTap));
      expect(merged.onLongPress, same(base.onLongPress));
      expect(merged.onScrollLeft, same(base.onScrollLeft));
      expect(merged.onScrollRight, same(base.onScrollRight));
      expect(merged.onScrollUp, same(base.onScrollUp));
      expect(merged.onScrollDown, same(base.onScrollDown));
      expect(merged.onIncrease, same(base.onIncrease));
      expect(merged.onDecrease, same(base.onDecrease));
      expect(merged.onCopy, same(base.onCopy));
      expect(merged.onCut, same(base.onCut));
      expect(merged.onPaste, same(base.onPaste));
      expect(
        merged.onMoveCursorForwardByCharacter,
        same(base.onMoveCursorForwardByCharacter),
      );
      expect(
        merged.onMoveCursorBackwardByCharacter,
        same(base.onMoveCursorBackwardByCharacter),
      );
      expect(
        merged.onMoveCursorForwardByWord,
        same(base.onMoveCursorForwardByWord),
      );
      expect(
        merged.onMoveCursorBackwardByWord,
        same(base.onMoveCursorBackwardByWord),
      );
      expect(merged.onSetSelection, same(base.onSetSelection));
      expect(merged.onSetText, same(base.onSetText));
      expect(
        merged.onDidGainAccessibilityFocus,
        same(base.onDidGainAccessibilityFocus),
      );
      expect(
        merged.onDidLoseAccessibilityFocus,
        same(base.onDidLoseAccessibilityFocus),
      );
      expect(merged.onFocus, same(base.onFocus));
      expect(merged.onDismiss, same(base.onDismiss));
      expect(merged.onExpand, same(base.onExpand));
      expect(merged.onCollapse, same(base.onCollapse));
      expect(merged.customSemanticsActions, base.customSemanticsActions);
    });

    test('populated override wins every field and merges custom actions', () {
      final base = _allPlainBase();
      final over = _allPlainOverride();
      final merged = mzMergeSemanticsProperties(base, over);

      expect(merged.enabled, over.enabled);
      expect(merged.checked, over.checked);
      expect(merged.mixed, over.mixed);
      expect(merged.expanded, over.expanded);
      expect(merged.selected, over.selected);
      expect(merged.toggled, over.toggled);
      expect(merged.button, over.button);
      expect(merged.link, over.link);
      expect(merged.linkUrl, over.linkUrl);
      expect(merged.header, over.header);
      expect(merged.headingLevel, over.headingLevel);
      expect(merged.textField, over.textField);
      expect(merged.slider, over.slider);
      expect(merged.keyboardKey, over.keyboardKey);
      expect(merged.readOnly, over.readOnly);
      expect(merged.focused, over.focused);
      expect(
        merged.accessibilityFocusBlockType,
        over.accessibilityFocusBlockType,
      );
      expect(merged.inMutuallyExclusiveGroup, over.inMutuallyExclusiveGroup);
      expect(merged.hidden, over.hidden);
      expect(merged.obscured, over.obscured);
      expect(merged.multiline, over.multiline);
      expect(merged.scopesRoute, over.scopesRoute);
      expect(merged.namesRoute, over.namesRoute);
      expect(merged.image, over.image);
      expect(merged.liveRegion, over.liveRegion);
      expect(merged.isRequired, over.isRequired);
      expect(merged.maxValueLength, over.maxValueLength);
      expect(merged.currentValueLength, over.currentValueLength);
      expect(merged.identifier, over.identifier);
      expect(merged.traversalParentIdentifier, over.traversalParentIdentifier);
      expect(merged.traversalChildIdentifier, over.traversalChildIdentifier);
      expect(merged.label, over.label);
      expect(merged.value, over.value);
      expect(merged.increasedValue, over.increasedValue);
      expect(merged.decreasedValue, over.decreasedValue);
      expect(merged.hint, over.hint);
      expect(merged.tooltip, over.tooltip);
      expect(merged.hintOverrides, over.hintOverrides);
      expect(merged.textDirection, over.textDirection);
      expect(merged.sortKey, over.sortKey);
      expect(merged.tagForChildren, over.tagForChildren);
      expect(merged.role, over.role);
      expect(merged.controlsNodes, over.controlsNodes);
      expect(merged.inputType, over.inputType);
      expect(merged.validationResult, over.validationResult);
      expect(merged.hitTestBehavior, over.hitTestBehavior);
      expect(merged.minValue, over.minValue);
      expect(merged.maxValue, over.maxValue);
      expect(merged.onTap, same(over.onTap));
      expect(merged.onLongPress, same(over.onLongPress));
      expect(merged.onScrollLeft, same(over.onScrollLeft));
      expect(merged.onScrollRight, same(over.onScrollRight));
      expect(merged.onScrollUp, same(over.onScrollUp));
      expect(merged.onScrollDown, same(over.onScrollDown));
      expect(merged.onIncrease, same(over.onIncrease));
      expect(merged.onDecrease, same(over.onDecrease));
      expect(merged.onCopy, same(over.onCopy));
      expect(merged.onCut, same(over.onCut));
      expect(merged.onPaste, same(over.onPaste));
      expect(
        merged.onMoveCursorForwardByCharacter,
        same(over.onMoveCursorForwardByCharacter),
      );
      expect(
        merged.onMoveCursorBackwardByCharacter,
        same(over.onMoveCursorBackwardByCharacter),
      );
      expect(
        merged.onMoveCursorForwardByWord,
        same(over.onMoveCursorForwardByWord),
      );
      expect(
        merged.onMoveCursorBackwardByWord,
        same(over.onMoveCursorBackwardByWord),
      );
      expect(merged.onSetSelection, same(over.onSetSelection));
      expect(merged.onSetText, same(over.onSetText));
      expect(
        merged.onDidGainAccessibilityFocus,
        same(over.onDidGainAccessibilityFocus),
      );
      expect(
        merged.onDidLoseAccessibilityFocus,
        same(over.onDidLoseAccessibilityFocus),
      );
      expect(merged.onFocus, same(over.onFocus));
      expect(merged.onDismiss, same(over.onDismiss));
      expect(merged.onExpand, same(over.onExpand));
      expect(merged.onCollapse, same(over.onCollapse));
      expect(merged.customSemanticsActions, {
        _actionA: _noop,
        _actionB: _noop2,
        _actionC: _noop2,
      });
    });

    test('attributed strings, link=false clearing linkUrl, and partial '
        'hintOverrides merge cleanly', () {
      final attributed = SemanticsProperties(
        attributedLabel: AttributedString('Attr label'),
        attributedValue: AttributedString('Attr value'),
        attributedIncreasedValue: AttributedString('Attr inc'),
        attributedDecreasedValue: AttributedString('Attr dec'),
        attributedHint: AttributedString('Attr hint'),
        link: false,
        hintOverrides: const SemanticsHintOverrides(onTapHint: 'child tap'),
      );

      // Attributed overrides plain & link=false clears base linkUrl.
      final aOverPlain = mzMergeSemanticsProperties(
        _allPlainBase(),
        attributed,
      );
      expect(aOverPlain.label, isNull);
      expect(aOverPlain.attributedLabel?.string, 'Attr label');
      expect(aOverPlain.value, isNull);
      expect(aOverPlain.attributedValue?.string, 'Attr value');
      expect(aOverPlain.increasedValue, isNull);
      expect(aOverPlain.attributedIncreasedValue?.string, 'Attr inc');
      expect(aOverPlain.decreasedValue, isNull);
      expect(aOverPlain.attributedDecreasedValue?.string, 'Attr dec');
      expect(aOverPlain.hint, isNull);
      expect(aOverPlain.attributedHint?.string, 'Attr hint');
      expect(aOverPlain.link, isFalse);
      expect(aOverPlain.linkUrl, isNull);
      expect(aOverPlain.hintOverrides?.onTapHint, 'child tap');
      expect(aOverPlain.hintOverrides?.onLongPressHint, 'base press');

      // Plain overrides attributed cleanly.
      final plainOverAttr = mzMergeSemanticsProperties(
        attributed,
        const SemanticsProperties(
          label: 'Plain label',
          value: 'Plain value',
          increasedValue: 'Plain inc',
          decreasedValue: 'Plain dec',
          hint: 'Plain hint',
        ),
      );
      expect(plainOverAttr.label, 'Plain label');
      expect(plainOverAttr.attributedLabel, isNull);
      expect(plainOverAttr.value, 'Plain value');
      expect(plainOverAttr.attributedValue, isNull);
      expect(plainOverAttr.increasedValue, 'Plain inc');
      expect(plainOverAttr.attributedIncreasedValue, isNull);
      expect(plainOverAttr.decreasedValue, 'Plain dec');
      expect(plainOverAttr.attributedDecreasedValue, isNull);
      expect(plainOverAttr.hint, 'Plain hint');
      expect(plainOverAttr.attributedHint, isNull);
    });
  });

  group('mzApplySemanticsProperties full 77-field coverage', () {
    test('overlays all plain fields onto SemanticsConfiguration', () {
      const existingAction = CustomSemanticsAction(label: 'Built-in');
      final config = SemanticsConfiguration()
        ..customSemanticsActions = {existingAction: _noop2};

      final props = _allPlainBase();
      mzApplySemanticsProperties(
        config,
        props,
        textDirection: TextDirection.ltr,
      );

      expect(config.isEnabled, props.enabled);
      expect(config.isChecked, props.checked);
      expect(config.isCheckStateMixed, props.mixed);
      expect(config.isExpanded, props.expanded);
      expect(config.isSelected, props.selected);
      expect(config.isToggled, props.toggled);
      expect(config.isButton, props.button);
      expect(config.isLink, props.link);
      expect(config.linkUrl, props.linkUrl);
      expect(config.isHeader, props.header);
      expect(config.headingLevel, props.headingLevel);
      expect(config.isTextField, props.textField);
      expect(config.isSlider, props.slider);
      expect(config.isKeyboardKey, props.keyboardKey);
      expect(config.isReadOnly, props.readOnly);
      expect(config.isFocused, props.focused);
      expect(
        config.accessibilityFocusBlockType,
        props.accessibilityFocusBlockType,
      );
      expect(config.isInMutuallyExclusiveGroup, props.inMutuallyExclusiveGroup);
      expect(config.isHidden, props.hidden);
      expect(config.isObscured, props.obscured);
      expect(config.isMultiline, props.multiline);
      expect(config.scopesRoute, props.scopesRoute);
      expect(config.explicitChildNodes, isTrue);
      expect(config.namesRoute, props.namesRoute);
      expect(config.isImage, props.image);
      expect(config.liveRegion, props.liveRegion);
      expect(config.isRequired, props.isRequired);
      expect(config.maxValueLength, props.maxValueLength);
      expect(config.currentValueLength, props.currentValueLength);
      expect(config.identifier, props.identifier);
      expect(config.isSemanticBoundary, isTrue);
      expect(config.traversalParentIdentifier, props.traversalParentIdentifier);
      expect(config.traversalChildIdentifier, props.traversalChildIdentifier);
      expect(config.label, props.label);
      expect(config.value, props.value);
      expect(config.increasedValue, props.increasedValue);
      expect(config.decreasedValue, props.decreasedValue);
      expect(config.hint, props.hint);
      expect(config.tooltip, props.tooltip);
      expect(config.hintOverrides, props.hintOverrides);
      expect(config.textDirection, props.textDirection);
      expect(config.sortKey, props.sortKey);
      expect(config.tagsForChildren, contains(props.tagForChildren));
      expect(config.role, props.role);
      expect(config.controlsNodes, props.controlsNodes);
      expect(config.inputType, props.inputType);
      expect(config.validationResult, props.validationResult);
      expect(config.hitTestBehavior, props.hitTestBehavior);
      expect(config.minValue, props.minValue);
      expect(config.maxValue, props.maxValue);
      expect(config.onTap, same(props.onTap));
      expect(config.onLongPress, same(props.onLongPress));
      expect(config.onScrollLeft, same(props.onScrollLeft));
      expect(config.onScrollRight, same(props.onScrollRight));
      expect(config.onScrollUp, same(props.onScrollUp));
      expect(config.onScrollDown, same(props.onScrollDown));
      expect(config.onIncrease, same(props.onIncrease));
      expect(config.onDecrease, same(props.onDecrease));
      expect(config.onCopy, same(props.onCopy));
      expect(config.onCut, same(props.onCut));
      expect(config.onPaste, same(props.onPaste));
      expect(
        config.onMoveCursorForwardByCharacter,
        same(props.onMoveCursorForwardByCharacter),
      );
      expect(
        config.onMoveCursorBackwardByCharacter,
        same(props.onMoveCursorBackwardByCharacter),
      );
      expect(
        config.getActionHandler(SemanticsAction.moveCursorForwardByWord),
        isNotNull,
      );
      expect(
        config.getActionHandler(SemanticsAction.moveCursorBackwardByWord),
        isNotNull,
      );
      expect(config.onSetSelection, same(props.onSetSelection));
      expect(config.onSetText, same(props.onSetText));
      expect(
        config.onDidGainAccessibilityFocus,
        same(props.onDidGainAccessibilityFocus),
      );
      expect(
        config.onDidLoseAccessibilityFocus,
        same(props.onDidLoseAccessibilityFocus),
      );
      expect(config.onFocus, same(props.onFocus));
      expect(config.onDismiss, same(props.onDismiss));
      expect(config.onExpand, same(props.onExpand));
      expect(config.onCollapse, same(props.onCollapse));
      expect(config.customSemanticsActions, {
        existingAction: _noop2,
        _actionA: _noop,
        _actionB: _noop,
      });
    });

    test('applies attributed strings, fallback textDirection, preserveRole, '
        'and preserveBoundary', () {
      final config = SemanticsConfiguration()
        ..role = SemanticsRole.cell
        ..isSemanticBoundary = false
        ..explicitChildNodes = false;

      mzApplySemanticsProperties(
        config,
        SemanticsProperties(
          identifier: 'attr.id',
          role: SemanticsRole.dialog,
          scopesRoute: true,
          attributedLabel: AttributedString('A-label'),
          attributedValue: AttributedString('A-val'),
          attributedIncreasedValue: AttributedString('A-inc'),
          attributedDecreasedValue: AttributedString('A-dec'),
          attributedHint: AttributedString('A-hint'),
        ),
        textDirection: TextDirection.rtl,
        preserveRole: true,
        preserveBoundary: true,
      );

      expect(config.identifier, 'attr.id');
      expect(config.role, SemanticsRole.cell);
      expect(config.isSemanticBoundary, isFalse);
      expect(config.explicitChildNodes, isFalse);
      expect(config.textDirection, TextDirection.rtl);
      expect(config.attributedLabel.string, 'A-label');
      expect(config.attributedValue.string, 'A-val');
      expect(config.attributedIncreasedValue.string, 'A-inc');
      expect(config.attributedDecreasedValue.string, 'A-dec');
      expect(config.attributedHint.string, 'A-hint');
    });
  });

  group('MzSemanticsResolver<T> covariance and {Object? identity}', () {
    test('disabled sentinel is covariant across arbitrary target types', () {
      const MzSemanticsResolver<String> strDisabled =
          MzSemanticsResolver.disabled;
      const MzSemanticsResolver<int> intDisabled = MzSemanticsResolver.disabled;
      expect(strDisabled.isDisabled, isTrue);
      expect(intDisabled.isDisabled, isTrue);
      expect(strDisabled.resolve('any'), isNull);
      expect(intDisabled.resolve(42), isNull);
      expect(strDisabled, equals(intDisabled));
      expect(strDisabled.hashCode, equals(intDisabled.hashCode));

      final builder = DiagnosticPropertiesBuilder();
      MzSemanticsResolver.disabled.debugFillProperties(builder);
      expect(
        builder.properties.any((p) => p.name == 'disabled' && p.value == true),
        isTrue,
      );
    });

    test('identity compares identity + resolver kind instead of closure', () {
      final a1 = MzSemanticsResolver<String>(
        (t) => SemanticsProperties(identifier: 'a.$t'),
        identity: 'orders',
      );
      final a2 = MzSemanticsResolver<String>(
        (t) => SemanticsProperties(identifier: 'a.$t'),
        identity: 'orders',
      );
      final idKind = MzSemanticsResolver<String>.identifiers(
        (t) => 'a.$t',
        identity: 'orders',
      );
      final idKind2 = MzSemanticsResolver<String>.identifiers(
        (t) => 'a.$t',
        identity: 'orders',
      );
      final diffId = MzSemanticsResolver<String>(
        (t) => SemanticsProperties(identifier: 'a.$t'),
        identity: 'invoices',
      );
      final noId = MzSemanticsResolver<String>(
        (t) => SemanticsProperties(identifier: 'a.$t'),
      );

      expect(a1, equals(a2));
      expect(a1.hashCode, equals(a2.hashCode));
      expect(idKind, equals(idKind2));
      expect(idKind.hashCode, equals(idKind2.hashCode));
      expect(a1, isNot(equals(idKind)));
      expect(a1, isNot(equals(diffId)));
      expect(a1, isNot(equals(noId)));

      // Merged resolvers with stable-identity children compare equal.
      final m1 = MzSemanticsResolver.merge(a1, idKind);
      final m2 = MzSemanticsResolver.merge(a2, idKind2);
      expect(m1, equals(m2));
      expect(m1.hashCode, equals(m2.hashCode));

      final props = DiagnosticPropertiesBuilder();
      a1.debugFillProperties(props);
      expect(
        props.properties.any(
          (p) => p.name == 'identity' && p.value == 'orders',
        ),
        isTrue,
      );
    });

    testWidgets('inline-closure {Object? identity} prevents spurious '
        'resolve() calls across 10 parent rebuilds, and flushes on change', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var calls = 0;
        var identity = 'orders-v1';
        var unrelatedTick = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Column(
                  children: [
                    Text('Tick $unrelatedTick'),
                    MzSemanticsAnnotation<String>(
                      // Fresh inline closure every build, stabilized by
                      // `identity`.
                      resolver: MzSemanticsResolver<String>.identifiers((
                        target,
                      ) {
                        calls++;
                        return '$identity.$target';
                      }, identity: identity),
                      target: 'card',
                      child: const Text('Order'),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        final initialCalls = calls;
        expect(initialCalls, greaterThan(0));
        expect(find.bySemanticsIdentifier('orders-v1.card'), findsOneWidget);

        // Rebuild parent 10x with fresh closures and the SAME identity.
        for (var i = 1; i <= 10; i++) {
          setHostState(() => unrelatedTick = i);
          await tester.pump();
        }
        expect(
          calls,
          initialCalls,
          reason: 'Same identity must cause 0 extra resolves',
        );
        expect(find.bySemanticsIdentifier('orders-v1.card'), findsOneWidget);

        // Change identity -> immediate semantics invalidation & update.
        setHostState(() => identity = 'orders-v2');
        await tester.pump();
        expect(calls, greaterThan(initialCalls));
        expect(find.bySemanticsIdentifier('orders-v2.card'), findsOneWidget);
        expect(find.bySemanticsIdentifier('orders-v1.card'), findsNothing);
      } finally {
        handle.dispose();
      }
    });
  });

  group('MzSemanticsAnnotation and MzSliverSemanticsAnnotation', () {
    testWidgets('box annotation supports targetBuilder, describeBase, '
        'explicitChildNodes, excludeSemantics, and rect-toggle identifier '
        'flush without mutating areUserActionsBlocked', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        var id = 'box.v1';
        var exclude = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return MzSemanticsAnnotation<String>(
                  resolver: MzSemanticsResolver<String>.identifiers(
                    (t) => '$id.$t',
                    identity: id,
                  ),
                  targetBuilder: (_) => 'dyn',
                  describeBase: (config) {
                    config
                      ..role = SemanticsRole.status
                      ..isSemanticBoundary = true;
                  },
                  baseSignature: 'base',
                  preserveRole: true,
                  preserveBoundary: true,
                  explicitChildNodes: true,
                  excludeSemantics: exclude,
                  child: Semantics(
                    identifier: 'inner.child',
                    child: const Text('Body'),
                  ),
                );
              },
            ),
          ),
        );

        final node = tester.getSemantics(
          find.bySemanticsIdentifier('box.v1.dyn'),
        );
        expect(node.getSemanticsData().role, SemanticsRole.status);
        expect(node.areUserActionsBlocked, isFalse);
        expect(find.bySemanticsIdentifier('inner.child'), findsOneWidget);

        // Identifier-only update flushes without touching
        // areUserActionsBlocked.
        var updates = 0;
        final owner = tester
            .renderObject(find.byType(MzSemanticsAnnotation<String>))
            .owner!
            .semanticsOwner!;
        void listener() => updates++;
        owner.addListener(listener);
        try {
          setHostState(() => id = 'box.v2');
          await tester.pump();
          expect(updates, greaterThan(0));
          final updated = tester.getSemantics(
            find.bySemanticsIdentifier('box.v2.dyn'),
          );
          expect(updated.areUserActionsBlocked, isFalse);
        } finally {
          owner.removeListener(listener);
        }

        // excludeSemantics removes descendant nodes from the live semantics
        // tree.
        setHostState(() => exclude = true);
        await tester.pump();
        expect(_liveIdentifiers(tester), isNot(contains('inner.child')));
        expect(_liveIdentifiers(tester), contains('box.v2.dyn'));

        // Diagnostics cover widget and render object.
        final widget = tester.widget<MzSemanticsAnnotation<String>>(
          find.byType(MzSemanticsAnnotation<String>),
        );
        final wProps = DiagnosticPropertiesBuilder();
        widget.debugFillProperties(wProps);
        expect(
          wProps.properties.any((p) => p.name == 'excludeSemantics'),
          isTrue,
        );
        final ro = tester.renderObject<RenderMzSemanticsAnnotation<String>>(
          find.byType(MzSemanticsAnnotation<String>),
        );
        final rProps = DiagnosticPropertiesBuilder();
        ro.debugFillProperties(rProps);
        expect(
          rProps.properties.any((p) => p.name == 'explicitChildNodes'),
          isTrue,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'sliver annotation resolves lazily, updates identifier, and supports '
      'excludeSemantics & explicitChildNodes',
      semanticsEnabled: false,
      (tester) async {
        var calls = 0;
        var id = 'sliver.v1';
        var exclude = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return CustomScrollView(
                  slivers: [
                    MzSliverSemanticsAnnotation<String>(
                      resolver: MzSemanticsResolver<String>.identifiers((t) {
                        calls++;
                        return '$id.$t';
                      }, identity: id),
                      target: 'section',
                      explicitChildNodes: true,
                      excludeSemantics: exclude,
                      sliver: SliverToBoxAdapter(
                        child: Semantics(
                          identifier: 'sliver.inner',
                          child: const SizedBox(
                            height: 60,
                            child: Text('Section'),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        expect(calls, 0);

        final handle = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(calls, 1);
          expect(
            find.bySemanticsIdentifier('sliver.v1.section'),
            findsOneWidget,
          );
          expect(find.bySemanticsIdentifier('sliver.inner'), findsOneWidget);

          setHostState(() => id = 'sliver.v2');
          await tester.pump();
          expect(
            find.bySemanticsIdentifier('sliver.v2.section'),
            findsOneWidget,
          );
          expect(find.bySemanticsIdentifier('sliver.v1.section'), findsNothing);

          setHostState(() => exclude = true);
          await tester.pump();
          expect(_liveIdentifiers(tester), isNot(contains('sliver.inner')));
          expect(_liveIdentifiers(tester), contains('sliver.v2.section'));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'MzSliverSemanticsAnnotation updates child SemanticsNode global rects '
      'on small-delta scroll (no child mount/park) for SliverList and MzSliver',
      (tester) async {
        Rect globalSemanticsRect(SemanticsNode node) {
          var rect = node.rect;
          for (SemanticsNode? cur = node; cur != null; cur = cur.parent) {
            final t = cur.transform;
            if (t != null) {
              rect = MatrixUtils.transformRect(t, rect);
            }
          }
          final dpr = tester.view.devicePixelRatio;
          return Rect.fromLTRB(
            rect.left / dpr,
            rect.top / dpr,
            rect.right / dpr,
            rect.bottom / dpr,
          );
        }

        Map<String, Rect> visibleItemRects(
          WidgetTester tester,
          String prefix,
          Rect viewport,
        ) {
          final root = tester
              .binding
              .renderViews
              .single
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!;
          final rects = <String, Rect>{};
          void walk(SemanticsNode node) {
            if (!node.isMergedIntoParent &&
                node.identifier.startsWith(prefix)) {
              final r = globalSemanticsRect(node);
              if (!r.isEmpty && r.overlaps(viewport)) {
                rects[node.identifier] = r;
              }
            }
            node.visitChildren((child) {
              walk(child);
              return true;
            });
          }

          walk(root);
          return rects;
        }

        final handle = tester.ensureSemantics();
        try {
          const viewport = Rect.fromLTWH(0, 0, 800, 600);
          for (final mode in const ['std', 'mz', 'mz-both-boundaries']) {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            final prefix = 'ann.$mode.';

            Widget buildItem(BuildContext context, int i) => Semantics(
              container: true,
              identifier: '$prefix$i',
              child: SizedBox(height: 100, child: Text('Row $i')),
            );

            final innerSliver = switch (mode) {
              'std' => SliverFixedExtentList.builder(
                itemCount: 30,
                itemExtent: 100,
                itemBuilder: buildItem,
              ),
              'mz' => MzSliver.builder(
                itemCount: 30,
                itemExtent: 100,
                itemBuilder: buildItem,
              ),
              _ => MzSliver.builder(
                itemCount: 30,
                itemExtent: 100,
                semanticsId: 'inner',
                semantics: MzSliverSemanticsResolver.identifiers(
                  (t) => switch (t) {
                    MzSliverViewTarget(:final scopeId) => 'inner.$scopeId',
                    MzSliverDragHandleTarget() => null,
                  },
                  identity: 'inner-view',
                ),
                itemBuilder: buildItem,
              ),
            };

            await tester.pumpWidget(
              _host(
                CustomScrollView(
                  key: ValueKey(mode),
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(300),
                  slivers: [
                    MzSliverSemanticsAnnotation<String>(
                      resolver: MzSemanticsResolver<String>.identifiers(
                        (t) => 'annotated.$mode.$t',
                        identity: mode,
                      ),
                      target: 'view',
                      explicitChildNodes: true,
                      sliver: innerSliver,
                    ),
                  ],
                ),
              ),
            );
            await tester.pump();

            var before = visibleItemRects(tester, prefix, viewport);
            expect(before, isNotEmpty);

            for (final step in const [40.0, 80.0]) {
              controller.jumpTo(step);
              await tester.pump();

              final after = visibleItemRects(tester, prefix, viewport);
              expect(after, isNotEmpty);

              final entries = after.entries.toList();
              for (var i = 0; i < entries.length; i++) {
                for (var j = i + 1; j < entries.length; j++) {
                  final inter = entries[i].value.intersect(entries[j].value);
                  expect(
                    inter.width > 0.5 && inter.height > 0.5,
                    isFalse,
                    reason:
                        '$mode @ $step: ${entries[i].key} overlaps '
                        '${entries[j].key}',
                  );
                }
              }

              var checked = 0;
              for (final entry in after.entries) {
                final prev = before[entry.key];
                if (prev == null) continue;
                if (prev.top < 40 ||
                    prev.bottom >= viewport.bottom ||
                    entry.value.top < 0 ||
                    entry.value.bottom >= viewport.bottom) {
                  continue;
                }
                checked++;
                expect(
                  entry.value.top,
                  closeTo(prev.top - 40.0, 0.01),
                  reason: '$mode @ $step: ${entry.key} top shifted -40',
                );
                expect(
                  entry.value.bottom,
                  closeTo(prev.bottom - 40.0, 0.01),
                  reason: '$mode @ $step: ${entry.key} bottom shifted -40',
                );
              }
              expect(checked, greaterThan(0));
              before = after;
            }
          }
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('MzSemanticsResolver.applyTo zero-allocation identifier fast path', () {
    SemanticsConfiguration makeBaseline() => SemanticsConfiguration()
      ..role = SemanticsRole.cell
      ..isSemanticBoundary = false
      ..explicitChildNodes = false
      ..label = 'existing'
      ..textDirection = TextDirection.ltr;

    void expectSameConfig(
      SemanticsConfiguration actual,
      SemanticsConfiguration expected, {
      required String reason,
    }) {
      expect(actual.identifier, expected.identifier, reason: '$reason: id');
      expect(actual.label, expected.label, reason: '$reason: label');
      expect(actual.hint, expected.hint, reason: '$reason: hint');
      expect(actual.tooltip, expected.tooltip, reason: '$reason: tooltip');
      expect(actual.role, expected.role, reason: '$reason: role');
      expect(
        actual.isSemanticBoundary,
        expected.isSemanticBoundary,
        reason: '$reason: isSemanticBoundary',
      );
      expect(
        actual.explicitChildNodes,
        expected.explicitChildNodes,
        reason: '$reason: explicitChildNodes',
      );
      expect(
        actual.scopesRoute,
        expected.scopesRoute,
        reason: '$reason: scopesRoute',
      );
      expect(actual.isButton, expected.isButton, reason: '$reason: isButton');
      expect(
        actual.isEnabled,
        expected.isEnabled,
        reason: '$reason: isEnabled',
      );
      expect(
        actual.textDirection,
        expected.textDirection,
        reason: '$reason: textDirection',
      );
      expect(
        actual.customSemanticsActions,
        expected.customSemanticsActions,
        reason: '$reason: customSemanticsActions',
      );
    }

    test('isIdentifierOnly reports resolver kind accurately across merges '
        'and subclasses', () {
      const MzSemanticsResolver<String> disabled = MzSemanticsResolver.disabled;
      final full = MzSemanticsResolver<String>(
        (t) => SemanticsProperties(identifier: 'full.$t'),
      );
      final idA = MzSemanticsResolver<String>.identifiers((t) => 'a.$t');
      final idB = MzSemanticsResolver<String>.identifiers((t) => 'b.$t');
      final idC = MzSemanticsResolver<String>.identifiers((t) => 'c.$t');
      var customApplyCalls = 0;
      final custom = _CustomIdentifierBridgeResolver(
        'bridge',
        () => customApplyCalls++,
      );

      expect(disabled.isIdentifierOnly, isFalse);
      expect(full.isIdentifierOnly, isFalse);
      expect(idA.isIdentifierOnly, isTrue);
      expect(MzSemanticsResolver.merge(idA, idB)!.isIdentifierOnly, isTrue);
      expect(
        MzSemanticsResolver.merge(
          MzSemanticsResolver.merge(idA, idB),
          idC,
        )!.isIdentifierOnly,
        isTrue,
      );
      expect(MzSemanticsResolver.merge(full, idB)!.isIdentifierOnly, isFalse);
      expect(MzSemanticsResolver.merge(idA, full)!.isIdentifierOnly, isFalse);
      expect(MzSemanticsResolver.merge(full, full)!.isIdentifierOnly, isFalse);

      // Subclass overriding isIdentifierOnly & applyTo participates in fast
      // merged dispatch.
      final mergedWithCustom = MzSemanticsResolver.merge(idA, custom)!;
      expect(mergedWithCustom.isIdentifierOnly, isTrue);
      final config = makeBaseline();
      expect(mergedWithCustom.applyTo(config, 'row1'), isTrue);
      expect(customApplyCalls, 1);
      expect(config.identifier, 'bridge.row1');
      expect(config.isSemanticBoundary, isTrue);
    });

    test('applyTo matches resolve + mzApplySemanticsProperties across all '
        'resolver kinds and preserveRole / preserveBoundary combinations', () {
      const MzSemanticsResolver<String> disabled = MzSemanticsResolver.disabled;
      final idOnly = MzSemanticsResolver<String>.identifiers(
        (t) => t == 'miss' ? null : 'id.$t',
      );
      final idChild = MzSemanticsResolver<String>.identifiers(
        (t) => t == 'hit' ? 'child.$t' : null,
      );
      final fullParent = MzSemanticsResolver<String>(
        (t) => switch (t) {
          'miss' => null,
          'empty' => const SemanticsProperties(),
          _ => SemanticsProperties(
            identifier: 'parent.$t',
            label: 'Parent $t',
            hint: 'Parent hint',
            role: SemanticsRole.dialog,
            scopesRoute: true,
            button: true,
            customSemanticsActions: {_actionA: _noop},
          ),
        },
      );
      final fullChild = MzSemanticsResolver<String>(
        (t) => switch (t) {
          'hit' => SemanticsProperties(
            identifier: 'fullchild.$t',
            hint: 'Child hint',
            role: SemanticsRole.status,
            customSemanticsActions: {_actionB: _noop2},
          ),
          _ => null,
        },
      );

      final resolvers = <String, MzSemanticsResolver<String>>{
        'disabled': disabled,
        'identifiers': idOnly,
        'full': fullParent,
        'identifiers+identifiers': MzSemanticsResolver.merge(idOnly, idChild)!,
        'full+identifiers': MzSemanticsResolver.merge(fullParent, idChild)!,
        'identifiers+full': MzSemanticsResolver.merge(idOnly, fullChild)!,
        'full+full': MzSemanticsResolver.merge(fullParent, fullChild)!,
      };

      for (final entry in resolvers.entries) {
        for (final target in const ['hit', 'fallback', 'miss', 'empty']) {
          for (final preserveRole in const [false, true]) {
            for (final preserveBoundary in const [false, true]) {
              final expected = makeBaseline();
              final props = entry.value.resolve(target);
              final expectedApplied = props != null;
              if (props != null) {
                mzApplySemanticsProperties(
                  expected,
                  props,
                  textDirection: TextDirection.rtl,
                  preserveRole: preserveRole,
                  preserveBoundary: preserveBoundary,
                );
              }

              final actual = makeBaseline();
              final actualApplied = entry.value.applyTo(
                actual,
                target,
                textDirection: TextDirection.rtl,
                preserveRole: preserveRole,
                preserveBoundary: preserveBoundary,
              );

              final label =
                  '${entry.key}($target, role=$preserveRole, '
                  'boundary=$preserveBoundary)';
              expect(actualApplied, expectedApplied, reason: '$label: applied');
              expectSameConfig(actual, expected, reason: label);
            }
          }
        }
      }
    });

    test('disabled sentinel applyTo is covariant across arbitrary target '
        'types', () {
      const MzSemanticsResolver<String> strDisabled =
          MzSemanticsResolver.disabled;
      const MzSemanticsResolver<int> intDisabled = MzSemanticsResolver.disabled;
      final strConfig = makeBaseline();
      final intConfig = makeBaseline();

      expect(strDisabled.applyTo(strConfig, 'any'), isFalse);
      expect(intDisabled.applyTo(intConfig, 42), isFalse);
      expect(strConfig.identifier, isEmpty);
      expect(intConfig.identifier, isEmpty);
      expect(strConfig.isSemanticBoundary, isFalse);
      expect(intConfig.isSemanticBoundary, isFalse);
    });

    test('merged identifier-only resolvers short-circuit parent when child '
        'returns non-null and fall back to parent on null', () {
      var grandparentCalls = 0;
      var parentCalls = 0;
      var childCalls = 0;

      final grandparent = MzSemanticsResolver<String>.identifiers((t) {
        grandparentCalls++;
        return t == 'none' ? null : 'gp.$t';
      });
      final parent = MzSemanticsResolver<String>.identifiers((t) {
        parentCalls++;
        return t == 'parent' || t == 'child' ? 'parent.$t' : null;
      });
      final child = MzSemanticsResolver<String>.identifiers((t) {
        childCalls++;
        return t == 'child' ? 'child.$t' : null;
      });

      final merged2 = MzSemanticsResolver.merge(parent, child)!;
      final merged3 = MzSemanticsResolver.merge(
        MzSemanticsResolver.merge(grandparent, parent),
        child,
      )!;

      // 2-level merge: child hits -> parent invoked 0 times.
      final c1 = makeBaseline();
      expect(merged2.applyTo(c1, 'child'), isTrue);
      expect(c1.identifier, 'child.child');
      expect(c1.isSemanticBoundary, isTrue);
      expect(childCalls, 1);
      expect(parentCalls, 0);

      // 2-level merge: child misses -> parent invoked and applied.
      final c2 = makeBaseline();
      expect(merged2.applyTo(c2, 'parent', preserveBoundary: true), isTrue);
      expect(c2.identifier, 'parent.parent');
      expect(c2.isSemanticBoundary, isFalse);
      expect(childCalls, 2);
      expect(parentCalls, 1);

      // 2-level merge: both miss -> returns false, config untouched.
      final c3 = makeBaseline();
      expect(merged2.applyTo(c3, 'none'), isFalse);
      expect(c3.identifier, isEmpty);
      expect(c3.isSemanticBoundary, isFalse);
      expect(childCalls, 3);
      expect(parentCalls, 2);

      // 3-level merge: child hits -> parent & grandparent untouched.
      grandparentCalls = parentCalls = childCalls = 0;
      final c4 = makeBaseline();
      expect(merged3.applyTo(c4, 'child'), isTrue);
      expect(c4.identifier, 'child.child');
      expect(childCalls, 1);
      expect(parentCalls, 0);
      expect(grandparentCalls, 0);

      // 3-level merge: child misses, parent hits -> grandparent untouched.
      grandparentCalls = parentCalls = childCalls = 0;
      final c5 = makeBaseline();
      expect(merged3.applyTo(c5, 'parent'), isTrue);
      expect(c5.identifier, 'parent.parent');
      expect(childCalls, 1);
      expect(parentCalls, 1);
      expect(grandparentCalls, 0);

      // 3-level merge: child & parent miss -> grandparent hits.
      grandparentCalls = parentCalls = childCalls = 0;
      final c6 = makeBaseline();
      expect(merged3.applyTo(c6, 'gp'), isTrue);
      expect(c6.identifier, 'gp.gp');
      expect(childCalls, 1);
      expect(parentCalls, 1);
      expect(grandparentCalls, 1);
    });
  });

  group('MzSemanticsAnnotation incrementable action-blocking transition', () {
    testWidgets(
      'preserves identifier, value, and increase/decrease actions after '
      'IgnorePointer transitions from ignoring to interactive',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var increased = 0;
          var decreased = 0;
          final resolver = MzSemanticsResolver<String>.identifiers(
            (target) => 'slider.$target',
            identity: 'slider',
          );

          Widget buildTree({required bool ignoring}) => Directionality(
            textDirection: TextDirection.ltr,
            child: IgnorePointer(
              ignoring: ignoring,
              child: MzSemanticsAnnotation<String>(
                resolver: resolver,
                target: 'col0',
                baseSignature: '120px',
                textDirection: TextDirection.ltr,
                describeBase: (config) {
                  config
                    ..label = 'Resize column'
                    ..value = '120 pixels'
                    ..increasedValue = '136 pixels'
                    ..decreasedValue = '104 pixels'
                    ..textDirection = TextDirection.ltr
                    ..onIncrease = () {
                      increased++;
                    }
                    ..onDecrease = () {
                      decreased++;
                    };
                },
                child: const SizedBox(width: 120, height: 40),
              ),
            ),
          );

          await tester.pumpWidget(buildTree(ignoring: true));
          final render = tester
              .renderObject<RenderMzSemanticsAnnotation<String>>(
                find.byType(MzSemanticsAnnotation<String>),
              );
          final blockedData = render.debugSemantics!.getSemanticsData();
          expect(blockedData.hasAction(SemanticsAction.increase), isFalse);
          expect(blockedData.hasAction(SemanticsAction.decrease), isFalse);
          expect(blockedData.identifier, kIsWeb ? isEmpty : 'slider.col0');

          await tester.pumpWidget(buildTree(ignoring: false));
          final unblockedData = render.debugSemantics!.getSemanticsData();
          expect(unblockedData.identifier, 'slider.col0');
          expect(unblockedData.label, 'Resize column');
          expect(unblockedData.value, '120 pixels');
          expect(unblockedData.increasedValue, '136 pixels');
          expect(unblockedData.decreasedValue, '104 pixels');
          expect(unblockedData.hasAction(SemanticsAction.increase), isTrue);
          expect(unblockedData.hasAction(SemanticsAction.decrease), isTrue);

          final nodeId = render.debugSemantics!.id;
          render.owner!.semanticsOwner!
            ..performAction(nodeId, SemanticsAction.increase)
            ..performAction(nodeId, SemanticsAction.decrease);
          expect(increased, 1);
          expect(decreased, 1);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}

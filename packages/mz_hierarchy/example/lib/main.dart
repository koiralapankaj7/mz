import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

void main() => runApp(const OrgChartExampleApp());

enum _DatasetPreset {
  classic50('Classic (50)', 50),
  enterprise1k('Enterprise (1,050)', 1050),
  stress5k('Stress (5,000)', 5000),
  multiRoot('Multi-Root Forest', 120),
  variableSizes('Variable Sizes', 80);

  const _DatasetPreset(this.label, this.approxCount);
  final String label;
  final int approxCount;
}

class Employee {
  const Employee({
    required this.id,
    required this.name,
    required this.title,
    required this.department,
    required this.location,
    required this.accent,
    this.managerId,
    this.isAssistant = false,
    this.matrixManagerIds = const <String>[],
    this.cardSize,
  });

  final String id;
  final String name;
  final String title;
  final String department;
  final String location;
  final Color accent;
  final String? managerId;
  final bool isAssistant;
  final List<String> matrixManagerIds;
  final Size? cardSize;

  Employee withManager(String? nextManagerId) => Employee(
    id: id,
    name: name,
    title: title,
    department: department,
    location: location,
    accent: accent,
    managerId: nextManagerId,
    isAssistant: isAssistant,
    matrixManagerIds: matrixManagerIds,
    cardSize: cardSize,
  );
}

const _departments = <(String, Color, String)>[
  ('Engineering', Color(0xFF2563EB), 'San Francisco'),
  ('Product', Color(0xFF7C3AED), 'New York'),
  ('Design', Color(0xFFDB2777), 'London'),
  ('Operations', Color(0xFF059669), 'Toronto'),
  ('Finance', Color(0xFFD97706), 'Chicago'),
  ('People', Color(0xFF0891B2), 'Austin'),
];

List<Employee> _generateDataset(_DatasetPreset preset) {
  return switch (preset) {
    _DatasetPreset.classic50 => _generateOrg(
      targetCount: 50,
      directorsPerVp: 2,
      managersPerDir: 2,
      icsPerMgr: 3,
    ),
    _DatasetPreset.enterprise1k => _generateOrg(
      targetCount: 1050,
      directorsPerVp: 4,
      managersPerDir: 3,
      icsPerMgr: 13,
    ),
    _DatasetPreset.stress5k => _generateOrg(
      targetCount: 5000,
      directorsPerVp: 6,
      managersPerDir: 6,
      icsPerMgr: 22,
    ),
    _DatasetPreset.multiRoot => _generateMultiRootForest(),
    _DatasetPreset.variableSizes => _generateVariableSizesOrg(),
  };
}

List<Employee> _generateOrg({
  required int targetCount,
  required int directorsPerVp,
  required int managersPerDir,
  required int icsPerMgr,
}) {
  final employees = <Employee>[
    const Employee(
      id: 'ceo',
      name: 'Elena Vance',
      title: 'Chief Executive Officer',
      department: 'Executive',
      location: 'San Francisco',
      accent: Color(0xFF0F172A),
    ),
    const Employee(
      id: 'ea-ceo',
      name: 'Marcus Sterling',
      title: 'Chief of Staff',
      department: 'Executive',
      location: 'San Francisco',
      accent: Color(0xFF475569),
      managerId: 'ceo',
      isAssistant: true,
    ),
  ];

  var seq = 1;
  final vpIds = <String>[];
  for (
    var d = 0;
    d < _departments.length && employees.length < targetCount;
    d++
  ) {
    final (dept, color, loc) = _departments[d];
    final vpId = 'vp-$d';
    vpIds.add(vpId);
    employees.add(
      Employee(
        id: vpId,
        name: 'VP $dept #${seq++}',
        title: 'VP of $dept',
        department: dept,
        location: loc,
        accent: color,
        managerId: 'ceo',
      ),
    );

    if (d < 2 && employees.length < targetCount) {
      employees.add(
        Employee(
          id: 'ea-$vpId',
          name: 'Exec Asst · $dept',
          title: 'Executive Assistant',
          department: dept,
          location: loc,
          accent: color,
          managerId: vpId,
          isAssistant: true,
        ),
      );
    }

    for (
      var dir = 0;
      dir < directorsPerVp && employees.length < targetCount;
      dir++
    ) {
      final dirId = 'dir-$d-$dir';
      employees.add(
        Employee(
          id: dirId,
          name: 'Director $dept ${dir + 1}',
          title: 'Director, $dept',
          department: dept,
          location: loc,
          accent: color,
          managerId: vpId,
          matrixManagerIds: dir == 0 && d > 0
              ? <String>[vpIds.first]
              : const <String>[],
        ),
      );

      for (
        var mgr = 0;
        mgr < managersPerDir && employees.length < targetCount;
        mgr++
      ) {
        final mgrId = 'mgr-$d-$dir-$mgr';
        employees.add(
          Employee(
            id: mgrId,
            name: 'Manager ${seq++}',
            title: '$dept Manager',
            department: dept,
            location: loc,
            accent: color,
            managerId: dirId,
          ),
        );

        for (
          var ic = 0;
          ic < icsPerMgr && employees.length < targetCount;
          ic++
        ) {
          employees.add(
            Employee(
              id: 'ic-$d-$dir-$mgr-$ic',
              name: 'Member ${seq++}',
              title: 'Senior $dept Specialist',
              department: dept,
              location: loc,
              accent: color,
              managerId: mgrId,
            ),
          );
        }
      }
    }
  }

  return employees;
}

List<Employee> _generateMultiRootForest() {
  final list = <Employee>[];
  const regions = <(String, String, Color)>[
    ('amer', 'Americas HQ', Color(0xFF2563EB)),
    ('emea', 'EMEA HQ', Color(0xFF7C3AED)),
    ('apac', 'APAC HQ', Color(0xFF059669)),
  ];
  var seq = 1;
  for (final (code, label, color) in regions) {
    final rootId = 'root-$code';
    list
      ..add(
        Employee(
          id: rootId,
          name: 'GM $label',
          title: 'Regional General Manager',
          department: label,
          location: label,
          accent: color,
        ),
      )
      ..add(
        Employee(
          id: 'ea-$code',
          name: 'Chief of Staff ($code)',
          title: 'Regional Staff',
          department: label,
          location: label,
          accent: color,
          managerId: rootId,
          isAssistant: true,
        ),
      );
    for (var lead = 0; lead < 3; lead++) {
      final leadId = '$code-lead-$lead';
      list.add(
        Employee(
          id: leadId,
          name: 'Lead ${seq++}',
          title: '$label Lead',
          department: label,
          location: label,
          accent: color,
          managerId: rootId,
        ),
      );
      for (var ic = 0; ic < 8; ic++) {
        list.add(
          Employee(
            id: '$code-ic-$lead-$ic',
            name: 'Specialist ${seq++}',
            title: '$label Team Member',
            department: label,
            location: label,
            accent: color,
            managerId: leadId,
          ),
        );
      }
    }
  }
  return list;
}

List<Employee> _generateVariableSizesOrg() {
  final base = _generateOrg(
    targetCount: 80,
    directorsPerVp: 2,
    managersPerDir: 2,
    icsPerMgr: 5,
  );
  return <Employee>[
    for (var i = 0; i < base.length; i++)
      Employee(
        id: base[i].id,
        name: base[i].name,
        title: base[i].title,
        department: base[i].department,
        location: base[i].location,
        accent: base[i].accent,
        managerId: base[i].managerId,
        isAssistant: base[i].isAssistant,
        matrixManagerIds: base[i].matrixManagerIds,
        cardSize: base[i].managerId == null
            ? const Size(270, 112)
            : base[i].isAssistant
            ? const Size(190, 74)
            : i % 5 == 0
            ? const Size(240, 102)
            : const Size(200, 88),
      ),
  ];
}

class OrgChartExampleApp extends StatefulWidget {
  const OrgChartExampleApp({super.key});

  @override
  State<OrgChartExampleApp> createState() => _OrgChartExampleAppState();
}

class _OrgChartExampleAppState extends State<OrgChartExampleApp> {
  bool _darkMode = false;

  @override
  Widget build(BuildContext context) {
    final brightness = _darkMode ? Brightness.dark : Brightness.light;
    return MaterialApp(
      title: 'mz_hierarchy Interactive Playground',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2563EB),
        brightness: brightness,
        useMaterial3: true,
      ),
      home: OrgChartHomePage(
        darkMode: _darkMode,
        onToggleDarkMode: () => setState(() => _darkMode = !_darkMode),
      ),
    );
  }
}

class OrgChartHomePage extends StatefulWidget {
  const OrgChartHomePage({
    super.key,
    required this.darkMode,
    required this.onToggleDarkMode,
  });

  final bool darkMode;
  final VoidCallback onToggleDarkMode;

  @override
  State<OrgChartHomePage> createState() => _OrgChartHomePageState();
}

class _OrgChartHomePageState extends State<OrgChartHomePage> {
  _DatasetPreset _preset = _DatasetPreset.enterprise1k;
  late List<Employee> _employees = _generateDataset(_preset);
  late final MzHierarchyController _controller = MzHierarchyController();
  final TextEditingController _searchController = TextEditingController();

  // Undo history for drag-to-reparent.
  final List<List<Employee>> _undoStack = <List<Employee>>[];

  MzHierarchyOrientation _orientation = MzHierarchyOrientation.compact;
  MzHierarchyEdgeStyle _edgeStyle = MzHierarchyEdgeStyle.rounded;
  int _compactColumns = 2;
  int _compactThreshold = 4;
  double _lodThreshold = 0.30;
  double _siblingSpacing = 24;
  double _subtreeSpacing = 40;
  double _levelSpacing = 56;
  double _edgeStrokeWidth = 1.5;
  double _edgeCornerRadius = 10;
  double _cacheExtent = 160;
  double _minScale = 0.1;
  double _maxScale = 2.5;
  bool _rtl = false;
  bool _reparentEnabled = true;
  bool _lockExecutives = false;
  bool _showMatrixEdges = true;
  bool _showSidebar = true;
  bool _showFpsHud = true;
  bool _multiSelect = false;
  bool _useIndexedConstructor = false;
  bool _uncontrolledExpansion = false;
  int? _initialExpandDepth;
  bool _panEnabled = true;
  bool _zoomEnabled = true;
  bool _keyboardNavEnabled = true;

  static final MzHierarchySemanticsResolver _qaSemanticsResolver =
      MzHierarchySemanticsResolver.identifiers(
        (target) => switch (target) {
          MzHierarchyViewportTarget(:final scopeId) =>
            '${scopeId ?? 'org'}.viewport',
          MzHierarchyNodeTarget(:final scopeId, :final nodeKey) =>
            '${scopeId ?? 'org'}.node.$nodeKey',
          MzHierarchyToggleTarget(:final scopeId, :final nodeKey) =>
            '${scopeId ?? 'org'}.toggle.$nodeKey',
        },
        identity: 'org-playground-qa-ids',
      );

  // Controlled expand state (`null` = all expanded).
  Set<String>? _expandedKeys;
  Set<String> _selectedKeys = const <String>{'ceo'};
  String? _focusedKey = 'ceo';
  String? _statusToast;

  @override
  void dispose() {
    _controller.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _selectPreset(_DatasetPreset next) {
    final generated = _generateDataset(next);
    final firstId = generated.isEmpty ? null : generated.first.id;
    setState(() {
      _preset = next;
      _employees = generated;
      _undoStack.clear();
      _expandedKeys = null;
      _selectedKeys = firstId == null ? const <String>{} : <String>{firstId};
      _focusedKey = firstId;
      _statusToast = 'Loaded ${generated.length} nodes (${next.label})';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          _controller.resetView(duration: const Duration(milliseconds: 220)),
        );
      }
    });
  }

  void _expandAll() {
    setState(() {
      _expandedKeys = null;
      _statusToast = 'Expanded all nodes';
    });
  }

  void _collapseToDepth(int maxOpenDepth) {
    final layout = MzHierarchyLayoutEngine.compute<Employee>(
      itemCount: _employees.length,
      itemAt: (i) => _employees[i],
      keyOf: (e) => e.id,
      parentKeyOf: (e) => e.managerId,
    );
    setState(() {
      _expandedKeys = <String>{
        for (final node in layout.nodes)
          if (node.depth < maxOpenDepth && node.hasChildren) node.key,
      };
      _statusToast = maxOpenDepth == 0
          ? 'Collapsed to roots only'
          : 'Expanded to depth $maxOpenDepth';
    });
  }

  void _handleToggleExpand(String key, bool expanded) {
    setState(() {
      final current =
          _expandedKeys ?? <String>{for (final emp in _employees) emp.id};
      final next = Set<String>.of(current);
      if (expanded) {
        next.add(key);
      } else {
        next.remove(key);
      }
      _expandedKeys = next;
    });
  }

  bool _canReparent(String draggedKey, String? newParentKey) {
    if (!_lockExecutives) return true;
    final dragged = _findById(draggedKey);
    final target = _findById(newParentKey);
    if (dragged?.department == 'Executive') return false;
    if (target?.department == 'Executive') return false;
    return true;
  }

  void _handleNodeTap(Employee emp, MzHierarchyNodeInfo info) {
    setState(() {
      if (_multiSelect) {
        final next = Set<String>.of(_selectedKeys);
        if (!next.add(emp.id)) {
          next.remove(emp.id);
        }
        _selectedKeys = next;
      } else {
        _selectedKeys = <String>{emp.id};
      }
      _focusedKey = emp.id;
    });
  }

  void _handleReparent(String draggedKey, String? newParentKey) {
    final dragged = _findById(draggedKey);
    if (dragged == null) return;
    final targetName = newParentKey == null
        ? 'Root level'
        : (_findById(newParentKey)?.name ?? newParentKey);

    setState(() {
      _undoStack.add(List<Employee>.of(_employees));
      _employees = <Employee>[
        for (final emp in _employees)
          if (emp.id == draggedKey) emp.withManager(newParentKey) else emp,
      ];
      if (newParentKey != null && _expandedKeys != null) {
        _expandedKeys = <String>{..._expandedKeys!, newParentKey};
      }
      _statusToast = 'Moved ${dragged.name} → $targetName';
    });
  }

  void _undoReparent() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _employees = _undoStack.removeLast();
      _statusToast = 'Undid last reparent';
    });
  }

  Employee? _findById(String? id) {
    if (id == null) return null;
    for (final emp in _employees) {
      if (emp.id == id) return emp;
    }
    return null;
  }

  List<Employee> _chainToRoot(Employee emp) {
    final chain = <Employee>[emp];
    final seen = <String>{emp.id};
    var cur = _findById(emp.managerId);
    while (cur != null && seen.add(cur.id)) {
      chain.add(cur);
      cur = _findById(cur.managerId);
    }
    return chain.reversed.toList();
  }

  void _searchAndCenter(String query) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return;
    for (final emp in _employees) {
      if (emp.name.toLowerCase().contains(trimmed) ||
          emp.title.toLowerCase().contains(trimmed) ||
          emp.department.toLowerCase().contains(trimmed) ||
          emp.id.toLowerCase() == trimmed) {
        // Ensure all ancestors of match are expanded so it is visible.
        if (_expandedKeys != null) {
          final chain = _chainToRoot(emp);
          _expandedKeys = <String>{
            ..._expandedKeys!,
            for (var i = 0; i < chain.length - 1; i++) chain[i].id,
          };
        }
        setState(() {
          _selectedKeys = <String>{emp.id};
          _focusedKey = emp.id;
          _statusToast = 'Centered on ${emp.name}';
        });
        unawaited(_controller.centerOn(emp.id, targetScale: 1));
        return;
      }
    }
    setState(() => _statusToast = 'No employee matching "$query"');
  }

  Widget _buildHierarchyView({
    required Color edgeColor,
    required Color secondaryEdgeColor,
    required Color canvasBg,
    required bool isDark,
  }) {
    final style = MzHierarchyStyle(
      edgeStyle: _edgeStyle,
      edgeColor: edgeColor,
      edgeStrokeWidth: _edgeStrokeWidth,
      edgeCornerRadius: _edgeCornerRadius,
      secondaryEdgeColor: secondaryEdgeColor,
      backgroundColor: canvasBg,
      lodNodeColor: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
    );
    final nodeSizeBuilder = _preset == _DatasetPreset.variableSizes
        ? _sizeOf
        : null;
    final MzHierarchySecondaryParentsExtractor<Employee>? secondaryParentsOf =
        _showMatrixEdges ? (e) => e.matrixManagerIds : null;
    final expandedKeys = _uncontrolledExpansion ? null : _expandedKeys;
    final onToggleExpand = _uncontrolledExpansion ? null : _handleToggleExpand;
    final onReparent = _reparentEnabled ? _handleReparent : null;
    final canReparent = _reparentEnabled && _lockExecutives
        ? _canReparent
        : null;
    String semanticLabelBuilder(Employee emp, MzHierarchyNodeInfo info) =>
        '${emp.name}, ${emp.title}, ${emp.department}, depth ${info.depth}';
    Color? lodColorBuilder(Employee emp, MzHierarchyNodeInfo info) =>
        info.isSelected ? const Color(0xFF3B82F6) : emp.accent;
    Widget nodeBuilder(
      BuildContext context,
      Employee emp,
      MzHierarchyNodeInfo info,
    ) => _EmployeeCard(employee: emp, info: info, darkMode: isDark);

    if (_useIndexedConstructor) {
      return MzHierarchyView<Employee>.indexed(
        itemCount: _employees.length,
        itemAt: (i) => _employees[i],
        dataVersion: _employees,
        controller: _controller,
        keyOf: (e) => e.id,
        parentKeyOf: (e) => e.managerId,
        isAssistant: (e) => e.isAssistant,
        secondaryParentKeysOf: secondaryParentsOf,
        nodeSize: const Size(216, 94),
        nodeSizeBuilder: nodeSizeBuilder,
        orientation: _orientation,
        siblingSpacing: _siblingSpacing,
        subtreeSpacing: _subtreeSpacing,
        levelSpacing: _levelSpacing,
        compactColumns: _compactColumns,
        compactThreshold: _compactThreshold,
        minScale: _minScale,
        maxScale: _maxScale,
        cacheExtent: _cacheExtent,
        lodThreshold: _lodThreshold,
        panEnabled: _panEnabled,
        zoomEnabled: _zoomEnabled,
        keyboardNavigationEnabled: _keyboardNavEnabled,
        expandedKeys: expandedKeys,
        onToggleExpand: onToggleExpand,
        initialExpandDepth: _uncontrolledExpansion ? _initialExpandDepth : null,
        selectedKeys: _selectedKeys,
        focusedKey: _focusedKey,
        style: style,
        lodColorBuilder: lodColorBuilder,
        semanticLabelBuilder: semanticLabelBuilder,
        onNodeTap: _handleNodeTap,
        onFocusChanged: (key) => setState(() => _focusedKey = key),
        onReparent: onReparent,
        canReparent: canReparent,
        nodeBuilder: nodeBuilder,
      );
    }

    return MzHierarchyView<Employee>(
      items: _employees,
      controller: _controller,
      keyOf: (e) => e.id,
      parentKeyOf: (e) => e.managerId,
      isAssistant: (e) => e.isAssistant,
      secondaryParentKeysOf: secondaryParentsOf,
      nodeSize: const Size(216, 94),
      nodeSizeBuilder: nodeSizeBuilder,
      orientation: _orientation,
      siblingSpacing: _siblingSpacing,
      subtreeSpacing: _subtreeSpacing,
      levelSpacing: _levelSpacing,
      compactColumns: _compactColumns,
      compactThreshold: _compactThreshold,
      minScale: _minScale,
      maxScale: _maxScale,
      cacheExtent: _cacheExtent,
      lodThreshold: _lodThreshold,
      panEnabled: _panEnabled,
      zoomEnabled: _zoomEnabled,
      keyboardNavigationEnabled: _keyboardNavEnabled,
      expandedKeys: expandedKeys,
      onToggleExpand: onToggleExpand,
      initialExpandDepth: _uncontrolledExpansion ? _initialExpandDepth : null,
      selectedKeys: _selectedKeys,
      focusedKey: _focusedKey,
      style: style,
      lodColorBuilder: lodColorBuilder,
      semanticLabelBuilder: semanticLabelBuilder,
      onNodeTap: _handleNodeTap,
      onFocusChanged: (key) => setState(() => _focusedKey = key),
      onReparent: onReparent,
      canReparent: canReparent,
      nodeBuilder: nodeBuilder,
    );
  }

  static Size _sizeOf(Employee e) => e.cardSize ?? const Size(216, 94);

  @override
  Widget build(BuildContext context) {
    final isDark = widget.darkMode;
    final canvasBg = isDark ? const Color(0xFF0B1120) : const Color(0xFFF8FAFC);
    final edgeColor = isDark
        ? const Color(0xFF475569)
        : const Color(0xFF94A3B8);
    final secondaryEdgeColor = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0284C7);
    final selectedEmployee = _findById(
      _selectedKeys.isEmpty ? _focusedKey : _selectedKeys.first,
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: <Widget>[
            IconButton(
              tooltip: _showSidebar ? 'Hide controls' : 'Show controls',
              icon: Icon(_showSidebar ? Icons.menu_open : Icons.tune),
              onPressed: () => setState(() => _showSidebar = !_showSidebar),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'mz_hierarchy (${_employees.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          SizedBox(
            width: 210,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  hintText: 'Search & center...',
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
                onSubmitted: _searchAndCenter,
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Zoom in (+)',
            icon: const Icon(Icons.zoom_in),
            onPressed: () =>
                _controller.zoomTo(_controller.targetZoomScale * 1.25),
          ),
          IconButton(
            tooltip: 'Zoom out (-)',
            icon: const Icon(Icons.zoom_out),
            onPressed: () =>
                _controller.zoomTo(_controller.targetZoomScale / 1.25),
          ),
          IconButton(
            tooltip: 'Fit to screen (0)',
            icon: const Icon(Icons.fit_screen),
            onPressed: _controller.fitToScreen,
          ),
          IconButton(
            tooltip: 'Reset view',
            icon: const Icon(Icons.center_focus_strong),
            onPressed: _controller.resetView,
          ),
          IconButton(
            tooltip: _showFpsHud ? 'Hide FPS overlay' : 'Show FPS overlay',
            icon: Icon(
              Icons.speed,
              color: _showFpsHud ? Theme.of(context).colorScheme.primary : null,
            ),
            onPressed: () => setState(() => _showFpsHud = !_showFpsHud),
          ),
          IconButton(
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onToggleDarkMode,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Row(
        children: <Widget>[
          if (_showSidebar)
            SizedBox(
              width: 280,
              child: _ControlsSidebar(
                preset: _preset,
                onPresetChanged: _selectPreset,
                edgeStyle: _edgeStyle,
                onEdgeStyleChanged: (v) => setState(() => _edgeStyle = v),
                orientation: _orientation,
                onOrientationChanged: (v) {
                  setState(() => _orientation = v);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      unawaited(
                        _controller.resetView(
                          duration: const Duration(milliseconds: 220),
                        ),
                      );
                    }
                  });
                },
                compactColumns: _compactColumns,
                onCompactColumnsChanged: (v) =>
                    setState(() => _compactColumns = v),
                compactThreshold: _compactThreshold,
                onCompactThresholdChanged: (v) =>
                    setState(() => _compactThreshold = v),
                lodThreshold: _lodThreshold,
                onLodThresholdChanged: (v) => setState(() => _lodThreshold = v),
                siblingSpacing: _siblingSpacing,
                onSiblingSpacingChanged: (v) =>
                    setState(() => _siblingSpacing = v),
                subtreeSpacing: _subtreeSpacing,
                onSubtreeSpacingChanged: (v) =>
                    setState(() => _subtreeSpacing = v),
                levelSpacing: _levelSpacing,
                onLevelSpacingChanged: (v) => setState(() => _levelSpacing = v),
                edgeStrokeWidth: _edgeStrokeWidth,
                onEdgeStrokeWidthChanged: (v) =>
                    setState(() => _edgeStrokeWidth = v),
                edgeCornerRadius: _edgeCornerRadius,
                onEdgeCornerRadiusChanged: (v) =>
                    setState(() => _edgeCornerRadius = v),
                cacheExtent: _cacheExtent,
                onCacheExtentChanged: (v) => setState(() => _cacheExtent = v),
                minScale: _minScale,
                onMinScaleChanged: (v) => setState(() => _minScale = v),
                maxScale: _maxScale,
                onMaxScaleChanged: (v) => setState(() => _maxScale = v),
                rtl: _rtl,
                onRtlChanged: (v) {
                  setState(() => _rtl = v);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      unawaited(
                        _controller.resetView(
                          duration: const Duration(milliseconds: 220),
                        ),
                      );
                    }
                  });
                },
                reparentEnabled: _reparentEnabled,
                onReparentEnabledChanged: (v) =>
                    setState(() => _reparentEnabled = v),
                lockExecutives: _lockExecutives,
                onLockExecutivesChanged: (v) =>
                    setState(() => _lockExecutives = v),
                showMatrixEdges: _showMatrixEdges,
                onShowMatrixEdgesChanged: (v) =>
                    setState(() => _showMatrixEdges = v),
                multiSelect: _multiSelect,
                onMultiSelectChanged: (v) => setState(() {
                  _multiSelect = v;
                  if (!v && _selectedKeys.length > 1) {
                    _selectedKeys = <String>{_selectedKeys.first};
                  }
                }),
                selectedCount: _selectedKeys.length,
                onClearSelection: () => setState(() {
                  _selectedKeys = const <String>{};
                  _focusedKey = null;
                }),
                useIndexedConstructor: _useIndexedConstructor,
                onUseIndexedConstructorChanged: (v) => setState(() {
                  _useIndexedConstructor = v;
                  _statusToast = v
                      ? 'Using MzHierarchyView.indexed (zero-copy)'
                      : 'Using MzHierarchyView(items: ...)';
                }),
                uncontrolledExpansion: _uncontrolledExpansion,
                onUncontrolledExpansionChanged: (v) => setState(() {
                  _uncontrolledExpansion = v;
                  _statusToast = v
                      ? 'Uncontrolled expansion (initialExpandDepth)'
                      : 'Controlled expansion (expandedKeys)';
                }),
                initialExpandDepth: _initialExpandDepth,
                onInitialExpandDepthChanged: (v) => setState(() {
                  _initialExpandDepth = v;
                  _uncontrolledExpansion = true;
                  _statusToast = v == null
                      ? 'Uncontrolled: all expanded'
                      : 'Uncontrolled: initialExpandDepth=$v';
                }),
                panEnabled: _panEnabled,
                onPanEnabledChanged: (v) => setState(() => _panEnabled = v),
                zoomEnabled: _zoomEnabled,
                onZoomEnabledChanged: (v) => setState(() => _zoomEnabled = v),
                keyboardNavEnabled: _keyboardNavEnabled,
                onKeyboardNavEnabledChanged: (v) =>
                    setState(() => _keyboardNavEnabled = v),
                canUndo: _undoStack.isNotEmpty,
                onUndo: _undoReparent,
                onExpandAll: _expandAll,
                onCollapseToDepth: _collapseToDepth,
                selectedEmployee: selectedEmployee,
                chainToRoot: selectedEmployee == null
                    ? const <Employee>[]
                    : _chainToRoot(selectedEmployee),
                onJumpToEmployee: (emp) {
                  setState(() {
                    _selectedKeys = <String>{emp.id};
                    _focusedKey = emp.id;
                  });
                  unawaited(_controller.centerOn(emp.id, targetScale: 1));
                },
              ),
            ),
          if (_showSidebar) const VerticalDivider(width: 1),
          Expanded(
            child: Stack(
              children: <Widget>[
                Directionality(
                  textDirection: _rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: MzHierarchySemantics(
                    scopeId: 'org-playground',
                    resolver: _qaSemanticsResolver,
                    child: _buildHierarchyView(
                      edgeColor: edgeColor,
                      secondaryEdgeColor: secondaryEdgeColor,
                      canvasBg: canvasBg,
                      isDark: isDark,
                    ),
                  ),
                ),
                if (_showFpsHud)
                  const Positioned(top: 12, right: 16, child: _FrameRateHud()),
                Positioned(
                  left: 16,
                  bottom: 16,
                  child: _StatusHud(
                    controller: _controller,
                    totalNodes: _employees.length,
                    statusToast: _statusToast,
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xCC1E293B)
                          : const Color(0xEEFFFFFF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        'Drag: pan · Ctrl/⌘+Wheel: zoom · '
                        'Arrows/Space/Enter: navigate · '
                        'Long-press drag: reparent',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFFCBD5E1)
                              : const Color(0xFF475569),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FrameRateHud extends StatefulWidget {
  const _FrameRateHud();

  @override
  State<_FrameRateHud> createState() => _FrameRateHudState();
}

class _FrameRateHudState extends State<_FrameRateHud> {
  static const int _kHistorySize = 32;
  static const int _kMinUpdateIntervalMicros = 200000; // 5 Hz max HUD refresh.

  final List<double> _recentWorkMs = List<double>.filled(_kHistorySize, 0);
  int _writeIndex = 0;
  int _sampleCount = 0;

  double _fps = 0;
  double _avgBuildMs = 0;
  double _avgRasterMs = 0;
  double _peakWorkMs = 0;
  int _lastVsyncMicros = 0;
  int _lastHudRefreshMicros = 0;

  // Rolling accumulators between throttled HUD updates.
  double _sumBuildMs = 0;
  double _sumRasterMs = 0;
  double _sumDeltaMs = 0;
  int _deltaFrames = 0;
  int _batchFrames = 0;
  double _batchPeakMs = 0;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || timings.isEmpty) return;
    var latestMicros = _lastHudRefreshMicros;

    for (var i = 0; i < timings.length; i++) {
      final t = timings[i];
      final buildMs = t.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = t.rasterDuration.inMicroseconds / 1000.0;
      final workMs = math.max<double>(buildMs, rasterMs);

      _recentWorkMs[_writeIndex] = workMs;
      _writeIndex = (_writeIndex + 1) % _kHistorySize;
      if (_sampleCount < _kHistorySize) _sampleCount++;

      _sumBuildMs += buildMs;
      _sumRasterMs += rasterMs;
      _batchFrames++;
      if (workMs > _batchPeakMs) _batchPeakMs = workMs;

      final vsyncMicros = t.timestampInMicroseconds(FramePhase.vsyncStart);
      if (_lastVsyncMicros > 0) {
        final deltaMicros = vsyncMicros - _lastVsyncMicros;
        // Count back-to-back active frames (<= 25 ms apart) OR any genuinely
        // janky frame (> 8.33 ms work), ignoring idle pauses between slow
        // pointer moves so on-demand rendering does not report false low FPS.
        if (deltaMicros > 500 && (deltaMicros <= 25000 || workMs > 8.33)) {
          _sumDeltaMs += math.max<double>(deltaMicros / 1000.0, workMs);
          _deltaFrames++;
        }
      }
      _lastVsyncMicros = vsyncMicros;
      latestMicros = vsyncMicros;
    }

    if (latestMicros - _lastHudRefreshMicros < _kMinUpdateIntervalMicros &&
        _lastHudRefreshMicros != 0) {
      return;
    }
    _lastHudRefreshMicros = latestMicros;

    final nextBuild = _batchFrames > 0 ? _sumBuildMs / _batchFrames : 0.0;
    final nextRaster = _batchFrames > 0 ? _sumRasterMs / _batchFrames : 0.0;
    final nextPeak = _batchPeakMs;
    final nextFps = _deltaFrames > 0 && _sumDeltaMs > 0
        ? (_deltaFrames * 1000.0 / _sumDeltaMs).clamp(0.0, 240.0)
        : _fps;

    _sumBuildMs = 0;
    _sumRasterMs = 0;
    _sumDeltaMs = 0;
    _deltaFrames = 0;
    _batchFrames = 0;
    _batchPeakMs = 0;

    setState(() {
      _fps = nextFps;
      _avgBuildMs = nextBuild;
      _avgRasterMs = nextRaster;
      _peakWorkMs = nextPeak;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeWork = math.max<double>(_avgBuildMs, _avgRasterMs);
    final Color statusColor;
    if (_sampleCount == 0) {
      statusColor = const Color(0xFF94A3B8);
    } else if (activeWork <= 8.33) {
      statusColor = const Color(0xFF22C55E);
    } else if (activeWork <= 16.67) {
      statusColor = const Color(0xFFF59E0B);
    } else {
      statusColor = const Color(0xFFEF4444);
    }

    final fpsText = _fps > 0 ? '${_fps.round()} FPS' : '— FPS';
    const monoStyle = TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    );
    const dimStyle = TextStyle(
      color: Color(0xFFCBD5E1),
      fontSize: 11,
      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    );

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xEE0F172A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(fpsText, style: monoStyle),
                      const SizedBox(width: 8),
                      Text(
                        'UI ${_avgBuildMs.toStringAsFixed(1)}ms · '
                        'Raster ${_avgRasterMs.toStringAsFixed(1)}ms · '
                        'Peak ${_peakWorkMs.toStringAsFixed(1)}ms',
                        style: dimStyle,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    width: 192,
                    height: 20,
                    child: CustomPaint(
                      painter: _FrameSparklinePainter(
                        samples: _recentWorkMs,
                        writeIndex: _writeIndex,
                        count: _sampleCount,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FrameSparklinePainter extends CustomPainter {
  _FrameSparklinePainter({
    required this.samples,
    required this.writeIndex,
    required this.count,
  });

  final List<double> samples;
  final int writeIndex;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    // 16.67 ms vertical scale, with crisp 8.33 ms (120 FPS) budget line.
    const maxMs = 16.67;
    final budgetY = size.height * (1.0 - 8.33 / maxMs);
    canvas.drawLine(
      Offset(0, budgetY),
      Offset(size.width, budgetY),
      Paint()
        ..color = const Color(0x5522C55E)
        ..strokeWidth = 1,
    );

    if (count == 0) return;
    final n = samples.length;
    final barW = size.width / n;
    final barPaint = Paint();
    final start = count < n ? 0 : writeIndex;

    for (var i = 0; i < count; i++) {
      final ms = samples[(start + i) % n];
      final h = ((ms / maxMs).clamp(0.05, 1.0)) * size.height;
      barPaint.color = ms <= 3.0
          ? const Color(0xFF22C55E)
          : ms <= 8.33
          ? const Color(0xFF38BDF8)
          : ms <= 16.67
          ? const Color(0xFFF59E0B)
          : const Color(0xFFEF4444);
      final x = (n - count + i) * barW;
      canvas.drawRect(
        Rect.fromLTWH(x + 0.75, size.height - h, math.max(1, barW - 1.5), h),
        barPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_FrameSparklinePainter oldDelegate) => true;
}

class _StatusHud extends StatefulWidget {
  const _StatusHud({
    required this.controller,
    required this.totalNodes,
    required this.statusToast,
  });

  final MzHierarchyController controller;
  final int totalNodes;
  final String? statusToast;

  @override
  State<_StatusHud> createState() => _StatusHudState();
}

class _StatusHudState extends State<_StatusHud> {
  late int _mounted;
  late int _zoomPct;
  late bool _isLod;

  @override
  void initState() {
    super.initState();
    _syncSnapshot();
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onChanged();
    });
  }

  @override
  void didUpdateWidget(_StatusHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _syncSnapshot();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _syncSnapshot() {
    _mounted = widget.controller.mountedNodeCount;
    _zoomPct = (widget.controller.zoomScale * 100).round();
    _isLod = widget.controller.isLodActive;
  }

  void _onChanged() {
    final nextMounted = widget.controller.mountedNodeCount;
    final nextZoomPct = (widget.controller.zoomScale * 100).round();
    final nextLod = widget.controller.isLodActive;
    if (nextMounted != _mounted ||
        nextZoomPct != _zoomPct ||
        nextLod != _isLod) {
      setState(() {
        _mounted = nextMounted;
        _zoomPct = nextZoomPct;
        _isLod = nextLod;
      });
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xEE0F172A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Text(
          'Nodes: ${widget.totalNodes}  ·  '
          'Mounted: $_mounted  ·  '
          'Zoom: $_zoomPct%'
          '${_isLod ? ' (Canvas LOD)' : ''}'
          '${widget.statusToast != null ? ' · ${widget.statusToast}' : ''}',
          style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12),
        ),
      ),
    ),
  );
}

class _ControlsSidebar extends StatelessWidget {
  const _ControlsSidebar({
    required this.preset,
    required this.onPresetChanged,
    required this.edgeStyle,
    required this.onEdgeStyleChanged,
    required this.orientation,
    required this.onOrientationChanged,
    required this.compactColumns,
    required this.onCompactColumnsChanged,
    required this.compactThreshold,
    required this.onCompactThresholdChanged,
    required this.lodThreshold,
    required this.onLodThresholdChanged,
    required this.siblingSpacing,
    required this.onSiblingSpacingChanged,
    required this.subtreeSpacing,
    required this.onSubtreeSpacingChanged,
    required this.levelSpacing,
    required this.onLevelSpacingChanged,
    required this.edgeStrokeWidth,
    required this.onEdgeStrokeWidthChanged,
    required this.edgeCornerRadius,
    required this.onEdgeCornerRadiusChanged,
    required this.cacheExtent,
    required this.onCacheExtentChanged,
    required this.minScale,
    required this.onMinScaleChanged,
    required this.maxScale,
    required this.onMaxScaleChanged,
    required this.rtl,
    required this.onRtlChanged,
    required this.reparentEnabled,
    required this.onReparentEnabledChanged,
    required this.lockExecutives,
    required this.onLockExecutivesChanged,
    required this.showMatrixEdges,
    required this.onShowMatrixEdgesChanged,
    required this.multiSelect,
    required this.onMultiSelectChanged,
    required this.selectedCount,
    required this.onClearSelection,
    required this.useIndexedConstructor,
    required this.onUseIndexedConstructorChanged,
    required this.uncontrolledExpansion,
    required this.onUncontrolledExpansionChanged,
    required this.initialExpandDepth,
    required this.onInitialExpandDepthChanged,
    required this.panEnabled,
    required this.onPanEnabledChanged,
    required this.zoomEnabled,
    required this.onZoomEnabledChanged,
    required this.keyboardNavEnabled,
    required this.onKeyboardNavEnabledChanged,
    required this.canUndo,
    required this.onUndo,
    required this.onExpandAll,
    required this.onCollapseToDepth,
    required this.selectedEmployee,
    required this.chainToRoot,
    required this.onJumpToEmployee,
  });

  final _DatasetPreset preset;
  final ValueChanged<_DatasetPreset> onPresetChanged;
  final MzHierarchyEdgeStyle edgeStyle;
  final ValueChanged<MzHierarchyEdgeStyle> onEdgeStyleChanged;
  final MzHierarchyOrientation orientation;
  final ValueChanged<MzHierarchyOrientation> onOrientationChanged;
  final int compactColumns;
  final ValueChanged<int> onCompactColumnsChanged;
  final int compactThreshold;
  final ValueChanged<int> onCompactThresholdChanged;
  final double lodThreshold;
  final ValueChanged<double> onLodThresholdChanged;
  final double siblingSpacing;
  final ValueChanged<double> onSiblingSpacingChanged;
  final double subtreeSpacing;
  final ValueChanged<double> onSubtreeSpacingChanged;
  final double levelSpacing;
  final ValueChanged<double> onLevelSpacingChanged;
  final double edgeStrokeWidth;
  final ValueChanged<double> onEdgeStrokeWidthChanged;
  final double edgeCornerRadius;
  final ValueChanged<double> onEdgeCornerRadiusChanged;
  final double cacheExtent;
  final ValueChanged<double> onCacheExtentChanged;
  final double minScale;
  final ValueChanged<double> onMinScaleChanged;
  final double maxScale;
  final ValueChanged<double> onMaxScaleChanged;
  final bool rtl;
  final ValueChanged<bool> onRtlChanged;
  final bool reparentEnabled;
  final ValueChanged<bool> onReparentEnabledChanged;
  final bool lockExecutives;
  final ValueChanged<bool> onLockExecutivesChanged;
  final bool showMatrixEdges;
  final ValueChanged<bool> onShowMatrixEdgesChanged;
  final bool multiSelect;
  final ValueChanged<bool> onMultiSelectChanged;
  final int selectedCount;
  final VoidCallback onClearSelection;
  final bool useIndexedConstructor;
  final ValueChanged<bool> onUseIndexedConstructorChanged;
  final bool uncontrolledExpansion;
  final ValueChanged<bool> onUncontrolledExpansionChanged;
  final int? initialExpandDepth;
  final ValueChanged<int?> onInitialExpandDepthChanged;
  final bool panEnabled;
  final ValueChanged<bool> onPanEnabledChanged;
  final bool zoomEnabled;
  final ValueChanged<bool> onZoomEnabledChanged;
  final bool keyboardNavEnabled;
  final ValueChanged<bool> onKeyboardNavEnabledChanged;
  final bool canUndo;
  final VoidCallback onUndo;
  final VoidCallback onExpandAll;
  final ValueChanged<int> onCollapseToDepth;
  final Employee? selectedEmployee;
  final List<Employee> chainToRoot;
  final ValueChanged<Employee> onJumpToEmployee;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: <Widget>[
        Text('ORIENTATION', style: textTheme.labelSmall),
        const SizedBox(height: 6),
        SegmentedButton<MzHierarchyOrientation>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<MzHierarchyOrientation>>[
            ButtonSegment(
              value: MzHierarchyOrientation.topDown,
              label: Text('Top-Down', style: TextStyle(fontSize: 11)),
            ),
            ButtonSegment(
              value: MzHierarchyOrientation.leftRight,
              label: Text('Left-Right', style: TextStyle(fontSize: 11)),
            ),
            ButtonSegment(
              value: MzHierarchyOrientation.compact,
              label: Text('Compact', style: TextStyle(fontSize: 11)),
            ),
          ],
          selected: <MzHierarchyOrientation>{orientation},
          onSelectionChanged: (s) => onOrientationChanged(s.first),
        ),
        const Divider(height: 24),
        Text('DATASET PRESET', style: textTheme.labelSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final p in _DatasetPreset.values)
              ChoiceChip(
                label: Text(p.label, style: const TextStyle(fontSize: 12)),
                selected: preset == p,
                onSelected: (_) => onPresetChanged(p),
              ),
          ],
        ),
        const Divider(height: 24),
        Text('CONNECTOR STYLE', style: textTheme.labelSmall),
        const SizedBox(height: 6),
        SegmentedButton<MzHierarchyEdgeStyle>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<MzHierarchyEdgeStyle>>[
            ButtonSegment(
              value: MzHierarchyEdgeStyle.rounded,
              label: Text('Rounded', style: TextStyle(fontSize: 11)),
            ),
            ButtonSegment(
              value: MzHierarchyEdgeStyle.orthogonal,
              label: Text('Ortho', style: TextStyle(fontSize: 11)),
            ),
            ButtonSegment(
              value: MzHierarchyEdgeStyle.bezier,
              label: Text('Bezier', style: TextStyle(fontSize: 11)),
            ),
          ],
          selected: <MzHierarchyEdgeStyle>{edgeStyle},
          onSelectionChanged: (s) => onEdgeStyleChanged(s.first),
        ),
        if (orientation == MzHierarchyOrientation.compact) ...<Widget>[
          const Divider(height: 24),
          Text('COMPACT SPINE', style: textTheme.labelSmall),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              const Expanded(
                child: Text('Columns', style: TextStyle(fontSize: 13)),
              ),
              SegmentedButton<int>(
                segments: const <ButtonSegment<int>>[
                  ButtonSegment(value: 1, label: Text('1 Col')),
                  ButtonSegment(value: 2, label: Text('2 Col')),
                ],
                selected: <int>{compactColumns},
                onSelectionChanged: (s) => onCompactColumnsChanged(s.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Text(
                'Threshold: $compactThreshold leaves',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          Slider(
            min: 2,
            max: 12,
            divisions: 10,
            value: compactThreshold.toDouble(),
            label: '$compactThreshold',
            onChanged: (v) => onCompactThresholdChanged(v.round()),
          ),
        ],
        const Divider(height: 24),
        Text('EXPANSION', style: textTheme.labelSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            FilledButton.tonal(
              onPressed: onExpandAll,
              child: const Text('Expand All', style: TextStyle(fontSize: 12)),
            ),
            OutlinedButton(
              onPressed: () => onCollapseToDepth(1),
              child: const Text('Depth 1', style: TextStyle(fontSize: 12)),
            ),
            OutlinedButton(
              onPressed: () => onCollapseToDepth(2),
              child: const Text('Depth 2', style: TextStyle(fontSize: 12)),
            ),
            OutlinedButton(
              onPressed: () => onCollapseToDepth(0),
              child: const Text('Roots', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const Divider(height: 24),
        Text(
          'LOD THRESHOLD (${(lodThreshold * 100).round()}%)',
          style: textTheme.labelSmall,
        ),
        Slider(
          max: 0.7,
          divisions: 14,
          value: lodThreshold,
          label: lodThreshold == 0 ? 'Off' : '${(lodThreshold * 100).round()}%',
          onChanged: onLodThresholdChanged,
        ),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Right-to-Left (RTL)',
            style: TextStyle(fontSize: 13),
          ),
          value: rtl,
          onChanged: onRtlChanged,
        ),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Matrix Dashed Edges',
            style: TextStyle(fontSize: 13),
          ),
          value: showMatrixEdges,
          onChanged: onShowMatrixEdgesChanged,
        ),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Long-Press Reparent',
            style: TextStyle(fontSize: 13),
          ),
          value: reparentEnabled,
          onChanged: onReparentEnabledChanged,
        ),
        if (canUndo)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: OutlinedButton.icon(
              onPressed: onUndo,
              icon: const Icon(Icons.undo, size: 16),
              label: const Text('Undo Reparent'),
            ),
          ),
        const Divider(height: 20),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('SPACING & STYLE', style: textTheme.labelSmall),
          children: <Widget>[
            _LabeledSlider(
              label: 'Sibling spacing',
              valueText: '${siblingSpacing.round()} px',
              min: 8,
              max: 60,
              divisions: 13,
              value: siblingSpacing,
              onChanged: onSiblingSpacingChanged,
            ),
            _LabeledSlider(
              label: 'Subtree spacing',
              valueText: '${subtreeSpacing.round()} px',
              min: 16,
              max: 96,
              divisions: 16,
              value: subtreeSpacing,
              onChanged: onSubtreeSpacingChanged,
            ),
            _LabeledSlider(
              label: 'Level spacing',
              valueText: '${levelSpacing.round()} px',
              min: 24,
              max: 112,
              divisions: 11,
              value: levelSpacing,
              onChanged: onLevelSpacingChanged,
            ),
            _LabeledSlider(
              label: 'Edge stroke width',
              valueText: '${edgeStrokeWidth.toStringAsFixed(1)} px',
              min: 0.5,
              max: 4,
              divisions: 7,
              value: edgeStrokeWidth,
              onChanged: onEdgeStrokeWidthChanged,
            ),
            _LabeledSlider(
              label: 'Edge corner radius',
              valueText: '${edgeCornerRadius.round()} px',
              min: 0,
              max: 20,
              divisions: 10,
              value: edgeCornerRadius,
              onChanged: onEdgeCornerRadiusChanged,
            ),
            _LabeledSlider(
              label: 'Cache extent',
              valueText: '${cacheExtent.round()} px',
              min: 0,
              max: 400,
              divisions: 10,
              value: cacheExtent,
              onChanged: onCacheExtentChanged,
            ),
            _LabeledSlider(
              label: 'Min scale',
              valueText: '${(minScale * 100).round()}%',
              min: 0.05,
              max: 0.30,
              divisions: 5,
              value: minScale,
              onChanged: onMinScaleChanged,
            ),
            _LabeledSlider(
              label: 'Max scale',
              valueText: '${(maxScale * 100).round()}%',
              min: 1.5,
              max: 4,
              divisions: 5,
              value: maxScale,
              onChanged: onMaxScaleChanged,
            ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('INTERACTION & DATA MODE', style: textTheme.labelSmall),
          children: <Widget>[
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Multi-Select ($selectedCount selected)',
                style: const TextStyle(fontSize: 12.5),
              ),
              value: multiSelect,
              onChanged: onMultiSelectChanged,
            ),
            if (selectedCount > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onClearSelection,
                  child: const Text('Clear selection'),
                ),
              ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Lock Executive Nodes (canReparent)',
                style: TextStyle(fontSize: 12.5),
              ),
              value: lockExecutives,
              onChanged: reparentEnabled ? onLockExecutivesChanged : null,
            ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Zero-Copy .indexed Constructor',
                style: TextStyle(fontSize: 12.5),
              ),
              value: useIndexedConstructor,
              onChanged: onUseIndexedConstructorChanged,
            ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Uncontrolled Expansion',
                style: TextStyle(fontSize: 12.5),
              ),
              value: uncontrolledExpansion,
              onChanged: onUncontrolledExpansionChanged,
            ),
            if (uncontrolledExpansion)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final depth in <int?>[null, 0, 1, 2])
                      ChoiceChip(
                        label: Text(
                          depth == null ? 'All' : 'Depth $depth',
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: initialExpandDepth == depth,
                        onSelected: (_) => onInitialExpandDepthChanged(depth),
                      ),
                  ],
                ),
              ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Pan Enabled',
                style: TextStyle(fontSize: 12.5),
              ),
              value: panEnabled,
              onChanged: onPanEnabledChanged,
            ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Zoom Enabled',
                style: TextStyle(fontSize: 12.5),
              ),
              value: zoomEnabled,
              onChanged: onZoomEnabledChanged,
            ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Keyboard Navigation',
                style: TextStyle(fontSize: 12.5),
              ),
              value: keyboardNavEnabled,
              onChanged: onKeyboardNavEnabledChanged,
            ),
          ],
        ),
        if (selectedEmployee != null) ...<Widget>[
          const Divider(height: 24),
          Text('SELECTED EMPLOYEE', style: textTheme.labelSmall),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: selectedEmployee!.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          selectedEmployee!.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(selectedEmployee!.title, style: textTheme.bodySmall),
                  Text(
                    '${selectedEmployee!.department} · '
                    '${selectedEmployee!.location}',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'QA ID: org-playground.node.${selectedEmployee!.id}',
                    style: textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('Reporting chain:', style: textTheme.labelSmall),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final ancestor in chainToRoot)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            ancestor.name,
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () => onJumpToEmployee(ancestor),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueText,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double min;
  final double max;
  final int divisions;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(fontSize: 12)),
          Text(valueText, style: const TextStyle(fontSize: 11)),
        ],
      ),
      Slider(
        min: min,
        max: max,
        divisions: divisions,
        value: value.clamp(min, max),
        onChanged: onChanged,
      ),
    ],
  );
}

class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({
    required this.employee,
    required this.info,
    required this.darkMode,
  });

  final Employee employee;
  final MzHierarchyNodeInfo info;
  final bool darkMode;

  @override
  Widget build(BuildContext context) {
    final surface = darkMode
        ? const Color(0xFF1E293B)
        : const Color(0xFFFFFFFF);
    final dropFill = darkMode
        ? const Color(0xFF1E3A8A)
        : const Color(0xFFDBEAFE);
    final titleColor = darkMode
        ? const Color(0xFFF8FAFC)
        : const Color(0xFF0F172A);
    final subtitleColor = darkMode
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);
    final borderColor = info.isDropTarget
        ? const Color(0xFF2563EB)
        : info.isFocused
        ? const Color(0xFF3B82F6)
        : info.isSelected
        ? employee.accent
        : (darkMode ? const Color(0xFF334155) : const Color(0xFFE2E8F0));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: info.isDropTarget ? dropFill : surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: info.isFocused || info.isSelected || info.isDropTarget ? 2 : 1,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: darkMode ? const Color(0x33000000) : const Color(0x140F172A),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 5,
            decoration: BoxDecoration(
              color: employee.accent,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(9),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          employee.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: titleColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (info.isAssistant)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: darkMode
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              child: Text(
                                'STAFF',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: subtitleColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    employee.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: subtitleColor),
                  ),
                  if (info.hasChildren) ...<Widget>[
                    const SizedBox(height: 4),
                    MzHierarchyExpandToggle(
                      info: info,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: darkMode
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          child: Text(
                            '${info.isExpanded ? '▾' : '▸'} '
                            '${info.childCount} direct '
                            '(${info.descendantCount} total)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: darkMode
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

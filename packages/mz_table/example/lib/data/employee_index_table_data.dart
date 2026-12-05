import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// The [IndexTableData] of a gallery page's employees on the rebuilt table
/// (`package:mz_table/mz_table.dart`): made once, on the page's first
/// dependencies (the sample size comes from the gallery settings), over
/// the columns [buildColumns] makes, and disposed with the page.
///
/// A page builds `ListenableBuilder(listenable: data, ...)` with an
/// `MzTable(delegate: data.rows, columns: data.columns, ...)` and the
/// settings it shows wired to the data's handlers. When the app-root tokens
/// or the text direction change, the columns take the new look and keep
/// their widths, pins, order and folds ([IndexTableData.restyle]).
///
/// [controller] holds screen state only (the cell cursor, the cell range,
/// an edit's draft, scrolling to a cell): every data state is [data]'s.
mixin EmployeeTableData<W extends StatefulWidget> on State<W> {
  /// The column factory, with widths the data owns; its cells find their
  /// employee through [data].
  late final EmployeeColumns columns;

  /// The page's data state.
  late final IndexTableData<Employee> data;

  /// The table's screen state (cursor, range, draft, reveal).
  final MzTableController controller = MzTableController();

  MzTableColors? _colors;

  /// The table's columns, from the shared column factory.
  List<MzColumnNode> buildColumns(EmployeeColumns columns);

  /// Whether columns get writers and editors.
  bool get editable => false;

  /// The sample rows for [rowCount].
  List<Employee> createItems(int rowCount) => EmployeeData.generate(rowCount);

  /// The data over [items]; override for a starting sort or grouping.
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
      );

  /// The employee table row [row] shows, which the columns' cells read:
  /// the data's ([IndexTableData.itemAt]); a page that shows its own
  /// delegate reads that one's.
  Employee? itemAt(int row) => data.itemAt(row);

  /// Called once after [data] exists, before the first build (listeners,
  /// a starting cursor).
  void didCreateData() {}

  /// Column resizing that reports to the data, with the gallery's resize
  /// choices (the table theme page's, [GallerySettings.columnResizing]).
  MzColumnResizing get columnResizing => GallerySettingsScope.of(context)
      .columnResizingFor(data.onColumnResize, MzTableTokens.of(context).colors);

  /// Column reordering ([behavior]) that reports to the data.
  MzColumnReordering columnReordering([
    MzColumnReorderBehavior behavior = MzColumnReorderBehavior.sameSection,
  ]) => MzColumnReordering(behavior: behavior, onReorder: data.onColumnReorder);

  /// Column hiding that reports to the data.
  MzColumnHiding get columnHiding =>
      MzColumnHiding(onChanged: data.onColumnHiding);

  /// The pin settings: pins the user changes reach the data; on a phone
  /// the pinned columns that do not fit scroll with the body instead of
  /// overlapping.
  MzTablePinning get tablePinning =>
      MzTablePinning(budget: pinBudget, onPinChanged: data.onPinChanged);

  /// The pin budget every page gives its table: pins that do not fit a
  /// narrow screen give way.
  MzPinBudget get pinBudget => const MzPinBudget(keepOutermost: false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = MzTableTokens.of(context).colors;
    final direction = Directionality.of(context);
    if (_colors == null) {
      _colors = colors;
      columns = EmployeeColumns(
        item: itemAt,
        colors: colors,
        editable: editable,
        direction: direction,
      );
      data = createData(
        createItems(GallerySettingsScope.read(context).rowCount),
      );
      didCreateData();
    } else if (colors != _colors || direction != columns.direction) {
      _colors = colors;
      columns
        ..colors = colors
        ..direction = direction;
      data.restyle(buildColumns(columns));
    }
  }

  @override
  void dispose() {
    data.dispose();
    controller.dispose();
    super.dispose();
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

/// Hand-written German strings of the table: every built-in string
/// [DefaultMzTableLocalizations] has, so nothing falls back to English.
class GermanMzTableLocalizations extends DefaultMzTableLocalizations {
  const GermanMzTableLocalizations();

  @override
  String get sortAscending => 'Aufsteigend sortieren';
  @override
  String get sortDescending => 'Absteigend sortieren';
  @override
  String get clearSort => 'Sortierung entfernen';
  @override
  String get filterMenuItem => 'Filtern…';
  @override
  String get clearFilter => 'Filter entfernen';
  @override
  String groupBy(String column) => 'Nach $column gruppieren';
  @override
  String ungroup(String column) => 'Gruppierung nach $column aufheben';
  @override
  String get pinLeading => 'Am Anfang fixieren';
  @override
  String get pinTrailing => 'Am Ende fixieren';
  @override
  String get unpin => 'Lösen';
  @override
  String get pinUpToHere => 'Bis hier fixieren';
  @override
  String get unpinLeading => 'Fixierung aufheben';
  @override
  String get autoFitWidth => 'Breite anpassen';
  @override
  String get hideColumn => 'Spalte ausblenden';
  @override
  String get chooseColumnsMenuItem => 'Spalten…';
  @override
  String filterTitle(String column) => '$column filtern';
  @override
  String get containsHint => 'Enthält…';
  @override
  String get clear => 'Leeren';
  @override
  String get apply => 'Anwenden';
  @override
  String get columns => 'Spalten';
  @override
  String get done => 'Fertig';
  @override
  String get total => 'Summe';
  @override
  String filterRowLabel(String column) => '$column filtern';
  @override
  String get numberFilterHint => '=, <, >, a..b';
  @override
  String get dateFilterHint => 'jjjj-mm-tt, a..b';
  @override
  String get invalidFilter => 'Ungültiger Filter';
  @override
  String get filterAll => 'Alle';
  @override
  String filterSelected(int count) => '$count ausgewählt';
  @override
  String get filterYes => 'Ja';
  @override
  String get filterNo => 'Nein';
  @override
  String get pickDateRange => 'Zeitraum wählen';
  @override
  String reorderColumn(String column) => '$column verschieben';
  @override
  String pinColumn(String column) => '$column fixieren';
  @override
  String get groupPanelHint =>
      'Spaltenkopf hierher ziehen, um danach zu gruppieren';
  @override
  String get selectAllRows => 'Alle Zeilen auswählen';
  @override
  String get selectionColumnTitle => 'Auswahl';
  @override
  String get columnMenu => 'Spaltenmenü';
  @override
  String get moveColumnLeft => 'Nach links verschieben';
  @override
  String get moveColumnRight => 'Nach rechts verschieben';
  @override
  String resizeColumn(String label) => 'Breite von $label ändern';
  @override
  String get sortedAscending => 'aufsteigend sortiert';
  @override
  String get sortedDescending => 'absteigend sortiert';
  @override
  String get filtered => 'gefiltert';
  @override
  String get sortHint => 'sortieren';
  @override
  String toggleLabel(String label, {required bool expanded}) =>
      '$label, ${expanded ? 'aufgeklappt' : 'zugeklappt'}';
  @override
  String get quickFilterHint => 'Suchen';
  @override
  String get clearQuickFilter => 'Suche leeren';
  @override
  String get loadingRow => 'Wird geladen';
  @override
  String get cancel => 'Abbrechen';
  @override
  String cellNote(String note) => 'Notiz: $note';
  @override
  String cellPosition({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) => '$header, Zeile $row von $rowCount, Spalte $column von $columnCount';
  @override
  String rowPosition(int row, int rowCount) => 'Zeile $row von $rowCount';
  @override
  String tableSummary(int rowCount, int columnCount) =>
      'Tabelle, $rowCount Zeilen, $columnCount Spalten';
  @override
  String get copy => 'Kopieren';
  @override
  String get copyWithHeaders => 'Mit Überschriften kopieren';
  @override
  String get copyRow => 'Zeile kopieren';
  @override
  String get rowsPerPage => 'Zeilen pro Seite';
  @override
  String pageRange(
    int first,
    int last,
    int total, {
    bool totalIsApproximate = false,
  }) => total == 0
      ? '0 von 0'
      : '$first–$last von ${totalIsApproximate ? 'etwa ' : ''}$total';
  @override
  String get firstPage => 'Erste Seite';
  @override
  String get previousPage => 'Vorherige Seite';
  @override
  String get nextPage => 'Nächste Seite';
  @override
  String get lastPage => 'Letzte Seite';
  @override
  String rowCount(int count) => count == 1 ? '1 Zeile' : '$count Zeilen';
  @override
  String selectedRowCount(int count) => '$count ausgewählt';
  @override
  String get cellChecked => 'aktiviert';
  @override
  String get cellNotChecked => 'nicht aktiviert';
  @override
  String get dismissMenu => 'Menü schließen';
  @override
  String get filterSearchHint => 'Suchen';
  @override
  String get filterSelectAll => '(Alle auswählen)';
  @override
  String get filterBlanks => '(Leer)';
  @override
  String get filterNoMatches => 'Keine passenden Werte';
  @override
  String get rowSelected => 'ausgewählt';
  @override
  String get minimizeColumn => 'Spalte minimieren';
  @override
  String get restoreColumn => 'Spalte wiederherstellen';
  @override
  String pasteRejected(int count) => count == 1
      ? '1 eingefügte Zelle wurde nicht übernommen'
      : '$count eingefügte Zellen wurden nicht übernommen';
  @override
  String validationWarning(String message) => 'Warnung: $message';
  @override
  String validationInfo(String message) => 'Hinweis: $message';
  @override
  String groupLabel(String value, int count) => '$value ($count)';
  @override
  String formatCount(int count) => _grouped(count, '.');
  @override
  String rangeAggregate(MzRangeAggregate name, String value) =>
      '${switch (name) {
        MzRangeAggregate.count => 'Anzahl',
        MzRangeAggregate.sum => 'Summe',
        MzRangeAggregate.average => 'Mittelwert',
        MzRangeAggregate.min => 'Min',
        MzRangeAggregate.max => 'Max',
      }}: $value';
}

/// Hand-written French strings of the table.
class FrenchMzTableLocalizations extends DefaultMzTableLocalizations {
  const FrenchMzTableLocalizations();

  @override
  String get sortAscending => 'Tri croissant';
  @override
  String get sortDescending => 'Tri décroissant';
  @override
  String get clearSort => 'Retirer le tri';
  @override
  String get filterMenuItem => 'Filtrer…';
  @override
  String get clearFilter => 'Retirer le filtre';
  @override
  String groupBy(String column) => 'Grouper par $column';
  @override
  String ungroup(String column) => 'Dégrouper $column';
  @override
  String get pinLeading => 'Épingler au début';
  @override
  String get pinTrailing => 'Épingler à la fin';
  @override
  String get unpin => 'Désépingler';
  @override
  String get pinUpToHere => "Figer jusqu'ici";
  @override
  String get unpinLeading => 'Libérer les colonnes';
  @override
  String get autoFitWidth => 'Ajuster la largeur';
  @override
  String get hideColumn => 'Masquer la colonne';
  @override
  String get chooseColumnsMenuItem => 'Colonnes…';
  @override
  String filterTitle(String column) => 'Filtrer $column';
  @override
  String get containsHint => 'Contient…';
  @override
  String get clear => 'Effacer';
  @override
  String get apply => 'Appliquer';
  @override
  String get columns => 'Colonnes';
  @override
  String get done => 'Terminé';
  @override
  String get total => 'Total';
  @override
  String filterRowLabel(String column) => 'Filtrer $column';
  @override
  String get numberFilterHint => '=, <, >, a..b';
  @override
  String get dateFilterHint => 'aaaa-mm-jj, a..b';
  @override
  String get invalidFilter => 'Filtre invalide';
  @override
  String get filterAll => 'Tous';
  @override
  String filterSelected(int count) =>
      count == 1 ? '1 sélectionné' : '$count sélectionnés';
  @override
  String get filterYes => 'Oui';
  @override
  String get filterNo => 'Non';
  @override
  String get pickDateRange => 'Choisir les dates';
  @override
  String reorderColumn(String column) => 'Déplacer $column';
  @override
  String pinColumn(String column) => 'Épingler $column';
  @override
  String get groupPanelHint => 'Glissez un en-tête de colonne ici pour grouper';
  @override
  String get selectAllRows => 'Sélectionner toutes les lignes';
  @override
  String get selectionColumnTitle => 'Sélection';
  @override
  String get columnMenu => 'Menu de la colonne';
  @override
  String get moveColumnLeft => 'Déplacer à gauche';
  @override
  String get moveColumnRight => 'Déplacer à droite';
  @override
  String resizeColumn(String label) => 'Redimensionner $label';
  @override
  String get sortedAscending => 'trié par ordre croissant';
  @override
  String get sortedDescending => 'trié par ordre décroissant';
  @override
  String get filtered => 'filtré';
  @override
  String get sortHint => 'trier';
  @override
  String toggleLabel(String label, {required bool expanded}) =>
      '$label, ${expanded ? 'déplié' : 'replié'}';
  @override
  String get quickFilterHint => 'Rechercher';
  @override
  String get clearQuickFilter => 'Effacer la recherche';
  @override
  String get loadingRow => 'Chargement';
  @override
  String get cancel => 'Annuler';
  @override
  String cellNote(String note) => 'Note : $note';
  @override
  String cellPosition({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) => '$header, ligne $row sur $rowCount, colonne $column sur $columnCount';
  @override
  String rowPosition(int row, int rowCount) => 'Ligne $row sur $rowCount';
  @override
  String tableSummary(int rowCount, int columnCount) =>
      'Tableau, $rowCount lignes, $columnCount colonnes';
  @override
  String get copy => 'Copier';
  @override
  String get copyWithHeaders => 'Copier avec les en-têtes';
  @override
  String get copyRow => 'Copier la ligne';
  @override
  String get rowsPerPage => 'Lignes par page';
  @override
  String pageRange(
    int first,
    int last,
    int total, {
    bool totalIsApproximate = false,
  }) => total == 0
      ? '0 sur 0'
      : '$first–$last sur ${totalIsApproximate ? 'environ ' : ''}$total';
  @override
  String get firstPage => 'Première page';
  @override
  String get previousPage => 'Page précédente';
  @override
  String get nextPage => 'Page suivante';
  @override
  String get lastPage => 'Dernière page';
  @override
  String rowCount(int count) => count <= 1 ? '$count ligne' : '$count lignes';
  @override
  String selectedRowCount(int count) =>
      count <= 1 ? '$count sélectionnée' : '$count sélectionnées';
  @override
  String get cellChecked => 'coché';
  @override
  String get cellNotChecked => 'non coché';
  @override
  String get dismissMenu => 'Fermer le menu';
  @override
  String get filterSearchHint => 'Rechercher';
  @override
  String get filterSelectAll => '(Tout sélectionner)';
  @override
  String get filterBlanks => '(Vides)';
  @override
  String get filterNoMatches => 'Aucune valeur correspondante';
  @override
  String get rowSelected => 'sélectionnée';
  @override
  String get minimizeColumn => 'Réduire la colonne';
  @override
  String get restoreColumn => 'Restaurer la colonne';
  @override
  String pasteRejected(int count) => count <= 1
      ? '$count cellule collée refusée'
      : '$count cellules collées refusées';
  @override
  String validationWarning(String message) => 'Avertissement : $message';
  @override
  String validationInfo(String message) => 'Info : $message';
  @override
  String groupLabel(String value, int count) => '$value ($count)';
  @override
  String formatCount(int count) => _grouped(count, '\u202f');
  @override
  String rangeAggregate(MzRangeAggregate name, String value) =>
      '${switch (name) {
        MzRangeAggregate.count => 'Nombre',
        MzRangeAggregate.sum => 'Somme',
        MzRangeAggregate.average => 'Moyenne',
        MzRangeAggregate.min => 'Min',
        MzRangeAggregate.max => 'Max',
      }} : $value';
}

/// [count] with its thousands joined by [separator].
String _grouped(int count, String separator) => count
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => separator);

/// A delegate that always loads [strings], whatever the locale: the page
/// keeps the app's English Material locale (Material has no German or
/// French without flutter_localizations) and swaps only the table's
/// strings with `Localizations.override`.
class FixedMzTableLocalizationsDelegate
    extends LocalizationsDelegate<MzTableLocalizations> {
  const FixedMzTableLocalizationsDelegate(this.strings);

  final MzTableLocalizations strings;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(strings);

  @override
  bool shouldReload(FixedMzTableLocalizationsDelegate old) =>
      !identical(old.strings, strings);
}

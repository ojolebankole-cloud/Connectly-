import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// A portable Quill custom block. Its JSON payload is stored in the Delta, so
/// tables remain editable and survive offline/cloud round trips.
class JournalTableEmbed extends CustomBlockEmbed {
  const JournalTableEmbed(String value) : super(embedType, value);
  static const String embedType = 'connectlyTable';

  static JournalTableEmbed fromRows(List<List<String>> rows) =>
      JournalTableEmbed(jsonEncode(<String, dynamic>{'version': 1, 'rows': rows}));

  List<List<String>> get rows {
    final decoded = jsonDecode(data) as Map<String, dynamic>;
    final source = decoded['rows'] as List<dynamic>? ?? const <dynamic>[];
    return source.map((row) => (row as List<dynamic>).map((cell) => cell.toString()).toList()).toList();
  }
}

class JournalTableEmbedBuilder extends EmbedBuilder {
  JournalTableEmbedBuilder({required this.onEdit});
  final Future<void> Function(BuildContext context, int offset, List<List<String>> rows) onEdit;

  @override
  String get key => JournalTableEmbed.embedType;

  @override
  String toPlainText(Embed node) {
    try {
      return JournalTableEmbed(node.value.data as String).rows
          .map((row) => row.join('\t')).join('\n');
    } catch (_) {
      return '[Table]';
    }
  }

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    List<List<String>> rows;
    try {
      rows = JournalTableEmbed(embedContext.node.value.data as String).rows;
    } catch (_) {
      rows = const <List<String>>[
        <String>['Table data unavailable'],
      ];
    }
    if (rows.isEmpty) rows = <List<String>>[<String>['Column 1']];
    final columns = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b).clamp(1, 8).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
          Row(children: <Widget>[
            const Padding(padding: EdgeInsets.only(left: 12), child: Icon(Icons.table_chart_outlined, size: 18)),
            const SizedBox(width: 8),
            const Expanded(child: Text('Editable table', style: TextStyle(fontWeight: FontWeight.w600))),
            TextButton.icon(
              onPressed: embedContext.readOnly ? null : () => onEdit(context, embedContext.node.documentOffset, rows),
              icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Edit'),
            ),
          ]),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 42,
              dataRowMinHeight: 38,
              dataRowMaxHeight: 72,
              columns: List<DataColumn>.generate(columns, (index) => DataColumn(label: Text(index < rows.first.length && rows.first[index].trim().isNotEmpty ? rows.first[index] : 'Column ${index + 1}'))),
              rows: rows.skip(1).map((row) => DataRow(cells: List<DataCell>.generate(columns, (index) => DataCell(ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 80, maxWidth: 220),
                child: Text(index < row.length ? row[index] : '', maxLines: 3, overflow: TextOverflow.ellipsis),
              ))))).toList(),
            ),
          ),
        ]),
      ),
    );
  }
}

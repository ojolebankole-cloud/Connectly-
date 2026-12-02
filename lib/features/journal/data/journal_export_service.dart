import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Exports the Quill Delta itself (not only plain text), retaining inline and
/// block formatting, embedded images, and Connectly editable-table blocks.
class JournalExportService {
  Future<File> createPdf({
    required String title,
    required List<dynamic> delta,
    String? accountId,
  }) async {
    final pdf = pw.Document(compress: true);
    final blocks = await _buildBlocks(delta);
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48, 62, 48, 54),
      maxPages: 500,
      header: (context) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(bottom: 18),
        padding: const pw.EdgeInsets.only(bottom: 10),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300))),
        child: pw.Text(title, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900)),
      ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 12),
        child: pw.Text('Connectly Journal  •  ${context.pageNumber} / ${context.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
      build: (_) => blocks,
    ));
    final bytes = await pdf.save();
    final directory = await getApplicationDocumentsDirectory();
    final scope = (accountId ?? 'offline_guest').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final folder = Directory(p.join(directory.path, 'Connectly Documents', scope));
    await folder.create(recursive: true);
    final safe = _safeName(title);
    final file = File(p.join(folder.path, '$safe.pdf'));
    return file.writeAsBytes(bytes, flush: true);
  }

  Future<List<pw.Widget>> _buildBlocks(List<dynamic> delta) async {
    final output = <pw.Widget>[];
    var orderedListNumber = 0;
    var spans = <pw.InlineSpan>[];
    var paragraphAttributes = <String, dynamic>{};
    var hasParagraphContent = false;

    void flushParagraph() {
      if (!hasParagraphContent && spans.isEmpty && paragraphAttributes.isEmpty) return;
      final header = (paragraphAttributes['header'] as num?)?.toInt() ?? 0;
      final fontSize = header == 1 ? 22.0 : header == 2 ? 18.0 : header == 3 ? 15.0 : 11.0;
      final align = switch (paragraphAttributes['align']) {
        'center' => pw.TextAlign.center,
        'right' => pw.TextAlign.right,
        'justify' => pw.TextAlign.justify,
        _ => pw.TextAlign.left,
      };
      final list = paragraphAttributes['list'];
      if (list == 'ordered') { orderedListNumber++; } else if (list != null) { orderedListNumber = 0; }
      final prefix = list == 'bullet' ? '•  ' : list == 'ordered' ? '$orderedListNumber.  ' : '';
      if (paragraphAttributes['blockquote'] == true) { spans.insert(0, pw.TextSpan(text: '│  ', style: pw.TextStyle(fontSize: fontSize, color: PdfColors.blueGrey500))); }
      if (prefix.isNotEmpty) spans.insert(0, pw.TextSpan(text: prefix, style: pw.TextStyle(fontSize: fontSize)));
      final indent = ((paragraphAttributes['indent'] as num?)?.toDouble() ?? 0).clamp(0, 8).toDouble() * 18;
      output.add(pw.Padding(
        padding: pw.EdgeInsets.only(left: indent, bottom: header > 0 ? 9 : 5, top: header > 0 ? 7 : 0),
        child: pw.RichText(
          textAlign: align,
          text: pw.TextSpan(children: spans, style: pw.TextStyle(fontSize: fontSize, lineSpacing: 3, color: PdfColors.grey900)),
        ),
      ));
      spans = <pw.InlineSpan>[];
      paragraphAttributes = <String, dynamic>{};
      hasParagraphContent = false;
    }

    for (final raw in delta) {
      if (raw is! Map || !raw.containsKey('insert')) continue;
      final insert = raw['insert'];
      final attributes = raw['attributes'] is Map ? Map<String, dynamic>.from(raw['attributes'] as Map) : <String, dynamic>{};
      if (insert is String) {
        final parts = insert.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (parts[i].isNotEmpty) { spans.add(pw.TextSpan(text: parts[i], style: _textStyle(attributes))); hasParagraphContent = true; }
          if (i < parts.length - 1) {
            hasParagraphContent = true;
            paragraphAttributes = attributes;
            flushParagraph();
          }
        }
      } else if (insert is Map) {
        flushParagraph();
        if (insert.containsKey('image')) {
          final path = insert['image']?.toString() ?? '';
          final image = await _loadImage(path);
          if (image != null) {
            output.add(pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 10),
              child: pw.Center(child: pw.Container(
                constraints: const pw.BoxConstraints(maxWidth: 460, maxHeight: 520),
                child: pw.Image(image, fit: pw.BoxFit.contain),
              )),
            ));
          } else {
            output.add(_missingImage(path));
          }
        } else if (insert.containsKey('connectlyTable')) {
          output.add(_table(insert['connectlyTable']));
        } else {
          output.add(pw.Text('[Unsupported embedded content]', style: const pw.TextStyle(color: PdfColors.grey600, fontSize: 9)));
        }
      }
    }
    flushParagraph();
    if (output.isEmpty) output.add(pw.Text(' '));
    return output;
  }

  pw.TextStyle _textStyle(Map<String, dynamic> attributes) {
    final rawSize = attributes['size']?.toString();
    final size = switch (rawSize) { 'small' => 9.0, 'large' => 16.0, 'huge' => 24.0, _ => double.tryParse(rawSize ?? '') ?? 11.0 };
    PdfColor? color;
    final rawColor = attributes['color']?.toString();
    if (rawColor != null) color = _hexColor(rawColor);
    final background = _hexColor(attributes['background']?.toString() ?? '');
    return pw.TextStyle(
      fontSize: size.clamp(7, 48).toDouble(),
      fontWeight: attributes['bold'] == true ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontStyle: attributes['italic'] == true ? pw.FontStyle.italic : pw.FontStyle.normal,
      decoration: attributes['underline'] == true || attributes['link'] != null ? pw.TextDecoration.underline : attributes['strike'] == true ? pw.TextDecoration.lineThrough : pw.TextDecoration.none,
      color: color ?? (attributes['link'] != null ? PdfColors.blue700 : PdfColors.grey900),
      background: background == null ? null : pw.BoxDecoration(color: background),
    );
  }

  PdfColor? _hexColor(String value) {
    final hex = value.replaceAll('#', '');
    if (hex.length != 6 && hex.length != 8) return null;
    final parsed = int.tryParse(hex.length == 8 ? hex.substring(2) : hex, radix: 16);
    if (parsed == null) return null;
    return PdfColor((parsed >> 16 & 255) / 255, (parsed >> 8 & 255) / 255, (parsed & 255) / 255);
  }

  Future<pw.MemoryImage?> _loadImage(String value) async {
    try {
      final uri = Uri.tryParse(value);
      final path = uri != null && uri.scheme == 'file' ? uri.toFilePath() : value;
      if (path.startsWith('http://') || path.startsWith('https://') || path.isEmpty) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) return null;
      final optimized = await Isolate.run(() => _optimizeJournalPdfImage(Uint8List.fromList(bytes)));
      return pw.MemoryImage(optimized);
    } catch (_) {
      return null;
    }
  }

  pw.Widget _missingImage(String path) => pw.Container(
    padding: const pw.EdgeInsets.all(12),
    decoration: pw.BoxDecoration(color: PdfColors.grey100, border: pw.Border.all(color: PdfColors.grey400)),
    child: pw.Text('Image unavailable for export: ${p.basename(path)}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
  );

  pw.Widget _table(dynamic raw) {
    try {
      final payload = raw is String ? jsonDecode(raw) : raw;
      final data = payload is Map ? payload['rows'] as List<dynamic>? ?? const <dynamic>[] : const <dynamic>[];
      final rows = data.map((row) => (row as List<dynamic>).map((cell) => cell.toString()).toList()).toList();
      if (rows.isEmpty) return pw.Text('[Empty table]');
      final columns = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b).clamp(1, 12).toInt();
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 8),
        child: pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: .6),
          columnWidths: <int, pw.TableColumnWidth>{for (var i = 0; i < columns; i++) i: const pw.FlexColumnWidth()},
          children: List<pw.TableRow>.generate(rows.length, (rowIndex) => pw.TableRow(
            decoration: rowIndex == 0 ? const pw.BoxDecoration(color: PdfColors.blueGrey100) : null,
            children: List<pw.Widget>.generate(columns, (columnIndex) => pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: pw.Text(columnIndex < rows[rowIndex].length ? rows[rowIndex][columnIndex] : '', style: pw.TextStyle(fontSize: 9, fontWeight: rowIndex == 0 ? pw.FontWeight.bold : pw.FontWeight.normal)),
            )),
          )),
        ),
      );
    } catch (_) {
      return pw.Text('[Table data could not be read]', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600));
    }
  }

  String _safeName(String value) {
    final safe = value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return safe.isEmpty ? 'document' : safe;
  }

  Future<void> printPdf(File file) async {
    final bytes = await file.readAsBytes();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }
}


Uint8List _optimizeJournalPdfImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final oriented = img.bakeOrientation(decoded);
  final scale = <double>[1, 1800 / oriented.width, 2200 / oriented.height].reduce((a, b) => a < b ? a : b);
  final normalized = scale < 1
      ? img.copyResize(oriented, width: (oriented.width * scale).round().clamp(1, oriented.width).toInt(), height: (oriented.height * scale).round().clamp(1, oriented.height).toInt(), interpolation: img.Interpolation.average)
      : oriented;
  // Preserve transparency for logos/diagrams; recompress photographs for
  // much smaller PDFs without changing their visual orientation.
  final optimized = normalized.hasAlpha
      ? img.encodePng(normalized, level: 6)
      : img.encodeJpg(normalized, quality: 88);
  return Uint8List.fromList(optimized);
}

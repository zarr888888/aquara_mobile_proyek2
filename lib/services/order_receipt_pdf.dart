import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

enum ReceiptPaper {
  mm58(58),
  mm80(80);

  const ReceiptPaper(this.mm);
  final int mm;
  double get points => mm * 72 / 25.4;
}

/// One layout for preview and export. Flutter shapes customer/product names
/// before rasterization, so the PDF does not need a built-in Latin-only font.
class ReceiptLayout {
  ReceiptLayout(List<String> lines, ReceiptPaper paper) : width = paper.points {
    var y = _margin;
    for (var i = 0; i < lines.length; i++) {
      final painter = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(
            color: const Color(0xff000000),
            fontSize: i == 0 ? 14 : 10,
            fontWeight: i < 3 ? FontWeight.bold : FontWeight.normal,
            height: 1.25,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: i < 3 ? TextAlign.center : TextAlign.start,
      )..layout(minWidth: width - 2 * _margin, maxWidth: width - 2 * _margin);
      _rows.add((painter, y));
      y += painter.height + (i == 2 || i == lines.length - 2 ? 9 : 3);
    }
    height = y + _margin;
  }

  static const _margin = 12.0;
  final double width;
  late final double height;
  final _rows = <(TextPainter, double)>[];

  void paint(Canvas canvas) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xffffffff),
    );
    for (final (row, y) in _rows) {
      row.paint(canvas, Offset(_margin, y));
    }
  }

  void dispose() {
    for (final (row, _) in _rows) {
      row.dispose();
    }
  }
}

/// PDF transport file only; does not invoke any printer or order mutation.
Future<Uint8List> buildReceiptPdf(
  List<String> lines,
  ReceiptPaper paper,
) async {
  final layout = ReceiptLayout(lines, paper);
  const scale = 3.0; // 216 DPI; printer rendering remains independent.
  final width = (layout.width * scale).ceil();
  final height = (layout.height * scale).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  layout.paint(canvas);
  final picture = recorder.endRecording();
  layout.dispose();
  try {
    final image = await picture.toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) throw StateError('Gambar struk tidak tersedia.');
      final gray = Uint8List(width * height);
      for (var i = 0; i < gray.length; i++) {
        final offset = i * 4;
        gray[i] = bytes.getUint8(offset + 3) == 0
            ? 255
            : bytes.getUint8(offset);
      }
      return _imagePdf(gray, width, height, layout.width, layout.height);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Uint8List _imagePdf(
  Uint8List pixels,
  int w,
  int h,
  double width,
  double height,
) {
  final out = BytesBuilder(copy: false);
  final offsets = <int>[0];
  void write(String value) => out.add(ascii.encode(value));
  void object(String body, [Uint8List? stream]) {
    offsets.add(out.length);
    write('${offsets.length - 1} 0 obj\n$body');
    if (stream != null) {
      write('\nstream\n');
      out.add(stream);
      write('\nendstream');
    }
    write('\nendobj\n');
  }

  final pw = width.toStringAsFixed(3);
  final ph = height.toStringAsFixed(3);
  write('%PDF-1.4\n%');
  out.add(const [226, 227, 207, 211, 10]);
  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  object(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pw $ph] '
    '/Resources << /XObject << /Receipt 4 0 R >> >> /Contents 5 0 R >>',
  );
  object(
    '<< /Type /XObject /Subtype /Image /Width $w /Height $h '
    '/ColorSpace /DeviceGray /BitsPerComponent 8 /Length ${pixels.length} >>',
    pixels,
  );
  final instructions = ascii.encode('q $pw 0 0 $ph 0 0 cm /Receipt Do Q');
  object('<< /Length ${instructions.length} >>', instructions);
  final xref = out.length;
  write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  return out.takeBytes();
}

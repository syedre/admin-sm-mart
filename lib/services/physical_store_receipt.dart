import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'tvs_printer_service.dart';

class PhysicalStoreReceipt {
  static const double _paperWidth = 3 * 72.0;
  static const double _margin = 8.0;
  static const String _upiId = 'smtraders12345qr@fbl';
  static const String _payeeName = 'SM TRADERS';

  static String _upiPaymentUri({required String saleNumber}) {
    final params = <String, String>{
      'pa': _upiId,
      'pn': _payeeName,
      'cu': 'INR',
      'tn': 'SM mart store sale $saleNumber',
    };
    return 'upi://pay?${params.entries.map((entry) => '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}').join('&')}';
  }

  static String _money(num value) =>
      NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 2)
          .format(value);

  static Future<Uint8List> build(Map<String, dynamic> sale) async {
    final fontBase64 = await rootBundle.loadString(
      'assets/fonts/NotoSansKannada.ttf.base64',
    );
    final fontBytes = base64Decode(fontBase64.replaceAll(RegExp(r'\s'), ''));
    final kannadaFont = pw.Font.ttf(ByteData.sublistView(fontBytes));
    final pdf = pw.Document();

    final items = List<Map<String, dynamic>>.from(sale['items'] ?? const []);
    final createdAt = DateTime.tryParse(sale['created_at']?.toString() ?? '');
    final saleNumber = sale['sale_number']?.toString() ?? '';
    final total = (sale['total'] as num?)?.toDouble() ?? 0;
    final payment = (sale['payment_method'] ?? 'cash').toString().toUpperCase();
    final dateText = createdAt == null
        ? 'Date unavailable'
        : DateFormat('dd MMM yyyy, hh:mm a').format(createdAt.toLocal());

    final itemHeight = items.fold<double>(0, (height, item) {
      final name = '${item['product_name'] ?? 'Item'} ${item['product_unit'] ?? ''}'.trim();
      return height + 29 + ((name.length / 24).ceil().clamp(1, 20) - 1) * 10;
    });
    // Reserve space for the 60 × 60 UPI QR code on every physical-store bill.\n    final pageHeight = (310.0 + itemHeight).clamp(350.0, 10000.0).toDouble();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(
          _paperWidth,
          pageHeight,
          marginAll: _margin,
        ),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(
              child: pw.Text(
                'SM mart',
                style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text('PHYSICAL STORE BILL',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 6),
            pw.Divider(color: PdfColors.black, thickness: .8),
            pw.Text('Bill: #$saleNumber', style: const pw.TextStyle(fontSize: 8)),
            pw.Text(dateText, style: const pw.TextStyle(fontSize: 8)),
            pw.SizedBox(height: 7),
            pw.Divider(color: PdfColors.grey700),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text('ITEM',
                      style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
                ),
                pw.Text('AMOUNT',
                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.Divider(color: PdfColors.grey700),
            ...items.map((item) {
              final quantity = (item['quantity'] as num?) ?? 0;
              final unitPrice = (item['unit_price'] as num?) ?? 0;
              final lineTotal = (item['line_total'] as num?) ?? quantity * unitPrice;
              final name =
                  '${item['product_name'] ?? 'Item'} ${item['product_unit'] ?? ''}'.trim();
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(name,
                        style: pw.TextStyle(font: kannadaFont, fontSize: 8)),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('($quantity × ${_money(unitPrice)})',
                            style: const pw.TextStyle(fontSize: 7.5)),
                        pw.Text(_money(lineTotal),
                            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              );
            }),
            pw.Divider(color: PdfColors.black, thickness: .8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('TOTAL',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                pw.Text(_money(total),
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.SizedBox(height: 5),
            pw.Text('Payment: $payment',
                style: const pw.TextStyle(fontSize: 8)),
            pw.SizedBox(height: 9),
            pw.Center(
              child: pw.Text('PAYMENT RECEIVED',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 7),
            pw.Center(
              child: pw.Text('SCAN TO PAY',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Container(
                width: 60,
                height: 60,
                padding: const pw.EdgeInsets.all(2),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  border: pw.Border.all(color: PdfColors.black, width: 0.6),
                ),
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: _upiPaymentUri(saleNumber: saleNumber),
                  width: 56,
                  height: 56,
                  drawText: false,
                  color: PdfColors.black,
                  backgroundColor: PdfColors.white,
                ),
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text('UPI: $_upiId',
                  style: const pw.TextStyle(fontSize: 6.5)),
            ),
            pw.Center(
              child: pw.Text('Payee: $_payeeName',
                  style: const pw.TextStyle(fontSize: 6.5)),
            ),
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.Text(
                'Thank you for shopping with SM mart!',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
    return pdf.save();
  }

  static Future<void> printSale(Map<String, dynamic> sale) async {
    final bytes = await build(sale);
    if (Platform.isIOS) {
      final rasters = await Printing.raster(bytes, pages: const [0], dpi: 192).toList();
      if (rasters.isEmpty) {
        throw Exception('Unable to render the physical-store receipt for TVS printing.');
      }
      await TvsPrinterService.printReceipt(await rasters.first.toPng());
      return;
    }

    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'SM-mart-store-bill-${sale['sale_number'] ?? 'sale'}',
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sm_mart_admin/services/tvs_printer_service.dart';

class OrderInvoice {
  static const gstin = '29CUDPA7162G1ZO';
  static const _upiId = 'smtraders12345qr@fbl';
  static const _payeeName = 'SM TRADERS';
  static const _paperWidth = 3 * 72.0;
  static const _margin = 8.0;

  static String _money(num value) =>
      NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 2)
          .format(value);

  static String _address(Map<String, dynamic> order) => [
        order['address_line'],
        order['apartment'],
        order['landmark'] == null ? null : 'Near ${order['landmark']}',
        order['city'],
        order['state'],
        order['postal_code'],
      ]
          .where((part) => part != null && part.toString().trim().isNotEmpty)
          .join(', ');

  static int _estimatedLines(String value, {int charsPerLine = 29}) {
    if (value.isEmpty) return 1;
    return (value.length / charsPerLine).ceil().clamp(1, 20);
  }

  static String _upiPaymentUri({
    required String orderNumber,
    required double amount,
  }) {
    final params = <String, String>{
      'pa': _upiId,
      'pn': _payeeName,
      'am': amount.toStringAsFixed(2),
      'cu': 'INR',
      'tn': 'SM mart order $orderNumber',
    };
    return 'upi://pay?${params.entries.map((entry) => '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}').join('&')}';
  }

  static Future<Uint8List> build(Map<String, dynamic> order) async {
    // Embed Noto Sans Kannada in the PDF so Kannada product names render
    // consistently on Android, iOS, and printers without Kannada code pages.
    final fontBase64 = await rootBundle.loadString(
      'assets/fonts/NotoSansKannada.ttf.base64',
    );
    // The bundled Base64 font is line-wrapped; strip whitespace before decoding.
    final fontBytes = base64Decode(fontBase64.replaceAll(RegExp(r'\s'), ''));
    final kannadaFont = pw.Font.ttf(ByteData.sublistView(fontBytes));

    final pdf = pw.Document();
    final items = List<Map<String, dynamic>>.from(order['order_items'] ?? const []);
    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '');
    final orderNumber = order['order_number']?.toString() ?? order['id'].toString();
    final total = ((order['total_cents'] as num?) ?? 0) / 100;
    final payment = order['payment_status'] == 'paid' ? 'Paid' : 'Not yet paid';
    final customerName = order['customer_name']?.toString() ?? 'SM mart customer';
    final address = _address(order);
    final dateText = createdAt == null
        ? 'Date unavailable'
        : DateFormat('dd MMM yyyy, hh:mm a').format(createdAt.toLocal());

    // Keep the roll length close to the actual content. Unpaid receipts need
    // extra room for the QR block; paid receipts do not, so avoid reserving it.
    final itemHeight = items.fold<double>(0, (height, item) {
      final name = '${item['product_name'] ?? 'Item'} ${item['product_unit'] ?? ''}'.trim();
      // Kannada and long product names can wrap earlier than English text.
      return height + 31 + (_estimatedLines(name, charsPerLine: 20) - 1) * 12;
    });
    final hasUpiQr = order['payment_status'] != 'paid' && total > 0;
    final baseHeight = hasUpiQr ? 358.0 : 274.0;
    final contentHeight = baseHeight +
        (_estimatedLines(customerName, charsPerLine: 26) - 1) * 10 +
        _estimatedLines(address, charsPerLine: 24) * 10 +
        itemHeight +
        48; // Compact safety clearance after the thank-you footer.
    final pageHeight = contentHeight.clamp(240.0, 10000.0);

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
            pw.SizedBox(height: 2),
            pw.Center(
              child: pw.Text('GSTIN: $gstin',
                  style: const pw.TextStyle(fontSize: 7.5)),
            ),
            pw.SizedBox(height: 7),
            pw.Divider(color: PdfColors.black, thickness: .8),
            pw.Center(
              child: pw.Text('ORDER BILL',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 4),
            pw.Text('Order: #$orderNumber', style: const pw.TextStyle(fontSize: 8)),
            pw.Text(dateText, style: const pw.TextStyle(fontSize: 8)),
            pw.SizedBox(height: 5),
            pw.Text('CUSTOMER',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            pw.Text(customerName, style: const pw.TextStyle(fontSize: 8)),
            if (address.isNotEmpty)
              pw.Text(address, style: const pw.TextStyle(fontSize: 7.5)),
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
              final unitPrice = ((item['unit_price_cents'] as num?) ?? 0) / 100;
              final name =
                  '${item['product_name'] ?? 'Item'} ${item['product_unit'] ?? ''}'.trim();
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(name, style: pw.TextStyle(font: kannadaFont, fontSize: 10, fontWeight: pw.FontWeight.bold)),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('($quantity × ${_money(unitPrice)})',
                            style: const pw.TextStyle(fontSize: 7.5)),
                        pw.Text(_money(unitPrice * quantity),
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
                pw.Text('GRAND TOTAL',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                pw.Text(_money(total),
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Text('Payment status: $payment',
                style: const pw.TextStyle(fontSize: 7.5)),
            pw.SizedBox(height: 9),
            pw.Divider(color: PdfColors.grey700),
            if (order['payment_status'] != 'paid' && total > 0) ...[
              pw.Center(
                child: pw.Text('SCAN TO PAY',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              ),
              pw.SizedBox(height: 5),
              pw.Center(
                child: pw.Container(
                  width: 72,
                  height: 72,
                  padding: const pw.EdgeInsets.all(6),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    border: pw.Border.all(color: PdfColors.black, width: 0.8),
                  ),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: _upiPaymentUri(orderNumber: orderNumber, amount: total),
                    width: 60,
                    height: 60,
                    drawText: false,
                    color: PdfColors.black,
                    backgroundColor: PdfColors.white,
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text('UPI: $_upiId',
                    style: const pw.TextStyle(fontSize: 7)),
              ),
              pw.Center(
                child: pw.Text('Payee: $_payeeName',
                    style: const pw.TextStyle(fontSize: 7)),
              ),
            ] else
              pw.Center(
                child: pw.Text('PAYMENT RECEIVED',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              ),
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.Text('Prices are inclusive of GST.',
                  style: const pw.TextStyle(fontSize: 7)),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text('Thank you for shopping with SM mart!',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    return pdf.save();
  }

  static Future<void> printBill(Map<String, dynamic> order) async {
    final bytes = await build(order);

    if (Platform.isIOS) {
      // The invoice is generated as one variable-height PDF page. Rasterize
      // it at 192 dpi so the 3-inch page width becomes 576 printer dots.
      final rasters = await Printing.raster(
        bytes,
        pages: const [0],
        dpi: 192,
      ).toList();

      if (rasters.isEmpty) {
        throw Exception('Unable to render the receipt for TVS printing.');
      }

      final imageBytes = await rasters.first.toPng();
      await TvsPrinterService.printReceipt(imageBytes);
      return;
    }

    // Preserve the existing system print flow on Android and other platforms.
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'SM-mart-bill-${order['order_number'] ?? 'order'}',
    );
  }

  static Future<void> shareBill(Map<String, dynamic> order) async {
    final bytes = await build(order);
    final number = order['order_number']?.toString() ?? 'order';
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'SM-mart-bill-$number.pdf',
    );
  }
}

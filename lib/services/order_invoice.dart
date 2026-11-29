import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class OrderInvoice {
  static const gstin = '29CUDPA7162G1ZO';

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

  static Future<Uint8List> build(Map<String, dynamic> order) async {
    final pdf = pw.Document();
    final items = List<Map<String, dynamic>>.from(order['order_items'] ?? const []);
    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '');
    final orderNumber = order['order_number']?.toString() ?? order['id'].toString();
    final total = ((order['total_cents'] as num?) ?? 0) / 100;
    final payment = order['payment_status'] == 'paid' ? 'Paid' : 'Cash on delivery';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('SM mart',
                      style: pw.TextStyle(
                          fontSize: 24, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 4),
                  pw.Text('GSTIN: $gstin',
                      style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('ORDER BILL',
                      style: pw.TextStyle(
                          fontSize: 16, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Order #$orderNumber'),
                  pw.Text(createdAt == null
                      ? 'Date unavailable'
                      : DateFormat('dd MMM yyyy, hh:mm a').format(createdAt.toLocal())),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Divider(),
          pw.Text('Bill to',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text(order['customer_name']?.toString() ?? 'SM mart customer'),
          if (_address(order).isNotEmpty) pw.Text(_address(order)),
          pw.SizedBox(height: 16),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
            columnWidths: {
              0: const pw.FlexColumnWidth(5),
              1: const pw.FlexColumnWidth(1.2),
              2: const pw.FlexColumnWidth(1.8),
              3: const pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: ['Item', 'Qty', 'Unit price', 'Amount']
                    .map((label) => pw.Padding(
                          padding: const pw.EdgeInsets.all(7),
                          child: pw.Text(label,
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 9)),
                        ))
                    .toList(),
              ),
              ...items.map((item) {
                final quantity = (item['quantity'] as num?) ?? 0;
                final unitPrice =
                    ((item['unit_price_cents'] as num?) ?? 0) / 100;
                return pw.TableRow(children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(7),
                    child: pw.Text(
                        '${item['product_name'] ?? 'Item'} ${item['product_unit'] ?? ''}',
                        style: const pw.TextStyle(fontSize: 9)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(7),
                    child: pw.Text('$quantity',
                        style: const pw.TextStyle(fontSize: 9)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(7),
                    child: pw.Text(_money(unitPrice),
                        style: const pw.TextStyle(fontSize: 9)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(7),
                    child: pw.Text(_money(unitPrice * quantity),
                        style: const pw.TextStyle(fontSize: 9)),
                  ),
                ]);
              }),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('Payment: $payment'),
                  pw.SizedBox(height: 6),
                  pw.Text('Grand total: ${_money(total)}',
                      style: pw.TextStyle(
                          fontSize: 16, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400)),
            child: pw.Text(
              'Prices are GST-inclusive. This order receipt shows the recorded order total without adding tax again. A GST rate-wise tax breakup is not shown because GST rates and HSN details are not present in the order item records.',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ),
          pw.SizedBox(height: 18),
          pw.Center(
            child: pw.Text('Thank you for shopping with SM mart!',
                style: pw.TextStyle(
                    fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ),
        ],
      ),
    );
    return pdf.save();
  }

  static Future<void> printBill(Map<String, dynamic> order) async {
    final bytes = await build(order);
    await Printing.layoutPdf(onLayout: (_) async => bytes);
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

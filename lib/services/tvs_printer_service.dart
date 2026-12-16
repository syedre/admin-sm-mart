import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Android bridge for the TVS RP-3230 ABW ESC SDK.
///
/// Flutter creates the receipt PDF unchanged. Android renders it natively and
/// streams bounded bitmap strips to the manufacturer's ESC SDK.
class TvsPrinterService {
  static const MethodChannel _channel =
      MethodChannel('com.smmart.admin/tvs_printer');

  static Future<List<Map<String, String>>> getPairedDevices() async {
    final devices = await _channel.invokeListMethod<dynamic>('getPairedDevices');
    return (devices ?? const [])
        .whereType<Map>()
        .map((device) => {
              'name': device['name']?.toString() ?? 'Bluetooth device',
              'address': device['address']?.toString() ?? '',
            })
        .toList(growable: false);
  }

  static Future<void> connectPrinter(String address) async {
    await _channel.invokeMethod<bool>(
      'connectPrinter',
      <String, dynamic>{'address': address},
    );
  }

  static Future<void> disconnectPrinter() async {
    await _channel.invokeMethod<bool>('disconnectPrinter');
  }

  static Future<void> printPdf(Uint8List pdfBytes) async {
    await _channel.invokeMethod<bool>(
      'printPdf',
      <String, dynamic>{'bytes': pdfBytes},
    );
  }
}

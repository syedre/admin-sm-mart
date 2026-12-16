import 'dart:typed_data';

import 'package:flutter/services.dart';

class TvsPrinterDevice {
  const TvsPrinterDevice({
    required this.id,
    required this.name,
    this.uuid,
    this.mac,
    this.rssi,
  });

  final String id;
  final String name;
  final String? uuid;
  final String? mac;
  final int? rssi;

  factory TvsPrinterDevice.fromMap(Map<dynamic, dynamic> map) {
    return TvsPrinterDevice(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString().trim().isNotEmpty == true
          ? map['name'].toString()
          : 'Bluetooth printer',
      uuid: map['uuid']?.toString(),
      mac: map['mac']?.toString(),
      rssi: (map['rssi'] as num?)?.toInt(),
    );
  }
}

class TvsPrinterService {
  TvsPrinterService._();

  static const MethodChannel _methods =
      MethodChannel('com.smmart.admin/tvs_printer');
  static const EventChannel _eventChannel =
      EventChannel('com.smmart.admin/tvs_printer_events');

  static Stream<Map<dynamic, dynamic>> get events =>
      _eventChannel.receiveBroadcastStream().map(
            (event) => Map<dynamic, dynamic>.from(event as Map),
          );

  static Future<void> scan() async {
    await _methods.invokeMethod<bool>('scanBluetooth');
  }

  static Future<void> stopScan() async {
    await _methods.invokeMethod<bool>('stopScan');
  }

  static Future<void> connect(String printerId) async {
    await _methods.invokeMethod<bool>(
      'connectPrinter',
      <String, dynamic>{'id': printerId},
    );
  }

  static Future<void> printReceipt(Uint8List imageBytes) async {
    await _methods.invokeMethod<bool>('printReceipt', imageBytes);
  }
}

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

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

  static Future<bool> isConnected() async =>
      await _channel.invokeMethod<bool>('isConnected') ?? false;

  static Future<void> openBluetoothSettings() async {
    await _channel.invokeMethod<bool>('openBluetoothSettings');
  }

  static Future<void> ensureConnected(BuildContext context) async {
    if (await isConnected()) return;
    final devices = await getPairedDevices();
    if (devices.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pair TVS printer'),
          content: const Text(
            'No paired Bluetooth devices were found. Pair the TVS RP-3230 ABW in Android Bluetooth settings, then tap Print bill again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await openBluetoothSettings();
              },
              child: const Text('Bluetooth settings'),
            ),
          ],
        ),
      );
      throw PlatformException(
        code: 'PRINTER_NOT_PAIRED',
        message: 'Pair the TVS printer in Android Bluetooth settings and try again.',
      );
    }

    final selectedAddress = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Select TVS printer'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: devices.map((device) => ListTile(
              leading: const Icon(Icons.print_outlined),
              title: Text(device['name'] ?? 'Bluetooth device'),
              subtitle: Text(device['address'] ?? ''),
              onTap: () => Navigator.pop(dialogContext, device['address']),
            )).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selectedAddress == null || selectedAddress.isEmpty) {
      throw PlatformException(code: 'PRINTER_SELECTION_CANCELLED', message: 'Printer selection was cancelled.');
    }
    await connectPrinter(selectedAddress);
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

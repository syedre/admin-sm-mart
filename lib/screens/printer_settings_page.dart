import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/tvs_printer_service.dart';

class PrinterSettingsPage extends StatefulWidget {
  const PrinterSettingsPage({super.key});

  @override
  State<PrinterSettingsPage> createState() => _PrinterSettingsPageState();
}

class _PrinterSettingsPageState extends State<PrinterSettingsPage> {
  StreamSubscription<Map<dynamic, dynamic>>? _eventsSubscription;
  Timer? _scanTimer;
  Timer? _connectionTimer;

  final List<TvsPrinterDevice> _printers = [];
  bool _scanning = false;
  String? _connectingId;
  String? _connectedId;
  String _message = 'Tap Scan for Printers to find a nearby Bluetooth printer.';
  String? _error;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (_isIos) {
      _eventsSubscription = TvsPrinterService.events.listen(
        _handleEvent,
        onError: (Object error) {
          if (!mounted) return;
          setState(() {
            _scanning = false;
            _error = 'Could not receive printer updates: $error';
          });
        },
      );
    }
  }

  void _handleEvent(Map<dynamic, dynamic> event) {
    if (!mounted) return;

    switch (event['event']) {
      case 'printersFound':
        final rawPrinters = event['printers'] as List? ?? const [];
        final found = rawPrinters
            .whereType<Map>()
            .map(TvsPrinterDevice.fromMap)
            .where((printer) => printer.id.isNotEmpty)
            .toList();

        setState(() {
          _printers
            ..clear()
            ..addAll(found);
          if (found.isNotEmpty) {
            _scanning = false;
            _message = found.length == 1
                ? '1 nearby printer found.'
                : '${found.length} nearby printers found.';
          }
        });

        if (found.isNotEmpty) {
          _scanTimer?.cancel();
          unawaited(TvsPrinterService.stopScan());
        }
        break;

      case 'scanError':
        _scanTimer?.cancel();
        setState(() {
          _scanning = false;
          _error = event['message']?.toString() ?? 'Bluetooth scanning failed.';
        });
        break;

      case 'connectionState':
        final state = event['state']?.toString();
        final printerId = event['printerId']?.toString();
        _connectionTimer?.cancel();

        if (state == 'connected') {
          setState(() {
            _connectedId = printerId;
            _connectingId = null;
            _message = '${event['name'] ?? 'Printer'} connected successfully.';
            _error = null;
          });
        } else {
          setState(() {
            _connectingId = null;
            _error = event['message']?.toString() ?? 'Could not connect to printer.';
          });
        }
        break;
    }
  }

  Future<void> _scan() async {
    if (!_isIos || _scanning) return;

    setState(() {
      _printers.clear();
      _error = null;
      _scanning = true;
      _message = 'Searching for nearby Bluetooth printers…';
    });

    _scanTimer?.cancel();
    _scanTimer = Timer(const Duration(seconds: 18), () {
      if (!mounted || !_scanning) return;
      unawaited(TvsPrinterService.stopScan());
      setState(() {
        _scanning = false;
        _message = _printers.isEmpty
            ? 'No printers found. Check that the printer is powered on and nearby, then scan again.'
            : '${_printers.length} nearby printers found.';
      });
    });

    try {
      await TvsPrinterService.scan();
    } on PlatformException catch (error) {
      _scanTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = error.message ?? error.code;
      });
    } catch (error) {
      _scanTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = 'Unable to start Bluetooth scanning: $error';
      });
    }
  }

  Future<void> _connect(TvsPrinterDevice printer) async {
    if (!_isIos || _connectingId != null) return;

    setState(() {
      _connectingId = printer.id;
      _error = null;
      _message = 'Connecting to ${printer.name}…';
    });

    _connectionTimer?.cancel();
    _connectionTimer = Timer(const Duration(seconds: 25), () {
      if (!mounted || _connectingId != printer.id) return;
      setState(() {
        _connectingId = null;
        _error = 'No connection confirmation received. Check the printer and try again.';
      });
    });

    try {
      await TvsPrinterService.connect(printer.id);
    } on PlatformException catch (error) {
      _connectionTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _connectingId = null;
        _error = error.message ?? error.code;
      });
    } catch (error) {
      _connectionTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _connectingId = null;
        _error = 'Unable to connect: $error';
      });
    }
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _connectionTimer?.cancel();
    _eventsSubscription?.cancel();
    if (_isIos) {
      unawaited(TvsPrinterService.stopScan());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Printer Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF2EC),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.print_rounded,
                          color: Color(0xFF246B45),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Receipt printer',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'TVS RP 3230 ABW · Bluetooth',
                              style: TextStyle(
                                color: Color(0xFF68736B),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_connectedId != null)
                        const Icon(Icons.check_circle, color: Color(0xFF246B45)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!_isIos)
                    const Text(
                      'The TVS PrinterSDK is currently integrated for iOS only. Android printer support has not been changed.',
                      style: TextStyle(height: 1.45),
                    )
                  else ...[
                    Text(_message, style: const TextStyle(height: 1.4)),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _scanning ? null : _scan,
                        icon: _scanning
                            ? const SizedBox(
                                width: 17,
                                height: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.bluetooth_searching_rounded),
                        label: Text(_scanning ? 'Scanning…' : 'Scan for Printers'),
                      ),
                    ),
                    if (_scanning)
                      Align(
                        alignment: Alignment.center,
                        child: TextButton.icon(
                          onPressed: () async {
                            _scanTimer?.cancel();
                            await TvsPrinterService.stopScan();
                            if (!mounted) return;
                            setState(() {
                              _scanning = false;
                              _message = 'Scanning stopped.';
                            });
                          },
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text('Stop scanning'),
                        ),
                      ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFB42318),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_isIos) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Nearby printers',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '${_printers.length}',
                  style: const TextStyle(color: Color(0xFF68736B)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_printers.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 26, horizontal: 18),
                  child: Column(
                    children: [
                      Icon(
                        Icons.bluetooth_searching_rounded,
                        size: 32,
                        color: Color(0xFF89938B),
                      ),
                      SizedBox(height: 9),
                      Text(
                        'No printers listed yet',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Turn on the printer and tap Scan for Printers.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF68736B),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._printers.map((printer) {
                final connected = _connectedId == printer.id;
                final connecting = _connectingId == printer.id;
                return Card(
                  margin: const EdgeInsets.only(bottom: 9),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFEAF2EC),
                      child: Icon(Icons.print_outlined, color: Color(0xFF246B45)),
                    ),
                    title: Text(
                      printer.name,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text([
                      if (printer.mac != null && printer.mac!.isNotEmpty)
                        'MAC: ${printer.mac}',
                      if (printer.rssi != null) 'Signal: ${printer.rssi} dBm',
                      if (printer.uuid != null) 'ID: ${printer.uuid}',
                    ].join(' · ')),
                    trailing: connected
                        ? const Icon(Icons.check_circle, color: Color(0xFF246B45))
                        : connecting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : TextButton(
                                onPressed: _connectingId == null
                                    ? () => _connect(printer)
                                    : null,
                                child: const Text('Connect'),
                              ),
                  ),
                );
              }),
            const SizedBox(height: 8),
            const Text(
              'Note: discovery depends on the printer being powered on and advertising a Bluetooth Low Energy signal. The simulator cannot test this SDK; use a physical iPhone.',
              style: TextStyle(
                color: Color(0xFF68736B),
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

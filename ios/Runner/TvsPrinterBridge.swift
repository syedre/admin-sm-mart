import Foundation
import Flutter
import PrinterSDK

final class TvsPrinterBridge: NSObject, FlutterStreamHandler {

    static let shared = TvsPrinterBridge()

    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?

    private override init() {
        super.init()
    }

    func register(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(
            name: "com.smmart.admin/tvs_printer",
            binaryMessenger: messenger
        )

        eventChannel = FlutterEventChannel(
            name: "com.smmart.admin/tvs_printer_events",
            binaryMessenger: messenger
        )

        methodChannel?.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(FlutterError(
                    code: "BRIDGE_UNAVAILABLE",
                    message: "Printer bridge unavailable",
                    details: nil
                ))
                return
            }

            switch call.method {
            case "scanBluetooth":
                self.startScanning()
                result(true)

            case "stopScan":
                self.stopScanning()
                result(true)

            default:
                result(FlutterMethodNotImplemented)
            }
        }

        eventChannel?.setStreamHandler(self)
    }

    private func startScanning() {
        guard let dispatcher = PTDispatcher.share() else {
            DispatchQueue.main.async {
                self.eventSink?([
                    "event": "scanError",
                    "message": "Printer SDK dispatcher unavailable"
                ])
            }
            return
        }

        dispatcher.whenFindAllBluetooth { [weak self] printers in
            guard let self = self else { return }

            let printerList: [[String: Any]] = (printers ?? []).compactMap  { value in
                guard let printer = value as? PTPrinter else {
                    return nil
                }

                var item: [String: Any] = [:]

                if let name = printer.name {
                    item["name"] = name
                }

                if let uuid = printer.uuid {
                    item["uuid"] = uuid
                }

                if let rssi = printer.rssi {
                    item["rssi"] = rssi
                }

                if let mac = printer.mac {
                    item["mac"] = mac
                }

                if let peripheralId = printer.peripheral?.identifier.uuidString {
                    item["peripheralId"] = peripheralId
                }

                return item
            }

            DispatchQueue.main.async {
                self.eventSink?([
                    "event": "printersFound",
                    "printers": printerList
                ])
            }
        }

        dispatcher.scanBluetooth()
    }

    private func stopScanning() {
        guard let dispatcher = PTDispatcher.share() else {
            return
        }

        dispatcher.stopScanBluetooth()
    }

    func onListen(
        withArguments arguments: Any?,
        eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
}

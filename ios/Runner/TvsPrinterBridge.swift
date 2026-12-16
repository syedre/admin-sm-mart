import Foundation
import Flutter
import UIKit
import PrinterSDK

final class TvsPrinterBridge: NSObject, FlutterStreamHandler {

    static let shared = TvsPrinterBridge()

    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?
    private var discoveredPrinters: [String: PTPrinter] = [:]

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

            case "connectPrinter":
                guard
                    let arguments = call.arguments as? [String: Any],
                    let printerId = arguments["id"] as? String
                else {
                    result(FlutterError(
                        code: "INVALID_ARGUMENT",
                        message: "A discovered printer id is required",
                        details: nil
                    ))
                    return
                }
                self.connectPrinter(id: printerId, result: result)

            case "printReceipt":
                guard let imageBytes = call.arguments as? FlutterStandardTypedData else {
                    result(FlutterError(
                        code: "INVALID_ARGUMENT",
                        message: "Receipt image data is missing.",
                        details: nil
                    ))
                    return
                }
                self.printReceipt(imageBytes: imageBytes, result: result)

            default:
                result(FlutterMethodNotImplemented)
            }
        }

        eventChannel?.setStreamHandler(self)
    }

    private func emit(_ event: [String: Any]) {
        DispatchQueue.main.async {
            self.eventSink?(event)
        }
    }

    private func startScanning() {
        guard let dispatcher = PTDispatcher.share() else {
            emit([
                "event": "scanError",
                "message": "Printer SDK dispatcher unavailable"
            ])
            return
        }

        dispatcher.whenFindAllBluetooth { [weak self] printers in
            guard let self = self else { return }

            let printerList: [[String: Any]] = (printers ?? []).compactMap { value in
                guard let printer = value as? PTPrinter else {
                    return nil
                }

                let printerId = printer.peripheral?.identifier.uuidString
                    ?? printer.uuid
                    ?? printer.mac
                    ?? UUID().uuidString

                self.discoveredPrinters[printerId] = printer

                var item: [String: Any] = ["id": printerId]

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

                return item
            }

            self.emit([
                "event": "printersFound",
                "printers": printerList
            ])
        }

        dispatcher.scanBluetooth()
    }

    private func stopScanning() {
        PTDispatcher.share()?.stopScanBluetooth()
    }

    private func connectPrinter(id: String, result: @escaping FlutterResult) {
        guard
            let dispatcher = PTDispatcher.share(),
            let printer = discoveredPrinters[id]
        else {
            result(FlutterError(
                code: "PRINTER_NOT_FOUND",
                message: "Scan again and select a printer from the discovered list.",
                details: nil
            ))
            return
        }

        dispatcher.whenConnectSuccess { [weak self] in
            self?.emit([
                "event": "connectionState",
                "state": "connected",
                "printerId": id,
                "name": printer.name ?? "TVS printer"
            ])
        }

        dispatcher.whenConnectFailureWithErrorBlock { [weak self] error in
            self?.emit([
                "event": "connectionState",
                "state": "failed",
                "printerId": id,
                "message": "Printer connection failed (SDK error \(error.rawValue))."
            ])
        }

        dispatcher.connect(printer)
        result(true)
    }

    private func printReceipt(
        imageBytes: FlutterStandardTypedData,
        result: @escaping FlutterResult
    ) {
        guard let dispatcher = PTDispatcher.share(),
              dispatcher.printerConnected != nil else {
            result(FlutterError(
                code: "PRINTER_NOT_CONNECTED",
                message: "Connect the TVS printer before printing.",
                details: nil
            ))
            return
        }

        guard let image = UIImage(data: imageBytes.data) else {
            result(FlutterError(
                code: "INVALID_IMAGE",
                message: "Unable to decode receipt image.",
                details: nil
            ))
            return
        }

        // PDF raster output can contain transparent pixels. The TVS SDK's
        // binary raster encoder may interpret those pixels as black. Flatten
        // the complete receipt onto an opaque white RGB bitmap before handing
        // it to the SDK so text, dividers, and the QR code all print normally.
        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.opaque = true
        rendererFormat.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: image.size,
            format: rendererFormat
        )
        let flattenedImage = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }

        guard let cgImage = flattenedImage.cgImage else {
            result(FlutterError(
                code: "INVALID_IMAGE",
                message: "Unable to prepare receipt image for printing.",
                details: nil
            ))
            return
        }

        let command = PTCommandESC()
        command.initializePrinter()
        // Use the midpoint of the SDK's supported positive density range (0...6).
        // This selects a moderate positive density level without changing raster mode.
        command.setDensity(3)
        command.setJustification(0)
        command.appendRasterImage(
            cgImage,
            mode: .binary,
            compress: .none
        )
        // Feed two additional printer lines after the complete receipt image,
        // then cut so the thank-you footer clears the print head before cutting.
        command.printAndFeedLines(1)
        command.setPartialCut1()

        let data = command.getCommandData()

        let completionLock = NSLock()
        var didComplete = false
        let finish: (Any?) -> Void = { value in
            completionLock.lock()
            defer { completionLock.unlock() }
            guard !didComplete else { return }
            didComplete = true
            DispatchQueue.main.async {
                result(value)
            }
        }

        dispatcher.whenSendSuccess { _ in
            finish(true)
        }

        dispatcher.whenSendFailure {
            finish(FlutterError(
                code: "PRINT_FAILED",
                message: "TVS printer failed to print the receipt.",
                details: nil
            ))
        }

        // The SDK's Objective-C sendData: selector is imported into Swift as send(_:).
        dispatcher.send(data)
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

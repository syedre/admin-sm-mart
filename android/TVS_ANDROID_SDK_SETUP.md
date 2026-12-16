# TVS RP-3230 ABW Android SDK

This branch integrates TVS ESC SDK V1.23.01.

## Vendor library files

Copy these files from the supplied `Android_ESC_V1.23.01` SDK folder:

- `ESC_SDK_V1.23.01.jar` → `android/app/libs/ESC_SDK_V1.23.01.jar`
- `app/libs/arm64-v8a/libLZO.so` → `android/app/src/main/jniLibs/arm64-v8a/libLZO.so`
- `app/libs/arm64-v8a/libprt_serial_port.so` → `android/app/src/main/jniLibs/arm64-v8a/libprt_serial_port.so`
- `app/libs/armeabi-v7a/libLZO.so` → `android/app/src/main/jniLibs/armeabi-v7a/libLZO.so`
- `app/libs/armeabi-v7a/libprt_serial_port.so` → `android/app/src/main/jniLibs/armeabi-v7a/libprt_serial_port.so`

The print path uses the vendor Java `PrintBitmap` API; it does not call the optional LZO compression method.

## Printing flow

Flutter builds the existing receipt PDF unchanged and sends its bytes over
`com.smmart.admin/tvs_printer`. Android uses the platform `PdfRenderer` to
render the PDF at 576 dots wide in bounded strips, sends each strip to
`Print.PrintBitmap`, and performs a partial cut after all pages.

Pair the RP-3230 ABW once in Android Bluetooth settings. The app can then list
paired devices and connect using the device address. Android 12+ requests the
Nearby devices / Bluetooth Connect permission at runtime.

## MethodChannel methods

- `getPairedDevices`
- `connectPrinter` with `address`
- `disconnectPrinter`
- `printPdf` with `bytes` (original PDF bytes)

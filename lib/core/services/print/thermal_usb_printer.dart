import 'dart:async';
import 'dart:io';
import 'package:flutter_thermal_printer/flutter_thermal_printer.dart';
import 'package:flutter_thermal_printer/utils/printer.dart';
import 'package:flutter/services.dart';

class ThermalUsbPrinter {
  ThermalUsbPrinter._();
  static final ThermalUsbPrinter instance = ThermalUsbPrinter._();

  final FlutterThermalPrinter _plugin = FlutterThermalPrinter.instance;
  static const MethodChannel _usbPermissionChannel =
      MethodChannel('com.bobburgers.ventas/usb_permission');
  StreamSubscription? _scanSub;

  final List<Printer> _devices = [];

  List<Printer> get devices => List.unmodifiable(_devices);

  Future<List<Printer>> scanUsbPrinters(
      {Duration wait = const Duration(seconds: 3)}) async {
    _devices.clear();
    final completer = Completer<void>();

    await _scanSub?.cancel();
    _scanSub = _plugin.devicesStream.listen((List<Printer> printers) {
      _devices
        ..clear()
        ..addAll(printers.where((p) =>
            p.connectionType == ConnectionType.USB ||
            p.connectionType == null));
      if (!completer.isCompleted) completer.complete();
    });

    try {
      await _plugin.getPrinters(
        connectionTypes: [ConnectionType.USB],
        refreshDuration: const Duration(milliseconds: 500),
      );
      await completer.future.timeout(wait, onTimeout: () {});
    } catch (_) {}

    await _scanSub?.cancel();
    _scanSub = null;
    return devices;
  }

  static String idOf(Printer p) {
    final uid = p.uniqueId;
    if (uid.isNotEmpty) return uid;
    return '${p.vendorId ?? ''}:${p.productId ?? ''}:${p.name ?? ''}';
  }

  Future<bool> connect(Printer printer) async {
    try {
      if (Platform.isAndroid) {
        return await _usbPermissionChannel.invokeMethod<bool>(
              'requestUsbPermission',
              {
                'vendorId': printer.vendorId,
                'productId': printer.productId,
              },
            ) ??
            false;
      }

      // Intentamos cerrar cualquier estado previo colgado
      await _plugin.disconnect(printer);
      await Future.delayed(const Duration(milliseconds: 300));

      // Conexión directa que solicita la sesión del dispositivo seleccionado
      final ok = await _plugin.connect(printer);
      return ok;
    } catch (e) {
      return false;
    }
  }

  Future<bool> printBytes(Printer printer, List<int> bytes) async {
    try {
      final List<int> payload = [
        0x1B, 0x40, // Inicialización ESC/POS obligatorio para POS-58
        ...bytes,
        0x0A, 0x0A, 0x0A, // Saltos de línea finales para expulsar el papel
        0x1D, 0x56, 0x00 // Comando de corte
      ];

      await _plugin.printData(printer, payload, longData: true);
      await Future.delayed(const Duration(milliseconds: 500));
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> disconnect(Printer printer) async {
    try {
      await _plugin.disconnect(printer);
    } catch (_) {}
  }

  Future<bool> printOnce(Printer printer, List<int> bytes) async {
    // Realizamos doble intento de conexión para asegurar el enlace del puerto USB
    bool connected = await connect(printer);
    if (!connected) {
      await Future.delayed(const Duration(milliseconds: 800));
      connected = await connect(printer);
    }

    if (!connected) return false;

    try {
      return await printBytes(printer, bytes);
    } finally {
      await disconnect(printer);
    }
  }
}

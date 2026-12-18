import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter_thermal_printer/utils/printer.dart';
import '../settings_service.dart';
import 'thermal_usb_printer.dart' as thermal;
import 'esc_pos_templates.dart';

class PrintService {
  PrintService._();
  static final PrintService instance = PrintService._();

  final thermal.ThermalUsbPrinter usb = thermal.ThermalUsbPrinter.instance;
  Printer? _androidPrinter;

  Future<List<Printer>> listUsbPrinters() => usb.scanUsbPrinters();
  Future<List<Printer>> listSystemPrinters() => usb.scanUsbPrinters();

  Future<void> selectSystemPrinter(String id) async {
    await SettingsService.instance.setSystemPrinterName(id);
  }

  Future<bool> selectUsbPrinter(Printer printer) async {
    await SettingsService.instance
        .setUsbPrinterId(thermal.ThermalUsbPrinter.idOf(printer));
    final connected = await usb.connect(printer);
    if (connected) _androidPrinter = printer;
    return connected;
  }

  Future<String> _getPcUrl() async {
    try {
      final ip = await SettingsService.instance.getPrinterIp();
      if (ip != null && ip.trim().isNotEmpty) {
        return 'http://${ip.trim()}:5000/print';
      }
    } catch (_) {}
    return 'http://192.168.101.6:5000/print';
  }

  Future<void> printTest() async {
    if (Platform.isAndroid) {
      final bytes = await EscPosTemplates.testTicket();
      await _sendBytesToUsb(bytes);
      return;
    }
    if (Platform.isWindows) {
      final bytes = await EscPosTemplates.testTicket();
      await _sendBytesToUsb(bytes);
      return;
    }
    final text = "\x1B\x40\x1B\x61\x01\x1D\x21\x11\x1B\x45\x01"
        "BOB BURGUER\n"
        "\x1D\x21\x00\x1B\x45\x00"
        "Prueba de conexion OK!\n\n\n\x0A\x0A\x0A";
    await _sendToPc(text);
  }

  Future<void> printFullSale({
    required int ticketNumber,
    required String serviceType,
    required List<Map<String, dynamic>> items,
    required double total,
    required String customerName,
  }) async {
    double totalBs = total;
    double totalUsd = 0.0;

    final data = TicketData(
      ticketNumber: ticketNumber,
      serviceType: serviceType,
      items: items,
      totalBs: totalBs,
      totalUsd: totalUsd,
      customerName: customerName,
    );

    if (Platform.isAndroid || Platform.isWindows) {
      // 1. TICKET PRINCIPAL DE CAJA / CLIENTE
      try {
        final saleBytes = await EscPosTemplates.saleTicket(data);
        await _sendBytesToUsb(saleBytes);
      } catch (e) {
        rethrow;
      }

      // 2. ÁREA COCINA
      final cocinaItems =
          items.where((i) => (i['area'] ?? 'COCINA') == 'COCINA').toList();
      if (cocinaItems.isNotEmpty) {
        await Future.delayed(const Duration(milliseconds: 1500));
        try {
          final cocinaBytes = await EscPosTemplates.areaTicket(
            areaTitle: 'COCINA',
            ticketNumber: ticketNumber,
            items: cocinaItems,
            customerName: customerName,
          );
          await _sendBytesToUsb(cocinaBytes);
        } catch (e) {
          rethrow;
        }
      }

      // 3. ÁREA SALCHIPAPAS
      final salchipapaItems =
          items.where((i) => (i['area'] ?? 'COCINA') == 'SALCHIPAPAS').toList();
      if (salchipapaItems.isNotEmpty) {
        await Future.delayed(const Duration(milliseconds: 1500));
        try {
          final salchiBytes = await EscPosTemplates.areaTicket(
            areaTitle: 'SALCHIPAPAS',
            ticketNumber: ticketNumber,
            items: salchipapaItems,
            customerName: customerName,
          );
          await _sendBytesToUsb(salchiBytes);
        } catch (e) {
          rethrow;
        }
      }

      // 4. TICKET DE TURNO GIGANTE
      await Future.delayed(const Duration(milliseconds: 1500));
      try {
        final numberBytes = await EscPosTemplates.numberTicket(
          ticketNumber,
          items: items,
        );
        await _sendBytesToUsb(numberBytes);
      } catch (e) {
        rethrow;
      }
      return;
    }
  }

  Future<void> printNumberTicket(int ticketNumber,
      {required List<Map<String, dynamic>> items}) async {
    if (Platform.isAndroid) {
      final bytes =
          await EscPosTemplates.numberTicket(ticketNumber, items: items);
      await _sendBytesToUsb(bytes);
      return;
    }
  }

  Future<void> printSaleTicket(TicketData ticketData) async {
    await printFullSale(
      ticketNumber: ticketData.ticketNumber,
      serviceType: ticketData.serviceType,
      items: ticketData.items,
      total: ticketData.totalBs,
      customerName: ticketData.customerName,
    );
  }

  Future<void> _sendBytesToUsb(List<int> bytes) async {
    if (Platform.isAndroid) {
      final selectedId = await SettingsService.instance.getUsbPrinterId();
      if (selectedId == null || selectedId.isEmpty) {
        throw Exception('Busca y selecciona la impresora USB en Ajustes.');
      }

      var printer = _androidPrinter;
      if (printer == null ||
          thermal.ThermalUsbPrinter.idOf(printer) != selectedId) {
        final printers = await usb.scanUsbPrinters();
        for (final candidate in printers) {
          if (thermal.ThermalUsbPrinter.idOf(candidate) == selectedId) {
            printer = candidate;
            break;
          }
        }
      }
      if (printer == null) {
        throw Exception(
          'No se detecta la impresora USB. Revisa el cable OTG y vuelve a buscar.',
        );
      }

      final success = await usb.printOnce(printer, bytes);
      if (!success) {
        throw Exception(
          'Android no pudo abrir la impresora. Revisa el permiso USB y el cable OTG.',
        );
      }
      return;
    }
    if (Platform.isWindows) {
      final selectedId = await SettingsService.instance.getSystemPrinterName();
      if (selectedId == null || selectedId.isEmpty) {
        throw Exception('Selecciona una impresora en Ajustes.');
      }

      var printers = usb.devices;
      if (printers.isEmpty) {
        printers = await usb.scanUsbPrinters();
      }
      Printer? printer;
      for (final candidate in printers) {
        if (thermal.ThermalUsbPrinter.idOf(candidate) == selectedId) {
          printer = candidate;
          break;
        }
      }
      if (printer == null) {
        throw Exception(
          'No se encontró la impresora seleccionada. Vuelve a buscarla en Ajustes.',
        );
      }

      final success = await usb.printOnce(printer, bytes);
      if (!success) {
        throw Exception('Windows no pudo enviar el ticket a la impresora.');
      }
    }
  }

  Future<void> _sendToPc(String text) async {
    try {
      final url = await _getPcUrl();
      final response = await http
          .post(
            Uri.parse(url),
            headers: {"Content-Type": "application/json"},
            body: jsonEncode({"text": text}),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        throw Exception('Error del servidor PC: ${response.body}');
      }
    } catch (e) {
      throw Exception('No se pudo conectar con la PC de impresión: $e');
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_thermal_printer/utils/printer.dart';
import '../settings_service.dart';

/// Clase de compatibilidad para evitar errores en la pantalla de ajustes
class ThermalUsbPrinter {
  ThermalUsbPrinter._();
  static final ThermalUsbPrinter instance = ThermalUsbPrinter._();

  String? lastError;

  Future<List<Printer>> scanUsbPrinters({Duration wait = const Duration(seconds: 3)}) async {
    return [];
  }
}

/// Estructura de datos requerida para compatibilidad con pantallas existentes
class TicketData {
  final int ticketNumber;
  final String serviceType;
  final List<Map<String, dynamic>> items;
  final double totalBs;
  final double totalUsd;
  final String customerName;

  TicketData({
    required this.ticketNumber,
    required this.serviceType,
    required this.items,
    required this.totalBs,
    required this.totalUsd,
    required this.customerName,
  });
}

/// =====================================================================
/// CLASE PUENTE / WRAPPER PARA IMPRESIÓN POR RED LOCAL (IP DINÁMICA)
/// =====================================================================
class PrintService {
  PrintService._();
  static final PrintService instance = PrintService._();

  final ThermalUsbPrinter usb = ThermalUsbPrinter.instance;

  Future<List<Printer>> listUsbPrinters() async => [];
  Future<List<Printer>> listSystemPrinters() async => [];

  Future<void> selectSystemPrinter(String id) async {}
  Future<void> selectUsbPrinter(Printer printer) async {}

  /// Obtiene la URL del servidor PC leyendo la IP desde SettingsService
  Future<String> _getPcUrl() async {
    try {
      final ip = await SettingsService.instance.getPrinterIp();
      if (ip != null && ip.trim().isNotEmpty) {
        return 'http://${ip.trim()}:5000/print';
      }
    } catch (_) {}

    // IP por defecto de respaldo si no hay ninguna configurada aún
    return 'http://192.168.101.6:5000/print';
  }

  Future<void> printTest() async {
    final text = "\x1B\x40\x1B\x61\x01\x1D\x21\x11\x1B\x45\x01"
        "BOB BURGUER\n"
        "\x1D\x21\x00\x1B\x45\x00"
        "Prueba de Red Local OK!\n\n\n\x0A\x0A\x0A";
    await _sendToPc(text);
  }

  /// FLUJO ÚNICO AUTOMÁTICO Y PROTEGIDO:
  Future<void> printFullSale({
    required int ticketNumber,
    required String serviceType,
    required List<Map<String, dynamic>> items,
    required double total,
    required String customerName,
  }) async {
    // 1. TICKET PRINCIPAL DE CAJA / CLIENTE
    try {
      StringBuffer sb = StringBuffer();
      sb.write('\x1B\x40\x1B\x61\x01');

      sb.write('\x1D\x21\x11\x1B\x45\x01');
      sb.write('BOB BURGUER\n');
      sb.write('\x1D\x21\x00\x1B\x45\x00');

      if (customerName.isNotEmpty) {
        sb.write('\x1D\x21\x01\x1B\x45\x01');
        sb.write('CLIENTE: $customerName\n');
        sb.write('\x1D\x21\x00\x1B\x45\x00');
      }

      sb.write('\x1D\x21\x01\x1B\x45\x01');
      sb.write('PEDIDO #$ticketNumber\n');
      sb.write('\x1D\x21\x00\x1B\x45\x00');

      sb.write('Servicio: ${_formatServiceType(serviceType, items)}\n');
      sb.write('--------------------------------\n');

      sb.write('\x1B\x61\x00');
      for (var item in items) {
        final qty = item['quantity'];
        final name = item['name'];
        final itemTotal = (item['price'] as num) * (item['quantity'] as num);

        sb.write('\x1D\x21\x01\x1B\x45\x01');
        sb.write('${qty}x $name - ${itemTotal.toStringAsFixed(2)} Bs.\n');
        sb.write('\x1D\x21\x00\x1B\x45\x00');

        final notes = (item['notes'] as String? ?? '').trim();
        if (notes.isNotEmpty) {
          sb.write('   ($notes)\n');
        }
      }

      sb.write('--------------------------------\n');
      sb.write('\x1B\x61\x01');

      sb.write('\x1D\x21\x11\x1B\x45\x01');
      sb.write('TOTAL: ${total.toStringAsFixed(2)} Bs.\n');
      sb.write('\x1D\x21\x00\x1B\x45\x00');

      sb.write('\n¡Gracias por su compra!\n\n\n\x0A\x0A\x0A');

      await _sendToPc(sb.toString());
    } catch (e) {
      print('Error al imprimir ticket principal: $e');
    }

    // 2. ÁREA COCINA
    final cocinaItems = items.where((i) => (i['area'] ?? 'COCINA') == 'COCINA').toList();
    if (cocinaItems.isNotEmpty) {
      await Future.delayed(const Duration(seconds: 2));
      try {
        await _printAreaTicketInternal('COCINA', ticketNumber, cocinaItems, customerName: customerName);
      } catch (e) {
        print('Error al imprimir área cocina: $e');
      }
    }

    // 3. ÁREA SALCHIPAPAS
    final salchipapaItems = items.where((i) => (i['area'] ?? 'COCINA') == 'SALCHIPAPAS').toList();
    if (salchipapaItems.isNotEmpty) {
      await Future.delayed(const Duration(seconds: 2));
      try {
        await _printAreaTicketInternal('SALCHIPAPAS', ticketNumber, salchipapaItems, customerName: customerName);
      } catch (e) {
        print('Error al imprimir área salchipapas: $e');
      }
    }

    // 4. TICKET DE TURNO GIGANTE
    await Future.delayed(const Duration(seconds: 2));
    try {
      await _printNumberTicketInternal(ticketNumber, items: items);
    } catch (e) {
      print('Error al imprimir ticket de turno: $e');
    }
  }

  Future<void> _printAreaTicketInternal(
      String areaTitle,
      int ticketNumber,
      List<Map<String, dynamic>> items, {
        String customerName = '',
      }) async {
    StringBuffer sb = StringBuffer();
    sb.write('\x1B\x40\x1B\x61\x01');

    sb.write('\x1D\x21\x11\x1B\x45\x01');
    sb.write('$areaTitle\n');
    sb.write('\x1D\x21\x00\x1B\x45\x00');

    if (customerName.isNotEmpty) {
      sb.write('\x1D\x21\x01\x1B\x45\x01');
      sb.write('NOTA/SALCHI: $customerName\n');
      sb.write('\x1D\x21\x00\x1B\x45\x00');
    }

    sb.write('\x1D\x21\x01\x1B\x45\x01');
    sb.write('PEDIDO #$ticketNumber\n');
    sb.write('\x1D\x21\x00\x1B\x45\x00');
    sb.write('--------------------------------\n');

    sb.write('\x1B\x61\x00');
    for (var item in items) {
      final qty = item['quantity'];
      final name = item['name'];
      final tag = (item['serviceType'] == 'PARA_LLEVAR') ? '[LLEVAR]' : '[AQUI]';

      sb.write('\x1D\x21\x01\x1B\x45\x01');
      sb.write('${qty}x $name  $tag\n');
      sb.write('\x1D\x21\x00\x1B\x45\x00');

      final notes = (item['notes'] as String? ?? '').trim();
      if (notes.isNotEmpty) {
        sb.write('   NOTA: $notes\n');
      }
      sb.write('\n');
    }

    sb.write('--------------------------------\n');
    final totalUnits = items.fold<int>(0, (sum, i) => sum + (i['quantity'] as num).toInt());
    sb.write('\x1B\x45\x01Unidades totales: $totalUnits\x1B\x45\x00\n\n\n\x0A\x0A\x0A');

    await _sendToPc(sb.toString());
  }

  Future<void> _printNumberTicketInternal(int ticketNumber, {required List<Map<String, dynamic>> items}) async {
    final hasDrink = items.any((i) => (i['area'] ?? 'COCINA') == 'BEBIDAS');

    StringBuffer sb = StringBuffer();
    sb.write('\x1B\x40\x1B\x61\x01');

    sb.write('\x1D\x21\x01\x1B\x45\x01');
    sb.write('TURNO DE LLAMADO\n\n');
    sb.write('\x1D\x21\x00\x1B\x45\x00');

    sb.write('\x1D\x21\x22\x1B\x45\x01');
    sb.write('#$ticketNumber\n');
    sb.write('\x1D\x21\x00\x1B\x45\x00');

    sb.write('\n');
    sb.write('\x1D\x21\x01\x1B\x45\x01');
    sb.write(hasDrink ? '*** CON BEBIDA ***\n' : '*** SIN BEBIDA ***\n');
    sb.write('\x1D\x21\x00\x1B\x45\x00');

    sb.write('\n¡Gracias por su compra!\n\n\n\x0A\x0A\x0A');

    await _sendToPc(sb.toString());
  }

  Future<void> printNumberTicket(int ticketNumber, {required List<Map<String, dynamic>> items}) async {
    await _printNumberTicketInternal(ticketNumber, items: items);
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

  String _formatServiceType(String serviceType, List<Map<String, dynamic>> items) {
    final comer = items.any((i) => i['serviceType'] == 'COMER_AQUI');
    final llevar = items.any((i) => i['serviceType'] == 'PARA_LLEVAR');
    if (comer && llevar) return 'Mixto';
    if (llevar) return 'Para llevar';
    return 'Comer aquí';
  }

  Future<void> _sendToPc(String text) async {
    try {
      final url = await _getPcUrl();
      final response = await http.post(
        Uri.parse(url),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"text": text}),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        throw Exception('Error del servidor PC: ${response.body}');
      }
    } catch (e) {
      throw Exception('No se pudo conectar con la PC de impresión: $e');
    }
  }
}
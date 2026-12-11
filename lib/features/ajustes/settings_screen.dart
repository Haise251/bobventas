import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_thermal_printer/flutter_thermal_printer.dart';
import 'package:flutter_thermal_printer/utils/printer.dart';

import 'package:bob_ventas/core/services/print/print_service.dart';
import 'package:bob_ventas/core/services/settings_service.dart';
import 'package:bob_ventas/core/theme/app_theme.dart';

/// Pantalla de ajustes:
///  - Configuración de IP del Servidor PC para impresión en red local.
///  - Windows: seleccionar impresora del sistema (driver PDF 58mm) + prueba.
///  - Android: escanear y seleccionar impresora térmica USB (OTG) + prueba.
///  - Nombre del negocio usado en el ticket.
///  - Información de la plataforma.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool get _isWindows => Platform.isWindows;
  bool get _isAndroid => Platform.isAndroid;

  List<Printer> _printers = [];
  String? _selectedId;
  bool _loadingPrinters = false;

  final TextEditingController _businessNameController =
  TextEditingController();
  final TextEditingController _printerIpController =
  TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadPrinters();
  }

  @override
  void dispose() {
    _businessNameController.dispose();
    _printerIpController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = SettingsService.instance;
    final businessName = await settings.getBusinessName();

    // Leemos la IP con SettingsService
    final printerIp = await settings.getPrinterIp();

    _selectedId = _isWindows
        ? await settings.getSystemPrinterName()
        : await settings.getUsbPrinterId();

    if (mounted) {
      setState(() {
        _businessNameController.text = businessName;
        _printerIpController.text = printerIp ?? '192.168.101.6';
      });
    }
  }

  Future<void> _loadPrinters() async {
    setState(() => _loadingPrinters = true);
    try {
      final printers = _isWindows
          ? await PrintService.instance.listSystemPrinters()
          : await ThermalUsbPrinter.instance.scanUsbPrinters();
      if (mounted) setState(() => _printers = printers);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Error buscando impresoras: $e'),
          backgroundColor: Colors.redAccent,
        ));
      }
    } finally {
      if (mounted) setState(() => _loadingPrinters = false);
    }
  }

  Future<void> _selectPrinter(Printer printer) async {
    final printerId = printer.uniqueId.isNotEmpty
        ? printer.uniqueId
        : '${printer.vendorId ?? ''}:${printer.productId ?? ''}:${printer.name ?? ''}';

    if (_isWindows) {
      await PrintService.instance.selectSystemPrinter(printerId);
    } else {
      await PrintService.instance.selectUsbPrinter(printer);
    }
    setState(() => _selectedId = printerId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Impresora seleccionada: ${printer.name ?? 'Desconocida'}'),
      ));
    }
  }

  Future<void> _testPrint() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await PrintService.instance.printTest();
      messenger.showSnackBar(const SnackBar(
        content: Text('Prueba enviada a la impresora.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('No se pudo imprimir la prueba: $e'),
        backgroundColor: Colors.redAccent,
        duration: const Duration(seconds: 5),
      ));
    }
  }

  Future<void> _saveBusinessName() async {
    final name = _businessNameController.text.trim();
    if (name.isEmpty) return;
    await SettingsService.instance.setBusinessName(name);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nombre del negocio actualizado.')),
      );
    }
  }

  Future<void> _savePrinterIp() async {
    final ip = _printerIpController.text.trim();
    if (ip.isEmpty) return;

    // Guardamos la IP con SettingsService
    await SettingsService.instance.setPrinterIp(ip);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('IP del Servidor PC guardada con éxito.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
        backgroundColor: Colors.black,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // SECCIÓN: IP DEL SERVIDOR PC
          _sectionTitle(Icons.router, 'Servidor de Impresión (PC)'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Dirección IP de la PC donde corre el servidor de Python:',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _printerIpController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Ej: 192.168.101.6',
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: _savePrinterIp,
                  icon: const Icon(Icons.save),
                  label: const Text('Guardar IP de Red'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accent,
                    foregroundColor: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionTitle(Icons.print, 'Impresora (Local / Android)'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isWindows
                      ? 'Impresoras del sistema (PDF 58mm vía driver):'
                      : 'Impresoras térmicas USB (conecta la impresora con tu cable OTG):',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                if (_loadingPrinters)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(color: AppTheme.accent),
                    ),
                  )
                else if (_printers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _isWindows
                          ? 'No se encontraron impresoras instaladas.\n'
                          'Instala el driver de tu impresora 58mm y vuelve a intentar.'
                          : 'No se encontró ninguna impresora USB.\n'
                          'Conecta la impresora con el cable OTG y toca "Buscar de nuevo".\n'
                          'Si Android pide permiso para usar el dispositivo USB, acéptalo.',
                      style: const TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  )
                else
                  ..._printers.map((p) {
                    final pId = p.uniqueId.isNotEmpty
                        ? p.uniqueId
                        : '${p.vendorId ?? ''}:${p.productId ?? ''}:${p.name ?? ''}';
                    final selected = _selectedId == pId;
                    return ListTile(
                      leading: Icon(
                        selected ? Icons.check_circle : Icons.print,
                        color: selected ? AppTheme.accent : Colors.white54,
                      ),
                      title: Text(p.name ?? 'Dispositivo USB', style: const TextStyle(color: Colors.white)),
                      tileColor: selected
                          ? AppTheme.accent.withValues(alpha: 0.1)
                          : null,
                      onTap: () => _selectPrinter(p),
                    );
                  }),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _loadPrinters,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Buscar de nuevo'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _testPrint,
                      icon: const Icon(Icons.receipt),
                      label: const Text('Probar impresora'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.accent,
                        foregroundColor: Colors.black,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionTitle(Icons.store, 'Negocio'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nombre que aparece arriba del ticket:',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _businessNameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'BOB BURGUER',
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: _saveBusinessName,
                  icon: const Icon(Icons.save),
                  label: const Text('Guardar nombre'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accent,
                    foregroundColor: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionTitle(Icons.info, 'Información'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _infoLine('Plataforma',
                    _isWindows ? 'Windows (PDF por driver)' : 'Android (USB OTG ESC/POS)'),
                _infoLine('Base de datos', 'pos_karen.db (v10)'),
                _infoLine('Formato papel', 'Térmico 58 mm'),
                _infoLine('Monedas', 'Bs. productos / \$ combos'),
                if (_isAndroid)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Consejo: si la impresora no aparece, prueba otro cable OTG o revisa que la impresora esté encendida. Algunos Android muestran un aviso de permiso USB la primera vez.',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(IconData icon, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.accent, size: 22),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: AppTheme.accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.2)),
      ),
      child: child,
    );
  }

  Widget _infoLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_thermal_printer/utils/printer.dart';

import 'package:bob_ventas/core/services/print/print_service.dart';
import 'package:bob_ventas/core/services/settings_service.dart';
import 'package:bob_ventas/core/theme/app_theme.dart';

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

  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _printerIpController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
    if (_isWindows || _isAndroid) {
      _loadPrinters();
    }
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
      final printers = _isAndroid
          ? await PrintService.instance.listUsbPrinters()
          : await PrintService.instance.listSystemPrinters();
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
    if (_isAndroid) {
      final connected = await PrintService.instance.selectUsbPrinter(printer);
      if (!mounted) return;
      setState(() => _selectedId = printerId);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(connected
            ? 'Impresora USB conectada y seleccionada.'
            : 'No se pudo abrir la impresora. Confirma el permiso USB y el OTG.'),
        backgroundColor: connected ? null : Colors.redAccent,
      ));
      return;
    }

    await PrintService.instance.selectSystemPrinter(printerId);
    setState(() => _selectedId = printerId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text('Impresora seleccionada: ${printer.name ?? 'Desconocida'}'),
      ));
    }
  }

  Future<void> _testPrint() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await PrintService.instance.printTest();
      messenger.showSnackBar(const SnackBar(
        content: Text('Prueba enviada correctamente.'),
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
          if (!_isAndroid) ...[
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
          ],
          const SizedBox(height: 16),
          _sectionTitle(
              Icons.print,
              _isWindows
                  ? 'Impresora (Windows)'
                  : 'Impresora Térmica (Android USB OTG)'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isWindows
                      ? 'Impresoras del sistema (PDF 58mm vía driver):'
                      : 'Conecta la impresora térmica al teléfono mediante USB OTG:',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 12),
                if (_isAndroid || _isWindows) ...[
                  if (_loadingPrinters)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child:
                            CircularProgressIndicator(color: AppTheme.accent),
                      ),
                    )
                  else if (_printers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        _isAndroid
                            ? 'No se detectó ninguna impresora USB. Conecta la impresora con un cable OTG y vuelve a buscar.'
                            : 'No se encontraron impresoras instaladas. Instala el driver de tu impresora 58mm y vuelve a intentar.',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 13),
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
                          p.isConnected == true
                              ? Icons.check_circle
                              : selected
                                  ? Icons.radio_button_checked
                                  : Icons.print,
                          color: p.isConnected == true || selected
                              ? AppTheme.accent
                              : Colors.white54,
                        ),
                        title: Text(p.name ?? 'Dispositivo USB',
                            style: const TextStyle(color: Colors.white)),
                        subtitle: Text(
                          p.isConnected == true
                              ? 'Conectada por USB'
                              : selected
                                  ? 'Seleccionada para imprimir'
                                  : 'Impresora USB detectada',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12),
                        ),
                        tileColor: selected
                            ? AppTheme.accent.withValues(alpha: 0.1)
                            : null,
                        onTap: () => _selectPrinter(p),
                      );
                    }),
                  const SizedBox(height: 8),
                ],
                if (_isAndroid || _isWindows) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _loadPrinters,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Buscar impresoras USB'),
                  ),
                ],
                const SizedBox(height: 12),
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
                _infoLine(
                    'Plataforma',
                    _isWindows
                        ? 'Windows (PDF por driver)'
                        : 'Android (USB OTG ESC/POS)'),
                _infoLine('Base de datos', 'pos_karen.db (v10)'),
                _infoLine('Formato papel', 'Térmico 58 mm'),
                _infoLine('Monedas', 'Bs. productos / \$ combos'),
                if (_isAndroid)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Conecta la impresora al teléfono con un adaptador USB OTG y selecciónala antes de imprimir.',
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

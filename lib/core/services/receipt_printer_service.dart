import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One line of a printed receipt.
class ReceiptLine {
  final String name;
  final double quantity;
  final double price;
  final double total;
  const ReceiptLine({required this.name, required this.quantity, required this.price, required this.total});
}

/// What goes on a printed receipt.
class ReceiptData {
  final String shopName;
  final String shopAddress;
  final String shopPhone;
  final String shopTin;
  final String title;
  final String receiptNumber;
  final String date;
  final String customer;
  final String cashier;
  final String paymentMode;
  final List<ReceiptLine> lines;
  final double subtotal;
  final double discount;
  final double total;
  final double paid;
  final String message;
  final String currency;

  const ReceiptData({
    required this.shopName,
    this.shopAddress = '',
    this.shopPhone = '',
    this.shopTin = '',
    this.title = 'Sales Receipt',
    this.receiptNumber = '',
    required this.date,
    this.customer = '',
    this.cashier = '',
    this.paymentMode = '',
    required this.lines,
    required this.subtotal,
    this.discount = 0,
    required this.total,
    required this.paid,
    this.message = '',
    this.currency = 'TZS',
  });
}

/// Bluetooth thermal receipt printer (ESC/POS, 58 mm or 80 mm).
///
/// The printer is paired once in the phone's Bluetooth settings, then chosen in
/// Shop Settings → Custom Features. The choice and paper width are kept on the
/// phone. Printing reconnects by itself when needed.
class ReceiptPrinterService {
  ReceiptPrinterService._();

  static const _kMac = 'receipt_printer_mac';
  static const _kName = 'receipt_printer_name';
  static const _kPaper = 'receipt_printer_paper';

  /// Why the last call failed (empty when it worked).
  static String lastError = '';

  static Future<({String mac, String name, int paper})> savedPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      mac: prefs.getString(_kMac) ?? '',
      name: prefs.getString(_kName) ?? '',
      paper: prefs.getInt(_kPaper) ?? 58,
    );
  }

  static Future<void> savePrinter({required String mac, required String name}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMac, mac);
    await prefs.setString(_kName, name);
  }

  static Future<void> savePaper(int mm) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kPaper, mm == 80 ? 80 : 58);
  }

  static Future<void> forgetPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kMac);
    await prefs.remove(_kName);
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
  }

  /// Printers paired with this phone (asks for the Bluetooth permission).
  static Future<List<BluetoothInfo>> pairedPrinters() async {
    lastError = '';
    try {
      if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
        lastError = 'Allow Bluetooth permission for DukaApp.';
        return [];
      }
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        lastError = 'Turn on Bluetooth.';
        return [];
      }
      return await PrintBluetoothThermal.pairedBluetooths;
    } catch (e) {
      lastError = 'Bluetooth error: $e';
      return [];
    }
  }

  static Future<bool> _ensureConnected() async {
    final saved = await savedPrinter();
    if (saved.mac.isEmpty) {
      lastError = 'Choose a printer in Shop Settings → Custom Features.';
      return false;
    }
    if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
      lastError = 'Allow Bluetooth permission for DukaApp.';
      return false;
    }
    if (!await PrintBluetoothThermal.bluetoothEnabled) {
      lastError = 'Turn on Bluetooth.';
      return false;
    }
    if (await PrintBluetoothThermal.connectionStatus) return true;
    final ok = await PrintBluetoothThermal.connect(macPrinterAddress: saved.mac);
    if (!ok) lastError = 'Could not connect to ${saved.name.isEmpty ? 'the printer' : saved.name}. Is it on?';
    return ok;
  }

  static Future<bool> _send(List<int> bytes) async {
    lastError = '';
    try {
      if (!await _ensureConnected()) return false;
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      if (!ok) lastError = 'The printer did not take the receipt. Try again.';
      return ok;
    } catch (e) {
      lastError = 'Printing failed: $e';
      debugPrint('[Printer] $e');
      return false;
    }
  }

  static Future<Generator> _generator() async {
    final saved = await savedPrinter();
    final profile = await CapabilityProfile.load();
    return Generator(saved.paper == 80 ? PaperSize.mm80 : PaperSize.mm58, profile);
  }

  /// Thermal printers print plain ASCII reliably: drop other characters.
  static String _a(String s) => s.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();

  static String _money(double v, String currency) {
    final whole = v.round() == v;
    final text = whole ? v.round().toString() : v.toStringAsFixed(2);
    final parts = text.split('.');
    final grouped = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return '${_a(currency)} ${parts.length > 1 ? '$grouped.${parts[1]}' : grouped}';
  }

  static String _qty(double q) => q.round() == q ? q.round().toString() : q.toStringAsFixed(2);

  static Future<bool> printReceipt(ReceiptData r) async {
    final g = await _generator();
    final b = <int>[];
    b.addAll(g.reset());
    b.addAll(g.text(_a(r.shopName), styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2)));
    if (r.shopAddress.isNotEmpty) b.addAll(g.text(_a(r.shopAddress), styles: const PosStyles(align: PosAlign.center)));
    if (r.shopPhone.isNotEmpty) b.addAll(g.text('Tel: ${_a(r.shopPhone)}', styles: const PosStyles(align: PosAlign.center)));
    if (r.shopTin.isNotEmpty) b.addAll(g.text('TIN: ${_a(r.shopTin)}', styles: const PosStyles(align: PosAlign.center)));
    b.addAll(g.hr());
    b.addAll(g.text(_a(r.title), styles: const PosStyles(align: PosAlign.center, bold: true)));
    if (r.receiptNumber.isNotEmpty) b.addAll(g.text('No: ${_a(r.receiptNumber)}'));
    b.addAll(g.text('Date: ${_a(r.date)}'));
    if (r.customer.isNotEmpty) b.addAll(g.text('Customer: ${_a(r.customer)}'));
    if (r.cashier.isNotEmpty) b.addAll(g.text('Served by: ${_a(r.cashier)}'));
    b.addAll(g.hr());
    for (final line in r.lines) {
      b.addAll(g.text(_a(line.name), styles: const PosStyles(bold: true)));
      b.addAll(g.row([
        PosColumn(text: '${_qty(line.quantity)} x ${_money(line.price, '')}'.trim(), width: 7),
        PosColumn(text: _money(line.total, ''), width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]));
    }
    b.addAll(g.hr());
    if (r.discount > 0) {
      b.addAll(g.row([
        PosColumn(text: 'Subtotal', width: 6),
        PosColumn(text: _money(r.subtotal, r.currency), width: 6, styles: const PosStyles(align: PosAlign.right)),
      ]));
      b.addAll(g.row([
        PosColumn(text: 'Discount', width: 6),
        PosColumn(text: '-${_money(r.discount, r.currency)}', width: 6, styles: const PosStyles(align: PosAlign.right)),
      ]));
    }
    b.addAll(g.row([
      PosColumn(text: 'TOTAL', width: 5, styles: const PosStyles(bold: true)),
      PosColumn(text: _money(r.total, r.currency), width: 7, styles: const PosStyles(align: PosAlign.right, bold: true)),
    ]));
    if (r.paymentMode.isNotEmpty) {
      b.addAll(g.row([
        PosColumn(text: 'Paid (${_a(r.paymentMode)})', width: 7),
        PosColumn(text: _money(r.paid, r.currency), width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]));
    }
    final balance = r.total - r.paid;
    if (balance > 0.009) {
      b.addAll(g.row([
        PosColumn(text: 'Balance', width: 6),
        PosColumn(text: _money(balance, r.currency), width: 6, styles: const PosStyles(align: PosAlign.right)),
      ]));
    }
    b.addAll(g.hr());
    b.addAll(g.text(_a(r.message.isNotEmpty ? r.message : 'Thank you!'), styles: const PosStyles(align: PosAlign.center)));
    b.addAll(g.text('Powered by DukaApp', styles: const PosStyles(align: PosAlign.center)));
    b.addAll(g.feed(3));
    b.addAll(g.cut());
    return _send(b);
  }

  static Future<bool> printTestPage(String shopName) async {
    final saved = await savedPrinter();
    final g = await _generator();
    final b = <int>[];
    b.addAll(g.reset());
    b.addAll(g.text(_a(shopName), styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2)));
    b.addAll(g.text('Printer test page', styles: const PosStyles(align: PosAlign.center)));
    b.addAll(g.hr());
    b.addAll(g.text('Printer: ${_a(saved.name)}'));
    b.addAll(g.text('Paper: ${saved.paper} mm'));
    b.addAll(g.text('If you can read this, printing works.'));
    b.addAll(g.feed(3));
    b.addAll(g.cut());
    return _send(b);
  }
}

import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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

  static const _bt = MethodChannel('com.dukaapp/bluetooth');

  /// Bluetooth off → show Android's "Turn on Bluetooth?" sheet. True when on.
  static Future<bool> _bluetoothOn() async {
    if (await PrintBluetoothThermal.bluetoothEnabled) return true;
    try {
      final on = await _bt.invokeMethod<bool>('enableBluetooth') ?? false;
      if (on) await Future.delayed(const Duration(milliseconds: 800));
      return on;
    } catch (_) {
      return false;
    }
  }

  static bool get _isLinux => !kIsWeb && Platform.isLinux;

  /// Linux has no Bluetooth plugin: thermal printers show up as device files.
  /// USB printers are /dev/usb/lp*, USB-serial ones /dev/ttyUSB* or
  /// /dev/ttyACM*, and a Bluetooth printer bound with `rfcomm` is /dev/rfcomm*.
  static Future<List<BluetoothInfo>> _linuxPrinters() async {
    final found = <BluetoothInfo>[];
    Future<void> scan(String dir, bool Function(String) match, String label) async {
      try {
        await for (final e in Directory(dir).list()) {
          final name = e.path.split('/').last;
          if (match(name)) found.add(BluetoothInfo(name: '$label ($name)', macAdress: e.path));
        }
      } catch (_) {}
    }
    await scan('/dev/usb', (n) => n.startsWith('lp'), 'USB printer');
    await scan('/dev', (n) => n.startsWith('rfcomm'), 'Bluetooth printer');
    await scan('/dev', (n) => n.startsWith('ttyUSB') || n.startsWith('ttyACM'), 'Serial printer');
    if (found.isEmpty) {
      lastError = 'No printer found. Plug in the USB printer, or bind the Bluetooth printer with: sudo rfcomm bind 0 <printer MAC>';
    }
    return found;
  }

  static Future<bool> _linuxSend(List<int> bytes) async {
    final saved = await savedPrinter();
    if (saved.mac.isEmpty) {
      lastError = 'Choose a printer in Shop Settings → Custom Features.';
      return false;
    }
    try {
      final raf = await File(saved.mac).open(mode: FileMode.writeOnlyAppend);
      await raf.writeFrom(bytes);
      await raf.flush();
      await raf.close();
      return true;
    } on FileSystemException catch (e) {
      final denied = (e.osError?.errorCode ?? 0) == 13;
      lastError = denied
          ? 'No permission to use ${saved.mac}. Run: sudo usermod -aG lp,dialout \$USER  then log out and in again.'
          : 'Could not reach the printer at ${saved.mac}. Is it on and plugged in?';
      return false;
    } catch (e) {
      lastError = 'Printing failed: $e';
      return false;
    }
  }

  static Future<void> forgetPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kMac);
    await prefs.remove(_kName);
    if (_isLinux) return;
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
  }

  /// Printers paired with this phone (asks for the Bluetooth permission).
  static Future<List<BluetoothInfo>> pairedPrinters() async {
    lastError = '';
    if (_isLinux) return _linuxPrinters();
    try {
      if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
        lastError = 'Allow Bluetooth permission for DukaApp.';
        return [];
      }
      if (!await _bluetoothOn()) {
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
    if (!await _bluetoothOn()) {
      lastError = 'Turn on Bluetooth.';
      return false;
    }
    // Always open a fresh link: an old socket can still "accept" bytes after
    // the printer dropped it, so the app says sent but nothing prints.
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 300));
    final ok = await PrintBluetoothThermal.connect(macPrinterAddress: saved.mac);
    if (!ok) lastError = 'Could not connect to ${saved.name.isEmpty ? 'the printer' : saved.name}. Is it on?';
    return ok;
  }

  static Future<bool> _send(List<int> bytes) async {
    lastError = '';
    if (_isLinux) return _linuxSend(bytes);
    try {
      if (!await _ensureConnected()) return false;
      var ok = await PrintBluetoothThermal.writeBytes(bytes);
      // Give the printer time to take the bytes before anything else runs.
      if (ok) await Future.delayed(const Duration(milliseconds: 1200));
      if (!ok) {
        // A stale link (printer switched off/on) reports connected but drops
        // the bytes: reconnect once and retry.
        try {
          await PrintBluetoothThermal.disconnect;
        } catch (_) {}
        if (await _ensureConnected()) ok = await PrintBluetoothThermal.writeBytes(bytes);
      }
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
    try {
      return await _send(await _receiptBytes(r));
    } catch (e) {
      lastError = 'Printing failed: $e';
      return false;
    }
  }

  static Future<List<int>> _receiptBytes(ReceiptData r) async {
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
    return b;
  }

  static Future<bool> printTestPage(String shopName) async {
    try {
      return await _send(await _testBytes(shopName));
    } catch (e) {
      lastError = 'Printing failed: $e';
      return false;
    }
  }

  static Future<List<int>> _testBytes(String shopName) async {
    final saved = await savedPrinter();
    final g = await _generator();
    // Plain text first (no printer commands): if this line prints but the rest
    // does not, the printer is not ESC/POS (e.g. a TSPL label printer).
    final b = <int>[...'PLAIN TEXT TEST OK\n\n'.codeUnits];
    b.addAll(g.reset());
    b.addAll(g.text(_a(shopName), styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2)));
    b.addAll(g.text('Printer test page', styles: const PosStyles(align: PosAlign.center)));
    b.addAll(g.hr());
    b.addAll(g.text('Printer: ${_a(saved.name)}'));
    b.addAll(g.text('Paper: ${saved.paper} mm'));
    b.addAll(g.text('If you can read this, printing works.'));
    b.addAll(g.feed(3));
    b.addAll(g.cut());
    return b;
  }
}

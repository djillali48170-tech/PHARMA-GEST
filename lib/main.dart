import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

void main() {
  runApp(const PharmaGestApp());
}

class PharmaGestApp extends StatelessWidget {
  const PharmaGestApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaGest',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const MainScreen(),
    );
  }
}

class Medicine {
  String barcode;
  String name;
  double price;
  int quantity;
  DateTime expiryDate;

  Medicine({
    this.barcode = '',
    required this.name,
    required this.price,
    required this.quantity,
    required this.expiryDate,
  });

  bool get isLowStock => quantity <= 10;
  bool get isExpired => expiryDate.isBefore(DateTime.now());
  bool get isExpiringSoon =>
      !isExpired && expiryDate.difference(DateTime.now()).inDays <= 90;

  Map<String, dynamic> toJson() => {
        'barcode': barcode,
        'name': name,
        'price': price,
        'quantity': quantity,
        'expiryDate': expiryDate.toIso8601String(),
      };

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
        barcode: json['barcode'] ?? '',
        name: json['name'],
        price: (json['price'] as num).toDouble(),
        quantity: json['quantity'],
        expiryDate: json['expiryDate'] != null
            ? DateTime.parse(json['expiryDate'])
            : DateTime.now().add(const Duration(days: 365)),
      );
}

class SaleRecord {
  final String invoiceNumber;
  final DateTime date;
  final double total;
  final String itemsSummary;
  final String patientLastName;
  final String patientFirstName;
  final String patientAge;
  final String doctorName;
  final bool hasChifa;
  final String chifaNumber;
  final int chifaRate;
  final double chifaPart;
  final double patientPart;

  SaleRecord({
    this.invoiceNumber = '',
    required this.date,
    required this.total,
    required this.itemsSummary,
    this.patientLastName = '',
    this.patientFirstName = '',
    this.patientAge = '',
    this.doctorName = '',
    this.hasChifa = false,
    this.chifaNumber = '',
    this.chifaRate = 80,
    double? chifaPart,
    double? patientPart,
  })  : chifaPart = chifaPart ?? (hasChifa ? total * chifaRate / 100 : 0),
        patientPart =
            patientPart ?? (hasChifa ? total * (100 - chifaRate) / 100 : total);

  String get patientFullName {
    final full = '$patientLastName $patientFirstName'.trim();
    if (full.isEmpty) return '';
    return patientAge.isNotEmpty ? '$full ($patientAge ans)' : full;
  }

  Map<String, dynamic> toJson() => {
        'invoiceNumber': invoiceNumber,
        'date': date.toIso8601String(),
        'total': total,
        'itemsSummary': itemsSummary,
        'patientLastName': patientLastName,
        'patientFirstName': patientFirstName,
        'patientAge': patientAge,
        'doctorName': doctorName,
        'hasChifa': hasChifa,
        'chifaNumber': chifaNumber,
        'chifaRate': chifaRate,
        'chifaPart': chifaPart,
        'patientPart': patientPart,
      };

  factory SaleRecord.fromJson(Map<String, dynamic> json) {
    final total = (json['total'] as num).toDouble();
    final hasChifa = json['hasChifa'] ?? false;
    final chifaRate = json['chifaRate'] ?? 80;
    return SaleRecord(
      invoiceNumber: json['invoiceNumber'] ?? '',
      date: DateTime.parse(json['date']),
      total: total,
      itemsSummary: json['itemsSummary'] ?? '',
      patientLastName: json['patientLastName'] ?? '',
      patientFirstName: json['patientFirstName'] ?? '',
      patientAge: json['patientAge'] ?? '',
      doctorName: json['doctorName'] ?? '',
      hasChifa: hasChifa,
      chifaNumber: json['chifaNumber'] ?? '',
      chifaRate: chifaRate,
      chifaPart: json['chifaPart'] != null
          ? (json['chifaPart'] as num).toDouble()
          : (hasChifa ? total * chifaRate / 100 : 0),
      patientPart: json['patientPart'] != null
          ? (json['patientPart'] as num).toDouble()
          : (hasChifa ? total * (100 - chifaRate) / 100 : total),
    );
  }
}

class SupplierInvoice {
  final String supplierName;
  final String invoiceNumber;
  final double amount;
  final DateTime date;
  final String imagePath;
  final String notes;

  SupplierInvoice({
    required this.supplierName,
    required this.invoiceNumber,
    required this.amount,
    required this.date,
    this.imagePath = '',
    this.notes = '',
  });

  Map<String, dynamic> toJson() => {
        'supplierName': supplierName,
        'invoiceNumber': invoiceNumber,
        'amount': amount,
        'date': date.toIso8601String(),
        'imagePath': imagePath,
        'notes': notes,
      };

  factory SupplierInvoice.fromJson(Map<String, dynamic> json) =>
      SupplierInvoice(
        supplierName: json['supplierName'] ?? '',
        invoiceNumber: json['invoiceNumber'] ?? '',
        amount: (json['amount'] as num).toDouble(),
        date: DateTime.parse(json['date']),
        imagePath: json['imagePath'] ?? '',
        notes: json['notes'] ?? '',
      );
}

// --- ÉCRAN SCANNER DE CODE-BARRES ---
class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});

  @override
  State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}

class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  final GlobalKey qrKey = GlobalKey(debugLabel: 'QR');
  QRViewController? _controller;
  bool _scanned = false;

  void _onQRViewCreated(QRViewController controller) {
    _controller = controller;
    controller.scannedDataStream.listen((scanData) {
      if (!_scanned && scanData.code != null) {
        _scanned = true;
        controller.pauseCamera();
        if (mounted) {
          Navigator.pop(context, scanData.code);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scanner le code-barres'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () async {
              await _controller?.toggleFlash();
            },
          ),
        ],
      ),
      body: QRView(
        key: qrKey,
        onQRViewCreated: _onQRViewCreated,
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;
  List<Medicine> _medicines = [];
  List<SaleRecord> _sales = [];
  List<SupplierInvoice> _supplierInvoices = [];
  final Map<int, int> _cart = {};
  String _searchQuery = '';
  String _salesSearchQuery = '';
  bool _chifaOnlyFilter = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  String _formatDate(DateTime d) {
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    return '$day/$month/${d.year}';
  }

  String _formatDateTime(DateTime d) {
    final hour = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '${_formatDate(d)} à $hour:$min';
  }

  String _nextInvoiceNumber() {
    final num = (_sales.length + 1).toString().padLeft(4, '0');
    return 'FAC-$num';
  }

  // --- EXTRACTION AUTOMATIQUE DE LA DATE DE PÉREMPTION (OCR CORRIGÉ) ---
  DateTime? _extractExpiryDate(String text) {
    final List<DateTime> foundDates = [];

    // Corrige les erreurs fréquentes de lecture caméra (O -> 0, | -> /)
    final cleaned = text
        .toUpperCase()
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1')
        .replaceAll('|', '/')
        .replaceAll('\\', '/');

    // 1. Format MM/AAAA, MM-AAAA, MM.AAAA ou MM AAAA (même collé à EXP:)
    final my4Regex =
        RegExp(r'(?<!\d)(0?[1-9]|1[0-2])\s*[/\-.\s]\s*(20[2-4]\d)(?!\d)');
    for (final m in my4Regex.allMatches(cleaned)) {
      foundDates.add(DateTime(
        int.parse(m.group(2)!),
        int.parse(m.group(1)!) + 1,
        0,
      ));
    }

    // 2. Format AAAA/MM ou AAAA-MM
    final ym4Regex =
        RegExp(r'(?<!\d)(20[2-4]\d)\s*[/\-.]\s*(0?[1-9]|1[0-2])(?!\d)');
    for (final m in ym4Regex.allMatches(cleaned)) {
      foundDates.add(DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!) + 1,
        0,
      ));
    }

    // 3. Format JJ/MM/AAAA
    final dmyRegex = RegExp(
      r'(?<!\d)(0?[1-9]|[12]\d|3[01])\s*[/\-.]\s*(0?[1-9]|1[0-2])\s*[/\-.]\s*(20[2-4]\d)(?!\d)',
    );
    for (final m in dmyRegex.allMatches(cleaned)) {
      foundDates.add(DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      ));
    }

    // 4. Format MM/AA (ex: 05/28)
    final my2Regex =
        RegExp(r'(?<!\d)(0?[1-9]|1[0-2])\s*[/\-.]\s*([2-3]\d|40)(?!\d)');
    for (final m in my2Regex.allMatches(cleaned)) {
      foundDates.add(DateTime(
        2000 + int.parse(m.group(2)!),
        int.parse(m.group(1)!) + 1,
        0,
      ));
    }

    // 5. Mois en lettres + Année (ex: OCT 2028)
    final monthNames = {
      'JAN': 1, 'FEV': 2, 'FÉV': 2, 'FEB': 2, 'MAR': 3,
      'AVR': 4, 'APR': 4, 'MAI': 5, 'MAY': 5, 'JUN': 6, 'JUIN': 6,
      'JUL': 7, 'JUIL': 7, 'AOU': 8, 'AOÛ': 8, 'AUG': 8,
      'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12, 'DÉC': 12,
    };
    final textMonthRegex = RegExp(
      r'(JAN|FEV|FÉV|FEB|MAR|AVR|APR|MAI|MAY|JUIN|JUN|JUIL|JUL|AOU|AOÛ|AUG|SEP|OCT|NOV|DEC|DÉC)[A-ZÉÛ.]*[\s/\-.]*(20[2-4]\d|[2-3]\d)',
      caseSensitive: false,
    );
    for (final m in textMonthRegex.allMatches(text)) {
      final month = monthNames[m.group(1)!.toUpperCase()];
      final yearStr = m.group(2)!;
      if (month != null) {
        final year = yearStr.length == 2
            ? 2000 + int.parse(yearStr)
            : int.parse(yearStr);
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

    if (foundDates.isEmpty) return null;
    foundDates.sort();
    return foundDates.last;
  }

  Future<DateTime?> _scanExpiryDateWithCamera() async {
    final picker = ImagePicker();
    final XFile? photo = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (photo == null) return null;

    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(photo.path);
      final recognizedText = await textRecognizer.processImage(inputImage);
      return _extractExpiryDate(recognizedText.text);
    } finally {
      await textRecognizer.close();
    }
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();

    final String? medData = prefs.getString('medicines_list');
    if (medData != null) {
      final List<dynamic> decoded = jsonDecode(medData);
      _medicines = decoded.map((item) => Medicine.fromJson(item)).toList();
    } else {
      _medicines = [
        Medicine(
          name: 'Paracétamol 500mg',
          price: 150,
          quantity: 40,
          expiryDate: DateTime.now().add(const Duration(days: 300)),
        ),
        Medicine(
          name: 'Amoxicilline 1g',
          price: 450,
          quantity: 8,
          expiryDate: DateTime.now().add(const Duration(days: 45)),
        ),
      ];
      _saveMedicines();
    }

    final String? salesData = prefs.getString('sales_history');
    if (salesData != null) {
      final List<dynamic> decodedSales = jsonDecode(salesData);
      _sales = decodedSales.map((item) => SaleRecord.fromJson(item)).toList();
    }

    final String? invData = prefs.getString('supplier_invoices');
    if (invData != null) {
      final List<dynamic> decodedInv = jsonDecode(invData);
      _supplierInvoices =
          decodedInv.map((item) => SupplierInvoice.fromJson(item)).toList();
    }

    setState(() => _isLoading = false);
  }

  Future<void> _saveMedicines() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded =
        jsonEncode(_medicines.map((m) => m.toJson()).toList());
    await prefs.setString('medicines_list', encoded);
  }

  Future<void> _saveSales() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_sales.map((s) => s.toJson()).toList());
    await prefs.setString('sales_history', encoded);
  }

  Future<void> _saveSupplierInvoices() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded =
        jsonEncode(_supplierInvoices.map((i) => i.toJson()).toList());
    await prefs.setString('supplier_invoices', encoded);
  }

  // --- GÉNÉRATION DE LA FACTURE / REÇU PDF ---
  Future<void> _printReceipt(SaleRecord sale) async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  'PHARMAGEST',
                  style: pw.TextStyle(
                      fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.Center(
                child: pw.Text(
                  sale.invoiceNumber.isNotEmpty
                      ? 'Facture ${sale.invoiceNumber}'
                      : 'Facture / Recu de vente',
                ),
              ),
              pw.Divider(),
              pw.Text('Date : ${_formatDateTime(sale.date)}'),
              if (sale.patientFullName.isNotEmpty)
                pw.Text('Patient : ${sale.patientFullName}'),
              if (sale.doctorName.isNotEmpty)
                pw.Text('Medecin : Dr. ${sale.doctorName}'),
              if (sale.hasChifa)
                pw.Text(
                  'Carte Chifa : ${sale.chifaNumber.isNotEmpty ? sale.chifaNumber : "Oui"} (${sale.chifaRate}%)',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
              pw.SizedBox(height: 8),
              pw.Text('Articles :',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 4),
              pw.Text(sale.itemsSummary),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('TOTAL',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text(
                    '${sale.total.toStringAsFixed(0)} DA',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold),
                  ),
                ],
              ),
              if (sale.hasChifa) ...[
                pw.SizedBox(height: 4),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Part Chifa (${sale.chifaRate}%)'),
                    pw.Text('- ${sale.chifaPart.toStringAsFixed(0)} DA'),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('A PAYER (PATIENT)',
                        style: pw.TextStyle(
                            fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.Text(
                      '${sale.patientPart.toStringAsFixed(0)} DA',
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
              ],
              pw.SizedBox(height: 12),
              pw.Center(child: pw.Text('Merci pour votre visite !')),
            ],
          );
        },
      ),
    );
    await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdf.save());
  }

  // --- SCANNER EN CAISSE ---
  Future<void> _scanForPos() async {
    final String? code = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
    );
    if (code == null || !mounted) return;

    final index = _medicines.indexWhere((m) => m.barcode == code);
    if (index != -1) {
      _addToCart(index);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_medicines[index].name} ajouté au panier')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Aucun médicament trouvé pour le code : $code')),
      );
    }
  }

  // --- PANIER (POS) ---
  double get _cartTotal {
    double total = 0;
    _cart.forEach((index, qty) {
      if (index < _medicines.length) {
        total += _medicines[index].price * qty;
      }
    });
    return total;
  }

  void _addToCart(int index) {
    final med = _medicines[index];
    final currentQty = _cart[index] ?? 0;
    if (currentQty < med.quantity) {
      setState(() => _cart[index] = currentQty + 1);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stock insuffisant pour ${med.name}')),
      );
    }
  }

  void _removeFromCart(int index) {
    final currentQty = _cart[index] ?? 0;
    setState(() {
      if (currentQty > 1) {
        _cart[index] = currentQty - 1;
      } else {
        _cart.remove(index);
      }
    });
  }

  // --- ENCAISSEMENT AVEC PATIENT, MÉDECIN & CARTE CHIFA ---
  void _showCheckoutDialog() {
    final lastNameCtrl = TextEditingController();
    final firstNameCtrl = TextEditingController();
    final ageCtrl = TextEditingController();
    final doctorCtrl = TextEditingController();
    final chifaCtrl = TextEditingController();
    final receivedCtrl = TextEditingController();

    bool hasChifa = false;
    int chifaRate = 80;
    double receivedAmount = 0;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final double chifaPart =
              hasChifa ? (_cartTotal * chifaRate / 100) : 0;
          final double toPay = _cartTotal - chifaPart;
          final double change = receivedAmount - toPay;

          return AlertDialog(
            title: const Text('Encaissement'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total panier : ${_cartTotal.toStringAsFixed(0)} DA',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color:
                          hasChifa ? Colors.green.shade50 : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: hasChifa ? Colors.green : Colors.grey.shade300,
                      ),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Carte Chifa (CNAS / CASNOS)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          value: hasChifa,
                          activeColor: Colors.green,
                          onChanged: (val) {
                            setDialogState(() => hasChifa = val);
                          },
                        ),
                        if (hasChifa) ...[
                          TextField(
                            controller: chifaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'N° Carte Chifa (Assuré)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('80 %'),
                                  selected: chifaRate == 80,
                                  onSelected: (_) =>
                                      setDialogState(() => chifaRate = 80),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('100 % Chronique'),
                                  selected: chifaRate == 100,
                                  onSelected: (_) =>
                                      setDialogState(() => chifaRate = 100),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Part Chifa :',
                                  style: TextStyle(fontSize: 13)),
                              Text(
                                '${chifaPart.toStringAsFixed(0)} DA',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Reste à payer (Patient) : ${toPay.toStringAsFixed(0)} DA',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Patient & Médecin (optionnel)',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: lastNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: firstNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Prénom',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      SizedBox(
                        width: 75,
                        child: TextField(
                          controller: ageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Âge',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: doctorCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Médecin traitant',
                            prefixText: 'Dr. ',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (toPay > 0) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: receivedCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Montant reçu du patient (DA)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        setDialogState(() {
                          receivedAmount = double.tryParse(value) ?? 0;
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      change >= 0
                          ? 'Monnaie à rendre : ${change.toStringAsFixed(0)} DA'
                          : 'Manque : ${(-change).toStringAsFixed(0)} DA',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: change >= 0 ? Colors.green : Colors.red,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: () {
                  final List<String> summaryParts = [];
                  final double saleTotal = _cartTotal;

                  setState(() {
                    _cart.forEach((index, qty) {
                      if (index < _medicines.length) {
                        _medicines[index].quantity -= qty;
                        summaryParts.add('${qty}x ${_medicines[index].name}');
                      }
                    });
                    _cart.clear();
                  });

                  final newSale = SaleRecord(
                    invoiceNumber: _nextInvoiceNumber(),
                    date: DateTime.now(),
                    total: saleTotal,
                    itemsSummary: summaryParts.join(', '),
                    patientLastName: lastNameCtrl.text.trim(),
                    patientFirstName: firstNameCtrl.text.trim(),
                    patientAge: ageCtrl.text.trim(),
                    doctorName: doctorCtrl.text.trim(),
                    hasChifa: hasChifa,
                    chifaNumber: chifaCtrl.text.trim(),
                    chifaRate: chifaRate,
                    chifaPart: chifaPart,
                    patientPart: toPay,
                  );

                  setState(() => _sales.insert(0, newSale));
                  _saveMedicines();
                  _saveSales();
                  Navigator.pop(dialogContext);

                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Facture ${newSale.invoiceNumber} enregistrée !'),
                      backgroundColor: Colors.teal,
                      action: SnackBarAction(
                        label: 'PDF',
                        textColor: Colors.white,
                        onPressed: () => _printReceipt(newSale),
                      ),
                    ),
                  );
                },
                child: const Text('Valider'),
              ),
            ],
          );
        },
      ),
    );
  }

  // --- AJOUT MÉDICAMENT ---
  void _addMedicineDialog() {
    final barcodeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now().add(const Duration(days: 365));
    bool scanningDate = false;

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Ajouter un médicament'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: barcodeCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Code-barres (optionnel)'),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner,
                          color: Colors.teal),
                      tooltip: 'Scanner le code-barres',
                      onPressed: () async {
                        final String? code = await Navigator.push(
                          dialogContext,
                          MaterialPageRoute(
                              builder: (_) => const BarcodeScannerPage()),
                        );
                        if (code != null) {
                          setDialogState(() => barcodeCtrl.text = code);
                        }
                      },
                    ),
                  ],
                ),
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nom')),
                TextField(
                    controller: priceCtrl,
                    decoration: const InputDecoration(labelText: 'Prix (DA)'),
                    keyboardType: TextInputType.number),
                TextField(
                    controller: qtyCtrl,
                    decoration: const InputDecoration(labelText: 'Quantité'),
                    keyboardType: TextInputType.number),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Exp : ${_formatDate(selectedDate)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: scanningDate
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.document_scanner,
                              color: Colors.teal),
                      tooltip: 'Capturer la date avec la caméra',
                      onPressed: scanningDate
                          ? null
                          : () async {
                              setDialogState(() => scanningDate = true);
                              final detectedDate =
                                  await _scanExpiryDateWithCamera();
                              if (!dialogContext.mounted) return;
                              setDialogState(() {
                                scanningDate = false;
                                if (detectedDate != null) {
                                  selectedDate = detectedDate;
                                }
                              });
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      detectedDate != null
                                          ? 'Date détectée : ${_formatDate(detectedDate)}'
                                          : 'Aucune date lue. Rapprochez la caméra de la date (ex: 05/2028).',
                                    ),
                                    backgroundColor: detectedDate != null
                                        ? Colors.teal
                                        : Colors.orange,
                                  ),
                                );
                              }
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.calendar_today,
                          size: 20, color: Colors.teal),
                      tooltip: 'Choisir au calendrier',
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: dialogContext,
                          initialDate: selectedDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.isNotEmpty) {
                  setState(() {
                    _medicines.add(Medicine(
                      barcode: barcodeCtrl.text.trim(),
                      name: nameCtrl.text,
                      price: double.tryParse(priceCtrl.text) ?? 0,
                      quantity: int.tryParse(qtyCtrl.text) ?? 0,
                      expiryDate: selectedDate,
                    ));
                  });
                  _saveMedicines();
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
  }

  // --- AJOUT FACTURE FOURNISSEUR (AVEC PHOTO) ---
  void _addSupplierInvoiceDialog() {
    final supplierCtrl = TextEditingController();
    final numberCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();
    String photoPath = '';

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Archiver une facture'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: supplierCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Fournisseur / Grossiste'),
                ),
                TextField(
                  controller: numberCtrl,
                  decoration: const InputDecoration(labelText: 'N° de facture'),
                ),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Montant total (DA)'),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Remarque (optionnel)'),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Date : ${_formatDate(selectedDate)}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: const Text('Changer'),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: dialogContext,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: Icon(
                      photoPath.isEmpty ? Icons.camera_alt : Icons.check_circle,
                      color: photoPath.isEmpty ? Colors.teal : Colors.green),
                  label: Text(
                    photoPath.isEmpty
                        ? 'Prendre la facture en photo'
                        : 'Photo enregistrée (Reprendre)',
                  ),
                  onPressed: () async {
                    final picker = ImagePicker();
                    final XFile? photo = await picker.pickImage(
                      source: ImageSource.camera,
                      imageQuality: 80,
                    );
                    if (photo != null) {
                      setDialogState(() => photoPath = photo.path);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () {
                if (supplierCtrl.text.trim().isNotEmpty) {
                  setState(() {
                    _supplierInvoices.insert(
                      0,
                      SupplierInvoice(
                        supplierName: supplierCtrl.text.trim(),
                        invoiceNumber: numberCtrl.text.trim(),
                        amount: double.tryParse(amountCtrl.text) ?? 0,
                        date: selectedDate,
                        imagePath: photoPath,
                        notes: notesCtrl.text.trim(),
                      ),
                    );
                  });
                  _saveSupplierInvoices();
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }

  void _viewInvoicePhoto(SupplierInvoice inv) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text(inv.supplierName),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (inv.imagePath.isNotEmpty && File(inv.imagePath).existsSync())
              InteractiveViewer(
                child: Image.file(File(inv.imagePath), fit: BoxFit.contain),
              )
            else
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Aucune photo disponible pour cette facture.'),
              ),
          ],
        ),
      ),
    );
  }

  // --- ÉCRAN 1 : STOCK ---
  Widget _buildStockView() {
    return ListView.builder(
      itemCount: _medicines.length,
      itemBuilder: (context, index) {
        final med = _medicines[index];
        Color iconColor = Colors.teal;
        String statusText = 'Exp : ${_formatDate(med.expiryDate)}';
        Color statusColor = Colors.grey.shade700;

        if (med.isExpired) {
          iconColor = Colors.red;
          statusText = 'PÉRIMÉ (${_formatDate(med.expiryDate)})';
          statusColor = Colors.red;
        } else if (med.isExpiringSoon) {
          iconColor = Colors.orange;
          statusText = 'Expire bientôt (${_formatDate(med.expiryDate)})';
          statusColor = Colors.orange.shade800;
        } else if (med.isLowStock) {
          iconColor = Colors.red;
        }

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: ListTile(
            leading: Icon(Icons.medication, color: iconColor, size: 32),
            title: Text(med.name,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Prix : ${med.price.toStringAsFixed(0)} DA${med.barcode.isNotEmpty ? " • #${med.barcode}" : ""}'),
                Text(statusText,
                    style: TextStyle(
                        color: statusColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Qté : ${med.quantity}',
                  style: TextStyle(
                      color: med.isLowStock ? Colors.red : Colors.black,
                      fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon:
                      const Icon(Icons.add_circle_outline, color: Colors.teal),
                  onPressed: () {
                    setState(() => med.quantity++);
                    _saveMedicines();
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () {
                    setState(() {
                      _cart.clear();
                      _medicines.removeAt(index);
                    });
                    _saveMedicines();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- ÉCRAN 2 : CAISSE (POS) ---
  Widget _buildPosView() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Rechercher un médicament...',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (val) =>
                      setState(() => _searchQuery = val.toLowerCase()),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.teal),
                icon: const Icon(Icons.qr_code_scanner, color: Colors.white),
                onPressed: _scanForPos,
                tooltip: 'Scanner un code-barres',
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _medicines.length,
            itemBuilder: (context, index) {
              final med = _medicines[index];
              if (!med.name.toLowerCase().contains(_searchQuery) &&
                  !med.barcode.toLowerCase().contains(_searchQuery)) {
                return const SizedBox.shrink();
              }
              final inCart = _cart[index] ?? 0;
              return ListTile(
                title: Text(med.name,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  '${med.price.toStringAsFixed(0)} DA  •  Stock : ${med.quantity}${med.isExpired ? "  •  PÉRIMÉ" : ""}',
                  style: TextStyle(color: med.isExpired ? Colors.red : null),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (inCart > 0) ...[
                      IconButton(
                        icon:
                            const Icon(Icons.remove_circle, color: Colors.red),
                        onPressed: () => _removeFromCart(index),
                      ),
                      Text('$inCart',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                    IconButton(
                      icon: Icon(Icons.add_circle,
                          color: med.quantity > 0 ? Colors.teal : Colors.grey),
                      onPressed:
                          med.quantity > 0 ? () => _addToCart(index) : null,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.teal.shade50,
            border: Border(top: BorderSide(color: Colors.teal.shade200)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total panier', style: TextStyle(fontSize: 14)),
                  Text(
                    '${_cartTotal.toStringAsFixed(0)} DA',
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                onPressed: _cart.isEmpty ? null : _showCheckoutDialog,
                icon: const Icon(Icons.point_of_sale),
                label: const Text('Encaisser'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- ÉCRAN 3 : VENTES & FACTURES CLIENTS ---
  Widget _buildSalesView() {
    final now = DateTime.now();
    final todaySales = _sales.where((s) =>
        s.date.year == now.year &&
        s.date.month == now.month &&
        s.date.day == now.day);

    final double todayRevenue =
        todaySales.fold(0, (sum, item) => sum + item.total);
    final double todayCash =
        todaySales.fold(0, (sum, item) => sum + item.patientPart);
    final double todayChifa =
        todaySales.fold(0, (sum, item) => sum + item.chifaPart);
    final int todayCount = todaySales.length;

    final filteredSales = _sales.where((sale) {
      if (_chifaOnlyFilter && !sale.hasChifa) return false;
      if (_salesSearchQuery.isEmpty) return true;
      final q = _salesSearchQuery;
      return sale.invoiceNumber.toLowerCase().contains(q) ||
          sale.patientFullName.toLowerCase().contains(q) ||
          sale.chifaNumber.toLowerCase().contains(q) ||
          sale.doctorName.toLowerCase().contains(q) ||
          sale.itemsSummary.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.teal,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chiffre d\'affaires du jour',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Text(
                '${todayRevenue.toStringAsFixed(0)} DA',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Espèces : ${todayCash.toStringAsFixed(0)} DA  •  Chifa : ${todayChifa.toStringAsFixed(0)} DA ($todayCount ventes)',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Chercher facture, patient, Chifa...',
                    prefixIcon: Icon(Icons.search, size: 20),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (val) =>
                      setState(() => _salesSearchQuery = val.toLowerCase()),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Chifa'),
                selected: _chifaOnlyFilter,
                selectedColor: Colors.green.shade100,
                onSelected: (val) => setState(() => _chifaOnlyFilter = val),
              ),
            ],
          ),
        ),
        Expanded(
          child: filteredSales.isEmpty
              ? const Center(child: Text('Aucune facture trouvée.'))
              : ListView.builder(
                  itemCount: filteredSales.length,
                  itemBuilder: (context, index) {
                    final sale = filteredSales[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: Icon(
                          sale.hasChifa
                              ? Icons.credit_card
                              : Icons.receipt_long,
                          color: sale.hasChifa ? Colors.green : Colors.teal,
                        ),
                        title: Row(
                          children: [
                            Text(
                              '${sale.invoiceNumber.isNotEmpty ? "${sale.invoiceNumber} • " : ""}${sale.total.toStringAsFixed(0)} DA',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.teal,
                                  fontSize: 14),
                            ),
                            if (sale.hasChifa) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade100,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Chifa ${sale.chifaRate}%',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(sale.itemsSummary),
                            if (sale.hasChifa)
                              Text(
                                'Chifa : ${sale.chifaPart.toStringAsFixed(0)} DA | Patient : ${sale.patientPart.toStringAsFixed(0)} DA${sale.chifaNumber.isNotEmpty ? " (N° ${sale.chifaNumber})" : ""}',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.green.shade800,
                                    fontWeight: FontWeight.w600),
                              ),
                            if (sale.patientFullName.isNotEmpty)
                              Text(
                                'Patient : ${sale.patientFullName}',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            if (sale.doctorName.isNotEmpty)
                              Text(
                                'Médecin : Dr. ${sale.doctorName}',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.teal),
                              ),
                            Text(
                              _formatDateTime(sale.date),
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.print, color: Colors.teal),
                          tooltip: 'Imprimer / Partager PDF',
                          onPressed: () => _printReceipt(sale),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // --- ÉCRAN 4 : ARCHIVE DES FACTURES FOURNISSEURS ---
  Widget _buildInvoicesView() {
    final double totalSuppliers =
        _supplierInvoices.fold(0, (sum, inv) => sum + inv.amount);

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.teal.shade700,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Factures fournisseurs archivées',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Text(
                '${totalSuppliers.toStringAsFixed(0)} DA',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '${_supplierInvoices.length} facture(s) enregistrée(s)',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: _supplierInvoices.isEmpty
              ? const Center(
                  child: Text(
                      'Appuyez sur + pour archiver une facture fournisseur.'),
                )
              : ListView.builder(
                  itemCount: _supplierInvoices.length,
                  itemBuilder: (context, index) {
                    final inv = _supplierInvoices[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: Icon(
                          inv.imagePath.isNotEmpty
                              ? Icons.image
                              : Icons.description,
                          color: Colors.teal,
                          size: 30,
                        ),
                        title: Text(
                          inv.supplierName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${inv.amount.toStringAsFixed(0)} DA${inv.invoiceNumber.isNotEmpty ? "  •  N° ${inv.invoiceNumber}" : ""}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.teal),
                            ),
                            if (inv.notes.isNotEmpty)
                              Text(inv.notes,
                                  style: const TextStyle(fontSize: 12)),
                            Text(
                              _formatDate(inv.date),
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                        onTap: inv.imagePath.isNotEmpty
                            ? () => _viewInvoicePhoto(inv)
                            : null,
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.red),
                          onPressed: () {
                            setState(() => _supplierInvoices.removeAt(index));
                            _saveSupplierInvoices();
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'PharmaGest - Stock',
      'PharmaGest - Caisse',
      'PharmaGest - Ventes',
      'PharmaGest - Factures',
    ];

    Widget body;
    if (_isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_selectedIndex == 0) {
      body = _buildStockView();
    } else if (_selectedIndex == 1) {
      body = _buildPosView();
    } else if (_selectedIndex == 2) {
      body = _buildSalesView();
    } else {
      body = _buildInvoicesView();
    }

    Widget? fab;
    if (_selectedIndex == 0) {
      fab = FloatingActionButton(
        onPressed: _addMedicineDialog,
        child: const Icon(Icons.add),
      );
    } else if (_selectedIndex == 3) {
      fab = FloatingActionButton(
        onPressed: _addSupplierInvoiceDialog,
        child: const Icon(Icons.add_a_photo),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_selectedIndex]),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(
              icon: Icon(Icons.point_of_sale), label: 'Caisse'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long), label: 'Ventes'),
          NavigationDestination(
              icon: Icon(Icons.folder_copy), label: 'Factures'),
        ],
      ),
    );
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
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
  final DateTime date;
  final double total;
  final String itemsSummary;

  SaleRecord({
    required this.date,
    required this.total,
    required this.itemsSummary,
  });

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'total': total,
        'itemsSummary': itemsSummary,
      };

  factory SaleRecord.fromJson(Map<String, dynamic> json) => SaleRecord(
        date: DateTime.parse(json['date']),
        total: (json['total'] as num).toDouble(),
        itemsSummary: json['itemsSummary'] ?? '',
      );
}

// --- ÉCRAN SCANNER DE CODE-BARRES ---
class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});

  @override
  State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}

class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _scanned = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scanner le code-barres'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: MobileScanner(
        controller: _controller,
        errorBuilder: (context, error, child) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Erreur caméra : ${error.errorCode.name}\n${error.errorDetails?.message ?? ""}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red, fontSize: 16),
              ),
            ),
          );
        },
        onDetect: (capture) {
          if (_scanned) return;
          final barcodes = capture.barcodes;
          if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
            _scanned = true;
            Navigator.pop(context, barcodes.first.rawValue);
          }
        },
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
  final Map<int, int> _cart = {};
  String _searchQuery = '';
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

    setState(() => _isLoading = false);
  }

  Future<void> _saveMedicines() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_medicines.map((m) => m.toJson()).toList());
    await prefs.setString('medicines_list', encoded);
  }

  Future<void> _saveSales() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_sales.map((s) => s.toJson()).toList());
    await prefs.setString('sales_history', encoded);
  }

  // --- GÉNÉRATION DU REÇU PDF ---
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
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.Center(child: pw.Text('Recu de vente')),
              pw.Divider(),
              pw.Text('Date : ${_formatDateTime(sale.date)}'),
              pw.SizedBox(height: 8),
              pw.Text('Articles :', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 4),
              pw.Text(sale.itemsSummary),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('TOTAL', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.Text(
                    '${sale.total.toStringAsFixed(0)} DA',
                    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
                  ),
                ],
              ),
              pw.SizedBox(height: 12),
              pw.Center(child: pw.Text('Merci pour votre visite !')),
            ],
          );
        },
      ),
    );
    await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => pdf.save());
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

  void _showCheckoutDialog() {
    final receivedCtrl = TextEditingController();
    double change = 0;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Encaissement'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Total à payer : ${_cartTotal.toStringAsFixed(0)} DA',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.teal),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: receivedCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Montant reçu (DA)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final received = double.tryParse(value) ?? 0;
                  setDialogState(() {
                    change = received - _cartTotal;
                  });
                },
              ),
              const SizedBox(height: 12),
              Text(
                change >= 0
                    ? 'Monnaie à rendre : ${change.toStringAsFixed(0)} DA'
                    : 'Manque : ${(-change).toStringAsFixed(0)} DA',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: change >= 0 ? Colors.green : Colors.red,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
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
                  date: DateTime.now(),
                  total: saleTotal,
                  itemsSummary: summaryParts.join(', '),
                );

                setState(() => _sales.insert(0, newSale));
                _saveMedicines();
                _saveSales();
                Navigator.pop(context);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Vente enregistrée !'),
                    backgroundColor: Colors.teal,
                    action: SnackBarAction(
                      label: 'Reçu PDF',
                      textColor: Colors.white,
                      onPressed: () => _printReceipt(newSale),
                    ),
                  ),
                );
              },
              child: const Text('Valider'),
            ),
          ],
        ),
      ),
    );
  }

  // --- AJOUT MÉDICAMENT AVEC CODE-BARRES ET DATE DE PÉREMPTION ---
  void _addMedicineDialog() {
    final barcodeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now().add(const Duration(days: 365));

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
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
                        decoration: const InputDecoration(labelText: 'Code-barres (optionnel)'),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner, color: Colors.teal),
                      onPressed: () async {
                        final String? code = await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
                        );
                        if (code != null) {
                          setDialogState(() => barcodeCtrl.text = code);
                        }
                      },
                    ),
                  ],
                ),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nom')),
                TextField(controller: priceCtrl, decoration: const InputDecoration(labelText: 'Prix (DA)'), keyboardType: TextInputType.number),
                TextField(controller: qtyCtrl, decoration: const InputDecoration(labelText: 'Quantité'), keyboardType: TextInputType.number),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Exp : ${_formatDate(selectedDate)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: const Text('Choisir'),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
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
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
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
                  Navigator.pop(context);
                }
              },
              child: const Text('Ajouter'),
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
            title: Text(med.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Prix : ${med.price.toStringAsFixed(0)} DA${med.barcode.isNotEmpty ? " • #${med.barcode}" : ""}'),
                Text(statusText, style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Qté : ${med.quantity}',
                  style: TextStyle(color: med.isLowStock ? Colors.red : Colors.black, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, color: Colors.teal),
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
                  onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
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
                title: Text(med.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  '${med.price.toStringAsFixed(0)} DA  •  Stock : ${med.quantity}${med.isExpired ? "  •  PÉRIMÉ" : ""}',
                  style: TextStyle(color: med.isExpired ? Colors.red : null),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (inCart > 0) ...[
                      IconButton(
                        icon: const Icon(Icons.remove_circle, color: Colors.red),
                        onPressed: () => _removeFromCart(index),
                      ),
                      Text('$inCart', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                    IconButton(
                      icon: Icon(Icons.add_circle, color: med.quantity > 0 ? Colors.teal : Colors.grey),
                      onPressed: med.quantity > 0 ? () => _addToCart(index) : null,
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
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.teal),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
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

  // --- ÉCRAN 3 : HISTORIQUE DES VENTES & REÇU PDF ---
  Widget _buildSalesView() {
    final now = DateTime.now();
    final todaySales = _sales.where((s) =>
        s.date.year == now.year &&
        s.date.month == now.month &&
        s.date.day == now.day);

    final double todayRevenue =
        todaySales.fold(0, (sum, item) => sum + item.total);
    final int todayCount = todaySales.length;

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.teal,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chiffre d\'affaires du jour',
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                '${todayRevenue.toStringAsFixed(0)} DA',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$todayCount vente(s) aujourd\'hui',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ],
          ),
        ),
        Expanded(
          child: _sales.isEmpty
              ? const Center(child: Text('Aucune vente enregistrée pour le moment.'))
              : ListView.builder(
                  itemCount: _sales.length,
                  itemBuilder: (context, index) {
                    final sale = _sales[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: const Icon(Icons.receipt_long, color: Colors.teal),
                        title: Text(
                          '${sale.total.toStringAsFixed(0)} DA',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(sale.itemsSummary),
                            Text(
                              _formatDateTime(sale.date),
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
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

  @override
  Widget build(BuildContext context) {
    final titles = [
      'PharmaGest - Stock',
      'PharmaGest - Caisse',
      'PharmaGest - Ventes',
    ];

    Widget body;
    if (_isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_selectedIndex == 0) {
      body = _buildStockView();
    } else if (_selectedIndex == 1) {
      body = _buildPosView();
    } else {
      body = _buildSalesView();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_selectedIndex]),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: body,
      floatingActionButton: _selectedIndex == 0
          ? FloatingActionButton(
              onPressed: _addMedicineDialog,
              child: const Icon(Icons.add),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Caisse'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Ventes'),
        ],
      ),
    );
  }
}

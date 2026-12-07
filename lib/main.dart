import 'package:flutter/material.dart';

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
      home: const InventoryHomePage(),
    );
  }
}

class Medicine {
  String name;
  double price;
  int quantity;
  Medicine({required this.name, required this.price, required this.quantity});
}

class InventoryHomePage extends StatefulWidget {
  const InventoryHomePage({super.key});

  @override
  State<InventoryHomePage> createState() => _InventoryHomePageState();
}

class _InventoryHomePageState extends State<InventoryHomePage> {
  final List<Medicine> _medicines = [
    Medicine(name: 'Paracétamol 500mg', price: 150, quantity: 40),
    Medicine(name: 'Amoxicilline 1g', price: 450, quantity: 8),
  ];

  void _addMedicineDialog() {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Ajouter un médicament'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nom')),
            TextField(controller: priceCtrl, decoration: const InputDecoration(labelText: 'Prix (DA)'), keyboardType: TextInputType.number),
            TextField(controller: qtyCtrl, decoration: const InputDecoration(labelText: 'Quantité'), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.isNotEmpty) {
                setState(() {
                  _medicines.add(Medicine(
                    name: nameCtrl.text,
                    price: double.tryParse(priceCtrl.text) ?? 0,
                    quantity: int.tryParse(qtyCtrl.text) ?? 0,
                  ));
                });
                Navigator.pop(context);
              }
            },
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PharmaGest - Stock'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: ListView.builder(
        itemCount: _medicines.length,
        itemBuilder: (context, index) {
          final med = _medicines[index];
          final lowStock = med.quantity <= 10;
          return ListTile(
            leading: Icon(Icons.medication, color: lowStock ? Colors.red : Colors.teal),
            title: Text(med.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Prix : ${med.price.toStringAsFixed(0)} DA'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Qté : ${med.quantity}',
                  style: TextStyle(color: lowStock ? Colors.red : Colors.black, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () {
                    if (med.quantity > 0) setState(() => med.quantity--);
                  },
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addMedicineDialog,
        child: const Icon(Icons.add),
      ),
    );
  }
}

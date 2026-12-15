import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PhysicalStoreBillingPage extends StatefulWidget {
  const PhysicalStoreBillingPage({super.key});
  @override
  State<PhysicalStoreBillingPage> createState() => _PhysicalStoreBillingPageState();
}

class _CartLine {
  _CartLine(this.product, {this.quantity = 1});
  final Map<String, dynamic> product;
  double quantity;
  final priceController = TextEditingController();
  double get price => double.tryParse(priceController.text.trim()) ?? 0;
  double get lineTotal => quantity * price;
  void dispose() => priceController.dispose();
}

class _PhysicalStoreBillingPageState extends State<PhysicalStoreBillingPage> {
  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  final List<_CartLine> _cart = [];
  List<Map<String, dynamic>> _products = [];
  bool _loading = true, _saving = false;
  String _payment = 'cash';
  String _query = '';

  @override
  void initState() { super.initState(); _loadProducts(); }
  @override
  void dispose() { _search.dispose(); for (final line in _cart) { line.dispose(); } super.dispose(); }

  Future<void> _loadProducts() async {
    setState(() => _loading = true);
    try {
      final rows = await _db.from('products')
        .select('product_id,name,price,unit,stock_quantity,inventory_quantity,is_active')
        .eq('is_active', true).order('name');
      _products = List<Map<String, dynamic>>.from(rows);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _add(Map<String, dynamic> product) {
    final existing = _cart.where((x) => x.product['product_id'] == product['product_id']);
    if (existing.isNotEmpty) { setState(() => existing.first.quantity += 1); return; }
    final line = _CartLine(product);
    line.priceController.text = (product['price'] ?? 0).toString();
    setState(() => _cart.add(line));
  }

  double get _total => _cart.fold(0, (sum, line) => sum + line.lineTotal);
  String _money(num value) => '₹${value.toStringAsFixed(2)}';
  double _available(Map<String, dynamic> p) =>
      ((p['inventory_quantity'] ?? p['stock_quantity'] ?? 0) as num).toDouble();

  Future<void> _saveSale() async {
    if (_cart.isEmpty || _saving) return;
    for (final line in _cart) {
      if (line.quantity <= 0 || line.price < 0 || line.priceController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid quantity and price for every product.')));
        return;
      }
    }
    setState(() => _saving = true);
    try {
      final response = await _db.rpc('create_physical_store_sale', params: {
        'p_payment_method': _payment,
        'p_items': _cart.map((line) => {
          'product_id': line.product['product_id'],
          'quantity': line.quantity,
          'unit_price': line.price,
        }).toList(),
      });
      final result = (response as List).first as Map;
      final number = result['sale_number'];
      final total = (result['total'] as num).toDouble();
      if (!mounted) return;
      for (final line in _cart) { line.dispose(); }
      setState(() => _cart.clear());
      await _loadProducts();
      if (!mounted) return;
      showDialog<void>(context: context, builder: (context) => AlertDialog(
        title: const Text('Bill created'),
        content: Text('Sale #$number\nTotal: ${_money(total)}\nStock has been updated.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is PostgrestException ? e.message : e.toString()), backgroundColor: Colors.red));
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final products = _products.where((p) => (p['name'] ?? '').toString().toLowerCase().contains(_query.toLowerCase())).toList();
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth > 760;
      final catalogue = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: _search, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search products'), onChanged: (v) => setState(() => _query = v)),
        const SizedBox(height: 10),
        if (_loading) const Center(child: CircularProgressIndicator())
        else Expanded(child: ListView.builder(itemCount: products.length, itemBuilder: (context, index) {
          final p = products[index];
          return Card(child: ListTile(
            title: Text(p['name'] ?? 'Product', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${p['unit'] ?? ''} · Stock: ${_available(p)} · Catalogue price ₹${p['price'] ?? 0}'),
            trailing: IconButton(onPressed: () => _add(p), icon: const Icon(Icons.add_circle, color: Color(0xFF246B45))),
          ));
        })),
      ]);
      final bill = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Current bill', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Expanded(child: _cart.isEmpty ? const Center(child: Text('Add products to start a bill.')) : ListView(children: _cart.map((line) => Card(
          child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(line.product['name'] ?? 'Product', style: const TextStyle(fontWeight: FontWeight.w700))), IconButton(onPressed: () => setState(() { _cart.remove(line); line.dispose(); }), icon: const Icon(Icons.delete_outline))]),
            Row(children: [
              Expanded(child: TextFormField(initialValue: line.quantity.toString(), decoration: const InputDecoration(labelText: 'Quantity'), keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (v) { final n = double.tryParse(v); if (n != null && n > 0) setState(() => line.quantity = n); })),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: line.priceController, decoration: const InputDecoration(labelText: 'Price per unit ₹'), keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}))),
            ]),
            Align(alignment: Alignment.centerRight, child: Text('Line total: ${_money(line.lineTotal)}', style: const TextStyle(fontWeight: FontWeight.w700))),
          ])),
        )).toList())),
        const Divider(),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('TOTAL', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), Text(_money(_total), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF246B45)))]),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(initialValue: _payment, decoration: const InputDecoration(labelText: 'Payment method'), items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')), DropdownMenuItem(value: 'upi', child: Text('UPI')), DropdownMenuItem(value: 'card', child: Text('Card')), DropdownMenuItem(value: 'other', child: Text('Other')),
        ], onChanged: (v) => setState(() => _payment = v ?? 'cash')),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: _saving || _cart.isEmpty ? null : _saveSale, icon: const Icon(Icons.check_circle_outline), label: Text(_saving ? 'Creating bill…' : 'Create bill')),
      ]);
      if (wide) return Padding(padding: const EdgeInsets.all(16), child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 3, child: catalogue), const SizedBox(width: 18), Expanded(flex: 2, child: bill)]));
      return Padding(padding: const EdgeInsets.all(16), child: Column(children: [Expanded(flex: 3, child: catalogue), const SizedBox(height: 14), Expanded(flex: 4, child: bill)]));
    });
  }
}

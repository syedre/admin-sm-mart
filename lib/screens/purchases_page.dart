import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PurchasesPage extends StatefulWidget {
  const PurchasesPage({super.key});

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  final _client = Supabase.instance.client;
  final _quantity = TextEditingController();
  final _supplier = TextEditingController();
  final _invoice = TextEditingController();
  final _unitCost = TextEditingController();
  final _notes = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _productId;
  String? _variantId;
  DateTime _purchaseDate = DateTime.now();

  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _variants = [];
  List<Map<String, dynamic>> _purchases = [];

  static const _green = Color(0xFF246B45);
  static const _muted = Color(0xFF68736B);

  Map<String, dynamic>? get _product {
    for (final item in _products) {
      if (item['product_id']?.toString() == _productId) return item;
    }
    return null;
  }

  List<Map<String, dynamic>> get _productVariants => _variants
      .where((item) =>
          item['product_id']?.toString() == _productId &&
          item['is_active'] == true)
      .toList();

  Map<String, dynamic>? get _variant {
    for (final item in _productVariants) {
      if (item['variant_id']?.toString() == _variantId) return item;
    }
    return null;
  }

  double get _convertedQuantity {
    final quantity = double.tryParse(_quantity.text) ?? 0;
    final conversion =
        (_variant?['inventory_quantity_per_pack'] as num?)?.toDouble() ?? 0;
    return quantity * conversion;
  }

  @override
  void initState() {
    super.initState();
    _quantity.addListener(_refreshPreview);
    load();
  }

  @override
  void dispose() {
    _quantity.removeListener(_refreshPreview);
    _quantity.dispose();
    _supplier.dispose();
    _invoice.dispose();
    _unitCost.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _refreshPreview() {
    if (mounted) setState(() {});
  }

  Future<void> load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _client
            .from('products')
            .select(
                'product_id,name,inventory_quantity,inventory_unit,stock_quantity')
            .order('name'),
        _client
            .from('product_variants')
            .select(
                'variant_id,product_id,variant_name,unit_label,inventory_quantity_per_pack,is_active,sort_order')
            .eq('is_active', true)
            .order('sort_order')
            .order('created_at'),
        _client
            .from('inventory_purchases')
            .select(
                'id,product_id,variant_id,supplier_name,invoice_number,purchase_date,purchase_quantity,unit_cost,total_cost,notes,created_at')
            .order('created_at', ascending: false)
            .limit(100),
      ]);

      _products = List<Map<String, dynamic>>.from(results[0]);
      _variants = List<Map<String, dynamic>>.from(results[1]);
      _purchases = List<Map<String, dynamic>>.from(results[2]);

      if (_productId == null ||
          !_products.any((p) => p['product_id'].toString() == _productId)) {
        _productId =
            _products.isEmpty ? null : _products.first['product_id'].toString();
      }
      final options = _productVariants;
      if (_variantId == null ||
          !options.any((v) => v['variant_id'].toString() == _variantId)) {
        _variantId =
            options.isEmpty ? null : options.first['variant_id'].toString();
      }
    } catch (e) {
      _error = e is PostgrestException ? e.message : e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _selectProduct(String? id) {
    setState(() {
      _productId = id;
      final options = _productVariants;
      _variantId =
          options.isEmpty ? null : options.first['variant_id'].toString();
    });
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (selected != null && mounted) {
      setState(() => _purchaseDate = selected);
    }
  }

  Future<void> _savePurchase() async {
    final product = _product;
    final variant = _variant;
    final quantity = double.tryParse(_quantity.text.trim());
    final supplier = _supplier.text.trim();
    final costText = _unitCost.text.trim();
    final unitCost = costText.isEmpty ? null : double.tryParse(costText);

    if (product == null || variant == null) {
      _showMessage('Choose a product and an active purchase variant.', error: true);
      return;
    }
    if (quantity == null || quantity <= 0) {
      _showMessage('Enter a purchase quantity greater than zero.', error: true);
      return;
    }
    if (supplier.isEmpty) {
      _showMessage('Enter the supplier name.', error: true);
      return;
    }
    if (costText.isNotEmpty && (unitCost == null || unitCost < 0)) {
      _showMessage('Enter a valid purchase cost or leave it blank.', error: true);
      return;
    }

    setState(() => _saving = true);
    try {
      await _client.rpc('record_inventory_purchase', params: {
        'p_product_id': product['product_id'],
        'p_variant_id': variant['variant_id'],
        'p_quantity': quantity,
        'p_supplier_name': supplier,
        'p_invoice_number':
            _invoice.text.trim().isEmpty ? null : _invoice.text.trim(),
        'p_purchase_date': DateFormat('yyyy-MM-dd').format(_purchaseDate),
        'p_unit_cost': unitCost,
        'p_notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      });

      _quantity.clear();
      _supplier.clear();
      _invoice.clear();
      _unitCost.clear();
      _notes.clear();
      _purchaseDate = DateTime.now();
      await load();
      if (mounted) _showMessage('Purchase saved and stock updated.');
    } catch (e) {
      if (mounted) {
        _showMessage(
          e is PostgrestException ? e.message : e.toString(),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : _green,
      ),
    );
  }

  String _productName(String? id) {
    for (final item in _products) {
      if (item['product_id']?.toString() == id) {
        return item['name']?.toString() ?? 'Product';
      }
    }
    return 'Product';
  }

  String _variantName(String? id) {
    for (final item in _variants) {
      if (item['variant_id']?.toString() == id) {
        return item['variant_name']?.toString() ?? 'Variant';
      }
    }
    return 'Variant';
  }

  String _formatNumber(num? value) =>
      NumberFormat('#,##0.###').format(value ?? 0);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Purchases')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final product = _product;
    final variant = _variant;
    final stock = (product?['inventory_quantity'] as num?)?.toDouble() ?? 0;
    final unit = product?['inventory_unit']?.toString() ?? 'unit';
    final cost = double.tryParse(_unitCost.text.trim());

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Purchases'),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
          ),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.add_shopping_cart_outlined), text: 'Add New Purchase'),
              Tab(icon: Icon(Icons.history), text: 'Purchase History'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16, 16, 16, 28 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
          const Text(
            'Purchases',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          const Text(
            'Record supplier purchases and add the received quantity to inventory.',
            style: TextStyle(fontSize: 12, color: _muted),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.error_outline, color: Colors.red),
                title: const Text('Could not load purchase data'),
                subtitle: Text(_error!),
                trailing: IconButton(
                  onPressed: load,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'New purchase',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 13),
                  DropdownButtonFormField<String>(
                    value: _productId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Product',
                      border: OutlineInputBorder(),
                    ),
                    items: _products
                        .map((p) => DropdownMenuItem<String>(
                              value: p['product_id'].toString(),
                              child: Text(p['name']?.toString() ?? 'Product',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: _saving ? null : _selectProduct,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _variantId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Purchase variant',
                      border: OutlineInputBorder(),
                    ),
                    items: _productVariants
                        .map((v) => DropdownMenuItem<String>(
                              value: v['variant_id'].toString(),
                              child: Text(
                                '${v['variant_name']} · ${v['unit_label']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _variantId = value),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _quantity,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    enabled: !_saving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Quantity purchased',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _supplier,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    enabled: !_saving,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Supplier name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _invoice,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Invoice number (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: _saving ? null : _chooseDate,
                    borderRadius: BorderRadius.circular(12),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Purchase date',
                        border: OutlineInputBorder(),
                        suffixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      child: Text(DateFormat('d MMM yyyy').format(_purchaseDate)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _unitCost,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    enabled: !_saving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Purchase cost per selected variant ₹ (optional)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _notes,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    enabled: !_saving,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF2EC),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Current inventory: ${_formatNumber(stock)} $unit'),
                        const SizedBox(height: 4),
                        Text(
                          'This purchase adds: ${_formatNumber(_convertedQuantity)} $unit',
                          style: const TextStyle(
                              color: _green, fontWeight: FontWeight.w800),
                        ),
                        if (variant != null)
                          Text(
                            'Conversion: 1 ${variant['variant_name']} = '
                            '${_formatNumber((variant['inventory_quantity_per_pack'] as num?)?.toDouble())} $unit',
                            style: const TextStyle(fontSize: 11, color: _muted),
                          ),
                        if (cost != null && cost >= 0 &&
                            double.tryParse(_quantity.text.trim()) != null)
                          Text(
                            'Purchase total: ₹${NumberFormat('#,##0.00').format(cost * (double.tryParse(_quantity.text.trim()) ?? 0))}',
                            style: const TextStyle(fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 13),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _savePurchase,
                      icon: _saving
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.add_shopping_cart_outlined),
                      label: Text(_saving ? 'Saving purchase…' : 'Save purchase & update stock'),
                    ),
                  ),
                ],
              ),
            ),
          ),
                  ],
                ),
              ),
            ),
            RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
          Row(
            children: [
              const Expanded(
                child: Text('Purchase history',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
              Text('${_purchases.length} recent',
                  style: const TextStyle(fontSize: 11, color: _muted)),
            ],
          ),
          const SizedBox(height: 8),
          if (_purchases.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(22),
                child: Center(
                  child: Text('No purchases recorded yet.',
                      style: TextStyle(color: _muted)),
                ),
              ),
            )
          else
            ..._purchases.map((purchase) {
              final quantity =
                  (purchase['purchase_quantity'] as num?)?.toDouble() ?? 0;
              final total = (purchase['total_cost'] as num?)?.toDouble();
              final date = DateTime.tryParse(
                  purchase['purchase_date']?.toString() ?? '');
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF2EC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.inventory_2_outlined, color: _green),
                  ),
                  title: Text(
                    _productName(purchase['product_id']?.toString()),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    '${purchase['supplier_name']} · '
                    '${_variantName(purchase['variant_id']?.toString())} · '
                    '${_formatNumber(quantity)} · '
                    '${date == null ? '' : DateFormat('d MMM yyyy').format(date)}'
                    '${purchase['invoice_number'] == null ? '' : ' · Invoice ${purchase['invoice_number']}'}',
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                  trailing: total == null
                      ? const Text('—')
                      : Text(
                          '₹${NumberFormat('#,##0.00').format(total)}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                ),
              );
            }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

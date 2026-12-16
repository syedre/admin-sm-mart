import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PhysicalStoreBillingPage extends StatefulWidget {
  const PhysicalStoreBillingPage({super.key});

  @override
  State<PhysicalStoreBillingPage> createState() => _PhysicalStoreBillingPageState();
}

class _CartLine {
  _CartLine({
    required this.product,
    required this.variants,
    required this.selectedVariant,
    this.quantity = 1,
  }) {
    priceController.text = (selectedVariant['price'] ?? 0).toString();
  }

  final Map<String, dynamic> product;
  final List<Map<String, dynamic>> variants;
  Map<String, dynamic> selectedVariant;
  double quantity;
  final TextEditingController priceController = TextEditingController();

  double get price => double.tryParse(priceController.text.trim()) ?? 0;
  double get lineTotal => quantity * price;
  String get variantId => selectedVariant['variant_id'].toString();

  void selectVariant(Map<String, dynamic> variant) {
    selectedVariant = variant;
    priceController.text = (variant['price'] ?? 0).toString();
  }

  void dispose() => priceController.dispose();
}

class _PhysicalStoreBillingPageState extends State<PhysicalStoreBillingPage> {
  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  final List<_CartLine> _cart = [];
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  bool _saving = false;
  String _payment = 'cash';
  String _query = '';
  final Set<String> _addingProductIds = {};

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _search.dispose();
    for (final line in _cart) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProducts() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await _db
          .from('products')
          .select('product_id,name,price,unit,stock_quantity,inventory_quantity,is_active')
          .eq('is_active', true)
          .order('name');
      _products = List<Map<String, dynamic>>.from(rows);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load products: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addProduct(Map<String, dynamic> product) async {
    final productId = product['product_id'].toString();
    if (_addingProductIds.contains(productId)) return;
    setState(() => _addingProductIds.add(productId));

    try {
      final rows = await _db
          .from('product_variants')
          .select('variant_id,product_id,variant_name,unit_label,price,mrp,inventory_quantity_per_pack,is_active,sort_order')
          .eq('product_id', productId)
          .eq('is_active', true)
          .order('sort_order');

      final variants = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;

      if (variants.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${product['name']} has no active variant and cannot be billed.')),
        );
        return;
      }

      // A separate cart line is maintained for each selected variant.
      if (variants.length == 1) {
        _insertOrIncrementLine(product, variants, variants.first);
      } else {
        await _chooseVariant(product, variants);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load variants: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _addingProductIds.remove(productId));
    }
  }

  Future<void> _chooseVariant(
    Map<String, dynamic> product,
    List<Map<String, dynamic>> variants,
  ) async {
    Map<String, dynamic>? selected = variants.first;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Select ${product['name']} variant'),
          content: DropdownButtonFormField<Map<String, dynamic>>(
            value: selected,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Variant'),
            items: variants.map((variant) {
              final name = variant['variant_name'] ?? variant['unit_label'] ?? 'Variant';
              final unit = variant['unit_label'] ?? '';
              final price = (variant['price'] as num?)?.toStringAsFixed(2) ?? '0.00';
              return DropdownMenuItem(
                value: variant,
                child: Text('$name · $unit · ₹$price', overflow: TextOverflow.ellipsis),
              );
            }).toList(),
            onChanged: (value) => setDialogState(() => selected = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected == null
                  ? null
                  : () => Navigator.pop(dialogContext, selected),
              child: const Text('Add to bill'),
            ),
          ],
        ),
      ),
    );

    if (result != null && mounted) {
      _insertOrIncrementLine(product, variants, result);
    }
  }

  void _insertOrIncrementLine(
    Map<String, dynamic> product,
    List<Map<String, dynamic>> variants,
    Map<String, dynamic> variant,
  ) {
    final variantId = variant['variant_id'].toString();
    final existing = _cart.where((line) => line.variantId == variantId);
    if (existing.isNotEmpty) {
      setState(() => existing.first.quantity += 1);
      return;
    }

    final line = _CartLine(
      product: product,
      variants: variants,
      selectedVariant: variant,
    );
    setState(() => _cart.add(line));
  }

  double get _total =>
      _cart.fold(0, (sum, line) => sum + line.lineTotal);

  String _money(num value) => '₹${value.toStringAsFixed(2)}';

  double _available(Map<String, dynamic> product) =>
      ((product['inventory_quantity'] ?? product['stock_quantity'] ?? 0) as num).toDouble();

  void _removeLine(_CartLine line) {
    setState(() => _cart.remove(line));
    line.dispose();
  }

  Future<void> _saveSale() async {
    if (_cart.isEmpty || _saving) return;

    for (final line in _cart) {
      if (line.quantity <= 0 ||
          !line.quantity.isFinite ||
          line.price < 0 ||
          !line.price.isFinite ||
          line.priceController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid quantity and price for every item.')),
        );
        return;
      }
      final conversion = line.selectedVariant['inventory_quantity_per_pack'];
      if (conversion is! num || conversion <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${line.product['name']} has an invalid stock conversion.')),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final response = await _db.rpc(
        'create_physical_store_sale',
        params: {
          'p_payment_method': _payment,
          'p_items': _cart.map((line) => {
                'product_id': line.product['product_id'],
                'variant_id': line.variantId,
                'quantity': line.quantity,
                'unit_price': line.price,
              }).toList(),
        },
      );

      final result = (response as List).first as Map;
      final number = result['sale_number'];
      final total = (result['total'] as num).toDouble();

      if (!mounted) return;
      for (final line in _cart) {
        line.dispose();
      }
      setState(() => _cart.clear());
      await _loadProducts();
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bill created'),
          content: Text('Sale #$number\nTotal: ${_money(total)}\nStock has been updated.'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        final message = e is PostgrestException ? e.message : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildCartLine(_CartLine line) {
    final variant = line.selectedVariant;
    final variantName = variant['variant_name'] ?? variant['unit_label'] ?? 'Variant';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.product['name'] ?? 'Product',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove item',
                  onPressed: () => _removeLine(line),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (line.variants.length > 1)
              DropdownButtonFormField<Map<String, dynamic>>(
                value: line.selectedVariant,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Variant'),
                items: line.variants.map((item) {
                  final name = item['variant_name'] ?? item['unit_label'] ?? 'Variant';
                  final unit = item['unit_label'] ?? '';
                  return DropdownMenuItem(
                    value: item,
                    child: Text('$name · $unit', overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value == null) return;
                        final alreadyInCart = _cart.any(
                          (other) => !identical(other, line) && other.variantId == value['variant_id'].toString(),
                        );
                        if (alreadyInCart) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('That variant is already in the bill. Update its existing line instead.')),
                          );
                          return;
                        }
                        setState(() => line.selectVariant(value));
                      },
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '$variantName · ${variant['unit_label'] ?? ''}',
                  style: const TextStyle(color: Colors.black54),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('quantity-${line.variantId}'),
                    initialValue: line.quantity.toString(),
                    decoration: const InputDecoration(labelText: 'Quantity'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (value) {
                      final quantity = double.tryParse(value);
                      if (quantity != null && quantity > 0 && quantity.isFinite) {
                        setState(() => line.quantity = quantity);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: line.priceController,
                    decoration: const InputDecoration(labelText: 'Price per unit ₹'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Line total: ${_money(line.lineTotal)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final products = _products
        .where((product) => (product['name'] ?? '').toString().toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 760;
        final catalogue = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search products',
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else
              Expanded(
                child: products.isEmpty
                    ? const Center(child: Text('No matching products.'))
                    : ListView.builder(
                        itemCount: products.length,
                        itemBuilder: (context, index) {
                          final product = products[index];
                          final productId = product['product_id'].toString();
                          final adding = _addingProductIds.contains(productId);
                          return Card(
                            child: ListTile(
                              title: Text(
                                product['name'] ?? 'Product',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${product['unit'] ?? ''} · Stock: ${_available(product)} · Catalogue price ${_money((product['price'] as num?) ?? 0)}',
                              ),
                              trailing: adding
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : IconButton(
                                      onPressed: () => _addProduct(product),
                                      icon: const Icon(Icons.add_circle, color: Color(0xFF246B45)),
                                    ),
                            ),
                          );
                        },
                      ),
              ),
          ],
        );

        final bill = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Current bill',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _cart.isEmpty
                  ? const Center(child: Text('Add products to start a bill.'))
                  : ListView(children: _cart.map(_buildCartLine).toList()),
            ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('TOTAL', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text(
                  _money(_total),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF246B45),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _payment,
              decoration: const InputDecoration(labelText: 'Payment method'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: _saving ? null : (value) => setState(() => _payment = value ?? 'cash'),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving || _cart.isEmpty ? null : _saveSale,
              icon: const Icon(Icons.check_circle_outline),
              label: Text(_saving ? 'Creating bill…' : 'Create bill'),
            ),
          ],
        );

        if (wide) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: catalogue),
                const SizedBox(width: 18),
                Expanded(flex: 2, child: bill),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Expanded(flex: 3, child: catalogue),
              const SizedBox(height: 14),
              Expanded(flex: 4, child: bill),
            ],
          ),
        );
      },
    );
  }
}

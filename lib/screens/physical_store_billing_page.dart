import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/physical_store_receipt.dart';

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
  }) {
    priceController.text = (selectedVariant['price'] ?? 0).toString();
  }

  final Map<String, dynamic> product;
  final List<Map<String, dynamic>> variants;
  Map<String, dynamic> selectedVariant;
  double quantity = 1;
  final TextEditingController priceController = TextEditingController();

  String get variantId => selectedVariant['variant_id'].toString();
  double get price => double.tryParse(priceController.text.trim()) ?? 0;
  double get lineTotal => quantity * price;

  void selectVariant(Map<String, dynamic> variant) {
    selectedVariant = variant;
    priceController.text = (variant['price'] ?? 0).toString();
  }

  void dispose() => priceController.dispose();
}

class _PhysicalStoreBillingPageState extends State<PhysicalStoreBillingPage> {
  static const _green = Color(0xFF246B45);
  static const _ink = Color(0xFF17231C);
  static const _muted = Color(0xFF718078);
  static const _line = Color(0xFFE5EBE6);

  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  final List<_CartLine> _cart = [];
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  bool _saving = false;
  String _payment = 'cash';
  String _query = '';
  final Set<String> _addingProductIds = {};
  VoidCallback? _drawerRefresh;
  bool _cartDrawerOpen = false;

  void _refreshUi() {
    if (mounted) setState(() {});
    _drawerRefresh?.call();
  }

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
      } else {
        await _configureProduct(product, variants);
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


  Future<void> _configureProduct(
    Map<String, dynamic> product,
    List<Map<String, dynamic>> variants,
  ) async {
    Map<String, dynamic>? selected = variants.first;
    final quantityController = TextEditingController(text: '1');
    final priceController = TextEditingController(
      text: ((selected['price'] as num?) ?? 0).toString(),
    );
    double quantity = 1;
    double price = (selected['price'] as num?)?.toDouble() ?? 0;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(product['name']?.toString() ?? 'Add product'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (variants.length > 1) ...[
                    DropdownButtonFormField<Map<String, dynamic>>(
                      value: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Pack / variant', isDense: true),
                      items: variants.map((variant) {
                        final name = variant['variant_name'] ?? variant['unit_label'] ?? 'Variant';
                        final unit = variant['unit_label'] ?? '';
                        final variantPrice = (variant['price'] as num?)?.toStringAsFixed(2) ?? '0.00';
                        return DropdownMenuItem(
                          value: variant,
                          child: Text('$name · $unit · ₹$variantPrice', overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() {
                          selected = value;
                          price = (value['price'] as num?)?.toDouble() ?? 0;
                          priceController.text = price.toString();
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                  ] else ...[
                    Text(
                      '${selected?['variant_name'] ?? 'Variant'} · ${selected?['unit_label'] ?? ''}',
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: quantityController,
                          decoration: const InputDecoration(labelText: 'Quantity', isDense: true, border: OutlineInputBorder()),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (value) => setDialogState(() {
                            quantity = double.tryParse(value) ?? 0;
                          }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: priceController,
                          decoration: const InputDecoration(labelText: 'Unit price (₹)', isDense: true, border: OutlineInputBorder()),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (value) => setDialogState(() {
                            price = double.tryParse(value) ?? 0;
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(color: const Color(0xFFF4F8F4), borderRadius: BorderRadius.circular(9)),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Line total', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
                        Text(
                          _money((quantity > 0 && quantity.isFinite ? quantity : 0) *
                              (price >= 0 && price.isFinite ? price : 0)),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _green),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(
              onPressed: selected == null || quantity <= 0 || !quantity.isFinite ||
                  price < 0 || !price.isFinite || quantityController.text.trim().isEmpty ||
                  priceController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, {
                      'variant': selected,
                      'quantity': quantity,
                      'price': price,
                    }),
              child: const Text('Add to bill'),
            ),
          ],
        ),
      ),
    );

    quantityController.dispose();
    priceController.dispose();
    if (result != null && mounted) {
      _insertOrIncrementLine(
        product,
        variants,
        result['variant'] as Map<String, dynamic>,
        result['quantity'] as double,
        result['price'] as double,
      );
    }
  }

  void _insertOrIncrementLine(
    Map<String, dynamic> product,
    List<Map<String, dynamic>> variants,
    Map<String, dynamic> variant,
    double quantity,
    double price,
  ) {
    final variantId = variant['variant_id'].toString();
    final existing = _cart.where((line) => line.variantId == variantId);
    if (existing.isNotEmpty) {
      existing.first
        ..quantity += quantity
        ..priceController.text = price.toString();
      _refreshUi();
      return;
    }
    final line = _CartLine(product: product, variants: variants, selectedVariant: variant);
    line
      ..quantity = quantity
      ..priceController.text = price.toString();
    _cart.add(line);
    _refreshUi();
  }

  double get _total => _cart.fold(0, (sum, line) => sum + line.lineTotal);
  String _money(num value) => '₹${value.toStringAsFixed(2)}';

  double _available(Map<String, dynamic> product) {
    final value = product['inventory_quantity'] ?? product['stock_quantity'] ?? 0;
    return value is num ? value.toDouble() : 0;
  }

  void _removeLine(_CartLine line) {
    _cart.remove(line);
    line.dispose();
    _refreshUi();
  }

  Future<void> _saveSale() async {
    if (_cart.isEmpty || _saving) return;
    for (final line in _cart) {
      if (line.quantity <= 0 || !line.quantity.isFinite ||
          line.price < 0 || !line.price.isFinite ||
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
      final receiptData = <String, dynamic>{
        'sale_number': number,
        'total': total,
        'payment_method': _payment,
        'created_at': DateTime.now().toIso8601String(),
        'items': _cart.map((line) => <String, dynamic>{
          'product_name': line.product['name']?.toString() ?? 'Product',
          'product_unit': line.selectedVariant['unit_label']?.toString() ?? '',
          'quantity': line.quantity,
          'unit_price': line.price,
          'line_total': line.lineTotal,
        }).toList(),
      };
      if (!mounted) return;
      for (final line in _cart) {
        line.dispose();
      }
      _cart.clear();
      _refreshUi();
      await _loadProducts();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          var printing = false;
          return StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Bill created'),
              content: Text('Sale #$number\nTotal: ${_money(total)}\nStock has been updated.'),
              actions: [
                TextButton(
                  onPressed: printing ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Done'),
                ),
                FilledButton.icon(
                  onPressed: printing ? null : () async {
                    setDialogState(() => printing = true);
                    try {
                      await PhysicalStoreReceipt.printSale(receiptData);
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(content: Text('Receipt sent to TVS printer.')),
                        );
                      }
                    } catch (error) {
                      if (dialogContext.mounted) {
                        setDialogState(() => printing = false);
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(content: Text('Receipt printing failed: $error')),
                        );
                      }
                    }
                  },
                  icon: printing
                      ? const SizedBox(width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.print_outlined),
                  label: Text(printing ? 'Printing…' : 'Print Receipt'),
                ),
              ],
            ),
          );
        },
      );
      // Return to the product catalogue after the success message is dismissed.
      if (mounted && _cartDrawerOpen) Navigator.of(context).pop();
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

  Widget _sectionHeading(String title, String subtitle, {Widget? trailing}) {
    return Row(
      children: [
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 12, color: _muted)),
          ],
        )),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _productTile(Map<String, dynamic> product) {
    final productId = product['product_id'].toString();
    final adding = _addingProductIds.contains(productId);
    final stock = _available(product);
    final price = (product['price'] as num?) ?? 0;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: adding ? null : () => _addProduct(product),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 3),
          decoration: BoxDecoration(
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: stock > 0 ? const Color(0xFFEAF4ED) : const Color(0xFFFFF0E8),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  stock > 0 ? 'Stock: ${stock.toStringAsFixed(stock % 1 == 0 ? 0 : 2)}' : 'Out of stock',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                    color: stock > 0 ? _green : const Color(0xFFB45309)),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                product['name']?.toString() ?? 'Product',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 1.15, fontWeight: FontWeight.w700, color: _ink),
              ),
              const SizedBox(height: 4),
              Text('${product['unit'] ?? ''}', maxLines: 1,
                style: const TextStyle(fontSize: 10, color: _muted)),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(child: Text(_money(price),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _green))),
                  if (adding)
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    const Icon(Icons.add_circle, size: 22, color: _green),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cartLine(_CartLine line) {
    final variant = line.selectedVariant;
    final variantLabel = '${variant['variant_name'] ?? 'Variant'} · ${variant['unit_label'] ?? ''}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(line.product['name']?.toString() ?? 'Product',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink))),
            Text(_money(line.lineTotal), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              tooltip: 'Remove',
              onPressed: _saving ? null : () => _removeLine(line),
              icon: const Icon(Icons.close, size: 17, color: _muted),
            ),
          ]),
          if (line.variants.length > 1)
            DropdownButtonFormField<Map<String, dynamic>>(
              value: line.selectedVariant,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Variant', contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 7)),
              items: line.variants.map((item) => DropdownMenuItem(
                value: item,
                child: Text('${item['variant_name'] ?? item['unit_label'] ?? 'Variant'} · ${item['unit_label'] ?? ''}',
                  overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: _saving ? null : (value) {
                if (value == null) return;
                final duplicate = _cart.any((other) => !identical(other, line) && other.variantId == value['variant_id'].toString());
                if (duplicate) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('That variant is already in the bill.')),
                  );
                  return;
                }
                line.selectVariant(value);
                _refreshUi();
              },
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(variantLabel, style: const TextStyle(fontSize: 11, color: _muted)),
            ),
          const SizedBox(height: 5),
          Row(children: [
            Expanded(child: SizedBox(height: 39, child: TextFormField(
              key: ValueKey('qty-${line.variantId}'),
              initialValue: line.quantity.toString(),
              decoration: const InputDecoration(labelText: 'Qty', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 8)),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onEditingComplete: () => FocusManager.instance.primaryFocus?.unfocus(),
              onFieldSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (value) {
                final quantity = double.tryParse(value);
                if (quantity != null && quantity > 0 && quantity.isFinite) {
                  line.quantity = quantity;
                  _refreshUi();
                }
              },
            ))),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: SizedBox(height: 39, child: TextField(
              controller: line.priceController,
              decoration: const InputDecoration(labelText: 'Rate ₹', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 8)),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onEditingComplete: () => FocusManager.instance.primaryFocus?.unfocus(),
              onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (_) => _refreshUi(),
            ))),
          ]),
        ],
      ),
    );
  }

  Widget _buildCatalogue(bool compact) {
    final filtered = _products.where((product) =>
      (product['name'] ?? '').toString().toLowerCase().contains(_query.toLowerCase())).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading('Products', '${filtered.length} products available',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: 'Previous bills',
              onPressed: _showPreviousBills,
              icon: const Icon(Icons.history, color: _green),
            ),
            IconButton(
              tooltip: 'Open current bill',
              onPressed: _cart.isEmpty ? null : _showCartDrawer,
              icon: Badge(
                label: Text('${_cart.length}'),
                isLabelVisible: _cart.isNotEmpty,
                child: const Icon(Icons.shopping_cart_outlined, color: _green),
              ),
            ),
            IconButton(
              tooltip: 'Refresh products',
              onPressed: _loading ? null : _loadProducts,
              icon: const Icon(Icons.refresh, color: _green),
            ),
          ])),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: 'Search by product name…',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _query.isEmpty ? null : IconButton(
              onPressed: () { _search.clear(); setState(() => _query = ''); },
              icon: const Icon(Icons.close, size: 18),
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: _line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: _line)),
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _loading
            ? const Center(child: CircularProgressIndicator())
            : filtered.isEmpty
              ? const Center(child: Text('No matching products.'))
              : LayoutBuilder(builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 1000 ? 5
                    : constraints.maxWidth >= 720 ? 4 : 3;
                  final ratio = constraints.maxWidth >= 1000 ? 1.15
                    : constraints.maxWidth >= 720 ? 1.05 : 0.92;
                  return GridView.builder(
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: filtered.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 9,
                      mainAxisSpacing: 9,
                      childAspectRatio: ratio,
                    ),
                    itemBuilder: (context, index) => _productTile(filtered[index]),
                  );
                }),
        ),
      ],
    );
  }

  Widget _buildBill() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading('Current bill', '${_cart.length} line items',
          trailing: TextButton.icon(
            onPressed: _cart.isEmpty || _saving ? null : () {
              for (final line in _cart) { line.dispose(); }
              _cart.clear();
              _refreshUi();
            },
            icon: const Icon(Icons.delete_sweep_outlined, size: 17),
            label: const Text('Clear'),
          )),
        const SizedBox(height: 7),
        Expanded(
          child: _cart.isEmpty
            ? Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFFF7FAF7), borderRadius: BorderRadius.circular(12)),
                child: const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.shopping_cart_outlined, size: 34, color: Color(0xFF9AA89F)),
                  SizedBox(height: 8),
                  Text('Tap a product to add it here', style: TextStyle(color: _muted, fontSize: 12)),
                ]),
              )
            : ListView.builder(
                itemCount: _cart.length,
                itemBuilder: (context, index) => _cartLine(_cart[index]),
              ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF4F8F4), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('TOTAL', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
              Text(_money(_total), style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: _green)),
            ]),
            const SizedBox(height: 9),
            DropdownButtonFormField<String>(
              value: _payment,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Payment method', contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9)),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: _saving ? null : (value) { _payment = value ?? 'cash'; _refreshUi(); },
            ),
            const SizedBox(height: 9),
            SizedBox(width: double.infinity, height: 46,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _green),
                onPressed: _saving || _cart.isEmpty ? null : _saveSale,
                icon: _saving
                  ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.receipt_long),
                label: Text(_saving ? 'Creating bill…' : 'Complete sale'),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Future<void> _showCartDrawer() async {
    if (_cartDrawerOpen) return;
    _cartDrawerOpen = true;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close current bill',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenWidth = MediaQuery.sizeOf(dialogContext).width;
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.white,
            elevation: 20,
            child: SizedBox(
              width: screenWidth < 560 ? screenWidth : 460,
              height: double.infinity,
              child: SafeArea(
                child: StatefulBuilder(
                  builder: (context, setDrawerState) {
                    _drawerRefresh = () {
                      if (dialogContext.mounted) setDrawerState(() {});
                    };
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(children: [
                        Row(children: [
                          const Expanded(child: Text('Current bill', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                          IconButton(
                            tooltip: 'Close bill drawer',
                            onPressed: () => Navigator.pop(dialogContext),
                            icon: const Icon(Icons.close),
                          ),
                        ]),
                        const Divider(height: 1),
                        const SizedBox(height: 10),
                        Expanded(child: _buildBill()),
                      ]),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final slide = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);
        return SlideTransition(position: slide, child: child);
      },
    );
    _drawerRefresh = null;
    _cartDrawerOpen = false;
    if (mounted) setState(() {});
  }

  Future<void> _showSaleDetails(Map<String, dynamic> sale) async {
    try {
      final rows = await _db.from('physical_store_sale_items')
          .select('product_name,product_unit,quantity,unit_price,line_total')
          .eq('sale_id', sale['id'])
          .order('product_name');
      final items = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;

      var printing = false;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Bill #${sale['sale_number']}'),
            content: SizedBox(
              width: MediaQuery.sizeOf(context).width < 460 ? MediaQuery.sizeOf(context).width * 0.82 : 420,
              height: 460,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${sale['created_at'] ?? ''}'),
                const SizedBox(height: 8),
                Flexible(child: ListView(
                  shrinkWrap: true,
                  children: items.map((item) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(item['product_name']?.toString() ?? 'Product'),
                    subtitle: Text('${item['quantity']} ${item['product_unit'] ?? ''} × ${_money((item['unit_price'] as num?) ?? 0)}'),
                    trailing: Text(_money((item['line_total'] as num?) ?? 0)),
                  )).toList(),
                )),
                const Divider(),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('Paid by: ${(sale['payment_method'] ?? '').toString().toUpperCase()}'),
                  Text(_money((sale['total'] as num?) ?? 0), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                ]),
              ]),
            ),
            actions: [
              TextButton(
                onPressed: printing ? null : () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              FilledButton.icon(
                onPressed: printing ? null : () async {
                  setDialogState(() => printing = true);
                  try {
                    await PhysicalStoreReceipt.printSale({
                      'sale_number': sale['sale_number'],
                      'total': sale['total'],
                      'payment_method': sale['payment_method'],
                      'created_at': sale['created_at'],
                      'items': items,
                    });
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        const SnackBar(content: Text('Receipt sent to TVS printer.')),
                      );
                    }
                  } catch (error) {
                    if (dialogContext.mounted) {
                      setDialogState(() => printing = false);
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(content: Text('Receipt printing failed: $error')),
                      );
                    }
                  }
                },
                icon: printing
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.print_outlined),
                label: Text(printing ? 'Printing…' : 'Print Receipt'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load bill details: $e')),
      );
    }
  }

  Future<void> _showPreviousBills() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: SizedBox(
          width: MediaQuery.sizeOf(dialogContext).width < 660 ? MediaQuery.sizeOf(dialogContext).width * 0.92 : 620,
          height: MediaQuery.sizeOf(dialogContext).height * 0.82,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(children: [
              Row(children: [
                const Expanded(child: Text('Previous bills', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close)),
              ]),
              const Divider(),
              Expanded(
                child: FutureBuilder<dynamic>(
                  future: _db.from('physical_store_sales').select('id,sale_number,total,payment_method,created_at')
                      .order('created_at', ascending: false).limit(100),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) return Center(child: Text('Could not load previous bills: ${snapshot.error}'));
                    final bills = List<Map<String, dynamic>>.from(snapshot.data ?? []);
                    if (bills.isEmpty) return const Center(child: Text('No physical-store bills yet.'));
                    return ListView.separated(
                      itemCount: bills.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final sale = bills[index];
                        final created = DateTime.tryParse(sale['created_at']?.toString() ?? '');
                        return ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.receipt_long_outlined)),
                          title: Text('Bill #${sale['sale_number']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${created?.toLocal().toString().substring(0, 16) ?? 'Date unavailable'} · ${(sale['payment_method'] ?? '').toString().toUpperCase()}'),
                          trailing: Text(_money((sale['total'] as num?) ?? 0), style: const TextStyle(fontWeight: FontWeight.w800)),
                          onTap: () => _showSaleDetails(sale),
                        );
                      },
                    );
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildCartSummaryBar() {
    return Material(
      color: Colors.white,
      elevation: 10,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_cart.length} items', style: const TextStyle(fontSize: 11, color: _muted)),
                Text(_money(_total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: _green)),
              ],
            )),
            OutlinedButton.icon(
              onPressed: _cart.isEmpty ? null : _showCartDrawer,
              icon: const Icon(Icons.shopping_cart_outlined, size: 18),
              label: const Text('View bill'),
            ),
            const SizedBox(width: 9),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green),
              onPressed: _cart.isEmpty || _saving ? null : _showCartDrawer,
              child: const Text('Checkout'),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF7F9F7),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Column(children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)),
            child: _buildCatalogue(false),
          ),
        ),
        const SizedBox(height: 8),
        _buildCartSummaryBar(),
      ]),
    );
  }
}

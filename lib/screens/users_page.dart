import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _brandGreen = Color(0xFF246B45);
const _muted = Color(0xFF68736B);

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  bool _loading = true;
  String? _error;
  String _search = '';
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await Supabase.instance.client.functions.invoke('admin-list-users');
      final data = response.data;
      if (data is! Map || data['users'] is! List) {
        throw const FormatException('The users service returned an unexpected response.');
      }

      final users = List<Map<String, dynamic>>.from(
        (data['users'] as List).map((item) => Map<String, dynamic>.from(item as Map)),
      );
      users.sort((a, b) {
        final aDate = DateTime.tryParse(a['created_at']?.toString() ?? '');
        final bDate = DateTime.tryParse(b['created_at']?.toString() ?? '');
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        return bDate.compareTo(aDate);
      });
      _users = users;
    } catch (error) {
      _error = error is FunctionException
          ? (error.reasonPhrase ?? error.toString())
          : error.toString();
    }

    if (mounted) setState(() => _loading = false);
  }

  String _registeredAt(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return 'Date unavailable';
    return DateFormat('d MMM yyyy · h:mm a').format(date.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.trim().toLowerCase();
    final filtered = _users.where((user) {
      final phone = user['phone']?.toString() ?? '';
      return phone.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Authenticated users', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('Customer accounts registered in SM mart', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh users',
            onPressed: _loading ? null : _loadUsers,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: _loading && _users.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadUsers,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  if (_error != null)
                    Card(
                      color: const Color(0xFFFFF1F0),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Could not load authenticated users',
                                style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFB42318))),
                            const SizedBox(height: 5),
                            Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _loadUsers,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Try again'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(color: const Color(0xFFE8F2EB), borderRadius: BorderRadius.circular(13)),
                            child: const Icon(Icons.people_alt_outlined, color: _brandGreen),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${_users.length}', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                                const Text('Total authenticated users', style: TextStyle(fontSize: 12, color: _muted)),
                              ],
                            ),
                          ),
                          if (_loading)
                            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    onChanged: (value) => setState(() => _search = value),
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Search mobile number',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: Text('Registered customers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                      Text('${filtered.length} shown', style: const TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ),
                  const SizedBox(height: 7),
                  if (filtered.isEmpty && _error == null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            _users.isEmpty ? 'No authenticated users were found.' : 'No users match this mobile number.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _muted),
                          ),
                        ),
                      ),
                    ),
                  ...filtered.map((user) {
                    final phone = user['phone']?.toString();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(color: const Color(0xFFE8F2EB), borderRadius: BorderRadius.circular(12)),
                          child: const Icon(Icons.phone_iphone_rounded, color: _brandGreen, size: 20),
                        ),
                        title: Text(
                          phone == null || phone.isEmpty ? 'Mobile number unavailable' : phone,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Registered · ${_registeredAt(user['created_at'])}',
                            style: const TextStyle(fontSize: 11, color: _muted),
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  const Text(
                    'Registration dates are shown in your device’s local time.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: _muted),
                  ),
                ],
              ),
            ),
    );
  }
}

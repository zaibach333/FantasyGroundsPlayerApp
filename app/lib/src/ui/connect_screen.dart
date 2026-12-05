import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../connection.dart';
import '../discovery.dart';

/// Find the host's companion on the LAN (or type its address), name this
/// device, and enter the pairing PIN the first time.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.link});
  final TableLink link;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final _name = TextEditingController(text: widget.link.deviceName);
  late final _address = TextEditingController(text: _startAddress());
  final _pin = TextEditingController();

  /// The last table; in a browser, first the companion that served this page.
  String _startAddress() {
    final last = widget.link.settings.lastAddress;
    if (last.isNotEmpty || !kIsWeb || Uri.base.host.isEmpty) return last;
    return '${Uri.base.host}:${Uri.base.port}';
  }
  List<FoundServer> _found = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    final found = await discoverServers();
    if (!mounted) return;
    setState(() {
      _found = found;
      _searching = false;
    });
  }

  void _connect(String address) {
    if (address.trim().isEmpty) return;
    widget.link.connect(address.trim(), name: _name.text);
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    final theme = Theme.of(context);
    final busy = link.state == LinkState.connecting;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(Icons.casino_outlined, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 8),
                Text('FGUTableLink', textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
                Text('Your character sheet, linked to the GM\'s Fantasy Grounds',
                    textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 24),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                      labelText: 'This device\'s name', hintText: 'e.g. Sam\'s tablet', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                if (link.rejoining) _rejoinCard(context)
                else if (link.state == LinkState.needPin) _pinCard(context) else ...[
                  Row(children: [
                    Text('Games on this network', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    _searching
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : IconButton(onPressed: _search, icon: const Icon(Icons.refresh), tooltip: 'Search again'),
                  ]),
                  if (_found.isEmpty && !_searching)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('None found. Make sure FGUTableLink-Companion is running on the GM\'s computer '
                          'and this device is on the same Wi-Fi, or enter the address it shows.'),
                    ),
                  for (final s in _found)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.computer),
                        title: Text(s.name),
                        subtitle: Text(s.address),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: busy ? null : () => _connect(s.address),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _address,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                            labelText: 'Or enter address', hintText: '192.168.1.20:8765', border: OutlineInputBorder()),
                        onSubmitted: _connect,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: busy ? null : () => _connect(_address.text), child: const Text('Connect')),
                  ]),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: link.settings.stayConnected,
                  onChanged: link.setStayConnected,
                  title: const Text('Stay connected'),
                  subtitle: const Text('Rejoin by itself after a drop-out or when the app opens again, '
                      'and take back your characters'),
                ),
                const SizedBox(height: 8),
                if (busy) const LinearProgressIndicator(),
                if (link.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(link.lastError!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rejoinCard(BuildContext context) {
    final link = widget.link;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.sync),
        title: Text('Rejoining ${link.serverName.isEmpty ? link.address : link.serverName}…'),
        subtitle: const Text("Keeps trying until the GM's computer answers."),
        trailing: TextButton(onPressed: link.disconnect, child: const Text('Stop')),
      ),
    );
  }

  Widget _pinCard(BuildContext context) {
    final link = widget.link;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pair with ${link.serverName.isEmpty ? link.address : link.serverName}',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Enter the PIN shown in the FGUTableLink-Companion window on the GM\'s computer. '
              'You only need to do this once.'),
          const SizedBox(height: 12),
          TextField(
            controller: _pin,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: InputDecoration(
                labelText: 'PIN', border: const OutlineInputBorder(), errorText: link.pinError),
            onSubmitted: link.submitPin,
          ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: link.disconnect, child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton(onPressed: () => link.submitPin(_pin.text), child: const Text('Pair')),
          ]),
        ]),
      ),
    );
  }
}

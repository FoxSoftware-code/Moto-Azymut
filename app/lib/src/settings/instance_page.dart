import 'package:flutter/material.dart';

import '../data/http_transport_impl.dart';
import '../data/instance_config.dart';

/// Podanie adresu instancji. Pierwszy ekran przy starcie i jedyne miejsce,
/// w którym aplikacja dowiaduje się, z czym rozmawia — żadnego serwera
/// nie ma wpisanego w kod.
class InstancePage extends StatefulWidget {
  const InstancePage({
    super.key,
    required this.transport,
    this.initialUrl,
    required this.onConnected,
  });

  final HttpClientTransport transport;
  final Uri? initialUrl;
  final void Function(InstanceConfig config) onConnected;

  @override
  State<InstancePage> createState() => _InstancePageState();
}

class _InstancePageState extends State<InstancePage> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialUrl?.toString() ?? '');
  bool _busy = false;
  String? _error;
  InstanceConfig? _probed;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _probe() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    var uri = Uri.tryParse(raw.startsWith('http') ? raw : 'http://$raw');
    if (uri == null || uri.host.isEmpty) {
      setState(() => _error = 'To nie wygląda na adres instancji.');
      return;
    }
    uri = uri.replace(path: uri.path.replaceAll(RegExp(r'/+$'), ''));

    setState(() {
      _busy = true;
      _error = null;
      _probed = null;
    });
    try {
      final reply = await widget.transport
          .get(uri.replace(path: '${uri.path}/instance.json'));
      if (!reply.ok) {
        throw StateError('HTTP ${reply.statusCode}');
      }
      final config = InstanceConfig.fromJson(uri, reply.body);
      if (!mounted) return;
      setState(() => _probed = config);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Nie udało się połączyć: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final probed = _probed;
    return Scaffold(
      appBar: AppBar(title: const Text('Instancja')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Podaj adres swojej instancji. Aplikacja nie ma domyślnego '
            'serwera — postaw własny (docker compose) albo wpisz publiczny, '
            'któremu ufasz.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Adres instancji',
              hintText: 'http://192.168.1.10:8080',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _probe(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _probe,
            icon: _busy
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_find),
            label: const Text('Sprawdź połączenie'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (probed != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(probed.name, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text('Region: ${probed.region ?? 'nieznany'}'),
                    // Data danych jest istotna produktowo: po niej widać,
                    // czy instancja jest utrzymywana.
                    Text('Dane z dnia: ${probed.dataBuilt ?? 'brak informacji'}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final e in probed.capabilities.entries)
                          Chip(
                            label: Text(e.key),
                            avatar: Icon(
                              e.value ? Icons.check : Icons.close,
                              size: 16,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(probed.attribution,
                        style: Theme.of(context).textTheme.labelSmall),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => widget.onConnected(probed),
                      child: const Text('Używaj tej instancji'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

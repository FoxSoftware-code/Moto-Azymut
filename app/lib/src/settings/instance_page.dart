import 'package:flutter/material.dart';

import '../data/http_transport_impl.dart';
import '../data/instance_compatibility.dart';
import '../data/instance_config.dart';
import '../text/pl_phrases.dart';
import '../ui/ui.dart';

/// Podanie adresu instancji. Pierwszy ekran przy starcie i jedyne miejsce,
/// w którym aplikacja dowiaduje się, z czym rozmawia — żadnego serwera
/// nie ma wpisanego w kod.
class InstancePage extends StatefulWidget {
  const InstancePage({
    super.key,
    required this.transport,
    this.initialUrl,
    this.note,
    required this.onConnected,
    this.onUseCached,
  });

  final HttpClientTransport transport;
  final Uri? initialUrl;

  /// Powód, dla którego stoimy tutaj mimo zapamiętanego adresu — np. gdy
  /// automatyczne połączenie przy starcie nie doszło do skutku. Bez tego
  /// ekran wygląda dokładnie jak pierwsze uruchomienie i nie wiadomo,
  /// czy to awaria, czy tak ma być.
  final String? note;

  final void Function(InstanceConfig config) onConnected;

  /// Wejście na zapamiętany opis instancji, bez pytania serwera. `null`, gdy
  /// nie ma czego odtworzyć. To jest wyjście z tego ekranu dla kogoś, kto
  /// stoi poza zasięgiem z pobranym regionem w telefonie.
  final VoidCallback? onUseCached;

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

  String? _compatibilityBanner(InstanceConfig config) =>
      switch (InstanceCompatibility(config).status) {
        ApiCompatibility.serverTooOld =>
          PlStatusPhrases.instanceOlderThanApp,
        ApiCompatibility.appTooOld => PlStatusPhrases.appOlderThanInstance,
        ApiCompatibility.compatible => null,
      };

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
    return SettingsScaffold(
      title: 'Instancja',
      subtitle: 'Aplikacja nie ma domyślnego serwera — postaw własny '
          '(docker compose) albo wpisz publiczny, któremu ufasz.',
      children: [
        if (widget.note != null) ...[
          StatusBanner(
            tone: StatusTone.warning,
            message: widget.note!,
            hint: 'Adres został zapamiętany — spróbuj połączyć się ponownie.',
          ),
          const SizedBox(height: MotoSpace.md),
        ],
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Adres instancji',
                  hintText: 'http://192.168.1.10:8080',
                ),
                onSubmitted: (_) => _probe(),
              ),
              const SizedBox(height: MotoSpace.md),
              FilledButton.icon(
                onPressed: _busy ? null : _probe,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_find),
                label: Text(_busy ? 'Sprawdzam…' : 'Sprawdź połączenie'),
              ),
              if (_error != null) ...[
                const SizedBox(height: MotoSpace.md),
                StatusBanner(
                  tone: StatusTone.error,
                  message: _error!,
                  hint: 'Sprawdź adres i to, czy instancja odpowiada '
                      'na /instance.json.',
                ),
              ],
              if (widget.onUseCached != null) ...[
                const SizedBox(height: MotoSpace.sm),
                TextButton.icon(
                  onPressed: _busy ? null : widget.onUseCached,
                  icon: const Icon(Icons.cloud_off),
                  label: const Text('Pracuj na zapamiętanej instancji'),
                ),
              ],
            ],
          ),
        ),

        // Karta instancji pojawia się dopiero po udanej próbie — i wjeżdża
        // płynnie, bo jest odpowiedzią na dotknięcie przycisku, a nie
        // częścią ekranu, która nagle wyskakuje.
        if (probed != null)
          TweenAnimationBuilder<double>(
            key: ValueKey(probed.baseUrl),
            tween: Tween(begin: 0, end: 1),
            duration: MotoMotion.normal,
            curve: MotoMotion.curve,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, (1 - t) * 12),
                child: child,
              ),
            ),
            child: SectionCard(
              title: probed.name,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoRow(
                    icon: Icons.public,
                    text: 'Region: ${probed.region ?? 'nieznany'}',
                  ),
                  // Data danych jest istotna produktowo: po niej widać,
                  // czy instancja jest utrzymywana.
                  InfoRow(
                    icon: Icons.event_outlined,
                    text: 'Dane z dnia: '
                        '${probed.dataBuilt ?? 'brak informacji'}',
                  ),
                  InfoRow(
                    icon: Icons.privacy_tip_outlined,
                    text: 'Deklaracja prywatności: '
                        '${PlStatusPhrases.privacyModelLabel(probed.privacyModel)}',
                  ),
                  InfoRow(
                    icon: Icons.sync_alt,
                    text: PlStatusPhrases.apiVersionLine(
                      probed.apiVersion,
                      kClientApiVersion,
                    ),
                  ),
                  if (_compatibilityBanner(probed) case final banner?) ...[
                    const SizedBox(height: MotoSpace.sm),
                    StatusBanner(
                      tone: StatusTone.warning,
                      message: banner,
                    ),
                  ],
                  const SizedBox(height: MotoSpace.sm),
                  Wrap(
                    spacing: MotoSpace.sm,
                    runSpacing: MotoSpace.sm,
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
                  const SizedBox(height: MotoSpace.md),
                  Text(
                    probed.attribution,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  const SizedBox(height: MotoSpace.md),
                  FilledButton(
                    onPressed: () => widget.onConnected(probed),
                    child: const Text('Używaj tej instancji'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

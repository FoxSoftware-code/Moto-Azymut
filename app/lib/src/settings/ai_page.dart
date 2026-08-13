import 'package:flutter/material.dart';

import '../ui/ui.dart';

/// Ustawienia warstwy AI.
///
/// Domyślnie wyłączona i domyślnie pusta. To jedyne miejsce w aplikacji,
/// z którego cokolwiek jedzie do usługi trzeciej strony — więc mówi wprost,
/// co i dokąd wysyła, zamiast chować to w polityce prywatności.
class AiSettings {
  const AiSettings({
    this.enabled = false,
    this.baseUrl,
    this.model = '',
    this.apiKey = '',
  });

  final bool enabled;

  /// `null` = użyj endpointu z instancji (`endpoints.ai`).
  final Uri? baseUrl;
  final String model;
  final String apiKey;

  AiSettings copyWith({
    bool? enabled,
    Uri? baseUrl,
    bool clearBaseUrl = false,
    String? model,
    String? apiKey,
  }) =>
      AiSettings(
        enabled: enabled ?? this.enabled,
        baseUrl: clearBaseUrl ? null : (baseUrl ?? this.baseUrl),
        model: model ?? this.model,
        apiKey: apiKey ?? this.apiKey,
      );
}

class AiPage extends StatefulWidget {
  const AiPage({
    super.key,
    required this.settings,
    required this.onChanged,
    this.instanceEndpoint,
    this.instanceName,
  });

  final AiSettings settings;
  final ValueChanged<AiSettings> onChanged;

  /// Endpoint z `instance.json`. `null`, gdy instancja nie ma proxy AI —
  /// wtedy adres trzeba podać ręcznie i ekran to mówi.
  final Uri? instanceEndpoint;
  final String? instanceName;

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  late final TextEditingController _url =
      TextEditingController(text: widget.settings.baseUrl?.toString() ?? '');
  late final TextEditingController _model =
      TextEditingController(text: widget.settings.model);
  late final TextEditingController _key =
      TextEditingController(text: widget.settings.apiKey);
  late AiSettings _current = widget.settings;
  bool _showKey = false;

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  void _push(AiSettings next) {
    setState(() => _current = next);
    widget.onChanged(next);
  }

  void _saveUrl() {
    final raw = _url.text.trim();
    if (raw.isEmpty) {
      _push(_current.copyWith(clearBaseUrl: true));
      return;
    }
    final uri = Uri.tryParse(raw.startsWith('http') ? raw : 'http://$raw');
    if (uri == null || uri.host.isEmpty) return;
    _push(_current.copyWith(baseUrl: uri));
  }

  @override
  Widget build(BuildContext context) {
    final endpoint = _current.baseUrl ?? widget.instanceEndpoint;
    return SettingsScaffold(
      title: 'Planowanie zdaniem',
      subtitle: 'Model układa zamówienie i opis. Trasę liczy silnik, '
          'a współrzędne biorą się z bazy instancji.',
      children: [
        SectionCard(
          padding: const EdgeInsets.fromLTRB(
              MotoSpace.lg, MotoSpace.sm, MotoSpace.lg, MotoSpace.sm),
          child: SwitchListTile(
            value: _current.enabled,
            onChanged: endpoint == null
                ? null
                : (on) => _push(_current.copyWith(enabled: on)),
            title: const Text('Włącz warstwę AI'),
            subtitle: Text(endpoint == null
                ? 'Podaj adres endpointu — bez niego nie ma czego włączać.'
                : 'Wyłączona domyślnie. Nic nie wychodzi z telefonu, '
                    'dopóki jej nie włączysz.'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const _Explainer(),
        SectionCard(
          title: 'Dokąd wysyłać',
          child: Column(children: [
          TextField(
            controller: _url,
            onEditingComplete: _saveUrl,
            onTapOutside: (_) => _saveUrl(),
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Adres endpointu (zgodny z OpenAI)',
              hintText: widget.instanceEndpoint?.toString() ??
                  'http://192.168.1.7:11434/v1',
              helperText: widget.instanceEndpoint == null
                  ? 'Ta instancja nie wystawia własnego proxy AI.'
                  : 'Puste = proxy instancji '
                      '„${widget.instanceName ?? 'tej instancji'}”.',
            ),
          ),
          const SizedBox(height: MotoSpace.lg),
          TextField(
            controller: _model,
            onChanged: (v) => _push(_current.copyWith(model: v.trim())),
            decoration: const InputDecoration(
              labelText: 'Model',
              hintText: 'np. llama3.1 albo gpt-4o-mini',
            ),
          ),
          const SizedBox(height: MotoSpace.lg),
          TextField(
            controller: _key,
            obscureText: !_showKey,
            onChanged: (v) => _push(_current.copyWith(apiKey: v.trim())),
            decoration: InputDecoration(
              labelText: 'Klucz API (opcjonalny)',
              helperText: 'Własny Ollama w sieci domowej i proxy instancji '
                  'klucza nie potrzebują.',
              suffixIcon: IconButton(
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                tooltip: _showKey ? 'Ukryj klucz' : 'Pokaż klucz',
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          ]),
        ),
      ],
    );
  }
}

/// Co dokładnie wychodzi z telefonu. Bez tego „warstwa AI” jest obietnicą
/// bez treści — a to projekt, który nie zbiera telemetrii i mówi o tym wprost.
class _Explainer extends StatelessWidget {
  const _Explainer();

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Co wychodzi z telefonu',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• twoje zdanie („kręta pętla 200 km z Kielc”),\n'
              '• liczby policzonej trasy: dystans, czas, krętość, nazwy '
              'przystanków.'),
          const SizedBox(height: MotoSpace.md),
          Text('Czego model nie robi',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: MotoSpace.xs),
          const Text('• nie podaje współrzędnych — biorą się z bazy '
              'OpenStreetMap tej instancji,\n'
              '• nie opisuje trasy, której nie policzył silnik.'),
        ],
      ),
    );
  }
}

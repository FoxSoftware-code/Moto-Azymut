import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/instance_config.dart';
import '../text/pl_phrases.dart';
import '../ui/ui.dart';
import 'group_controller.dart';
import 'group_invites.dart';

/// Ekran jazdy w grupie: kto jedzie, w jakiej kolejności, co się dzieje
/// i jak wpuścić kolejną osobę.
///
/// Nie jest ekranem jazdy — tu się patrzy na postoju albo z tylnego siedzenia.
/// To, co musi być widoczne w kasku (znaczniki, alert), idzie na mapę
/// planera i na ekran jazdy.
class GroupPage extends StatelessWidget {
  const GroupPage({
    super.key,
    required this.controller,
    required this.invite,
    this.privacyModel = PrivacyModel.operatorEphemeral,
    this.invites = const GroupInvites(),
    this.onLeave,
    this.onScan,
    this.label,
    this.onLabel,
  });

  final GroupController controller;
  final GroupInvite invite;

  /// Deklaracja prywatności z `instance.json` — decyduje o copy pod tytułem.
  final PrivacyModel privacyModel;

  final GroupInvites invites;

  /// Wyjście z grupy. Osobne od `controller.leave()`, bo poza rozłączeniem
  /// trzeba jeszcze sprzątnąć kontroler w aplikacji.
  final Future<void> Function()? onLeave;

  final VoidCallback? onScan;

  final String? label;
  final ValueChanged<String>? onLabel;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => SettingsScaffold(
          title: 'Jazda w grupie',
          subtitle: PlStatusPhrases.groupPrivacySubtitle(privacyModel),
          bottom: onLeave == null
              ? null
              : FilledButton.tonalIcon(
                  onPressed: onLeave,
                  icon: const Icon(Icons.logout),
                  label: const Text('Wyjdź z grupy'),
                ),
          children: [
            _Polaczenie(controller: controller, invite: invite),
            _Uczestnicy(controller: controller),
            if (controller.recentAlerts.isNotEmpty)
              _Alerty(controller: controller),
            _Zaproszenie(
              invite: invite,
              invites: invites,
              onScan: onScan,
            ),
            _Ja(label: label, onLabel: onLabel, controller: controller),
          ],
        ),
      );
}

class _Polaczenie extends StatelessWidget {
  const _Polaczenie({required this.controller, required this.invite});

  final GroupController controller;
  final GroupInvite invite;

  @override
  Widget build(BuildContext context) {
    final error = controller.error;
    final link = controller.linkMessage;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Stan połączenia jest właściwością, a nie zdarzeniem sprzed
          // sekundy, więc zostaje na ekranie jako baner. SnackBar zniknąłby
          // razem z informacją, że nikt nas nie widzi.
          if (error != null)
            StatusBanner(tone: StatusTone.error, message: error)
          else if (link != null)
            StatusBanner(
              tone: StatusTone.warning,
              message: link,
              hint: 'Próbuję połączyć się dalej.',
            )
          else
            StatusBanner(
              tone: StatusTone.success,
              message: 'Grupa połączona.',
              hint: 'Zaproszenie ważne do ${_godzina(invite.expiresAt)}.',
            ),
          const SizedBox(height: MotoSpace.sm),
          // Bez tego zdania funkcja wygląda na zepsutą dokładnie wtedy, gdy
          // działa: kolega chowa telefon i wszyscy myślą, że go zgubili.
          const InfoRow(
            icon: Icons.screen_lock_portrait,
            text: 'Twoja pozycja idzie także przy zgaszonym ekranie, dopóki '
                'jesteś w grupie.',
          ),
        ],
      ),
    );
  }
}

class _Uczestnicy extends StatelessWidget {
  const _Uczestnicy({required this.controller});

  final GroupController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final riders = state?.riders ?? const <GroupRider>[];
    if (riders.isEmpty) {
      return const SectionCard(
        child: EmptyState(
          icon: Icons.groups_outlined,
          title: 'Jesteś sam w grupie',
          message: 'Pokaż komuś kod QR z dołu ekranu albo wyślij link. '
              'Nie trzeba zakładać konta.',
        ),
      );
    }

    final last = state?.last;
    return SectionCard(
      title: 'Kolumna',
      description: controller.state?.riders.every((r) => r.progressM == null) ??
              true
          // Rdzeń wprost o to prosi: bez trasy sortujemy po odległości ode
          // mnie, a to nie mówi, czy ktoś jest z przodu, czy z tyłu.
          ? 'Bez policzonej trasy kolejność jest przybliżona — liczy się '
              'odległość ode mnie, nie miejsce w kolumnie.'
          : 'Od czoła kolumny.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final rider in riders) _Uczestnik(rider: rider),
          if (last != null) ...[
            const Divider(height: MotoSpace.xl),
            Row(
              children: [
                StatBlock(
                  value: _odleglosc(state?.distanceToLastM),
                  label: 'do ostatniego',
                ),
                const SizedBox(width: MotoSpace.xl),
                StatBlock(value: last.name, label: 'zamyka kolumnę'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Uczestnik extends StatelessWidget {
  const _Uczestnik({required this.rider});

  final GroupRider rider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final kolor = riderColor(rider.riderId);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MotoSpace.sm),
      child: Opacity(
        // Wyszarzenie zamiast zniknięcia: „tu go ostatnio widziano" mówi
        // więcej niż pusta mapa.
        opacity: rider.stale ? 0.5 : 1,
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: kolor, shape: BoxShape.circle),
            ),
            const SizedBox(width: MotoSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rider.name, style: text.bodyLarge),
                  Text(
                    _wiek(rider),
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Text(_odleglosc(rider.distanceM), style: text.titleMedium),
            if (rider.batteryPct != null) ...[
              const SizedBox(width: MotoSpace.md),
              Icon(
                rider.batteryPct! <= 15
                    ? Icons.battery_alert
                    : Icons.battery_std,
                size: 16,
                color: rider.batteryPct! <= 15
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _wiek(GroupRider rider) {
    if (rider.stale) return 'ostatnio widziany ${_minuty(rider.ageS)} temu';
    if (rider.ageS < 30) return 'teraz';
    return '${_minuty(rider.ageS)} temu';
  }
}

class _Alerty extends StatelessWidget {
  const _Alerty({required this.controller});

  final GroupController controller;

  @override
  Widget build(BuildContext context) => SectionCard(
        title: 'Co się dzieje',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final alert in controller.recentAlerts.take(4)) ...[
              StatusBanner(
                tone: switch (alert.alert.kind) {
                  GroupAlertKind.dropped => StatusTone.warning,
                  GroupAlertKind.silent => StatusTone.warning,
                  GroupAlertKind.stopped => StatusTone.info,
                },
                message: PlStatusPhrases.groupAlert(alert.alert),
              ),
              const SizedBox(height: MotoSpace.sm),
            ],
          ],
        ),
      );
}

class _Zaproszenie extends StatelessWidget {
  const _Zaproszenie({
    required this.invite,
    required this.invites,
    this.onScan,
  });

  final GroupInvite invite;
  final GroupInvites invites;
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    final link = invite.toUri().toString();
    return SectionCard(
      title: 'Zaproszenie',
      description: 'Kto ma ten link, ten jest w grupie — innej kontroli '
          'dostępu nie ma i dlatego zaproszenie wygasa.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.all(MotoSpace.md),
              decoration: const BoxDecoration(
                // Kod skanuje się z cudzego telefonu w słońcu, więc tło jest
                // białe niezależnie od motywu - odwrócony kod QR czyta się
                // wyraźnie gorzej.
                color: Colors.white,
                borderRadius: MotoRadius.md,
              ),
              child: QrImageView(
                data: link,
                version: QrVersions.auto,
                size: 220,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
          ),
          const SizedBox(height: MotoSpace.md),
          InfoRow(
            icon: Icons.schedule,
            text: 'Ważne do ${_godzina(invite.expiresAt)}.',
          ),
          const SizedBox(height: MotoSpace.md),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => invites.share(invite),
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Wyślij link'),
                ),
              ),
              const SizedBox(width: MotoSpace.sm),
              IconButton.filledTonal(
                tooltip: 'Skopiuj link',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: link));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Link skopiowany.')),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
              ),
            ],
          ),
          if (onScan != null) ...[
            const SizedBox(height: MotoSpace.sm),
            OutlinedButton.icon(
              onPressed: onScan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Skanuj cudzy kod'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Ja extends StatelessWidget {
  const _Ja({
    required this.label,
    required this.onLabel,
    required this.controller,
  });

  final String? label;
  final ValueChanged<String>? onLabel;
  final GroupController controller;

  @override
  Widget build(BuildContext context) => SectionCard(
        title: 'Ty w grupie',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: label,
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Etykieta',
                // Dwa znaki nie są kaprysem: tyle wozi pole `tid` OwnTracks,
                // a klienci zapasowi mają widzieć to samo, co my.
                helperText: 'Dwa znaki — tyle mieści się w znaczniku na mapie.',
              ),
              onChanged: onLabel,
            ),
            SwitchListTile(
              value: controller.spoken,
              onChanged: controller.setSpoken,
              title: const Text('Mów o tym, co się dzieje'),
              subtitle: const Text(
                'Odpadnięcie i dłuższy postój czytane głosem, tak jak manewry.',
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      );
}

String _odleglosc(double? m) {
  if (m == null) return '—';
  if (m < 1000) return '${(m / 100).round() * 100} m';
  return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

String _minuty(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes < 1) return 'chwilę';
  return minutes == 1 ? 'minutę' : '$minutes min';
}

String _godzina(DateTime utc) {
  final local = utc.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

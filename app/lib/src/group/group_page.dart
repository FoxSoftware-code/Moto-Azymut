import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/instance_config.dart';
import '../text/phrases.dart';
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
          title: AppLocalizations.of(context).menuGroup,
          subtitle:
              Phrases.of(context).status.groupPrivacySubtitle(privacyModel),
          bottom: onLeave == null
              ? null
              : FilledButton.tonalIcon(
                  onPressed: onLeave,
                  icon: const Icon(Icons.logout),
                  label: Text(AppLocalizations.of(context).groupLeave),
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
    final l = AppLocalizations.of(context);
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
              hint: l.groupRetrying,
            )
          else
            StatusBanner(
              tone: StatusTone.success,
              message: l.groupConnected,
              hint: l.groupInviteValidUntil(_godzina(invite.expiresAt)),
            ),
          const SizedBox(height: MotoSpace.sm),
          // Bez tego zdania funkcja wygląda na zepsutą dokładnie wtedy, gdy
          // działa: kolega chowa telefon i wszyscy myślą, że go zgubili.
          InfoRow(
            icon: Icons.screen_lock_portrait,
            text: l.groupBackgroundInfo,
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
    final l = AppLocalizations.of(context);
    if (riders.isEmpty) {
      return SectionCard(
        child: EmptyState(
          icon: Icons.groups_outlined,
          title: l.groupAloneTitle,
          message: l.groupAloneMessage,
        ),
      );
    }

    final last = state?.last;
    return SectionCard(
      title: l.groupColumn,
      description: controller.state?.riders.every((r) => r.progressM == null) ??
              true
          // Rdzeń wprost o to prosi: bez trasy sortujemy po odległości ode
          // mnie, a to nie mówi, czy ktoś jest z przodu, czy z tyłu.
          ? l.groupColumnApprox
          : l.groupColumnFromFront,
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
                  value: _odleglosc(state?.distanceToLastM, l),
                  label: l.groupToLast,
                ),
                const SizedBox(width: MotoSpace.xl),
                StatBlock(value: last.name, label: l.groupLastRider),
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
                    _wiek(rider, AppLocalizations.of(context)),
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Text(_odleglosc(rider.distanceM, AppLocalizations.of(context)), style: text.titleMedium),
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

  String _wiek(GroupRider rider, AppLocalizations l) {
    if (rider.stale) return l.groupLastSeen(rider.ageS ~/ 60);
    if (rider.ageS < 30) return l.groupNow;
    return l.groupAgo(rider.ageS ~/ 60);
  }
}

class _Alerty extends StatelessWidget {
  const _Alerty({required this.controller});

  final GroupController controller;

  @override
  Widget build(BuildContext context) => SectionCard(
        title: AppLocalizations.of(context).groupEvents,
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
                message: Phrases.of(context).status.groupAlert(alert.alert),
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
    final l = AppLocalizations.of(context);
    return SectionCard(
      title: l.groupInvite,
      description: l.groupInviteDescription,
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
            text: l.groupValidUntil(_godzina(invite.expiresAt)),
          ),
          const SizedBox(height: MotoSpace.md),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => invites.share(invite, subject: l.menuGroup),
                  icon: const Icon(Icons.ios_share),
                  label: Text(l.groupSendLink),
                ),
              ),
              const SizedBox(width: MotoSpace.sm),
              IconButton.filledTonal(
                tooltip: l.groupCopyLink,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: link));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l.groupLinkCopied)),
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
              label: Text(l.groupScan),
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
        title: AppLocalizations.of(context).groupMe,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: label,
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).groupLabel,
                // Dwa znaki nie są kaprysem: tyle wozi pole `tid` OwnTracks,
                // a klienci zapasowi mają widzieć to samo, co my.
                helperText: AppLocalizations.of(context).groupLabelHelper,
              ),
              onChanged: onLabel,
            ),
            SwitchListTile(
              value: controller.spoken,
              onChanged: controller.setSpoken,
              title: Text(AppLocalizations.of(context).groupSpoken),
              subtitle: Text(AppLocalizations.of(context).groupSpokenSubtitle),
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      );
}

String _odleglosc(double? m, AppLocalizations l) {
  if (m == null) return '—';
  if (m < 1000) return '${(m / 100).round() * 100} m';
  return '${(m / 1000).toStringAsFixed(1).replaceAll('.', l.decimalSeparator)} km';
}

String _godzina(DateTime utc) {
  final local = utc.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

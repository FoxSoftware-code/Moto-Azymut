import 'package:flutter_test/flutter_test.dart';
import 'package:moto_azymut/src/data/profile_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('profile offline wczytują się w komplecie', () async {
    final profiles = await const ProfileAssets().loadOffline();

    expect(profiles.keys, unorderedEquals(ProfileAssets.ids));
    for (final entry in profiles.entries) {
      expect(entry.value.id, entry.key);
      expect(entry.value.costing, isNotEmpty);
      // Każdy profil ma powiedzieć, czym różni się od swojego odpowiednika
      // z instancji — to zdanie trafia wprost do UI po policzeniu trasy.
      expect(entry.value.difference, isNotEmpty,
          reason: 'profil ${entry.key} nie mówi, czym się różni');
    }
  });
}

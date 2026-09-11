import '../../navigation/maneuver_sign.dart';

/// Tłumaczenie manewrów Valhalli na znaki GraphHoppera.
///
/// Osobny plik, bo to jedyne miejsce w warstwie offline, które da się
/// **zepsuć po cichu**: zły znak niczego nie wywala, tylko każe lektorowi
/// powiedzieć „w prawo” przed skrętem w lewo. Reszta aplikacji
/// ([ManeuverText], `NavigationSession`, glify w `navigation_page.dart`)
/// mówi znakami GraphHoppera i nie ma powodu wiedzieć, który silnik
/// policzył trasę.
///
/// Valhalla ma **więcej** typów niż GraphHopper znaków, więc kilka wpada
/// w ten sam znak. Test wymusza kompletność zakresu: brak wpisu ma być
/// czerwonym testem, a nie cichym „jedź prosto” w miejscu ostrego skrętu.

/// `maneuver.type` z Valhalli → `Instruction.sign`.
///
/// Zakres 0..36 wg dokumentacji API Valhalli. Typy przesiadkowe (30..36)
/// nie wystąpią przy costingu `motorcycle`, ale mają wpisy — kompletność
/// tabeli jest tu ważniejsza od oszczędności miejsca.
const Map<int, int> valhallaSignForType = {
  0: ManeuverSign.straight, // kNone
  1: ManeuverSign.straight, // kStart
  2: ManeuverSign.straight, // kStartRight
  3: ManeuverSign.straight, // kStartLeft
  4: ManeuverSign.finish, // kDestination
  5: ManeuverSign.finish, // kDestinationRight
  6: ManeuverSign.finish, // kDestinationLeft
  7: ManeuverSign.straight, // kBecomes — droga zmienia nazwę, nie kierunek
  8: ManeuverSign.straight, // kContinue
  9: ManeuverSign.slightRight, // kSlightRight
  10: ManeuverSign.right, // kRight
  11: ManeuverSign.sharpRight, // kSharpRight
  12: ManeuverSign.uturn, // kUturnRight
  13: ManeuverSign.uturn, // kUturnLeft
  14: ManeuverSign.sharpLeft, // kSharpLeft
  15: ManeuverSign.left, // kLeft
  16: ManeuverSign.slightLeft, // kSlightLeft
  17: ManeuverSign.straight, // kRampStraight
  // Zjazdy i rozwidlenia to „trzymaj się prawej/lewej”, a nie skręt:
  // na węźle nie ma w co skręcić, jest w czym zostać.
  18: ManeuverSign.keepRight, // kRampRight
  19: ManeuverSign.keepLeft, // kRampLeft
  20: ManeuverSign.keepRight, // kExitRight
  21: ManeuverSign.keepLeft, // kExitLeft
  22: ManeuverSign.straight, // kStayStraight
  23: ManeuverSign.keepRight, // kStayRight
  24: ManeuverSign.keepLeft, // kStayLeft
  25: ManeuverSign.straight, // kMerge
  26: ManeuverSign.roundabout, // kRoundaboutEnter
  27: ManeuverSign.roundabout, // kRoundaboutExit
  28: ManeuverSign.straight, // kFerryEnter
  29: ManeuverSign.straight, // kFerryExit
  30: ManeuverSign.straight, // kTransit
  31: ManeuverSign.straight, // kTransitTransfer
  32: ManeuverSign.straight, // kTransitRemainOn
  33: ManeuverSign.straight, // kTransitConnectionStart
  34: ManeuverSign.straight, // kTransitConnectionTransfer
  35: ManeuverSign.straight, // kTransitConnectionDestination
  36: ManeuverSign.straight, // kPostTransitConnectionDestination
};

/// Najwyższy typ manewru opisany w API Valhalli.
///
/// Test pilnuje, żeby tabela pokrywała cały zakres — nowa wersja silnika
/// z typem 37 ma odezwać się czerwonym testem, a nie cichą zmianą
/// zachowania nawigacji.
const int valhallaMaxManeuverType = 36;

/// Znak dla typu z odpowiedzi.
///
/// Nieznany typ to „jedź prosto”: lepszy brak podpowiedzi niż podpowiedź
/// w złą stronę. W testach ten przypadek nie może się zdarzyć, bo tabela
/// pokrywa cały zakres.
int signForManeuverType(int? type) =>
    type == null ? ManeuverSign.straight
                 : valhallaSignForType[type] ?? ManeuverSign.straight;

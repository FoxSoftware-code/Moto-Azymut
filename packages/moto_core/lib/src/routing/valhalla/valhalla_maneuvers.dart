import '../../navigation/maneuver_text.dart';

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
  0: ManeuverText.signContinue, // kNone
  1: ManeuverText.signContinue, // kStart
  2: ManeuverText.signContinue, // kStartRight
  3: ManeuverText.signContinue, // kStartLeft
  4: ManeuverText.signFinish, // kDestination
  5: ManeuverText.signFinish, // kDestinationRight
  6: ManeuverText.signFinish, // kDestinationLeft
  7: ManeuverText.signContinue, // kBecomes — droga zmienia nazwę, nie kierunek
  8: ManeuverText.signContinue, // kContinue
  9: ManeuverText.signSlightRight, // kSlightRight
  10: ManeuverText.signRight, // kRight
  11: ManeuverText.signSharpRight, // kSharpRight
  12: ManeuverText.signUturn, // kUturnRight
  13: ManeuverText.signUturn, // kUturnLeft
  14: ManeuverText.signSharpLeft, // kSharpLeft
  15: ManeuverText.signLeft, // kLeft
  16: ManeuverText.signSlightLeft, // kSlightLeft
  17: ManeuverText.signContinue, // kRampStraight
  // Zjazdy i rozwidlenia to „trzymaj się prawej/lewej”, a nie skręt:
  // na węźle nie ma w co skręcić, jest w czym zostać.
  18: ManeuverText.signKeepRight, // kRampRight
  19: ManeuverText.signKeepLeft, // kRampLeft
  20: ManeuverText.signKeepRight, // kExitRight
  21: ManeuverText.signKeepLeft, // kExitLeft
  22: ManeuverText.signContinue, // kStayStraight
  23: ManeuverText.signKeepRight, // kStayRight
  24: ManeuverText.signKeepLeft, // kStayLeft
  25: ManeuverText.signContinue, // kMerge
  26: ManeuverText.signRoundabout, // kRoundaboutEnter
  27: ManeuverText.signRoundabout, // kRoundaboutExit
  28: ManeuverText.signContinue, // kFerryEnter
  29: ManeuverText.signContinue, // kFerryExit
  30: ManeuverText.signContinue, // kTransit
  31: ManeuverText.signContinue, // kTransitTransfer
  32: ManeuverText.signContinue, // kTransitRemainOn
  33: ManeuverText.signContinue, // kTransitConnectionStart
  34: ManeuverText.signContinue, // kTransitConnectionTransfer
  35: ManeuverText.signContinue, // kTransitConnectionDestination
  36: ManeuverText.signContinue, // kPostTransitConnectionDestination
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
    type == null ? ManeuverText.signContinue
                 : valhallaSignForType[type] ?? ManeuverText.signContinue;

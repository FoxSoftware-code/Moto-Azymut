import CoreLocation
import Flutter
import UIKit

/// Pozycja z CoreLocation.
///
/// Odpowiednik `MainActivity.kt` po stronie Androida i celowo ten sam
/// kontrakt kanalow: te same nazwy, te same klucze w mapie zdarzenia.
/// Dart nie ma prawa wiedziec, na czym stoi — `PositionSource` w
/// `position_source.dart` jest jeden dla obu platform.
///
/// Wszystko siedzi w AppDelegate z tego samego powodu, co na Androidzie
/// w MainActivity: osobny plik .swift trzeba recznie dopisac do
/// `project.pbxproj`, a to gorszy rodzaj dlugu niz jedna klasa wiecej tutaj.
@main
@objc class AppDelegate: FlutterAppDelegate {

  private let eventsChannel = "org.motorouter/location"
  private let controlChannel = "org.motorouter/location_control"
  private let linksChannel = "org.motorouter/links"
  private let linkEventsChannel = "org.motorouter/links_events"

  private let locations = LocationBridge()
  private let links = LinkBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // Link, ktorym aplikacje uruchomiono. Odczytany tutaj, bo Flutter pyta
    // o niego dopiero po zbudowaniu ekranu - dokladnie jak w MainActivity.kt.
    if let url = launchOptions?[.url] as? URL {
      links.initialLink = url.absoluteString
    }

    if let controller = window?.rootViewController as? FlutterViewController {
      let messenger = controller.binaryMessenger

      FlutterMethodChannel(name: controlChannel, binaryMessenger: messenger)
        .setMethodCallHandler { [weak self] call, result in
          switch call.method {
          case "requestPermission":
            self?.locations.requestPermission(result)
          // Pozycja przy zgaszonym ekranie. Odpowiednik uslugi
          // pierwszoplanowej z Androida - te same nazwy metod, bo Dart nie
          // ma prawa wiedziec, na czym stoi.
          case "startBackground":
            self?.locations.setBackground(true)
            result(true)
          case "stopBackground":
            self?.locations.setBackground(false)
            result(true)
          default:
            result(FlutterMethodNotImplemented)
          }
        }

      FlutterEventChannel(name: eventsChannel, binaryMessenger: messenger)
        .setStreamHandler(locations)

      FlutterMethodChannel(name: linksChannel, binaryMessenger: messenger)
        .setMethodCallHandler { [weak self] call, result in
          switch call.method {
          // Konsumowany raz: przebudowa ekranu nie ma wciagac tej samej
          // trasy drugi raz.
          case "takeInitialLink":
            result(self?.links.takeInitialLink())
          default:
            result(FlutterMethodNotImplemented)
          }
        }

      FlutterEventChannel(name: linkEventsChannel, binaryMessenger: messenger)
        .setStreamHandler(links)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Link do dzialajacej juz aplikacji: `motorouter://plan#…` albo
  /// `motorouter://grupa#…`. Rozdzial robi Dart po hoscie (`isGroupLink`),
  /// tak samo jak na Androidzie - tutaj przepuszczamy oba.
  ///
  /// Zwracamy `super`, a nie `true`: inaczej zabralibysmy linki wtyczkom,
  /// ktore rejestruja wlasne schematy.
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    links.deliver(url.absoluteString)
    return super.application(app, open: url, options: options)
  }
}

/// Most miedzy `ACTION_VIEW`-owym odpowiednikiem iOS a kanalami Fluttera.
///
/// Lustro `MainActivity.kt`: link, ktory przyszedl zanim Dart zaczal
/// sluchac, czeka w `initialLink` zamiast zniknac - trafienie w link bez
/// uruchomionej aplikacji jest typowym pierwszym kontaktem z nia.
class LinkBridge: NSObject, FlutterStreamHandler {

  var initialLink: String?
  private var sink: FlutterEventSink?

  func takeInitialLink() -> String? {
    let link = initialLink
    initialLink = nil
    return link
  }

  func deliver(_ link: String) {
    if let sink {
      sink(link)
    } else {
      initialLink = link
    }
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}

/// Most miedzy CLLocationManager a kanalami Fluttera.
class LocationBridge: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {

  private let manager = CLLocationManager()
  private var events: FlutterEventSink?
  private var pendingPermission: FlutterResult?

  override init() {
    super.init()
    manager.delegate = self
    // Nawigacja na motocyklu, nie logger turystyczny: najwyzsza dokladnosc
    // i kazda zmiana pozycji, bez progu odleglosci.
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.distanceFilter = kCLDistanceFilterNone
  }

  // MARK: - Pozycja przy zgaszonym ekranie

  /// Zostajemy przy zgodzie `WhenInUse`.
  ///
  /// Z wlaczonym trybem tla (`UIBackgroundModes: location` w Info.plist)
  /// i `allowsBackgroundLocationUpdates` iOS podaje pozycje dalej takze po
  /// zgaszeniu ekranu - z niebieska plakietka na gorze, ktora mowi
  /// uzytkownikowi wprost, ze cos czyta jego polozenie. Zgoda `Always`
  /// kosztowalaby drugi dialog i osobne uzasadnienie w App Store, a nie
  /// dalaby tu nic wiecej: aplikacja nie sledzi nikogo w tle sama z siebie,
  /// tylko wtedy, gdy uzytkownik jest w grupie albo w trasie.
  func setBackground(_ on: Bool) {
    if on {
      manager.allowsBackgroundLocationUpdates = true
      manager.showsBackgroundLocationIndicator = true
    } else {
      manager.showsBackgroundLocationIndicator = false
      manager.allowsBackgroundLocationUpdates = false
    }
  }

  // MARK: - Zgoda

  /// Deployment target projektu to iOS 13, a `manager.authorizationStatus`
  /// jest wlasciwoscia dopiero od 14. Metoda klasowa dziala wszedzie, ale
  /// jest przestarzala od 14 — stad rozgalezienie zamiast wyboru jednego
  /// wariantu i ostrzezen kompilatora.
  private var authorization: CLAuthorizationStatus {
    if #available(iOS 14.0, *) {
      return manager.authorizationStatus
    }
    return CLLocationManager.authorizationStatus()
  }

  func requestPermission(_ result: @escaping FlutterResult) {
    switch authorization {
    case .authorizedWhenInUse, .authorizedAlways:
      result(true)
    case .denied, .restricted:
      result(false)
    case .notDetermined:
      // Odpowiedz przyjdzie w delegacie — dopiero wtedy wolno odpowiedziec
      // Dartowi, inaczej nawigacja ruszylaby przed decyzja uzytkownika.
      pendingPermission = result
      manager.requestWhenInUseAuthorization()
    @unknown default:
      result(false)
    }
  }

  /// iOS 14+.
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    resolvePendingPermission()
  }

  /// iOS 13. Na nowszych systemach nie jest wolane — obie sciezki prowadza
  /// do tej samej odpowiedzi, wiec nie ma ryzyka podwojnego `result`.
  func locationManager(
    _ manager: CLLocationManager,
    didChangeAuthorization status: CLAuthorizationStatus
  ) {
    resolvePendingPermission()
  }

  private func resolvePendingPermission() {
    guard let pending = pendingPermission else { return }
    switch authorization {
    case .notDetermined:
      return  // uzytkownik jeszcze nie zdecydowal
    case .authorizedWhenInUse, .authorizedAlways:
      pendingPermission = nil
      pending(true)
    default:
      pendingPermission = nil
      pending(false)
    }
  }

  // MARK: - Strumien pozycji

  func onListen(
    withArguments arguments: Any?,
    eventSink: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = authorization
    guard status == .authorizedWhenInUse || status == .authorizedAlways else {
      return FlutterError(
        code: "permission",
        message: "Brak zgody na dostep do lokalizacji",
        details: nil
      )
    }
    events = eventSink
    manager.startUpdatingLocation()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    manager.stopUpdatingLocation()
    events = nil
    return nil
  }

  func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    guard let events, let location = locations.last else { return }
    // CoreLocation sygnalizuje brak pomiaru wartoscia ujemna, a nie nil.
    // Przepuszczenie -1 jako predkosci dawaloby "-4 km/h" na ekranie jazdy.
    events([
      "lat": location.coordinate.latitude,
      "lon": location.coordinate.longitude,
      "accuracy": location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil,
      "speed": location.speed >= 0 ? location.speed : nil,
      "bearing": location.course >= 0 ? location.course : nil,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    events?(
      FlutterError(
        code: "location",
        message: error.localizedDescription,
        details: nil
      ))
  }
}

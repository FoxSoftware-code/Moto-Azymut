package org.motorouter.moto_router

import android.Manifest
import android.content.Intent
import android.os.Build
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Pozycja z android.location.LocationManager.
 *
 * SWIADOMIE bez geolocatora i bez FusedLocationProvider: obie drogi ciagna
 * com.google.android.gms:play-services-location, czyli zamknieta zaleznosc,
 * ktora zamyka publikacje w F-Droid (ARCHITECTURE.md -> "Gotowosc na F-Droid").
 *
 * GPS_PROVIDER zamiast NETWORK_PROVIDER, bo w Bieszczadach nie ma z czego
 * trilaterowac, a i tak jedziemy z widokiem na niebo.
 */
class MainActivity : FlutterActivity() {

    private val eventsChannel = "org.motorouter/location"
    private val controlChannel = "org.motorouter/location_control"
    private val linksChannel = "org.motorouter/links"
    private val linkEventsChannel = "org.motorouter/links_events"
    private val permissionRequestCode = 4711
    private val notificationRequestCode = 4713

    /**
     * Czy pozycja ma isc takze przy zgaszonym ekranie. Wlaczane z Dart-a przy
     * dolaczeniu do grupy i przy starcie nawigacji.
     */
    private var background = false

    private var pendingPermission: MethodChannel.Result? = null
    private var locationListener: LocationListener? = null

    /**
     * Link, ktorym aplikacje uruchomiono. Trzymany, bo Flutter pyta o niego
     * dopiero po zbudowaniu ekranu — a intent jest juz wtedy przeczytany.
     */
    private var initialLink: String? = null
    private var linkSink: EventChannel.EventSink? = null

    /** Ostatni sink pozycji - usluga wysyla w ten sam kanal, co Activity. */
    private var locationSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, controlChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> requestLocationPermission(result)
                    // Wlacznik uslugi pierwszoplanowej. Osobna metoda, a nie
                    // skutek uboczny nasluchu pozycji: planer tez czyta
                    // pozycje (kropka "jestes tu"), a od patrzenia na mape
                    // w domu nie ma prawa wstawac stale powiadomienie.
                    "startBackground" -> {
                        setBackground(true)
                        result.success(true)
                    }
                    "stopBackground" -> {
                        setBackground(false)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, linksChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Konsumowany raz: obrot ekranu przebudowuje silnik i bez
                    // tego ta sama trasa wskakiwalaby drugi raz.
                    "takeInitialLink" -> {
                        result.success(initialLink)
                        initialLink = null
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, linkEventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    linkSink = events
                }

                override fun onCancel(arguments: Any?) {
                    linkSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    locationSink = events
                    startUpdates(events)
                }

                override fun onCancel(arguments: Any?) {
                    locationSink = null
                    LocationService.sink = null
                    stopUpdates()
                }
            })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initialLink = linkOf(intent)
    }

    /**
     * Link przyszedl do dzialajacej juz aplikacji (launchMode=singleTop).
     * Leci strumieniem, bo ekran planera juz stoi i ma go po prostu otworzyc.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = linkOf(intent) ?: return
        val sink = linkSink
        if (sink == null) initialLink = link else sink.success(link)
    }

    private fun linkOf(intent: Intent?): String? =
        if (intent?.action == Intent.ACTION_VIEW) intent.dataString else null

    private fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (hasPermission()) {
            result.success(true)
            return
        }
        pendingPermission = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION),
            permissionRequestCode
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermission?.success(granted)
            pendingPermission = null
        }
    }

    /**
     * Przelacza nasluch miedzy Activity a usluga pierwszoplanowa.
     *
     * W danej chwili nasluchuje dokladnie jedno z dwojga. Dwa rownoczesne
     * listenery daly by podwojne odczyty w pierwszym planie - sesje w rdzeniu
     * by to przetrawily, ale to jest balagan, ktorego nie widac az do chwili,
     * gdy ktos liczy pakiety.
     */
    private fun setBackground(on: Boolean) {
        if (background == on) return
        background = on
        if (on) {
            requestNotificationPermission()
            stopUpdates()
            LocationService.sink = locationSink
            val intent = Intent(this, LocationService::class.java)
                .setAction(LocationService.ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } else {
            LocationService.sink = null
            stopService(Intent(this, LocationService::class.java))
            startUpdates(locationSink)
        }
    }

    /**
     * Od API 33 powiadomienia wymagaja zgody. Usluga pierwszoplanowa dziala
     * takze bez niej - po prostu bez widocznego powiadomienia - wiec pytamy
     * i jedziemy dalej, zamiast blokowac dolaczenie do grupy na dialogu.
     */
    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationRequestCode
        )
    }

    private fun startUpdates(events: EventChannel.EventSink?) {
        if (events == null) return
        // W tle nasluchuje usluga - Activity trzyma sie z dala od odbiornika.
        if (background) return
        if (!hasPermission()) {
            events.error("permission", "Brak zgody na dostep do lokalizacji", null)
            return
        }
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                events.success(
                    mapOf(
                        "lat" to location.latitude,
                        "lon" to location.longitude,
                        "accuracy" to if (location.hasAccuracy()) location.accuracy else null,
                        "speed" to if (location.hasSpeed()) location.speed else null,
                        "bearing" to if (location.hasBearing()) location.bearing else null
                    )
                )
            }

            // Wymagane na API < 30; bez tego stare Androidy wywracaja sie
            // na AbstractMethodError przy pierwszej zmianie statusu.
            @Deprecated("Wymagane dla zgodnosci wstecznej")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

            override fun onProviderEnabled(provider: String) = Unit

            override fun onProviderDisabled(provider: String) = Unit
        }
        locationListener = listener
        try {
            manager.requestLocationUpdates(
                LocationManager.GPS_PROVIDER,
                1000L, // 1 s - nawigacja na motocyklu, nie logger turystyczny
                0f,
                listener
            )
        } catch (e: SecurityException) {
            events.error("permission", e.message, null)
        }
    }

    private fun stopUpdates() {
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        locationListener?.let { manager.removeUpdates(it) }
        locationListener = null
    }

    override fun onDestroy() {
        stopUpdates()
        // Usluga przezywa ekran celowo (o to w niej chodzi), ale nie ma prawa
        // przezyc aplikacji: bez silnika Fluttera nie ma komu odebrac pozycji.
        LocationService.sink = null
        stopService(Intent(this, LocationService::class.java))
        super.onDestroy()
    }
}

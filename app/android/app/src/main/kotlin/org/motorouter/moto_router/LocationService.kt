package org.motorouter.moto_router

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.EventChannel

/**
 * Pozycja przy zgaszonym ekranie.
 *
 * Bez tego kolega, ktory schowa telefon do kieszeni, znika reszcie grupy
 * z mapy po 90 sekundach jako "przestarzaly" - czyli funkcja wyglada na
 * zepsuta dokladnie wtedy, gdy dziala. Nawigacja ma ten sam problem po
 * wygaszeniu ekranu na dluzszym odcinku prostej.
 *
 * SWIADOMIE bez ACCESS_BACKGROUND_LOCATION: usluga startuje z pierwszego
 * planu (uzytkownik wlasnie dolaczyl do grupy albo ruszyl w trase), a wtedy
 * Android nie wymaga tego uprawnienia. Mniej do audytu przed F-Droidem
 * i brak osobnego przegladu "background location" w sklepach.
 *
 * Nasluch jest tu, a nie w MainActivity, i to jest cala roznica: listener
 * przypiety do Activity gasnie razem z ekranem. W danej chwili nasluchuje
 * DOKLADNIE JEDNO z dwojga - patrz MainActivity.startUpdates/stopUpdates.
 */
class LocationService : Service() {

    companion object {
        /**
         * Kanal do Dart-a. Ustawiany przez MainActivity, bo to ona trzyma
         * silnik Fluttera - usluga zyje dluzej niz ekran, ale nie dluzej niz
         * proces, wiec referencja nie przezywa niczego, co nie zylo wczesniej.
         */
        @Volatile
        var sink: EventChannel.EventSink? = null

        const val ACTION_START = "org.motorouter.location.START"
        const val ACTION_STOP = "org.motorouter.location.STOP"

        private const val CHANNEL_ID = "moto_router_location"
        private const val NOTIFICATION_ID = 4712
    }

    private var listener: LocationListener? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }

        startForeground(NOTIFICATION_ID, notification())
        startUpdates()
        // START_STICKY wskrzeszaloby usluge po zabiciu procesu, juz bez
        // kontekstu grupy - telefon wysylalby pozycje na temat, o ktorym
        // aplikacja zapomniala. Lepiej zniknac z mapy niz nadawac w prozne.
        return START_NOT_STICKY
    }

    private fun startUpdates() {
        if (listener != null) return
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                sink?.success(
                    mapOf(
                        "lat" to location.latitude,
                        "lon" to location.longitude,
                        "accuracy" to if (location.hasAccuracy()) location.accuracy else null,
                        "speed" to if (location.hasSpeed()) location.speed else null,
                        "bearing" to if (location.hasBearing()) location.bearing else null
                    )
                )
            }

            @Deprecated("Wymagane dla zgodnosci wstecznej")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

            override fun onProviderEnabled(provider: String) = Unit

            override fun onProviderDisabled(provider: String) = Unit
        }
        this.listener = listener
        try {
            manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, listener)
        } catch (e: SecurityException) {
            sink?.error("permission", e.message, null)
            stopSelf()
        }
    }

    private fun notification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Pozycja w trasie",
                // LOW, a nie DEFAULT: to powiadomienie ma byc widoczne (system
                // tego wymaga), ale nie ma dzwonic ani wibrowac w kasku.
                NotificationManager.IMPORTANCE_LOW
            )
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }

        val otworz = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )

        // NotificationCompat, a nie Notification.Builder: konstruktor
        // z identyfikatorem kanalu istnieje dopiero od API 26, a minSdk to 24.
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("moto-router podaje twoja pozycje")
            .setContentText("Grupa widzi, gdzie jestes. Dotknij, by wrocic.")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(otworz)
            .setOngoing(true)
            .build()
    }

    private fun stopUpdates() {
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        listener?.let { manager.removeUpdates(it) }
        listener = null
    }

    override fun onDestroy() {
        stopUpdates()
        super.onDestroy()
    }
}

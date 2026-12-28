package pl.montersieci.montersieci_wifi_tester

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.wifi.WifiManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.InetAddress
import java.io.File
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pl.montersieci/network")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeFirstRun" -> {
                        val prefs = getSharedPreferences("montersieci", Context.MODE_PRIVATE)
                        val first = prefs.getBoolean("firstRun", true)
                        if (first) prefs.edit().putBoolean("firstRun", false).apply()
                        result.success(first)
                    }
                    "getString" -> {
                        val key = call.argument<String>("key")
                        val prefs = getSharedPreferences("montersieci", Context.MODE_PRIVATE)
                        result.success(key?.let { prefs.getString(it, null) })
                    }
                    "setString" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null) {
                            val prefs = getSharedPreferences("montersieci", Context.MODE_PRIVATE)
                            if (value == null) prefs.edit().remove(key).apply()
                            else prefs.edit().putString(key, value).apply()
                        }
                        result.success(null)
                    }
                    "setMulticastLock" -> {
                        // Bez multicast lock Android filtruje pakiety SSDP/mDNS.
                        val acquire = call.argument<Boolean>("acquire") == true
                        try {
                            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                            if (acquire) {
                                if (multicastLock == null) {
                                    multicastLock = wifi.createMulticastLock("montersieci-scan")
                                    multicastLock?.setReferenceCounted(false)
                                }
                                if (multicastLock?.isHeld != true) multicastLock?.acquire()
                            } else if (multicastLock?.isHeld == true) {
                                multicastLock?.release()
                            }
                        } catch (e: Exception) {
                            // Brak locka: skan TCP działa dalej.
                        }
                        result.success(null)
                    }
                    "pingSweep" -> {
                        val hosts = call.argument<List<String>>("hosts") ?: emptyList()
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 900
                        executor.execute {
                            val results = pingSweep(hosts, timeoutMs)
                            runOnUiThread { result.success(results) }
                        }
                    }
                    "readArpTable" -> executor.execute {
                        val entries = readArpTable()
                        runOnUiThread { result.success(entries) }
                    }
                    "getNetworkInfo" -> executor.execute {
                        val info = collectNetworkInfo()
                        runOnUiThread { result.success(info) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun collectNetworkInfo(): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>()
        val locationGranted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        out["locationPermissionGranted"] = locationGranted
        if (!locationGranted) {
            runOnUiThread {
                ActivityCompat.requestPermissions(
                    this, arrayOf(Manifest.permission.ACCESS_FINE_LOCATION), 41
                )
            }
        }

        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        // Przy pierwszym odczycie po starcie Android (zwłaszcza starszy, np. 8.1)
        // potrafi zwrócić RSSI = -127 (brak danych), mimo połączenia z WiFi.
        // Ponów odczyt kilka razy, zanim uznamy siłę sygnału za niedostępną.
        @Suppress("DEPRECATION")
        var info = wifi.connectionInfo
        var attempts = 0
        while (info != null && info.rssi == -127 && info.networkId != -1 && attempts < 5) {
            try {
                Thread.sleep(400)
            } catch (e: InterruptedException) {
                break
            }
            @Suppress("DEPRECATION")
            info = wifi.connectionInfo
            attempts++
        }
        if (info != null) {
            val ssid = info.ssid?.trim('"')
            if (!ssid.isNullOrEmpty() && ssid != "<unknown ssid>") out["ssid"] = ssid
            if (info.bssid != null && info.bssid != "02:00:00:00:00:00") out["bssid"] = info.bssid
            if (info.rssi != -127) {
                out["rssiDbm"] = info.rssi
            } else {
                // Zapasowo: siła sygnału bieżącego AP z ostatnich wyników
                // skanowania (cache systemowy, bez wymuszania nowego skanu).
                try {
                    @Suppress("DEPRECATION")
                    val match = wifi.scanResults?.firstOrNull {
                        (info.bssid != null && it.BSSID == info.bssid) ||
                            it.SSID == ssid
                    }
                    if (match != null && match.level != -127) {
                        out["rssiDbm"] = match.level
                    }
                } catch (e: SecurityException) {
                    // Brak zgody na lokalizację: RSSI zostaje niedostępne.
                }
            }
            if (info.frequency > 0) out["frequencyMhz"] = info.frequency
            if (info.linkSpeed > 0) out["linkSpeedMbps"] = info.linkSpeed
            if (Build.VERSION.SDK_INT >= 30) {
                val std = info.wifiStandard
                if (std > 0) out["wifiStandard"] = std
            }
            if (Build.VERSION.SDK_INT >= 31) {
                out["security"] = when (info.currentSecurityType) {
                    0 -> "Otwarta"
                    1 -> "WEP"
                    2 -> "WPA2"
                    3 -> "WPA2-EAP"
                    4 -> "WPA3"
                    5 -> "WPA3-EAP"
                    6 -> "WAPI"
                    7 -> "OWE"
                    else -> null
                }
            }
        }

        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = cm.activeNetwork
        val props: LinkProperties? = network?.let { cm.getLinkProperties(it) }
        if (props != null) {
            for (la in props.linkAddresses) {
                val addr = la.address
                if (addr is Inet4Address) {
                    out["ipAddress"] = addr.hostAddress
                    out["prefixLength"] = la.prefixLength
                    break
                }
            }
            val dns = props.dnsServers.mapNotNull { it.hostAddress }
            if (dns.isNotEmpty()) out["dnsServers"] = dns
            for (route in props.routes) {
                val gw = route.gateway
                if (route.isDefaultRoute && gw is Inet4Address) {
                    out["gateway"] = gw.hostAddress
                    break
                }
            }
        }
        @Suppress("DEPRECATION")
        val dhcp = wifi.dhcpInfo
        if (dhcp != null) {
            if (out["gateway"] == null && dhcp.gateway != 0) out["gateway"] = intToIp(dhcp.gateway)
            if (out["dnsServers"] == null && dhcp.dns1 != 0) {
                out["dnsServers"] = listOf(intToIp(dhcp.dns1))
            }
            if (out["ipAddress"] == null && dhcp.ipAddress != 0) {
                out["ipAddress"] = intToIp(dhcp.ipAddress)
            }
        }

        val gateway = out["gateway"] as? String
        if (gateway != null) {
            val times = mutableListOf<Double>()
            var lost = 0
            repeat(3) {
                val start = System.nanoTime()
                val ok = try {
                    InetAddress.getByName(gateway).isReachable(1000)
                } catch (e: Exception) {
                    false
                }
                if (ok) times.add((System.nanoTime() - start) / 1_000_000.0) else lost++
            }
            if (times.isNotEmpty()) {
                out["pingMs"] = times.average()
                if (times.size > 1) {
                    out["jitterMs"] = times.zipWithNext { a, b -> abs(a - b) }.average()
                }
            }
            out["lossPercent"] = lost * 100.0 / 3.0
        }
        return out
    }


    /**
     * Ping sweep ICMP bez roota: najpierw /system/bin/ping (toybox),
     * zapasowo InetAddress.isReachable. Komputer bez otwartych portów
     * odpowiada na ping albo przynajmniej na ARP wywołany pingiem,
     * więc po sweepie Dart czyta tabelę ARP.
     */
    private fun pingSweep(hosts: List<String>, timeoutMs: Int): List<Map<String, Any?>> {
        if (hosts.isEmpty()) return emptyList()
        val pool = Executors.newFixedThreadPool(48)
        try {
            val futures = hosts.map { host ->
                pool.submit(Callable<Map<String, Any?>> {
                    val ms = pingHost(host, timeoutMs)
                    mapOf<String, Any?>(
                        "ip" to host,
                        "reachable" to (ms != null),
                        "ms" to ms
                    )
                })
            }
            return futures.map { it.get() }
        } catch (e: Exception) {
            return emptyList()
        } finally {
            pool.shutdownNow()
        }
    }

    private fun pingHost(host: String, timeoutMs: Int): Double? {
        // 1) Systemowy ping: niezawodny ICMP echo na Androidzie 8.1 bez roota.
        try {
            val seconds = maxOf(1, (timeoutMs + 999) / 1000)
            val process = ProcessBuilder(
                "/system/bin/ping", "-c", "1", "-W", seconds.toString(), host
            ).redirectErrorStream(true).start()
            val output = process.inputStream.bufferedReader().readText()
            val finished = process.waitFor(
                (timeoutMs + 1500).toLong(), java.util.concurrent.TimeUnit.MILLISECONDS
            )
            if (!finished) {
                process.destroyForcibly()
            } else if (process.exitValue() == 0) {
                val match = Regex("time[=<]([0-9.]+)\\s*ms").find(output)
                return match?.groupValues?.get(1)?.toDoubleOrNull() ?: 1.0
            }
        } catch (e: Exception) {
            // Brak binarki ping: próbujemy isReachable poniżej.
        }
        // 2) Zapasowo isReachable (ICMP, a gdy niedostępny — TCP echo).
        return try {
            val start = System.nanoTime()
            if (InetAddress.getByName(host).isReachable(timeoutMs)) {
                (System.nanoTime() - start) / 1_000_000.0
            } else {
                null
            }
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Tabela ARP z /proc/net/arp, jeśli system pozwala ją odczytać.
     * Wpisy kompletne (flaga ATF_COM 0x2) po ping sweepie pokazują
     * urządzenia obecne w sieci, także z firewallem blokującym ping/TCP.
     * Na nowszych Androidach odczyt może być zablokowany — wtedy pusta lista.
     */
    private fun readArpTable(): List<Map<String, Any?>> {
        return try {
            val lines = File("/proc/net/arp").readLines()
            lines.drop(1).mapNotNull { line ->
                val fields = line.trim().split(Regex("\\s+"))
                if (fields.size < 4) return@mapNotNull null
                val ip = fields[0]
                val flags = fields[2].removePrefix("0x").toIntOrNull(16) ?: 0
                val mac = fields[3].lowercase()
                if (flags and 0x2 == 0 || mac == "00:00:00:00:00:00") {
                    return@mapNotNull null
                }
                mapOf<String, Any?>("ip" to ip, "mac" to mac, "flags" to flags)
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun intToIp(value: Int): String =
        listOf(value and 0xff, value shr 8 and 0xff, value shr 16 and 0xff, value shr 24 and 0xff)
            .joinToString(".")
}

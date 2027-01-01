package pl.montersieci.montersieci_wifi_tester

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.wifi.WifiManager
import android.net.Uri
import androidx.core.content.FileProvider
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
    private var pendingPickResult: MethodChannel.Result? = null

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
                    "scanWifi" -> scanWifi(result)
                    "copyToAppStorage" -> {
                        val source = call.argument<String>("sourcePath")
                        val name = call.argument<String>("name")
                        executor.execute {
                            val dest = copyToAppStorage(source, name)
                            runOnUiThread { result.success(dest) }
                        }
                    }
                    "shareTextFile" -> {
                        val name = call.argument<String>("fileName")
                        val content = call.argument<String>("content")
                        result.success(shareTextFile(name, content))
                    }
                    "pickTextFile" -> pickTextFile(result)
                    "deleteAppFile" -> {
                        val path = call.argument<String>("path")
                        executor.execute {
                            try {
                                if (path != null) File(path).delete()
                            } catch (e: Exception) {
                                // Plik mógł już zniknąć; usuwanie jest best-effort.
                            }
                            runOnUiThread { result.success(null) }
                        }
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
        val pool = Executors.newFixedThreadPool(64)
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

    /**
     * Skan sąsiednich sieci (etap 3): WifiManager.startScan + odbiornik
     * SCAN_RESULTS_AVAILABLE_ACTION. Wymaga zgody na lokalizację
     * i włączonej lokalizacji; Android ogranicza częstość skanów
     * (startScan zwraca false) — wtedy oddajemy wyniki z cache
     * z flagą throttled, zamiast udawać świeży skan.
     */
    private fun scanWifi(result: MethodChannel.Result) {
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val locationGranted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!locationGranted) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.ACCESS_FINE_LOCATION), 42
            )
        }
        @Suppress("DEPRECATION")
        val wifiEnabled = wifi.isWifiEnabled
        if (!wifiEnabled || !locationGranted) {
            result.success(
                mapOf<String, Any?>(
                    "results" to scanResultMaps(wifi),
                    "throttled" to false,
                    "locationGranted" to locationGranted,
                    "wifiEnabled" to wifiEnabled
                )
            )
            return
        }
        var replied = false
        fun reply(throttled: Boolean) {
            if (replied) return
            replied = true
            result.success(
                mapOf<String, Any?>(
                    "results" to scanResultMaps(wifi),
                    "throttled" to throttled,
                    "locationGranted" to true,
                    "wifiEnabled" to true
                )
            )
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                try {
                    unregisterReceiver(this)
                } catch (e: Exception) {
                    // Odbiornik mógł zostać już wyrejestrowany.
                }
                val success = intent.getBooleanExtra(
                    WifiManager.EXTRA_RESULTS_UPDATED, false
                )
                reply(throttled = !success)
            }
        }
        try {
            registerReceiver(
                receiver,
                IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
            )
        } catch (e: Exception) {
            reply(throttled = true)
            return
        }
        val started = try {
            @Suppress("DEPRECATION")
            wifi.startScan()
        } catch (e: SecurityException) {
            false
        }
        if (!started) {
            try {
                unregisterReceiver(receiver)
            } catch (e: Exception) {
                // Jak wyżej.
            }
            reply(throttled = true)
            return
        }
        // Zabezpieczenie: gdyby system nie wysłał broadcastu, oddaj cache.
        android.os.Handler(mainLooper).postDelayed({
            try {
                unregisterReceiver(receiver)
            } catch (e: Exception) {
                // Jak wyżej.
            }
            reply(throttled = true)
        }, 15000)
    }

    private fun scanResultMaps(wifi: WifiManager): List<Map<String, Any?>> {
        return try {
            @Suppress("DEPRECATION")
            val results = wifi.scanResults ?: return emptyList()
            results.map { r ->
                val map = mutableMapOf<String, Any?>(
                    "ssid" to r.SSID,
                    "bssid" to r.BSSID,
                    "frequencyMhz" to r.frequency,
                    "rssiDbm" to r.level,
                    "capabilities" to r.capabilities,
                    // channelWidth: 0=20, 1=40, 2=80, 3=160, 4=80+80 MHz.
                    "channelWidthMhz" to when (r.channelWidth) {
                        0 -> 20
                        1 -> 40
                        2 -> 80
                        3 -> 160
                        4 -> 160
                        else -> null
                    }
                )
                if (Build.VERSION.SDK_INT >= 30) {
                    val std = r.wifiStandard
                    if (std > 0) map["wifiStandard"] = std
                }
                map
            }
        } catch (e: SecurityException) {
            emptyList()
        }
    }

    /** Udostępnia plik tekstowy (eksport bazy) przez systemowy arkusz. */
    private fun shareTextFile(name: String?, content: String?): Boolean {
        if (name == null || content == null) return false
        return try {
            val dir = File(cacheDir, "exports")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, name.replace(Regex("[^A-Za-z0-9._-]"), "_"))
            file.writeText(content)
            val uri = FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "application/json"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, name)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "Eksport bazy MonterSieci"))
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Wybór pliku importu bazy przez systemowy selektor dokumentów. */
    private fun pickTextFile(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.success(null)
            return
        }
        pendingPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, 7101)
        } catch (e: Exception) {
            pendingPickResult = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7101) return
        val result = pendingPickResult ?: return
        pendingPickResult = null
        val uri: Uri? = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
            return
        }
        executor.execute {
            val text = try {
                contentResolver.openInputStream(uri)?.use { input ->
                    val bytes = input.readBytes()
                    if (bytes.size > 2_000_000) null
                    else String(bytes, Charsets.UTF_8)
                }
            } catch (e: Exception) {
                null
            }
            runOnUiThread { result.success(text) }
        }
    }

    /** Kopiuje zdjęcie planu do pamięci aplikacji (filesDir/plany). */
    private fun copyToAppStorage(source: String?, name: String?): String? {
        if (source == null || name == null) return null
        return try {
            val dir = File(filesDir, "plany")
            if (!dir.exists()) dir.mkdirs()
            val dest = File(dir, name.replace(Regex("[^A-Za-z0-9._-]"), "_"))
            File(source).inputStream().use { input ->
                dest.outputStream().use { output -> input.copyTo(output) }
            }
            dest.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}

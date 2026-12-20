package id.aangwie.lanmonitor

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.ScanResult
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.Inet4Address

class MainActivity : FlutterActivity() {
    private val channelName = "id.aangwie.lanmonitor/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getNetworkInfo" -> result.success(getNetworkInfo())
                        "getWifiStatus" -> result.success(getWifiStatus())
                        "getArpTable" -> result.success(getArpTable())
                        "openUrl" -> result.success(openUrl(call.argument<String>("url")))
                        "getAppDirs" -> result.success(getAppDirs())
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
        requestWifiPermissionsIfNeeded()
    }

    private fun requestWifiPermissionsIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val needed = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            needed.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission("android.permission.NEARBY_WIFI_DEVICES") !=
            PackageManager.PERMISSION_GRANTED
        ) {
            needed.add("android.permission.NEARBY_WIFI_DEVICES")
        }
        if (needed.isNotEmpty()) {
            requestPermissions(needed.toTypedArray(), 1001)
        }
    }

    private fun getNetworkInfo(): List<Map<String, Any?>> {
        val list = mutableListOf<Map<String, Any?>>()
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val wifiManager =
                applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            for (network in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(network) ?: continue
                val isWifi = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                val isEthernet = caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                val isVpn = caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                // Jaringan seluler operator bukan LAN lokal; lewati.
                if (!isWifi && !isEthernet && !isVpn) continue

                val lp = cm.getLinkProperties(network) ?: continue
                var ipv4: Inet4Address? = null
                var prefix = 24
                for (la in lp.linkAddresses) {
                    val addr = la.address
                    if (addr is Inet4Address && !addr.isLoopbackAddress &&
                        !addr.isLinkLocalAddress
                    ) {
                        ipv4 = addr
                        prefix = la.prefixLength
                        break
                    }
                }
                if (ipv4 == null) continue

                var gateway: String? = null
                for (route in lp.routes) {
                    val gw = route.gateway
                    if (route.isDefaultRoute && gw is Inet4Address) {
                        gateway = gw.hostAddress
                        break
                    }
                }
                if (gateway == null) {
                    for (route in lp.routes) {
                        val gw = route.gateway
                        if (gw is Inet4Address && !gw.isLoopbackAddress) {
                            gateway = gw.hostAddress
                            break
                        }
                    }
                }
                if (gateway == null) {
                    val octets = ipv4.hostAddress.split(".")
                    if (octets.size == 4) {
                        gateway = "${octets[0]}.${octets[1]}.${octets[2]}.1"
                    }
                }

                val dns = lp.dnsServers
                    .filterIsInstance<Inet4Address>()
                    .mapNotNull { it.hostAddress }

                val alias = when {
                    isWifi -> "Wi-Fi"
                    isEthernet -> "Ethernet"
                    isVpn -> "VPN"
                    else -> lp.interfaceName ?: "Jaringan"
                }
                val profile = if (isWifi) ssidForNetwork(cm, network, wifiManager) else null

                list.add(
                    mapOf(
                        "alias" to alias,
                        "description" to (lp.interfaceName ?: alias),
                        "ip" to ipv4.hostAddress,
                        "prefixLength" to prefix,
                        "gateway" to gateway,
                        "dns" to dns,
                        "profileName" to profile,
                    )
                )
            }
        } catch (_: Exception) {
        }
        return list
    }

    private fun ssidForNetwork(
        cm: ConnectivityManager,
        network: Network,
        wifiManager: WifiManager,
    ): String? {
        return try {
            val caps = cm.getNetworkCapabilities(network) ?: return null
            val info: WifiInfo? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                caps.transportInfo as? WifiInfo
            } else {
                @Suppress("DEPRECATION")
                wifiManager.connectionInfo
            }
            cleanSsid(info?.ssid)
        } catch (_: Exception) {
            null
        }
    }

    private fun cleanSsid(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        if (raw == WifiManager.UNKNOWN_SSID || raw.contains("unknown", ignoreCase = true)) {
            return null
        }
        if (raw.length >= 2 && raw.startsWith("\"") && raw.endsWith("\"")) {
            return raw.substring(1, raw.length - 1)
        }
        return raw
    }

    private fun getWifiStatus(): Map<String, Any?>? {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val wifiManager =
                applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            val network = cm.activeNetwork ?: return null
            val caps = cm.getNetworkCapabilities(network) ?: return null
            if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return null
            val info: WifiInfo? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                caps.transportInfo as? WifiInfo
            } else {
                @Suppress("DEPRECATION")
                wifiManager.connectionInfo
            }
            if (info == null) {
                return mapOf("ssid" to "Wi-Fi")
            }
            val ssid = cleanSsid(info.ssid) ?: "Wi-Fi"
            val rssi = info.rssi
            val signal = if (rssi <= -100) {
                0
            } else if (rssi >= -50) {
                100
            } else {
                ((rssi + 100) * 2).coerceIn(0, 100)
            }
            val freq = info.frequency
            var radio: String? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                radio = when (info.wifiStandard) {
                    ScanResult.WIFI_STANDARD_11AX -> "Wi-Fi 6"
                    ScanResult.WIFI_STANDARD_11AC -> "Wi-Fi 5"
                    ScanResult.WIFI_STANDARD_11N -> "Wi-Fi 4"
                    else -> null
                }
            }
            if (radio == null) {
                radio = when {
                    freq in 2400..2500 -> "2.4 GHz"
                    freq in 4900..5900 -> "5 GHz"
                    freq >= 5925 -> "6 GHz"
                    else -> null
                }
            }
            val bssid = info.bssid
            mapOf(
                "ssid" to ssid,
                "signalPercent" to signal,
                "radioType" to radio,
                "bssid" to bssid,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun getArpTable(): Map<String, String> {
        val result = mutableMapOf<String, String>()
        try {
            val file = File("/proc/net/arp")
            if (!file.canRead()) return result
            val lines = file.readLines()
            val ipRegex = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")
            val macRegex = Regex("^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$")
            for (line in lines.drop(1)) {
                val parts = line.trim().split(Regex("\\s+"))
                if (parts.size < 4) continue
                val ip = parts[0]
                val flags = parts[2]
                val mac = parts[3].lowercase()
                if (!ipRegex.matches(ip)) continue
                if (!macRegex.matches(mac)) continue
                if (flags == "0x0") continue
                if (mac == "00:00:00:00:00:00") continue
                if (mac.startsWith("ff:")) continue
                result[ip] = mac
            }
        } catch (_: Exception) {
        }
        return result
    }

    private fun openUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun getAppDirs(): Map<String, String> {
        val dataDir = filesDir.absolutePath
        val external = getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS)
            ?: getExternalFilesDir(null)
        return mapOf(
            "dataDir" to dataDir,
            "exportDir" to (external?.absolutePath ?: dataDir),
        )
    }
}

package com.dynops.bcwms.feature

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import androidx.core.os.CancellationSignal
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

/** A position reported with a job step; coordinates rounded as BC stores them. */
data class ServicePosition(val latitude: Double, val longitude: Double, val accuracyMeters: Double)

internal val SERVICE_LOCATION_PERMISSIONS = arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)

internal fun serviceHasLocationPermission(context: Context): Boolean = SERVICE_LOCATION_PERMISSIONS.any {
    ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
}

/** Null for a missing, out-of-range or (0,0) fix: such a position is never sent. */
fun servicePositionOf(latitude: Double, longitude: Double, accuracy: Float): ServicePosition? {
    if (!latitude.isFinite() || !longitude.isFinite()) return null
    if (kotlin.math.abs(latitude) > 90 || kotlin.math.abs(longitude) > 180) return null
    if (latitude == 0.0 && longitude == 0.0) return null
    val meters = if (accuracy.isFinite() && accuracy > 0) Math.round(accuracy).toDouble() else 0.0
    return ServicePosition(Math.round(latitude * 1_000_000) / 1_000_000.0, Math.round(longitude * 1_000_000) / 1_000_000.0, meters)
}

fun serviceLocationBody(serviceItemLineNo: Int, kind: String, position: ServicePosition): String = serviceActionBody(
    "serviceItemLineNo" to serviceItemLineNo, "kind" to kind, "latitude" to position.latitude,
    "longitude" to position.longitude, "accuracyMeters" to position.accuracyMeters)

/**
 * One position for a job step: the first fix any enabled provider gives within the timeout,
 * otherwise a last known position of the last ten minutes. Never tracks; null when there is
 * no permission, no provider or no fix.
 */
internal suspend fun serviceCurrentPosition(context: Context, timeoutMs: Long = 8000): ServicePosition? {
    if (!serviceHasLocationPermission(context)) return null
    val manager = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
    val fine = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
    val providers = runCatching { manager.getProviders(true) }.getOrDefault(emptyList())
        .filter { it != LocationManager.PASSIVE_PROVIDER && (fine || it != LocationManager.GPS_PROVIDER) }
    if (providers.isEmpty()) return null
    val fresh: Location? = withTimeoutOrNull(timeoutMs) {
        suspendCancellableCoroutine { continuation ->
            val signal = CancellationSignal()
            val lock = Any()
            var pending = providers.size
            continuation.invokeOnCancellation { signal.cancel() }
            providers.forEach { provider ->
                runCatching {
                    LocationManagerCompat.getCurrentLocation(manager, provider, signal, ContextCompat.getMainExecutor(context)) { location ->
                        val done = synchronized(lock) { pending -= 1; continuation.isActive && (location != null || pending == 0) }
                        if (done) { continuation.resume(location); signal.cancel() }
                    }
                }.onFailure {
                    val done = synchronized(lock) { pending -= 1; continuation.isActive && pending == 0 }
                    if (done) continuation.resume(null)
                }
            }
        }
    }
    val location = fresh ?: providers.mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }
        .filter { System.currentTimeMillis() - it.time < 10 * 60 * 1000 }.maxByOrNull { it.time }
    return location?.let { servicePositionOf(it.latitude, it.longitude, it.accuracy) }
}

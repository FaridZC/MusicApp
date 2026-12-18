package com.musicapp.music_app

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Ícono de la app (Ajustes > Ícono de la app). Cada ícono es un
 * `<activity-alias>` del manifiesto (`.Icon_<id>`); se enciende uno y se
 * apagan los demás.
 *
 * Al apagar el alias con el que se abrió la app, algunos lanzadores (EMUI
 * de Huawei, entre otros) cierran la app. Por eso el cambio queda pendiente
 * y se aplica cuando la app pasa a segundo plano sin música, o al cerrarla.
 */
object AppIconBridge {
    private const val PREFS = "app_icon"
    private const val PENDING = "pending"
    const val DEFAULT = "violeta"
    val ICONS = listOf(
        "violeta", "negro", "claro", "menta", "naranja", "azul",
        "laser", "aurora", "eclipse", "ion", "plasma", "solar",
    )

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, "musicapp/icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "current" -> result.success(pending(app) ?: current(app))
                "set" -> {
                    val id = call.arguments as? String
                    if (id == null || id !in ICONS) {
                        result.error("bad_icon", "Ícono desconocido: $id", null)
                    } else {
                        prefs(app).edit().putString(PENDING, id).apply()
                        result.success(null)
                    }
                }
                "apply" -> {
                    applyPending(app)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun pending(context: Context): String? =
        prefs(context).getString(PENDING, null)

    private fun component(context: Context, id: String) =
        ComponentName(context, "${context.packageName}.Icon_$id")

    /** Ícono encendido ahora en el lanzador. */
    fun current(context: Context): String {
        val pm = context.packageManager
        return ICONS.firstOrNull { id ->
            when (pm.getComponentEnabledSetting(component(context, id))) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> id == DEFAULT
                else -> false
            }
        } ?: DEFAULT
    }

    /** Aplica el ícono pendiente, si hay uno distinto del actual. */
    fun applyPending(context: Context) {
        val app = context.applicationContext
        val id = pending(app) ?: return
        prefs(app).edit().remove(PENDING).apply()
        if (id == current(app)) return
        val pm = app.packageManager
        try {
            // Primero el nuevo, así nunca quedan los dos apagados.
            pm.setComponentEnabledSetting(
                component(app, id),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for (other in ICONS) {
                if (other == id) continue
                pm.setComponentEnabledSetting(
                    component(app, other),
                    if (other == DEFAULT) {
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                    } else {
                        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                    },
                    PackageManager.DONT_KILL_APP,
                )
            }
        } catch (_: Exception) {
            // Si el sistema no deja, se queda el ícono de antes.
        }
    }
}

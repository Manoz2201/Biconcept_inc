package com.example.biconcept

import android.content.Context
import org.json.JSONArray

data class CallerIdHit(val name: String, val project: String)

object CallerIdStore {
    private const val PREFS = "biconcept_caller_id"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_DIRECTORY = "directory"

    fun isEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLED, false)

    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    fun setDirectoryJson(context: Context, json: String) {
        prefs(context).edit().putString(KEY_DIRECTORY, json).apply()
    }

    fun clientCount(context: Context): Int = directory(context).length()

    fun lookup(context: Context, rawNumber: String?): CallerIdHit? {
        if (rawNumber.isNullOrBlank()) return null
        val digits = rawNumber.filter { it.isDigit() }
        if (digits.isEmpty()) return null
        val keys = linkedSetOf(digits)
        if (digits.length >= 10) keys.add(digits.takeLast(10))
        if (digits.length >= 8) keys.add(digits.takeLast(8))
        val rows = directory(context)
        for (index in 0 until rows.length()) {
            val row = rows.optJSONObject(index) ?: continue
            val stored = row.optJSONArray("keys") ?: continue
            for (keyIndex in 0 until stored.length()) {
                if (keys.contains(stored.optString(keyIndex))) {
                    val name = row.optString("name").trim()
                    if (name.isEmpty()) return null
                    return CallerIdHit(name = name, project = row.optString("project").trim())
                }
            }
        }
        return null
    }

    private fun directory(context: Context): JSONArray {
        val raw = prefs(context).getString(KEY_DIRECTORY, "[]") ?: "[]"
        return try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

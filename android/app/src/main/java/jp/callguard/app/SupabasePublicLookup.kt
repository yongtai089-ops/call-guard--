package jp.callguard.app

import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONArray
import org.json.JSONObject

data class CallerMatch(val category: String, val company: String, val description: String)

object SupabasePublicLookup {
    private const val BASE_URL = "https://fqrcycsthmnwhvkmzowy.supabase.co"
    // Publishable client key only. Never place a service-role key in an Android app.
    private const val PUBLISHABLE_KEY = "sb_publishable_5OX1L-X4XG5lbzQ-_39rag_GjmrJ0Sg"

    fun find(number: String): CallerMatch? {
        val normalized = normalize(number)
        if (normalized.length !in 7..20) return null
        val body = JSONObject().put("p_phone", number).toString()
        return parseMatch(request("/rest/v1/rpc/lookup_public_caller_alerts", body))
    }

    private fun request(path: String, body: String): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(BASE_URL + path).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 1800
                readTimeout = 1800
                doOutput = true
                setRequestProperty("apikey", PUBLISHABLE_KEY)
                setRequestProperty("Authorization", "Bearer $PUBLISHABLE_KEY")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
            }
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            if (connection.responseCode !in 200..299) null
            else connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun parseMatch(json: String?): CallerMatch? {
        if (json.isNullOrBlank()) return null
        return try {
            val rows = JSONArray(json)
            if (rows.length() == 0) null else {
                val row = rows.getJSONObject(0)
                CallerMatch(
                    row.optString("category").ifBlank { "注意情報" },
                    row.optString("company_name"),
                    row.optString("description")
                )
            }
        } catch (_: Exception) {
            null
        }
    }

    internal fun normalize(value: String): String {
        val digits = value.mapNotNull { ch ->
            when {
                ch in '０'..'９' -> ('0'.code + ch.code - '０'.code).toChar()
                ch in '0'..'9' -> ch
                else -> null
            }
        }.joinToString("")
        val national = when {
            value.trim().startsWith("+81") -> digits.drop(2)
            digits.startsWith("0081") -> digits.drop(4)
            digits.startsWith("81") && digits.length >= 11 -> digits.drop(2)
            else -> digits
        }
        return if (national.startsWith("0")) national
        else if (digits != national && national.isNotEmpty()) "0$national"
        else national
    }
}

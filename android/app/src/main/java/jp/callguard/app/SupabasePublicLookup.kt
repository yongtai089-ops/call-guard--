package jp.callguard.app

import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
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

        val rpcBody = JSONObject().put("p_phone", number).toString()
        val published = request("/rest/v1/rpc/lookup_published_phone_reports", "POST", rpcBody)
        parseMatch(published)?.let { return it }

        val variants = phoneSearchVariants(normalized)
        val internalFilter = "in.(${variants.joinToString(",")})"
        val internal = request(
            "/rest/v1/published_reports?select=category,description,company_name&phone_number=" +
                encode(internalFilter) + "&order=created_at.desc&limit=1"
        )
        parseMatch(internal)?.let { return it }

        val external = request(
            "/rest/v1/external_phone_records?select=category,description,company_name&normalized_number=" +
                encode("eq.$normalized") + "&review_status=eq.approved&is_active=eq.true&limit=1"
        )
        return parseMatch(external)
    }

    private fun request(path: String, method: String = "GET", body: String? = null): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(BASE_URL + path).openConnection() as HttpURLConnection).apply {
                requestMethod = method
                connectTimeout = 1800
                readTimeout = 1800
                setRequestProperty("apikey", PUBLISHABLE_KEY)
                setRequestProperty("Authorization", "Bearer $PUBLISHABLE_KEY")
                setRequestProperty("Accept", "application/json")
                if (body != null) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=utf-8")
                }
            }
            if (body != null) {
                connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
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
        val digits = value.filter { it.isDigit() }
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

    private fun phoneSearchVariants(number: String): List<String> =
        if (number.startsWith("0") && number.length >= 7) {
            listOf(number, "81" + number.drop(1), "81$number", "0081" + number.drop(1), "0081$number").distinct()
        } else listOf(number)

    private fun encode(value: String): String = URLEncoder.encode(value, "UTF-8")
}

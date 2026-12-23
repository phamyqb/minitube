// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** InnerTube answers are walked as plain maps/lists, like the Swift version's [String: Any]. */
typealias J = Map<String, Any?>

object Js {
    val codec = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true; isLenient = true }

    fun parse(text: String): Any? = try { codec.parseToJsonElement(text).toAny() } catch (_: Exception) { null }

    fun JsonElement.toAny(): Any? = when (this) {
        is JsonObject -> LinkedHashMap<String, Any?>(size).also { m -> for ((k, v) in this) m[k] = v.toAny() }
        is JsonArray -> map { it.toAny() }
        JsonNull -> null
        is JsonPrimitive -> if (isString) content else (booleanOrNull ?: longOrNull ?: doubleOrNull ?: content)
    }

    fun toJson(v: Any?): JsonElement = when (v) {
        null -> JsonNull
        is JsonElement -> v
        is Map<*, *> -> JsonObject(v.entries.associate { (k, x) -> k.toString() to toJson(x) })
        is List<*> -> JsonArray(v.map { toJson(it) })
        is Boolean -> JsonPrimitive(v)
        is Number -> JsonPrimitive(v)
        else -> JsonPrimitive(v.toString())
    }

    fun encode(v: Any?): String = toJson(v).toString()
}

@Suppress("UNCHECKED_CAST")
fun Any?.obj(): J? = this as? Map<String, Any?>
@Suppress("UNCHECKED_CAST")
fun Any?.arr(): List<Any?>? = this as? List<Any?>
fun Any?.objs(): List<J> = arr()?.mapNotNull { it.obj() } ?: emptyList()
fun Any?.str(): String? = this as? String
fun Any?.num(): Double? = (this as? Number)?.toDouble() ?: (this as? String)?.toDoubleOrNull()
fun Any?.int(): Int? = (this as? Number)?.toInt()
fun Any?.bool(): Boolean? = this as? Boolean

/** Path walk: string keys for maps, numeric strings for list indexes. */
fun dig(o: Any?, vararg path: String): Any? {
    var cur = o
    for (k in path) {
        cur = when (cur) {
            is Map<*, *> -> cur[k]
            is List<*> -> k.toIntOrNull()?.let { cur.getOrNull(it) }
            else -> return null
        } ?: return null
    }
    return cur
}

/** simpleText / content / runs → plain text */
fun text(v: Any?): String {
    val o = v.obj() ?: return v as? String ?: ""
    o["simpleText"].str()?.let { return it }
    o["content"].str()?.let { return it }
    o["runs"].arr()?.let { runs -> return runs.mapNotNull { it.obj()?.get("text").str() }.joinToString("") }
    return ""
}

/** first value for `key` anywhere inside */
fun find(v: Any?, key: String, depth: Int = 0): Any? {
    if (depth > 14) return null
    when (v) {
        is Map<*, *> -> {
            v[key]?.let { return it }
            for (x in v.values) find(x, key, depth + 1)?.let { return it }
        }
        is List<*> -> for (x in v) find(x, key, depth + 1)?.let { return it }
    }
    return null
}

fun containsString(v: Any?, prefix: String, depth: Int = 0): Boolean {
    if (depth > 14) return false
    return when (v) {
        is String -> v.startsWith(prefix)
        is Map<*, *> -> v.values.any { containsString(it, prefix, depth + 1) }
        is List<*> -> v.any { containsString(it, prefix, depth + 1) }
        else -> false
    }
}

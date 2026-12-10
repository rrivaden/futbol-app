package futbol.core.vectors

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** A malformed vector: names the file and the JSON pointer of the problem (Requirement 11.6). */
class VectorFormatException(val file: String, val pointer: String, msg: String) :
    RuntimeException("$file $pointer: $msg")

/**
 * A strict view of one JSON value at [pointer] in [file]. Every accessor fails with a
 * [VectorFormatException] on a wrong type; [obj] checks the key set against an allowed list.
 * The runner does not re-implement the JSON Schema (`scripts/vectors.sh check` is the gate);
 * it checks what it reads, so an unknown or mistyped key never passes silently.
 */
class Node(val file: String, val pointer: String, val el: JsonElement) {
    fun fail(msg: String): Nothing = throw VectorFormatException(file, if (pointer.isEmpty()) "/" else pointer, msg)

    private fun child(key: String, e: JsonElement) =
        Node(file, "$pointer/" + key.replace("~", "~0").replace("/", "~1"), e)

    val isNull: Boolean get() = el is JsonNull

    // ---- objects ----

    /** This value as an object whose keys are all in [allowed]; [required] keys must be present. */
    fun obj(allowed: Set<String>, required: Set<String> = emptySet()): Obj {
        val o = el as? JsonObject ?: fail("expected an object, got ${describe()}")
        for (k in o.keys) if (k !in allowed) child(k, o[k]!!).fail("unknown key \"$k\" (allowed: ${allowed.sorted().joinToString()})")
        for (k in required) if (k !in o) fail("missing key \"$k\"")
        return Obj(this, o)
    }

    /** Any object, keys unchecked (the caller checks them). */
    fun anyObj(): Obj = Obj(this, el as? JsonObject ?: fail("expected an object, got ${describe()}"))

    inner class Obj(val node: Node, val o: JsonObject) {
        val keys: Set<String> get() = o.keys
        fun has(k: String) = k in o
        operator fun get(k: String): Node = node.child(k, o[k] ?: node.fail("missing key \"$k\""))
        fun opt(k: String): Node? = o[k]?.let { node.child(k, it) }
        fun entries(): List<Pair<String, Node>> = o.entries.map { (k, v) -> k to node.child(k, v) }
    }

    // ---- arrays ----

    fun arr(nonEmpty: Boolean = false): List<Node> {
        val a = el as? JsonArray ?: fail("expected an array, got ${describe()}")
        if (nonEmpty && a.isEmpty()) fail("expected a non-empty array")
        return a.mapIndexed { i, e -> child(i.toString(), e) }
    }

    // ---- scalars ----

    private fun prim(what: String): JsonPrimitive {
        val p = el as? JsonPrimitive
        if (p == null || p is JsonNull) fail("expected $what, got ${describe()}")
        return p
    }

    fun str(): String {
        val p = prim("a string")
        if (!p.isString) fail("expected a string, got ${describe()}")
        return p.content
    }

    fun bool(): Boolean {
        val p = prim("a boolean")
        if (p.isString || (p.content != "true" && p.content != "false")) fail("expected a boolean, got ${describe()}")
        return p.content == "true"
    }

    val isBool: Boolean get() = el is JsonPrimitive && !el.isString && (el.content == "true" || el.content == "false")
    val isString: Boolean get() = el is JsonPrimitive && el.isString
    val isNumber: Boolean get() = el is JsonPrimitive && el !is JsonNull && !el.isString && !isBool

    /** True for a JSON number written without fraction or exponent. */
    val isInteger: Boolean get() = isNumber && el.toString().none { it == '.' || it == 'e' || it == 'E' }

    fun long(): Long {
        val p = prim("an integer")
        if (!isInteger) fail("expected an integer, got ${describe()}")
        return p.content.toLongOrNull() ?: fail("integer out of 64-bit range: ${p.content}")
    }

    fun int(): Int {
        val v = long()
        if (v < Int.MIN_VALUE || v > Int.MAX_VALUE) fail("integer out of 32-bit range: $v")
        return v.toInt()
    }

    fun double(): Double {
        val p = prim("a number")
        if (!isNumber) fail("expected a number, got ${describe()}")
        return p.content.toDoubleOrNull() ?: fail("not a number: ${p.content}")
    }

    fun intOrNull(): Int? = if (isNull) null else int()
    fun longOrNull(): Long? = if (isNull) null else long()
    fun doubleOrNull(): Double? = if (isNull) null else double()
    fun strOrNull(): String? = if (isNull) null else str()

    /** One of [names]. */
    fun enumName(names: Collection<String>): String {
        val s = str()
        if (s !in names) fail("\"$s\" is not one of ${names.joinToString()}")
        return s
    }

    fun describe(): String = when {
        el is JsonNull -> "null"
        el is JsonObject -> "an object"
        el is JsonArray -> "an array"
        isString -> "string ${el}"
        isBool -> "boolean $el"
        else -> "number $el"
    }
}

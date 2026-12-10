package futbol.core.vectors

import kotlinx.serialization.json.Json
import java.io.File

/** Loads every Behaviour_Vector under `shared/vectors` (design "Behaviour_Vector format"). */
object VectorLoader {
    const val PROPERTY = "futbol.shared"
    const val TARGET = "android"

    private val TOP_COMMON = setOf("id", "title", "targets", "kind")
    private val TARGETS = setOf("garmin", "android", "apple")
    private val ID_RE = Regex("^[a-z0-9]+(-[a-z0-9]+)*$")

    /** One entry of a vector file: a well-formed vector or a malformed one. */
    sealed interface Entry {
        val file: String
        val index: Int
    }

    data class Loaded(
        override val file: String,
        override val index: Int,
        val id: String,
        val kind: String,
        val targets: Set<String>,
        val top: Node.Obj,
    ) : Entry

    data class Malformed(override val file: String, override val index: Int, val error: VectorFormatException) : Entry

    /** `shared/` from the system property; fails clearly if missing or incomplete. */
    fun sharedDir(): File {
        val p = System.getProperty(PROPERTY)
            ?: error("system property $PROPERTY is not set (android/core/build.gradle.kts sets it on tasks.test)")
        val dir = File(p)
        check(File(dir, "vectors").isDirectory) { "$PROPERTY=$p has no vectors/ directory" }
        val strings = File(dir.parentFile, "garmin/resources/strings/strings.xml")
        check(strings.isFile) { "missing ${strings.path} (repository root is the parent of $PROPERTY)" }
        return dir
    }

    fun load(shared: File): List<Entry> {
        val files = File(shared, "vectors").listFiles { f -> f.isFile && f.name.endsWith(".json") && f.name != "vector.schema.json" }
            ?.sortedBy { it.name } ?: emptyList()
        val out = ArrayList<Entry>()
        val seen = HashMap<String, String>()
        for (f in files) {
            val root = try {
                Node(f.name, "", Json.parseToJsonElement(f.readText(Charsets.UTF_8)))
            } catch (e: VectorFormatException) {
                out += Malformed(f.name, 0, e); continue
            } catch (e: Exception) {
                out += Malformed(f.name, 0, VectorFormatException(f.name, "/", "not valid JSON: ${e.message}")); continue
            }
            val items: List<Node> = try {
                if (root.el is kotlinx.serialization.json.JsonArray) root.arr(nonEmpty = true) else listOf(root)
            } catch (e: VectorFormatException) {
                out += Malformed(f.name, 0, e); continue
            }
            items.forEachIndexed { i, n ->
                out += try {
                    parseTop(n, i, seen)
                } catch (e: VectorFormatException) {
                    Malformed(f.name, i, e)
                }
            }
        }
        return out
    }

    private fun parseTop(n: Node, index: Int, seen: MutableMap<String, String>): Loaded {
        val head = n.anyObj()
        val kind = head["kind"].str()
        val body = when (kind) {
            "match" -> setOf("store", "steps", "final")
            "liveStatus", "present", "settingsPush", "heatMap" -> setOf("cases")
            in TableExecutors.KINDS -> setOf("cases")
            else -> head["kind"].fail("unknown kind \"$kind\"")
        }
        val top = n.obj(TOP_COMMON + body, TOP_COMMON + if (kind == "match") setOf("steps") else setOf("cases"))
        val idNode = top["id"]
        val id = idNode.str()
        if (!ID_RE.matches(id) || id.length > 80) idNode.fail("id \"$id\" is not lower-case kebab-case of at most 80 characters")
        val prev = seen[id]
        if (prev != null) idNode.fail("duplicate id \"$id\" (first in $prev)")
        seen[id] = "${n.file}${n.pointer.ifEmpty { "" }}"
        top["title"].str()
        val targets = top["targets"].arr(nonEmpty = true).map { it.enumName(TARGETS) }
        if (targets.toSet().size != targets.size) top["targets"].fail("duplicate target")
        return Loaded(n.file, index, id, kind, targets.toSet(), top)
    }
}

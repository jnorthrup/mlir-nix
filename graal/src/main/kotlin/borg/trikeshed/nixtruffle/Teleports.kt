package borg.trikeshed.nixtruffle

import borg.trikeshed.vm.Teleported
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary

// Nix values across the isolate's wall as TrikeShed's Teleported, the one value ABI of every VM edge (borg.trikeshed.vm.Teleported).
//   out: bounded.  A set or a list at `depth`, or past `elements` in all, is Opaque and its cells are not forced; a cell not yet
//        forced at `depth` is Opaque("lazy").  Asking for a table that is a whole ontology does not walk it.
//   into: every Teleported has a Nix value but Bytes and Opaque.
class Teleports(private val depth: Int, private val elements: Int = ELEMENTS) {
    private var seen = 0

    @TruffleBoundary
    fun out(cell: Any?, at: Int = 0): Teleported {
        if (cell is Thunk && at >= depth) return Teleported.Opaque("lazy")
        return when (val v = force(cell)) {
            NixNull -> Teleported.Null
            is Boolean -> Teleported.Bool(v)
            is Long -> Teleported.Num(v)
            is Double -> if (v.isFinite()) Teleported.Real(v) else Teleported.Opaque("float:$v")
            is NixString -> Teleported.Str(v.s)
            is NixPath -> Teleported.Opaque("path:${v.p}")
            is NixList ->
                if (at >= depth || seen + v.size > elements) Teleported.Opaque("list:${v.size}")
                else { seen += v.size; Teleported.Arr(v.items.map { out(it, at + 1) }) }
            is NixAttrs ->
                if (at >= depth || seen + v.size > elements) Teleported.Opaque("set:${v.size}")
                else {
                    seen += v.size
                    val m = LinkedHashMap<String, Teleported>(v.size * 2)
                    for (i in 0 until v.size) m[v.names[i]] = out(v.cells[i], at + 1)
                    Teleported.Obj(m)
                }
            else -> Teleported.Opaque("function")
        }
    }

    companion object {
        /** The most list and set cells one answer holds, as TrikeShed's own teleport bound. */
        const val ELEMENTS = 10_000
    }
}

fun nixOf(t: Teleported): Any = when (t) {
    Teleported.Null -> NixNull
    is Teleported.Bool -> t.v
    is Teleported.Num -> t.v
    is Teleported.Real -> t.v
    is Teleported.Str -> NixString(t.v)
    is Teleported.Arr -> NixList(Array<Any?>(t.v.size) { nixOf(t.v[it]) })
    is Teleported.Obj -> Rows().apply { for ((k, v) in t.v) put(k, nixOf(v)) }.set(last = true)
    is Teleported.Bytes -> throw NixError("a pointcut carries bytes, which Nix has no value for")
    is Teleported.Opaque -> throw NixError("a pointcut carries an opaque value (${t.repr}), which Nix has no value for")
}

/** The isolate's links into the parent instance: a pointcut is addressed by name, and the parent names the ones it answers. */
object Pointcut {
    @Volatile var wire: ((String, Teleported) -> Teleported)? = null

    @TruffleBoundary
    fun call(name: String, arg: Teleported): Teleported =
        (wire ?: throw NixError("pointcut '$name': this nix-truffle has no parent instance")).invoke(name, arg)
}

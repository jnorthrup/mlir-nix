package borg.trikeshed.nixtruffle

import borg.trikeshed.vm.SubVmProtocol
import borg.trikeshed.vm.Teleported
import borg.trikeshed.vm.field
import borg.trikeshed.vm.int
import borg.trikeshed.vm.str
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary
import java.io.BufferedReader
import java.io.File
import java.io.FileDescriptor
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.io.PrintStream
import java.nio.file.Files
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.system.exitProcess

// nix-truffle as an isolate: one standing instance (its JIT stays warm across requests) that speaks TrikeShed's SubVmProtocol on
// stdin and stdout, as borg.trikeshed.graal.subvm.SubVmMain does for a polyglot guest.  The parent owns the wall; it is a
// borg.trikeshed.vm.ProcessIsolateHost over a process pipe.
//
//   parent -> here   {"id":n,"op":"eval","source":NIX,"name":NAME}   evaluate NIX; keep its value as NAME; answer what it bound
//                    {"id":n,"op":"call","root":"NAME.a.b","args":[T..]}   apply the function at that path to the args; answer its value
//                    {"id":n,"op":"delegate","name":P}                the parent answers pointcut P (an unnamed pointcut is refused here)
//                    {"id":n,"op":"interrupt"|"stats"|"close"}
//                    {"id":m,"value":T} / {"id":m,"error":..}          the reply to a pointcut
//   here -> parent   {"id":n,"ok":true,"value":T} / {"id":n,"ok":false,"kind":"GUEST_ERROR","error":..}
//                    {"op":"host","id":m,"name":P,"args":[T]}          a pointcut: `builtins.hostCall "P" arg` in the Nix program
object Serve {
    /** Depth of an `eval` answer: what the source bound, a set's names. */
    const val BOUND_EVAL = 1
    /** Depth of a `call` answer and of a pointcut's argument. */
    const val BOUND_CALL = 8

    private val ops = LinkedBlockingQueue<Teleported.Obj>()
    private val replies = ConcurrentHashMap<Int, LinkedBlockingQueue<Teleported.Obj>>()
    private val hostIds = AtomicInteger()
    private val addressed = ConcurrentHashMap.newKeySet<String>()
    private val bound = HashMap<String, Any?>()  // the evaluating thread's
    private val evals = AtomicLong(); private val calls = AtomicLong(); private val hostCalls = AtomicLong()
    private lateinit var wire: PrintStream

    private fun send(message: Teleported.Obj) = synchronized(wire) { wire.println(SubVmProtocol.encode(message)); wire.flush() }

    private fun fail(id: Int, error: String) = send(Teleported.obj("id" to id, "ok" to false, "kind" to "GUEST_ERROR", "error" to error))

    private fun answer(id: Int, block: () -> Teleported) {
        try { send(Teleported.obj("id" to id, "ok" to true, "value" to block())) }
        catch (e: NixError) { fail(id, e.message ?: "nix error") }
        catch (e: StackOverflowError) { fail(id, "stack overflow") }
        catch (e: Exception) { fail(id, "internal: $e") }
    }

    /** A pointcut: the evaluating thread waits for the parent's reply, which the reader thread routes by id. */
    @TruffleBoundary
    private fun host(name: String, arg: Teleported): Teleported {
        if (name !in addressed) throw NixError("pointcut '$name' is not addressed: the parent has not named it")
        val id = hostIds.incrementAndGet()
        val reply = replies.computeIfAbsent(id) { LinkedBlockingQueue() }
        try {
            hostCalls.incrementAndGet()
            send(Teleported.obj("op" to "host", "id" to id, "name" to name, "args" to Teleported.Arr(listOf(arg))))
            val r = reply.take()
            r.str("error")?.let { throw NixError("pointcut '$name': $it") }
            return r.field("value") ?: Teleported.Null
        } finally { replies.remove(id) }
    }

    fun main(bin: String) {
        wire = PrintStream(FileOutputStream(FileDescriptor.out), false, "UTF-8")
        System.setOut(System.err)  // the wire is the protocol's alone
        val loader = Loader(File(bin).absolutePath)
        Prims.loader = loader
        Pointcut.wire = ::host
        val dir = Files.createTempDirectory("nix-truffle-serve").toFile().also { it.deleteOnExit() }
        var seq = 0

        Thread {
            val input = BufferedReader(InputStreamReader(System.`in`, Charsets.UTF_8))
            while (true) {
                val line = input.readLine() ?: break
                val m = runCatching { SubVmProtocol.decode(line) }.getOrNull() ?: continue
                if (m.str("op") == null) m.int("id")?.let { replies[it]?.offer(m) } else ops.put(m)
            }
            for (r in replies.values) r.offer(Teleported.obj("error" to "the parent closed"))
            ops.put(Teleported.obj("op" to "close", "id" to -1))
        }.apply { isDaemon = true; start() }

        // Nix recurses deeply (kif.nix, sumo.nix): the evaluating thread has the stack for it.
        Thread(null, {
            while (true) {
                val m = ops.take()
                val id = m.int("id") ?: -1
                when (val op = m.str("op")) {
                    "eval" -> answer(id) {
                        evals.incrementAndGet()
                        val name = m.str("name") ?: "eval"
                        val file = File(dir, "${seq++}-${name.replace(Regex("[^A-Za-z0-9._-]"), "_")}.nix")
                        file.writeText(m.str("source") ?: "")
                        val v = force(loader.import(file.absolutePath))
                        bound[name] = v
                        Teleports(BOUND_EVAL).out(v)
                    }
                    "call" -> answer(id) {
                        calls.incrementAndGet()
                        val root = m.str("root") ?: ""
                        val parts = root.split('.')
                        var v: Any? = bound[parts[0]] ?: throw NixError("no root '${parts[0]}': evaluate it first")
                        for (p in parts.drop(1)) v = forceAttrs(v)[p] ?: throw NixError("no attribute '$p' in '$root'")
                        val args = (m.field("args") as? Teleported.Arr)?.v ?: emptyList()
                        Teleports(BOUND_CALL).out(if (args.isEmpty()) force(v) else Apply.call(v, Array<Any?>(args.size) { nixOf(args[it]) }))
                    }
                    "delegate" -> answer(id) { addressed.add(m.str("name") ?: ""); Teleported.Null }
                    "interrupt" -> answer(id) { Teleported.Bool(false) }
                    "stats" -> answer(id) { Teleported.Str("evals=$evals calls=$calls hostCalls=$hostCalls") }
                    "close" -> { answer(id) { Teleported.Null }; exitProcess(0) }
                    "stdin", "stdin-close" -> {}
                    else -> fail(id, "unknown op $op")
                }
            }
        }, "nix-truffle-serve", 1L shl 29).apply { start(); join() }
    }
}

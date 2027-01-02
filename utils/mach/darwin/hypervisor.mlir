// What TrikeShed's legion/virtio takes from the Mac it runs on, for a kir module that is spliced beside it (host.mlir): a
// machine of Hypervisor.framework's with one processor, its memory, and this process's terminal.  Nothing here knows a
// device: what the machine finds at an address is the module's.  Every function of the framework's answers 0 when it has
// done what it was asked; when one has not, the program says so and ends (@done).
//
//   vm_open          `bytes` of memory from `ram`, the file the program's first argument names in it at `entry`, and a
//                    processor stopped there at EL1 with interrupts masked (CPSR 0x3c5).  1: no argument, 2: no such
//                    file, 3: it does not fit.  A terminal is put in raw mode until the program ends
//   vm_close         the program's end, with a status
//   vm_run           until the processor stops: 1 an exception for the host, 2 the virtual timer, 0 it was told to
//   vm_syndrome, vm_address    the exception's syndrome, and the address in the machine's memory map it was for
//   vm_register, vm_register_set    general register 0 to 30, 31 the program counter
//   vm_interrupt     whether an interrupt is pending when it runs: the framework forgets it at every stop
//   vm_timer         milliseconds until the virtual timer fires, rounded up, 0 when it has, -1 when it is off or masked
//   vm_timer_seen    the timer let through again: the framework masks it when it has stopped the processor for it
//   ram_read, ram_write    1, 2, 4 or 8 bytes at an address of the machine's, which the module has held to its memory.  The
//                    index a driver publishes is read as an acquire, and every write is a release, as virtio's rings ask
//   line_await       whether standard input has something, or has ended, within so many milliseconds; -1 waits for it
//   line_sleep       as long as that, and nothing else
//   line_read, line_write    standard input to the machine's memory, 0 at its end; the machine's memory to standard output

llvm.func @hv_vm_create(!llvm.ptr) -> i32
llvm.func @hv_vm_map(!llvm.ptr, i64, i64, i64) -> i32
llvm.func @hv_vcpu_create(!llvm.ptr, !llvm.ptr, !llvm.ptr) -> i32
llvm.func @hv_vcpu_run(i64) -> i32
llvm.func @hv_vcpu_get_reg(i64, i32, !llvm.ptr) -> i32
llvm.func @hv_vcpu_set_reg(i64, i32, i64) -> i32
llvm.func @hv_vcpu_get_sys_reg(i64, i16, !llvm.ptr) -> i32
llvm.func @hv_vcpu_set_pending_interrupt(i64, i32, i1 {llvm.zeroext}) -> i32
llvm.func @hv_vcpu_set_vtimer_mask(i64, i1 {llvm.zeroext}) -> i32
llvm.func @hv_vcpu_get_vtimer_offset(i64, !llvm.ptr) -> i32
llvm.func @mach_absolute_time() -> i64
llvm.func @mmap(!llvm.ptr, i64, i32, i32, i32, i64) -> !llvm.ptr
llvm.func @open(!llvm.ptr, i32, ...) -> i32
llvm.func @read(i32, !llvm.ptr, i64) -> i64
llvm.func @write(i32, !llvm.ptr, i64) -> i64
llvm.func @close(i32) -> i32
llvm.func @poll(!llvm.ptr, i32, i32) -> i32
llvm.func @isatty(i32) -> i32
llvm.func @tcgetattr(i32, !llvm.ptr) -> i32
llvm.func @tcsetattr(i32, i32, !llvm.ptr) -> i32
llvm.func @cfmakeraw(!llvm.ptr)
llvm.func @atexit(!llvm.ptr) -> i32
func.func private @exit(i32)
llvm.func @_exit(i32)
llvm.func @_NSGetArgc() -> !llvm.ptr
llvm.func @_NSGetArgv() -> !llvm.ptr

// where the machine's memory is here, its first address there; the processor and what it says when it stops; the terminal as
// it was (struct termios: 72 bytes)
llvm.mlir.global internal @vm_memory(0 : i64) : i64
llvm.mlir.global internal @vm_start(0 : i64) : i64
llvm.mlir.global internal @vm_processor(0 : i64) : i64
llvm.mlir.global internal @vm_exit(#llvm.zero) : !llvm.ptr
llvm.mlir.global internal @vm_value(0 : i64) : i64
llvm.mlir.global internal @terminal_was(#llvm.zero) {alignment = 8 : i64} : !llvm.array<72 x i8>

// what a function of the framework's said
func.func private @done(%said: i32) {
  %ok = arith.constant 0 : i32
  %fails = arith.cmpi ne, %said, %ok : i32
  scf.if %fails {
    %stderr = arith.constant 2 : i32
    %n = arith.constant 59 : i64
    %text = llvm.mlir.addressof @vm_refused : !llvm.ptr
    %w = llvm.call @write(%stderr, %text, %n) : (i32, !llvm.ptr, i64) -> i64
    func.call @terminal_back() : () -> ()
    %three = arith.constant 3 : i32
    llvm.call @_exit(%three) : (i32) -> ()
  }
  return
}
llvm.mlir.global internal constant @vm_refused("the hypervisor refused: has this program its entitlement?\0D\0A") : !llvm.array<59 x i8>

func.func private @terminal_back() {
  %in = arith.constant 0 : i32
  %now = arith.constant 0 : i32
  %was = llvm.mlir.addressof @terminal_was : !llvm.ptr
  %first = llvm.load %was : !llvm.ptr -> i64
  %none = arith.constant 0 : i64
  %changed = arith.cmpi ne, %first, %none : i64
  scf.if %changed {
    %r = llvm.call @tcsetattr(%in, %now, %was) : (i32, i32, !llvm.ptr) -> i32
  }
  return
}
llvm.func @terminal_at_exit() {
  func.call @terminal_back() : () -> ()
  llvm.return
}

func.func private @processor() -> i64 {
  %at = llvm.mlir.addressof @vm_processor : !llvm.ptr
  %x = llvm.load %at : !llvm.ptr -> i64
  return %x : i64
}

func.func private @here(%at: i64) -> !llvm.ptr {
  %mp = llvm.mlir.addressof @vm_memory : !llvm.ptr
  %sp = llvm.mlir.addressof @vm_start : !llvm.ptr
  %memory = llvm.load %mp : !llvm.ptr -> i64
  %start = llvm.load %sp : !llvm.ptr -> i64
  %offset = arith.subi %at, %start : i64
  %address = arith.addi %memory, %offset : i64
  %p = llvm.inttoptr %address : i64 to !llvm.ptr
  return %p : !llvm.ptr
}

func.func @vm_open(%ram: i64, %bytes: i64, %entry: i64) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %two = arith.constant 2 : i32
  %three = arith.constant 3 : i32
  %none = arith.constant 0 : i64
  %null = llvm.mlir.zero : !llvm.ptr
  %argcp = llvm.call @_NSGetArgc() : () -> !llvm.ptr
  %argc = llvm.load %argcp : !llvm.ptr -> i32
  %named = arith.cmpi sgt, %argc, %one : i32
  %answer = scf.if %named -> (i32) {
    %argvp = llvm.call @_NSGetArgv() : () -> !llvm.ptr
    %argv = llvm.load %argvp : !llvm.ptr -> !llvm.ptr
    %name_at = llvm.getelementptr %argv[1] : (!llvm.ptr) -> !llvm.ptr, !llvm.ptr
    %name = llvm.load %name_at : !llvm.ptr -> !llvm.ptr
    %fd = llvm.call @open(%name, %zero) vararg(!llvm.func<i32 (ptr, i32, ...)>) : (!llvm.ptr, i32) -> i32
    %found = arith.cmpi sge, %fd, %zero : i32
    %opened = scf.if %found -> (i32) {
      // PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE
      %prot = arith.constant 3 : i32
      %flags = arith.constant 4098 : i32
      %nofd = arith.constant -1 : i32
      %memory = llvm.call @mmap(%null, %bytes, %prot, %flags, %nofd, %none) : (!llvm.ptr, i64, i32, i32, i32, i64) -> !llvm.ptr
      %memory64 = llvm.ptrtoint %memory : !llvm.ptr to i64
      %mp = llvm.mlir.addressof @vm_memory : !llvm.ptr
      %sp = llvm.mlir.addressof @vm_start : !llvm.ptr
      llvm.store %memory64, %mp : i64, !llvm.ptr
      llvm.store %ram, %sp : i64, !llvm.ptr
      %offset = arith.subi %entry, %ram : i64
      %room = arith.subi %bytes, %offset : i64
      %end, %left = scf.while (%at = %entry, %left = %room) : (i64, i64) -> (i64, i64) {
        %p = func.call @here(%at) : (i64) -> !llvm.ptr
        %n = llvm.call @read(%fd, %p, %left) : (i32, !llvm.ptr, i64) -> i64
        %more = arith.cmpi sgt, %n, %none : i64
        %got = arith.maxsi %n, %none : i64
        %next = arith.addi %at, %got : i64
        %rest = arith.subi %left, %got : i64
        scf.condition(%more) %next, %rest : i64, i64
      } do {
      ^bb0(%at: i64, %rest: i64):
        scf.yield %at, %rest : i64, i64
      }
      %c = llvm.call @close(%fd) : (i32) -> i32
      %full = arith.cmpi eq, %left, %none : i64
      %r = scf.if %full -> (i32) {
        scf.yield %three : i32
      } else {
        func.call @start(%memory, %ram, %bytes, %entry) : (!llvm.ptr, i64, i64, i64) -> ()
        scf.yield %zero : i32
      }
      scf.yield %r : i32
    } else {
      scf.yield %two : i32
    }
    scf.yield %opened : i32
  } else {
    scf.yield %one : i32
  }
  return %answer : i32
}

func.func private @start(%memory: !llvm.ptr, %ram: i64, %bytes: i64, %entry: i64) {
  %null = llvm.mlir.zero : !llvm.ptr
  %all = arith.constant 7 : i64
  %pc = arith.constant 31 : i32
  %cpsr = arith.constant 34 : i32
  %el1h_masked = arith.constant 965 : i64
  %in = arith.constant 0 : i32
  %now = arith.constant 0 : i32
  %zero = arith.constant 0 : i32
  %a = llvm.call @hv_vm_create(%null) : (!llvm.ptr) -> i32
  func.call @done(%a) : (i32) -> ()
  %b = llvm.call @hv_vm_map(%memory, %ram, %bytes, %all) : (!llvm.ptr, i64, i64, i64) -> i32
  func.call @done(%b) : (i32) -> ()
  %cpu_at = llvm.mlir.addressof @vm_processor : !llvm.ptr
  %exit_at = llvm.mlir.addressof @vm_exit : !llvm.ptr
  %c = llvm.call @hv_vcpu_create(%cpu_at, %exit_at, %null) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> i32
  func.call @done(%c) : (i32) -> ()
  %cpu = func.call @processor() : () -> i64
  %d = llvm.call @hv_vcpu_set_reg(%cpu, %pc, %entry) : (i64, i32, i64) -> i32
  func.call @done(%d) : (i32) -> ()
  %e = llvm.call @hv_vcpu_set_reg(%cpu, %cpsr, %el1h_masked) : (i64, i32, i64) -> i32
  func.call @done(%e) : (i32) -> ()
  %tty = llvm.call @isatty(%in) : (i32) -> i32
  %is_tty = arith.cmpi ne, %tty, %zero : i32
  scf.if %is_tty {
    %was = llvm.mlir.addressof @terminal_was : !llvm.ptr
    %f = llvm.call @tcgetattr(%in, %was) : (i32, !llvm.ptr) -> i32
    %size = arith.constant 72 : i64
    %one = arith.constant 1 : i32
    %copy = llvm.alloca %one x !llvm.array<72 x i8> {alignment = 8 : i64} : (i32) -> !llvm.ptr
    "llvm.intr.memcpy"(%copy, %was, %size) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
    llvm.call @cfmakeraw(%copy) : (!llvm.ptr) -> ()
    %g = llvm.call @tcsetattr(%in, %now, %copy) : (i32, i32, !llvm.ptr) -> i32
    %back = llvm.mlir.addressof @terminal_at_exit : !llvm.ptr
    %h = llvm.call @atexit(%back) : (!llvm.ptr) -> i32
  }
  return
}

func.func @vm_close(%status: i32) {
  func.call @exit(%status) : (i32) -> ()
  return
}

func.func @vm_run() -> i32 {
  %cpu = func.call @processor() : () -> i64
  %said = llvm.call @hv_vcpu_run(%cpu) : (i64) -> i32
  func.call @done(%said) : (i32) -> ()
  %exit_at = llvm.mlir.addressof @vm_exit : !llvm.ptr
  %exit = llvm.load %exit_at : !llvm.ptr -> !llvm.ptr
  %why = llvm.load %exit : !llvm.ptr -> i32
  return %why : i32
}

// hv_vcpu_exit_t: the reason, then from byte 8 the syndrome, the virtual address and the physical one
func.func private @exception(%word: i32) -> i64 {
  %exit_at = llvm.mlir.addressof @vm_exit : !llvm.ptr
  %exit = llvm.load %exit_at : !llvm.ptr -> !llvm.ptr
  %at = llvm.getelementptr %exit[%word] : (!llvm.ptr, i32) -> !llvm.ptr, i64
  %x = llvm.load %at : !llvm.ptr -> i64
  return %x : i64
}
func.func @vm_syndrome() -> i64 {
  %word = arith.constant 1 : i32
  %x = func.call @exception(%word) : (i32) -> i64
  return %x : i64
}
func.func @vm_address() -> i64 {
  %word = arith.constant 3 : i32
  %x = func.call @exception(%word) : (i32) -> i64
  return %x : i64
}

func.func @vm_register(%i: i32) -> i64 {
  %cpu = func.call @processor() : () -> i64
  %at = llvm.mlir.addressof @vm_value : !llvm.ptr
  %said = llvm.call @hv_vcpu_get_reg(%cpu, %i, %at) : (i64, i32, !llvm.ptr) -> i32
  func.call @done(%said) : (i32) -> ()
  %x = llvm.load %at : !llvm.ptr -> i64
  return %x : i64
}
func.func @vm_register_set(%i: i32, %x: i64) {
  %cpu = func.call @processor() : () -> i64
  %said = llvm.call @hv_vcpu_set_reg(%cpu, %i, %x) : (i64, i32, i64) -> i32
  func.call @done(%said) : (i32) -> ()
  return
}

func.func @vm_interrupt(%up: i1) {
  %irq = arith.constant 0 : i32
  %cpu = func.call @processor() : () -> i64
  %said = llvm.call @hv_vcpu_set_pending_interrupt(%cpu, %irq, %up) : (i64, i32, i1) -> i32
  func.call @done(%said) : (i32) -> ()
  return
}

// CNTV_CTL_EL0 says whether the timer is on (bit 0) and not masked (bit 1), CNTV_CVAL_EL0 the count it fires at; the
// machine's count is this one's less the offset, 24 million a second
func.func @vm_timer() -> i32 {
  %control = arith.constant -8423 : i16
  %compare = arith.constant -8422 : i16
  %cpu = func.call @processor() : () -> i64
  %at = llvm.mlir.addressof @vm_value : !llvm.ptr
  %a = llvm.call @hv_vcpu_get_sys_reg(%cpu, %control, %at) : (i64, i16, !llvm.ptr) -> i32
  func.call @done(%a) : (i32) -> ()
  %ctl = llvm.load %at : !llvm.ptr -> i64
  %b = llvm.call @hv_vcpu_get_sys_reg(%cpu, %compare, %at) : (i64, i16, !llvm.ptr) -> i32
  func.call @done(%b) : (i32) -> ()
  %cval = llvm.load %at : !llvm.ptr -> i64
  %c = llvm.call @hv_vcpu_get_vtimer_offset(%cpu, %at) : (i64, !llvm.ptr) -> i32
  func.call @done(%c) : (i32) -> ()
  %offset = llvm.load %at : !llvm.ptr -> i64
  %time = llvm.call @mach_absolute_time() : () -> i64
  %count = arith.subi %time, %offset : i64
  %bits = arith.constant 3 : i64
  %on = arith.constant 1 : i64
  %state = arith.andi %ctl, %bits : i64
  %fires = arith.cmpi eq, %state, %on : i64
  %none = arith.constant 0 : i64
  %until = arith.subi %cval, %count : i64
  %left = arith.maxsi %until, %none : i64
  %round = arith.constant 23999 : i64
  %millisecond = arith.constant 24000 : i64
  %up = arith.addi %left, %round : i64
  %ms = arith.divui %up, %millisecond : i64
  %most = arith.constant 60000 : i64
  %bounded = arith.minui %ms, %most : i64
  %off = arith.constant -1 : i64
  %r = arith.select %fires, %bounded, %off : i64
  %r32 = arith.trunci %r : i64 to i32
  return %r32 : i32
}
func.func @vm_timer_seen() {
  %no = arith.constant false
  %cpu = func.call @processor() : () -> i64
  %said = llvm.call @hv_vcpu_set_vtimer_mask(%cpu, %no) : (i64, i1) -> i32
  func.call @done(%said) : (i32) -> ()
  return
}

func.func @ram_read(%at: i64, %size: i32) -> i64 {
  %p = func.call @here(%at) : (i64) -> !llvm.ptr
  %which = arith.index_cast %size : i32 to index
  %x = scf.index_switch %which -> i64
  case 1 {
    %v = llvm.load %p : !llvm.ptr -> i8
    %w = arith.extui %v : i8 to i64
    scf.yield %w : i64
  }
  case 2 {
    %v = llvm.load %p atomic acquire {alignment = 2 : i64} : !llvm.ptr -> i16
    %w = arith.extui %v : i16 to i64
    scf.yield %w : i64
  }
  case 4 {
    %v = llvm.load %p : !llvm.ptr -> i32
    %w = arith.extui %v : i32 to i64
    scf.yield %w : i64
  }
  default {
    %v = llvm.load %p : !llvm.ptr -> i64
    scf.yield %v : i64
  }
  return %x : i64
}

func.func @ram_write(%at: i64, %size: i32, %x: i64) {
  %p = func.call @here(%at) : (i64) -> !llvm.ptr
  %which = arith.index_cast %size : i32 to index
  scf.index_switch %which
  case 1 {
    %v = arith.trunci %x : i64 to i8
    llvm.store %v, %p : i8, !llvm.ptr
    scf.yield
  }
  case 2 {
    %v = arith.trunci %x : i64 to i16
    llvm.store %v, %p atomic release {alignment = 2 : i64} : i16, !llvm.ptr
    scf.yield
  }
  case 4 {
    %v = arith.trunci %x : i64 to i32
    llvm.store %v, %p : i32, !llvm.ptr
    scf.yield
  }
  default {
    llvm.store %x, %p : i64, !llvm.ptr
  }
  return
}

// struct pollfd { int fd; short events, revents }: standard input, POLLIN
func.func @line_await(%milliseconds: i32) -> i1 {
  %one = arith.constant 1 : i32
  %none = arith.constant 0 : i32
  %pollin = arith.constant 1 : i32
  %fds = llvm.alloca %one x !llvm.struct<(i32, i32)> : (i32) -> !llvm.ptr
  %events = llvm.getelementptr %fds[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.struct<(i32, i32)>
  llvm.store %none, %fds : i32, !llvm.ptr
  llvm.store %pollin, %events : i32, !llvm.ptr
  %n = llvm.call @poll(%fds, %one, %milliseconds) : (!llvm.ptr, i32, i32) -> i32
  %has = arith.cmpi sgt, %n, %none : i32
  return %has : i1
}
func.func @line_sleep(%milliseconds: i32) {
  %none = arith.constant 0 : i32
  %null = llvm.mlir.zero : !llvm.ptr
  %n = llvm.call @poll(%null, %none, %milliseconds) : (!llvm.ptr, i32, i32) -> i32
  return
}

func.func @line_read(%at: i64, %room: i32) -> i32 {
  %in = arith.constant 0 : i32
  %p = func.call @here(%at) : (i64) -> !llvm.ptr
  %bytes = arith.extui %room : i32 to i64
  %n = llvm.call @read(%in, %p, %bytes) : (i32, !llvm.ptr, i64) -> i64
  %n32 = arith.trunci %n : i64 to i32
  %none = arith.constant 0 : i32
  %got = arith.maxsi %n32, %none : i32
  return %got : i32
}

func.func @line_write(%at: i64, %bytes: i32) {
  %out = arith.constant 1 : i32
  %none = arith.constant 0 : i64
  %p = func.call @here(%at) : (i64) -> !llvm.ptr
  %all = arith.extui %bytes : i32 to i64
  %left = scf.while (%done = %none) : (i64) -> i64 {
    %rest = arith.subi %all, %done : i64
    %from = llvm.getelementptr %p[%done] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %n = llvm.call @write(%out, %from, %rest) : (i32, !llvm.ptr, i64) -> i64
    %wrote = arith.cmpi sgt, %n, %none : i64
    %now = arith.addi %done, %n : i64
    %short = arith.cmpi slt, %now, %all : i64
    %more = arith.andi %wrote, %short : i1
    scf.condition(%more) %now : i64
  } do {
  ^bb0(%now: i64):
    scf.yield %now : i64
  }
  return
}

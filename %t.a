module {
  kir.func @"t.f(kotlin.Int,S)" (!kir.type<"kotlin.Int">, !kir.type<"S">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%arg0: !kir.type<"kotlin.Int">, %arg1: !kir.type<"S">):
    %0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %1 = kir.cell %0 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %2 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %3 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %7 = kir.cell_get %1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %8 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%7, %arg0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean">
      kir.yield %8 : !kir.type<"kotlin.Boolean">
    } body {
      %7 = kir.cell_get %1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %8 = kir.call "s.yield(kotlin.Int)"(%arg1, %7) : (!kir.type<"S">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {suspend}
      %9 = kir.cell_get %1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %10 = kir.call "kotlin.Int.plus(kotlin.Int)"(%9, %2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      kir.cell_set %1, %10 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %4 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %5 = kir.call "s.yield(kotlin.Int)"(%arg1, %4) : (!kir.type<"S">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {suspend}
    %6 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %6 : !kir.type<"kotlin.Unit">
  }
}


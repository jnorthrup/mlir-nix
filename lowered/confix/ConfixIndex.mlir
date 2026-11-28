// ConfixIndex.mlir -- the bodies of the confix dialect's confix.index and confix.columns (Confix.td): a JSON or CBOR
// text's index as TrikeShed hands it out (ConfixIndexK's Spans, Tags and DirectChildren, and the kid series) and its
// Columns facet (ConfixColumns.kt).  trikeshed-lower-cursors lowers each of the two ops into a call of its function here
// (ConfixDialect.cpp), so what the ops do is written once, in the confix dialect's reads of the scan's record and in
// TrikeShed's ops, and not built op by op by the lowering.
//
//   confix_index(bytes, syntax) -> spans, tags, kids, kid, fault, at
//       the scan (confix.scan, into a record sized for the text), then the rows' columns, each a series over
//       confix.row, and the kid series over confix.kid.  After a fault the series are empty.
//   confix_columns(rows, kids, text, objects, names, at) -> table
//       ConfixColumns.kt's slots, a column after the other: cell c * size(objects) + r is the row of the value of the
//       member of objects[r] whose key is written as name c (names[at[c]]: the names are one text and each one's
//       (start, length) in it), the last such member's, or -1.
//   confix_column(table, width, c) -> column
//       column c of that table as cells of its own: a cursor's column, which whoever holds the cursor frees.
//
// A series is its buffer at a function's boundary (memref<?xT, strided<[1], offset: ?>>: trikeshed-lower-cursors), so a
// module that lowers one of the ops calls these by name with the buffers it has, and every result is a buffer of its own, which
// the caller frees.  Lowered by mlnix-opt --trikeshed-lower-cursors --confix-to-llvm (the scan's ops), then the buffer
// pipeline.  Whoever links a module that lowered one of the ops links this: lib/CMakeLists.txt puts it in TrikeShedRuntime with
// the scanner (lib/Confix/confix.ll) for the tests that run a lowered module; utils/mlnixci's Makefile links its LLVM IR
// into the modules that call it.  The rows are numbered in 32 bits and read unsigned, as the scanner writes them.

!text = !trikeshed.series<i8>
!s32 = !trikeshed.series<i32>
!tw = !trikeshed.twin<i32>
!tp = !trikeshed.twinpacked<i32>
!spans = !trikeshed.series<!tw>
!pieces = !trikeshed.series<!tp>
!ix = !trikeshed.cursor<"ConfixIndex", [!tw, i8, !tp]>
!ik = !trikeshed.colkey<"ConfixIndex">
// Confix.td's Flat record (total, fault, at, room, span, tag, depth, start, kid, work) and the CharSeries the scan reads
// (size, data, pos, limit, mark)
!flat = !llvm.struct<(i32, i32, i32, i32, ptr, ptr, ptr, ptr, ptr, ptr)>
!chars = !llvm.struct<(i32, ptr, i32, i32, i32)>

// ---- confix.index

// The record's six arrays are one block of 32-bit words, sized for room = n + 1 rows (a JSON or CBOR text of n bytes has
// at most n): span 2 room, depth room, start room + 1, kid room, work 3 room, then the tags' room bytes.
func.func @confix_index(%bytes: memref<?xi8, strided<[1], offset: ?>>, %syntax: i32) -> (!spans, !text, !pieces, !s32, i32, i32) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %c3 = arith.constant 3 : index
  %c4 = arith.constant 4 : index
  %c5 = arith.constant 5 : index
  %c8 = arith.constant 8 : index
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %unset = arith.constant -1 : i32
  %n = memref.dim %bytes, %c0 : memref<?xi8, strided<[1], offset: ?>>
  %room = arith.addi %n, %c1 : index
  %room2 = arith.muli %room, %c2 : index
  %room3 = arith.muli %room, %c3 : index
  %room4 = arith.muli %room, %c4 : index
  %room5 = arith.muli %room, %c5 : index
  %room8 = arith.muli %room, %c8 : index
  %kidAt = arith.addi %room4, %c1 : index
  %workAt = arith.addi %room5, %c1 : index
  %tagAt = arith.addi %room8, %c1 : index
  %tagRoom = arith.addi %room, %c3 : index
  %tagWords = arith.divui %tagRoom, %c4 : index
  %words = arith.addi %tagAt, %tagWords : index
  %block = memref.alloc(%words) : memref<?xi32>
  %blockAt = memref.extract_aligned_pointer_as_index %block : memref<?xi32> -> index
  %blockWord = arith.index_castui %blockAt : index to i64
  %span = llvm.inttoptr %blockWord : i64 to !llvm.ptr
  %depthOff = arith.index_castui %room2 : index to i64
  %startOff = arith.index_castui %room3 : index to i64
  %kidOff = arith.index_castui %kidAt : index to i64
  %workOff = arith.index_castui %workAt : index to i64
  %tagOff = arith.index_castui %tagAt : index to i64
  %depth = llvm.getelementptr %span[%depthOff] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %start = llvm.getelementptr %span[%startOff] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %kid = llvm.getelementptr %span[%kidOff] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %work = llvm.getelementptr %span[%workOff] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %tag = llvm.getelementptr %span[%tagOff] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  // the record, and the text as the CharSeries the scan reads: its bytes start at its view's offset
  %flat = llvm.alloca %one x !flat : (i32) -> !llvm.ptr
  %chars = llvm.alloca %one x !chars : (i32) -> !llvm.ptr
  %room32 = arith.index_castui %room : index to i32
  %f3 = llvm.getelementptr %flat[0, 3] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f4 = llvm.getelementptr %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f5 = llvm.getelementptr %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f6 = llvm.getelementptr %flat[0, 6] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f7 = llvm.getelementptr %flat[0, 7] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f8 = llvm.getelementptr %flat[0, 8] : (!llvm.ptr) -> !llvm.ptr, !flat
  %f9 = llvm.getelementptr %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
  llvm.store %room32, %f3 : i32, !llvm.ptr
  llvm.store %span, %f4 : !llvm.ptr, !llvm.ptr
  llvm.store %tag, %f5 : !llvm.ptr, !llvm.ptr
  llvm.store %depth, %f6 : !llvm.ptr, !llvm.ptr
  llvm.store %start, %f7 : !llvm.ptr, !llvm.ptr
  llvm.store %kid, %f8 : !llvm.ptr, !llvm.ptr
  llvm.store %work, %f9 : !llvm.ptr, !llvm.ptr
  %base, %offset, %size, %stride = memref.extract_strided_metadata %bytes : memref<?xi8, strided<[1], offset: ?>> -> memref<i8>, index, index, index
  %bytesAt = memref.extract_aligned_pointer_as_index %bytes : memref<?xi8, strided<[1], offset: ?>> -> index
  %firstAt = arith.addi %bytesAt, %offset : index
  %firstWord = arith.index_castui %firstAt : index to i64
  %data = llvm.inttoptr %firstWord : i64 to !llvm.ptr
  %n32 = arith.index_castui %n : index to i32
  %s0 = llvm.getelementptr %chars[0, 0] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s1 = llvm.getelementptr %chars[0, 1] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s2 = llvm.getelementptr %chars[0, 2] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s3 = llvm.getelementptr %chars[0, 3] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s4 = llvm.getelementptr %chars[0, 4] : (!llvm.ptr) -> !llvm.ptr, !chars
  llvm.store %n32, %s0 : i32, !llvm.ptr
  llvm.store %data, %s1 : !llvm.ptr, !llvm.ptr
  llvm.store %zero, %s2 : i32, !llvm.ptr
  llvm.store %n32, %s3 : i32, !llvm.ptr
  llvm.store %unset, %s4 : i32, !llvm.ptr
  %json = arith.cmpi eq, %syntax, %zero : i32
  %fault, %at = scf.if %json -> (i32, i32) {
    %f, %a = confix.scan json %chars into %flat : !llvm.ptr, !llvm.ptr
    scf.yield %f, %a : i32, i32
  } else {
    %f, %a = confix.scan cbor %chars into %flat : !llvm.ptr, !llvm.ptr
    scf.yield %f, %a : i32, i32
  }
  %total = confix.size %flat : !llvm.ptr
  %ok = arith.cmpi eq, %fault, %zero : i32
  %found = arith.index_castui %total : i32 to index
  %rows = arith.select %ok, %found, %c0 : index
  // Spans (open, close), Tags, and DirectChildren as (first, count) into the kids
  %spans = trikeshed.series %rows : !spans {
  ^bb0(%r: index):
    %k = arith.index_cast %r : index to i32
    %open, %close, %t, %d, %first, %count = confix.row %flat[%k] : !llvm.ptr
    %s = trikeshed.j %open, %close : i32, i32 -> !tw
    trikeshed.yield %s : !tw
  }
  %tags = trikeshed.series %rows : !text {
  ^bb0(%r: index):
    %k = arith.index_cast %r : index to i32
    %open, %close, %t, %d, %first, %count = confix.row %flat[%k] : !llvm.ptr
    %t8 = arith.trunci %t : i32 to i8
    trikeshed.yield %t8 : i8
  }
  %kids = trikeshed.series %rows : !pieces {
  ^bb0(%r: index):
    %k = arith.index_cast %r : index to i32
    %open, %close, %t, %d, %first, %count = confix.row %flat[%k] : !llvm.ptr
    %p = trikeshed.j %first, %count : i32, i32 -> !tp
    trikeshed.yield %p : !tp
  }
  // the kid series: every row but the root, as many as where the last row's children end
  %some = arith.cmpi ne, %rows, %c0 : index
  %nk = scf.if %some -> (index) {
    %last = arith.subi %rows, %c1 : index
    %k = arith.index_cast %last : index to i32
    %open, %close, %t, %d, %first, %count = confix.row %flat[%k] : !llvm.ptr
    %end = arith.addi %first, %count : i32
    %e = arith.index_castui %end : i32 to index
    scf.yield %e : index
  } else {
    scf.yield %c0 : index
  }
  %kid_series = trikeshed.series %nk : !s32 {
  ^bb0(%i: index):
    %k = arith.index_cast %i : index to i32
    %row = confix.kid %flat[%k] : !llvm.ptr
    trikeshed.yield %row : i32
  }
  return %spans, %tags, %kids, %kid_series, %fault, %at : !spans, !text, !pieces, !s32, i32, i32
}

// ---- confix.columns

func.func @confix_columns(%rows: !ix, %kids: !s32, %text: !text, %objects: !s32, %names: !text, %at: !pieces) -> !s32 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %zero = arith.constant 0 : i32
  %none = arith.constant -1 : i32
  %one64 = arith.constant 1 : i64
  %c63_64 = arith.constant 63 : i64
  %string = arith.constant 4 : i8
  %object = arith.constant 5 : i8
  %k0 = trikeshed.key 0 : !ik
  %k1 = trikeshed.key 1 : !ik
  %k2 = trikeshed.key 2 : !ik
  %spans = trikeshed.column %rows[%k0] : !ix, !ik -> !spans
  %tags = trikeshed.column %rows[%k1] : !ix, !ik -> !text
  %children = trikeshed.column %rows[%k2] : !ix, !ik -> !pieces
  %m = trikeshed.size %objects : !s32
  %width = trikeshed.size %at : !pieces
  %cells = arith.muli %m, %width : index
  %slots = memref.alloc(%cells) : memref<?xi32>
  scf.for %i = %c0 to %cells step %c1 {
    memref.store %none, %slots[%i] : memref<?xi32>
  }
  // the names by length: head[min(length, 63)] the last name of that length, next[c] the one before it
  %c63 = arith.constant 63 : index
  %c64 = arith.constant 64 : index
  %head = memref.alloca() : memref<64xi32>
  %next = memref.alloca(%width) : memref<?xi32>
  scf.for %b = %c0 to %c64 step %c1 {
    memref.store %none, %head[%b] : memref<64xi32>
  }
  scf.for %c = %c0 to %width step %c1 {
    %piece = trikeshed.at %at[%c] : !pieces, index -> !tp
    %size32 = trikeshed.second %piece : !tp -> i32
    %size = arith.index_castui %size32 : i32 to index
    %b = arith.minui %size, %c63 : index
    %before = memref.load %head[%b] : memref<64xi32>
    memref.store %before, %next[%c] : memref<?xi32>
    %me = arith.index_castui %c : index to i32
    memref.store %me, %head[%b] : memref<64xi32>
  }
  scf.for %r = %c0 to %m step %c1 {
    %obj32 = trikeshed.at %objects[%r] : !s32, index -> i32
    %obj = arith.index_castui %obj32 : i32 to index
    %tag = trikeshed.at %tags[%obj] : !text, index -> i8
    %isObject = arith.cmpi eq, %tag, %object : i8
    scf.if %isObject {
      // its members: a key and a value, alternating (a key with no value after it is none)
      %fc = trikeshed.at %children[%obj] : !pieces, index -> !tp
      %first32 = trikeshed.first %fc : !tp -> i32
      %count32 = trikeshed.second %fc : !tp -> i32
      %first = arith.index_castui %first32 : i32 to index
      %count = arith.index_castui %count32 : i32 to index
      %members = arith.divui %count, %c2 : index
      scf.for %j = %c0 to %members step %c1 {
        %j2 = arith.muli %j, %c2 : index
        %keyAt = arith.addi %first, %j2 : index
        %valueAt = arith.addi %keyAt, %c1 : index
        %key32 = trikeshed.at %kids[%keyAt] : !s32, index -> i32
        %value = trikeshed.at %kids[%valueAt] : !s32, index -> i32
        %key = arith.index_castui %key32 : i32 to index
        %keyTag = trikeshed.at %tags[%key] : !text, index -> i8
        %isString = arith.cmpi eq, %keyTag, %string : i8
        scf.if %isString {
          // the key as written, between its quotes: [open + 1, close); in 64 bits, so that a string cut short at the
          // text's end (close = open) has the length -1, which is no name's
          %span = trikeshed.at %spans[%key] : !spans, index -> !tw
          %open32 = trikeshed.first %span : !tw -> i32
          %close32 = trikeshed.second %span : !tw -> i32
          %open = arith.extui %open32 : i32 to i64
          %close = arith.extui %close32 : i32 to i64
          %inner = arith.addi %open, %one64 : i64
          %len = arith.subi %close, %inner : i64
          %bucket64 = arith.minui %len, %c63_64 : i64
          %bucket = arith.index_castui %bucket64 : i64 to index
          %chain = memref.load %head[%bucket] : memref<64xi32>
          scf.while (%cur = %chain) : (i32) -> i32 {
            %more = arith.cmpi ne, %cur, %none : i32
            scf.condition(%more) %cur : i32
          } do {
          ^bb0(%c32: i32):
            %c = arith.index_castui %c32 : i32 to index
            %piece = trikeshed.at %at[%c] : !pieces, index -> !tp
            %size32 = trikeshed.second %piece : !tp -> i32
            %size = arith.extui %size32 : i32 to i64
            %sized = arith.cmpi eq, %len, %size : i64
            scf.if %sized {
              %from32 = trikeshed.first %piece : !tp -> i32
              %from = arith.index_castui %from32 : i32 to index
              %innerAt = arith.index_castui %inner : i64 to index
              %n = arith.index_castui %len : i64 to index
              %empty = arith.cmpi eq, %n, %c0 : index
              %lead = scf.if %empty -> i1 {
                %yes = arith.constant true
                scf.yield %yes : i1
              } else {
                %b0 = trikeshed.at %text[%innerAt] : !text, index -> i8
                %b1 = trikeshed.at %names[%from] : !text, index -> i8
                %e0 = arith.cmpi eq, %b0, %b1 : i8
                scf.yield %e0 : i1
              }
              scf.if %lead {
                %written = trikeshed.slice %text[%innerAt, %n] : !text -> !text
                %name = trikeshed.slice %names[%from, %n] : !text -> !text
                %order = trikeshed.compare %written, %name : !text, !text
                %same = arith.cmpi eq, %order, %zero : i32
                scf.if %same {
                  %column = arith.muli %c, %m : index
                  %cell = arith.addi %column, %r : index
                  memref.store %value, %slots[%cell] : memref<?xi32>
                }
              }
            }
            %after = memref.load %next[%c] : memref<?xi32>
            scf.yield %after : i32
          }
        }
      }
    }
  }
  %table = trikeshed.text %slots : memref<?xi32> -> !s32
  return %table : !s32
}

func.func @confix_column(%table: !s32, %width: index, %c: index) -> !s32 {
  %all = trikeshed.size %table : !s32
  %m = arith.divui %all, %width : index
  %from = arith.muli %c, %m : index
  %run = trikeshed.slice %table[%from, %m] : !s32 -> !s32
  %cells = memref.alloc(%m) : memref<?xi32>
  %end = trikeshed.drain %run, %cells : !s32, memref<?xi32> -> index
  %column = trikeshed.text %cells : memref<?xi32> -> !s32
  return %column : !s32
}

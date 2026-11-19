(**pp -syntax camlp5o *)

open OUnit2

let test_simple ctxt = ()


let suite = "Test Antlrtest" >::: [
      "simple"   >:: test_simple
    ]

let _ = 
if not !Sys.interactive then
  run_test_tt_main suite
else ()

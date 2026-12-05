open Antlr
open Exec

let init ~atn ~actions ~sempreds ~input ~output =
  let decisionToDFA : DFA.t array =
    atn.Atn.decisionToState
    |> Dynarray.to_array
    |> Array.mapi (fun i stid ->
           DFA.init atn Atn.LEXER stid i
         ) in
  let recog = R.init input ~output ~actions ~sempreds () in
  let interp : LAS.t =
    Tracelog.with_disabled (fun () ->
        LAS.init atn decisionToDFA [] ~recog ()
      ) ()
  in
  Tracelog.with_disabled (fun () ->
      Lexer.init ~recog ~interp ()
    ) ()

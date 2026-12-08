(**pp -syntax camlp5o -package pa_ppx_regexp,pa_ppx.deriving_plugins.std *)

let hey () = Cmdliner.Cmd.Exit.ok
let ho () = Cmdliner.Cmd.Exit.ok

open Pa_ppx_base
open Ppxutil
open Pa_ppx_utils
open Coll
open Cmdliner
open Cmdliner.Term.Syntax

open Antlr
open Atn

let caches = Simulate.Caches.mk () ;;
Exec.file_init ~dfast_cache:caches.dfast ~acs_cache:caches.acs ~ac_cache:caches.ac () ;;

module EmitATN = struct

let pp_option ppf pps = function
    None -> Fmt.(pf pps "None")
  | Some x -> Fmt.(pf pps "Some %a" ppf x)

let emit ~debug file =
  Atn.debug := debug ;
  let raw_atn =
    file
    |>  Bos.OS.File.read
    |> Result.get_ok
    |> Interp_syntax.read_raw in

    Fmt.(pf stdout
{|
let raw_atn = Antlr.Interp.Raw.{
  token_literal_names = Dynarray.of_list [%a]
; token_symbolic_names = Dynarray.of_list [%a]
; rule_names = Dynarray.of_list [%a]
; channel_names = Dynarray.of_list [%a]
; mode_names = Dynarray.of_list [%a]
; atn = [%a]@ 
 }
 |}
(Util.dynarray ~sep:semi (pp_option Dump.string)) raw_atn.Interp.Raw.token_literal_names
(Util.dynarray ~sep:semi (pp_option Dump.string)) raw_atn.Interp.Raw.token_symbolic_names
(Util.dynarray ~sep:semi Dump.string) raw_atn.Interp.Raw.rule_names
(Util.dynarray ~sep:semi (pp_option Dump.string)) raw_atn.Interp.Raw.channel_names
(Util.dynarray ~sep:semi Dump.string) raw_atn.Interp.Raw.mode_names
(list ~sep:semi int) raw_atn.Interp.Raw.atn) ;
         ()

let cmd =
let file =
  let docv = "The file to read-and-convert to OCaml." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

let debug =
  let doc = "enable debugging." in
  Arg.(value & flag & info ["debug"] ~doc) in

  let doc = "Convert an ATN to OCaml" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "emit-ocaml-atn" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file and+ debug in
  emit ~debug (Fpath.v file) ;
  Cmdliner.Cmd.Exit.ok

end

module EmitConstants = struct

let pp_option ppf pps = function
    None -> Fmt.(pf pps "None")
  | Some x -> Fmt.(pf pps "Some %a" ppf x)

let emit ~debug file =
  Atn.debug := debug ;
  let raw_atn =
    file
    |>  Bos.OS.File.read
    |> Rresult.R.failwith_error_msg
    |> Interp_syntax.read_raw in

  let open Interp.Raw in
  let channel_constants =
    raw_atn.channel_names
    |> Dynarray.to_list
    |> List.filter Std.isSome
    |> List.mapi (fun i -> function (Some n) -> (n,i) | None -> assert false) in
  let mode_constants =
    raw_atn.mode_names
    |> Dynarray.to_list
    |> List.mapi (fun i n -> (n,i)) in
  let token_constants =
    raw_atn.token_symbolic_names
    |> Dynarray.to_list
    |> List.mapi (fun i -> Option.map (fun n -> (n, i)))
    |> List.filter_map (fun x -> x) in

  let pp1 pps (n,i) = Fmt.(pf pps "let _%s = %d" n i) in

    Fmt.(pf stdout
{|
 module Channels = struct
 %a
 end
 module Modes = struct
 %a
 end
 module Tokens = struct
 %a
 end
 |}
(list ~sep:(const string "\n") pp1) channel_constants
(list ~sep:(const string "\n") pp1) mode_constants
(list ~sep:(const string "\n") pp1) token_constants
    ) ;
    ()

let cmd =
let file =
  let docv = "The file to read-and-convert to OCaml." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

let debug =
  let doc = "enable debugging." in
  Arg.(value & flag & info ["debug"] ~doc) in

  let doc = "Convert an ATN to OCaml" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "emit-ocaml-constants" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file and+ debug in
  emit ~debug (Fpath.v file) ;
  Cmdliner.Cmd.Exit.ok

end

module EmitLexer = struct
open Parse_antlrv4

let emit ~debug ~grammar_lib ~interp_file ~constants_module file =
  if constants_module = "" then
    failwith "must specify constants-moodule" ;
  EmitATN.emit ~debug interp_file ;
  Grammar_tools.generate_lexer ~path:[Fpath.v grammar_lib] ~constants_module file

let cmd =
let file =
  let docv = "The file to read-and-convert to OCaml." in
  let absent = "absent." in
  Arg.(value & pos 0 file "" & info [] ~absent ~docv) in

let interp_file =
  let docv = "interp-file: ANTLR-generated .interp file for lexer." in
  Arg.(value & opt file "" & info ["i"; "interp-file"] ~docv) in

let constants_module =
  let docv = "constants-module: module mame into which emitted constants were written." in
  Arg.(value & opt string "" & info ["constants-module"] ~docv) in

let grammar_lib =
  let docv = "grammar-lib: directory for looking up grammar files." in
  Arg.(value & opt dir "" & info ["grammar-lib"] ~docv) in

let debug =
  let doc = "enable debugging." in
  Arg.(value & flag & info ["debug"] ~doc) in

  let doc = "Convert an ATN to OCaml" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "emit-ocaml-lexer" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file and+ debug and+ constants_module and+ interp_file and+ grammar_lib in
  emit ~debug ~grammar_lib ~interp_file:(Fpath.v interp_file) ~constants_module (Fpath.v file) ;
  Cmdliner.Cmd.Exit.ok

end

module Dump = struct
open State
let check_rule_separation atn =
  let state2rule = MHM.mk 23 in
  atn.states
  |> State.iter
       (fun st ->
         MHM.add state2rule (st.stateNumber, st.ruleIndex)
       ) ;
  atn.states
  |> State.iter
       (fun st ->
         st.State.transitions
         |> List.iter
              (fun e ->
                let t = Edge.target e in
                if MHM.map state2rule st.stateNumber <> MHM.map state2rule t then
                  Fmt.(pf stderr "transition %a (rule %d) -> %a (rule %d) (type %s)@."
                         dump_state_id st.stateNumber
                         (MHM.map state2rule st.stateNumber)
                         dump_state_id t
                         (MHM.map state2rule t)
                         (Edge.serialization_type_string e))
       ))

let dump ~json ~debug ~disable_verify ~check_rule_separation:check file =
  Antlr.Atn.debug := debug ;
  let atn =
    file
    |> Fpath.v
    |>  Bos.OS.File.read
    |> Result.get_ok
    |> Antlr.Interp_syntax.read_raw
    |> Antlr.Atn.Deser.deser ~verify:(not disable_verify) in
  if json then
    Fmt.(pf stdout "%a@." (Yojson.Safe.pretty_print ~std:true) (Yojson.Safe.sort (Antlr.Atn.to_yojson atn)))
  else
    Fmt.(pf stdout "%a@." Antlr.Atn.dump atn) ;
  if check then
    check_rule_separation atn ;
  ()

let cmd =
let file =
  let docv = "The file to read-and-dump." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

let debug =
  let doc = "enable debugging." in
  Arg.(value & flag & info ["debug"] ~doc) in

let check_rule_separation =
  let doc = "check that rules don't share states." in
  Arg.(value & flag & info ["check-rule-separation"] ~doc) in

let json =
  let doc = "JSON output." in
  Arg.(value & flag & info ["json"] ~doc) in

let disable_verify =
  let doc = "disable verify." in
  Arg.(value & flag & info ["disable-verify"] ~doc) in

  let doc = "dump an ATN" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "dump" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file and+ debug and+ json and+ disable_verify and+ check_rule_separation in
  dump ~check_rule_separation ~json ~debug ~disable_verify file ;
  Cmdliner.Cmd.Exit.ok

end

module Graph = struct
let graph ~xdot ~with_rule_index ~ruleIndex file =
  let ruleIndex = if ruleIndex = -1 then None else Some ruleIndex in
  let atn =
    file
    |> Fpath.v
    |>  Bos.OS.File.read
    |> Result.get_ok
    |> Interp_syntax.read_raw
    |> Atn.Deser.deser ~verify:false in

  let states =
    atn.states
    |> State.states_to_list
    |> List.filter_map
         (fun st -> match ruleIndex with
                      None -> Some st
                    | Some n when st.State.ruleIndex = n -> Some st
                    | _ -> None) in

  let edge_label = function
      Edge.RuleTransition {ruleIndex} -> Fmt.(str "<rule %d>" ruleIndex)
    | SetTransition {set} -> Fmt.(str "<set %a>" IntervalSet.dump set)
    | RangeTransition {label} -> Fmt.(str "<range %a>" IntervalSet.dump label)
    | AtomTransition {label} -> Fmt.(str "<atom %a>" IntervalSet.dump label)
    | t -> Edge.serialization_type_string t in
  let edges =
  states
  |> List.concat_map
       (fun st ->
         st.State.transitions
         |> List.map (fun e ->
                (st.State.stateNumber,
                 edge_label e,
                 Edge.target e))
       ) in

  if xdot then
    Visualization.to_dot ~with_rule_index stdout atn edges
  else
    List.iter (fun (s,e,t) ->
        Fmt.(pf stdout "%a -[%s]-> %a\n"
               dump_state_id s
               e
               dump_state_id t)) edges

let cmd =
let file =
  let docv = "The file to convert to dot format." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

let xdot =
  let doc = "output graphviz (xdot) format." in
  Arg.(value & flag & info ["x"; "xdot"] ~doc) in

let with_rule_index =
  let doc = "include ruleIndex in state-label." in
  Arg.(value & flag & info ["with-rule-index"] ~doc) in

  let ruleIndex =
    let docv = "rule-index" in
    Arg.(value & opt int (-1) & info ["r"; "rule-index"] ~docv) in

  let doc = "convert an ATN to dot" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "graph" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file and+ ruleIndex and+ xdot and+ with_rule_index in
  graph ~with_rule_index ~xdot ~ruleIndex file ;
  Cmdliner.Cmd.Exit.ok
end

module PrintLexerATN = struct
let print_lexer_atn file =
  let open Atn in
  let raw =
    file
    |> Fpath.v
    |>  Bos.OS.File.read
    |> Result.get_ok
    |> Interp_syntax.read_raw in
  let atn = Atn.Deser.deser ~verify:false raw in
  let g = (raw, atn) in
  atn.modeToStartState
  |> Dynarray.iteri (fun i st ->
         let mode_name = Dynarray.get raw.mode_names i in
         let txt = Printer.asString g st in
         Fmt.(pf stdout "==== %s ====\n%s========@." mode_name txt)
       )

let cmd =
let file =
  let docv = "The Lexer ATN to print." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

  let doc = "print a lexer ATN" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "print-lexer-atn" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file in
  print_lexer_atn file ;
  Cmdliner.Cmd.Exit.ok
end

module PrintParserATN = struct

let print_parser_atn_rule (raw, atn as g) entrypoint =
  let open Atn in
  let st = Full.rule_name_to_start_state (raw, atn) entrypoint in
  let txt = Printer.asString g st in
  Fmt.(pf stdout "==== %s ====\n%s========@." entrypoint txt)

let print_parser_atn file =
  let open Atn in
  let raw =
    file
    |> Fpath.v
    |>  Bos.OS.File.read
    |> Result.get_ok
    |> Interp_syntax.read_raw in
  let atn = Atn.Deser.deser ~verify:false raw in
  let g = (raw, atn) in
  let l = List.stable_sort Stdlib.compare (Full.rule_names g) in
  l |> List.iter (fun entrypoint ->
           print_parser_atn_rule g entrypoint       
         )

let cmd =
let file =
  let docv = "The Parser ATN to print." in
  let absent = "absent." in
  Arg.(required & pos 0 (some string) None & info [] ~absent ~docv) in

  let doc = "print a Parser ATN" in
  let man = [
    `S Manpage.s_bugs;
    `P "Email bug reports to <bugs@example.org>." ]
  in
  Cmd.make (Cmd.info "print-parser-atn" ~version:"%%VERSION%%" ~doc ~man) @@
  let+ file in
  print_parser_atn file ;
  Cmdliner.Cmd.Exit.ok
end

let cmd =
  let doc = "The tool synopsis is TODO" in
  Cmd.group (Cmd.info "TODO" ~version:"%%VERSION%%" ~doc) @@
  [EmitATN.cmd
  ; EmitLexer.cmd
  ; EmitConstants.cmd
  ; Dump.cmd
  ; Graph.cmd
  ; PrintLexerATN.cmd
  ; PrintParserATN.cmd
  ]

let main () = Cmd.eval' cmd
let () = if !Sys.interactive then () else exit (main ())

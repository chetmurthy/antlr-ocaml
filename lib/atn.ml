(**pp -syntax camlp5o -package pa_ppx_regexp,pa_ppx.utils,pa_ppx.deriving_plugins.std,pa_ppx.deriving_plugins.located_yojson,pa_ppx.deriving_plugins.yojson,pa_ppx.deriving_plugins.located_yojson,pa_ppx.import,pa_ppx_tracelog *)

open Pa_ppx_base
open Ppxutil
open Pa_ppx_utils.Std
open Pa_ppx_utils.Coll
open Interp
open Util

let debug = ref false

let readInt = parser [< 'n >] -> n

let readBool = parser [< 'n >] -> n<>0

let _INVALID_ALT_NUMBER = 0
let _SERIALIZED_VERSION = 4
let _MIN_CHAR_VALUE = 0x0000
let _MAX_CHAR_VALUE = 0x10FFFF

type state_id = [%import: Types.state_id]
[@@deriving yojson,located_yojson, show]

let state_id_to_yojson (STID n) = `Int n
let state_id_of_yojson = function
    `Int n -> Result.Ok (STID n)
  | _ -> Result.Error "state_id"

let state_id_to_located_yojson (STID n) = (Ploc.dummy, `Int n)
let state_id_of_located_yojson = function
    (_, `Int n) -> Result.Ok (STID n)
  | (loc, _) -> Result.Error (loc, "state_id")

let dump_state_id pps (STID n) = Fmt.(pf pps "%d" n)

let dump_state_id_opt pps = function
    None -> Fmt.(pf pps "None")
  | Some stid -> Fmt.(pf pps "%a" dump_state_id stid)

let dump_pybool pps b =
  Fmt.(pf pps "%s" (if b then "True" else "False"))

let dump_bool_opt pps = function
    None -> Fmt.(pf pps "None")
  | Some b -> Fmt.(pf pps "%a" dump_pybool b)

module Node = struct
type t = [%import: Types.node_t]
[@@deriving yojson,located_yojson, show]


let dump pps = function
    BasicState -> ()
| RuleStartState { stopState ; isPrecedenceRule } ->
   Fmt.(pf pps {|  stopState: %a@.|} dump_state_id_opt stopState)
  ; Fmt.(pf pps {|  isPrecedenceRule: %a@.|} dump_pybool isPrecedenceRule)

| BasicBlockStartState { decision ; nonGreedy ; endState } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)
  ; Fmt.(pf pps {|  endState: %a@.|} dump_state_id_opt endState)

| PlusBlockStartState { decision ; nonGreedy ; endState ; loopBackState } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)
  ; Fmt.(pf pps {|  endState: %a@.|} dump_state_id_opt endState)
  ; Fmt.(pf pps {|  loopBackState: %a@.|} dump_state_id_opt loopBackState)
   
| StarBlockStartState { decision ; nonGreedy ; endState } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)
  ; Fmt.(pf pps {|  endState: %a@.|} dump_state_id_opt endState)

| TokensStartState { decision ; nonGreedy } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)

| RuleStopState -> ()
| BlockEndState { startState } ->
   Fmt.(pf pps {|  startState: %a@.|} dump_state_id_opt startState)

| StarLoopbackState -> ()
| StarLoopEntryState { decision ; nonGreedy ; loopBackState ; isPrecedenceDecision } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)
  ; Fmt.(pf pps {|  loopBackState: %a@.|} dump_state_id_opt loopBackState)
  ; Fmt.(pf pps {|  isPrecedenceDecision: %a@.|} dump_bool_opt isPrecedenceDecision)

| PlusLoopbackState { decision ; nonGreedy } ->
   Fmt.(pf pps {|  decision: %d@.|} decision)
  ; Fmt.(pf pps {|  nonGreedy: %a@.|} dump_pybool nonGreedy)

| LoopEndState { loopBackState } ->
   Fmt.(pf pps {|  loopBackState: %a@.|} dump_state_id_opt loopBackState)

let deser_state_type bp = function
  0 -> Types.INVALID_TYPE
| 1 -> BASIC
| 2 -> RULE_START
| 3 -> BLOCK_START
| 4 -> PLUS_BLOCK_START
| 5 -> STAR_BLOCK_START
| 6 -> TOKEN_START
| 7 -> RULE_STOP
| 8 -> BLOCK_END
| 9 -> STAR_LOOP_BACK
| 10 -> STAR_LOOP_ENTRY
| 11 -> PLUS_LOOP_BACK
| 12 -> LOOP_END
| n ->
   Fmt.(failwithf "pos %d: deser_state_type with invalid arg %d" bp n)


let serialization_name =
  function
  BasicState -> Types.BASIC
| RuleStartState _ -> RULE_START
| BasicBlockStartState _ -> BLOCK_START
| PlusBlockStartState _ -> PLUS_BLOCK_START
| StarBlockStartState _ -> STAR_BLOCK_START
| TokensStartState _ -> TOKEN_START
| RuleStopState -> RULE_STOP
| BlockEndState _ -> BLOCK_END
| StarLoopbackState -> STAR_LOOP_BACK
| StarLoopEntryState _ -> STAR_LOOP_ENTRY
| PlusLoopbackState _ -> PLUS_LOOP_BACK
| LoopEndState _ -> LOOP_END
end

module Edge = struct
  type t = [%import: Types.edge_t]
  and edge_serialization_type_t = [%import: Types.edge_serialization_type_t]
[@@deriving yojson,located_yojson, show]

let isEpsilon = function
    (EpsilonTransition _
     | RuleTransition _
    | PredicateTransition _
    | ActionTransition _
    | PrecedencePredicateTransition _) -> true

  | (RangeTransition _
     | AtomTransition _
    | SetTransition _
    | NotSetTransition _
    | WildcardTransition _) -> false

let _matches e symbol minVocabSymbol maxVocabSymbol =
  match e with
    EpsilonTransition _ -> false
  | RangeTransition t -> t.start <= symbol && symbol <= t.stop
  | RuleTransition _ -> false
  | PredicateTransition _ -> false
  | AtomTransition t -> t.label_ = symbol
  | ActionTransition _ -> false
  | SetTransition t -> IntervalSet.contains t.set symbol
  | NotSetTransition t ->
     symbol >= minVocabSymbol
     && symbol <= maxVocabSymbol
     && not (IntervalSet.contains t.set symbol)

  | WildcardTransition _ ->  symbol >= minVocabSymbol && symbol <= maxVocabSymbol
  | PrecedencePredicateTransition _ -> false

let matches e symbol minVocabSymbol maxVocabSymbol =
  [%trace
    (Transition_ENTER_matches (e, symbol, minVocabSymbol, maxVocabSymbol))] ;
  let rv = _matches e symbol minVocabSymbol maxVocabSymbol in
  [%trace
    (Transition_EXIT_matches rv)] ;
  rv

let serialization_type e = match e with
    EpsilonTransition _ -> EPSILON
  | RangeTransition _ -> RANGE
  | RuleTransition _ -> RULE
  | PredicateTransition _ -> PREDICATE
  | AtomTransition _ -> ATOM
  | ActionTransition _ -> ACTION
  | SetTransition _ -> SET
  | NotSetTransition _ -> NOT_SET
  | WildcardTransition _ -> WILDCARD
  | PrecedencePredicateTransition _ -> PRECEDENCE

let serialization_type_string e = match e with
    EpsilonTransition _ -> "EPSILON"
  | RangeTransition _ -> "RANGE"
  | RuleTransition _ -> "RULE"
  | PredicateTransition _ -> "PREDICATE"
  | AtomTransition _ -> "ATOM"
  | ActionTransition _ -> "ACTION"
  | SetTransition _ -> "SET"
  | NotSetTransition _ -> "NOT_SET"
  | WildcardTransition _ -> "WILDCARD"
  | PrecedencePredicateTransition _ -> "PRECEDENCE"

let dump pps e = match e with
    EpsilonTransition { _target ; outermostPrecedenceReturn } ->
     ()
    ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
    ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
    ; Fmt.(pf pps {|    label: None@.|})
    ; Fmt.(pf pps {|    serializationType: EPSILON@.|})
    ; Fmt.(pf pps {|    outermostPrecedenceReturn: %d@.|} outermostPrecedenceReturn)

| RangeTransition { _target ; label ; start ; stop } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: %a@.|} IntervalSet.dump label)
  ; Fmt.(pf pps {|    serializationType: RANGE@.|})
  ; Fmt.(pf pps {|    start: %d@.|} start)
  ; Fmt.(pf pps {|    stop: %d@.|} stop)


| RuleTransition { ruleStart ; ruleIndex ; precedence ; followState } ->
     ()
    ; Fmt.(pf pps {|    target: %a@.|} dump_state_id ruleStart)
    ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
    ; Fmt.(pf pps {|    label: None@.|})
    ; Fmt.(pf pps {|    serializationType: RULE@.|})
    ; Fmt.(pf pps {|    ruleIndex: %d@.|} ruleIndex)
    ; Fmt.(pf pps {|    precedence: %d@.|} precedence)
    ; Fmt.(pf pps {|    followState: %a@.|} dump_state_id followState)

| PredicateTransition { _target ; ruleIndex ; predIndex ; isCtxDependent } ->
     ()
    ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
    ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
    ; Fmt.(pf pps {|    label: None@.|})
    ; Fmt.(pf pps {|    serializationType: PREDICATE@.|})
    ; Fmt.(pf pps {|    ruleIndex: %d@.|} ruleIndex)
    ; Fmt.(pf pps {|    predIndex: %d@.|} predIndex)
  ; Fmt.(pf pps {|    isCtxDependent: %a@.|} dump_pybool isCtxDependent)


| AtomTransition { _target ; label ; label_ } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: %a@.|} IntervalSet.dump label)
  ; Fmt.(pf pps {|    serializationType: ATOM@.|})
  ; Fmt.(pf pps {|    label_: %d@.|} label_)
   
| ActionTransition { _target ; ruleIndex ; actionIndex ; isCtxDependent } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: None@.|})
  ; Fmt.(pf pps {|    serializationType: ACTION@.|})
  ; Fmt.(pf pps {|    ruleIndex: %d@.|} ruleIndex)
  ; Fmt.(pf pps {|    actionIndex: %d@.|} actionIndex)
  ; Fmt.(pf pps {|    isCtxDependent: %a@.|} dump_pybool isCtxDependent)

| SetTransition { _target ; set } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: %a@.|} IntervalSet.dump set)
  ; Fmt.(pf pps {|    serializationType: SET@.|})

| NotSetTransition { _target ; set } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: %a@.|} IntervalSet.dump set)
  ; Fmt.(pf pps {|    serializationType: NOT_SET@.|})

| WildcardTransition { _target ; label } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: None@.|})
  ; Fmt.(pf pps {|    serializationType: WILDCARD@.|})

| PrecedencePredicateTransition { _target ; precedence } ->
   ()
  ; Fmt.(pf pps {|    target: %a@.|} dump_state_id _target)
  ; Fmt.(pf pps {|    isEpsilon: %a@.|} dump_pybool (isEpsilon e))
  ; Fmt.(pf pps {|    label: None@.|})
  ; Fmt.(pf pps {|    serializationType: PRECEDENCE@.|})
  ; Fmt.(pf pps {|    precedence: %d@.|} precedence)

| x ->
     Fmt.(pf pps {|    #<unhandled< %a >>@.|} pp x)


let mkEpsilonTransition ~target ?label ?(outermostPrecedenceReturn = -1) () =
  let serializationType = EPSILON in
  EpsilonTransition { _target=target ; outermostPrecedenceReturn ; label ; serializationType }

let mkRangeTransition ~target ~start ~stop () =
  let serializationType = RANGE in
  let labelSet = IntervalSet.( () |> mk |> add (Range.mk ~start (stop+1)) ) in
  RangeTransition { _target=target ; start ; stop ; label=labelSet ; serializationType }

let mkRuleTransition ~ruleStart ~ruleIndex ~precedence ~followState ?label () =
  let serializationType = RULE in
  RuleTransition { ruleStart ; ruleIndex ; precedence ; followState ; label ; serializationType }

let mkPredicateTransition ~target ~ruleIndex ~predIndex ~isCtxDependent ?label () =
  let serializationType = PREDICATE in
  PredicateTransition { _target=target ; ruleIndex ; predIndex ; isCtxDependent ; serializationType ; label }

let mkAtomTransition ~target ~label () =
  let labelSet = IntervalSet.( () |> mk |> addOne label ) in
  let serializationType = ATOM in
  AtomTransition { _target=target ; label=labelSet ; label_=label ; serializationType }

let mkActionTransition ~target ~ruleIndex ~actionIndex ~isCtxDependent ?label () =
  let serializationType = ACTION in
  ActionTransition { _target=target ; ruleIndex ; actionIndex ; isCtxDependent ; label ; serializationType }

let mkSetTransition ~target ~set () =
  let serializationType = SET in
  SetTransition { _target=target ; set ; serializationType }

let mkNotSetTransition ~target ~set () =
  let serializationType = NOT_SET in
  NotSetTransition { _target=target ; set ; serializationType }

let mkWildcardTransition ~target ?label () =
  let serializationType = WILDCARD in
  WildcardTransition { _target=target ; label ; serializationType }

let mkPrecedencePredicateTransition ~target ~precedence ?label () =
  let serializationType = PRECEDENCE in
  PrecedencePredicateTransition { _target=target ; precedence ; label ; serializationType }

let target = function
  EpsilonTransition { _target } -> _target
| RangeTransition { _target } -> _target
| RuleTransition { ruleStart=target } -> target
| PredicateTransition { _target } -> _target
| AtomTransition { _target } -> _target
| ActionTransition { _target } -> _target
| SetTransition { _target } -> _target
| NotSetTransition { _target } -> _target
| WildcardTransition {_target} -> _target
| PrecedencePredicateTransition { _target } -> _target

let toString = function
    ActionTransition { ruleIndex ; actionIndex } ->
    Fmt.(str "action_%d:%d" ruleIndex actionIndex)

  | RangeTransition { start ; stop } ->
     Fmt.(str "'%s'..'%s'"
            Util.(string_of_uchar (Uchar.of_int start))
            Util.(string_of_uchar (Uchar.of_int stop)))

  | WildcardTransition _ -> "."

  | SetTransition { set } ->
     IntervalSet.toString set

  | NotSetTransition { set } ->
     Fmt.(str "~%s" (IntervalSet.toString set))

  | PredicateTransition { ruleIndex ; predIndex } ->
     Fmt.(str "pred_%d:%d" ruleIndex predIndex)

  | PrecedencePredicateTransition _ -> ">= p"

  | t -> Fmt.(failwithf "Edge.toString: unimplemented at %a" pp t)
end

module State = struct
  let mk_id n = Types.STID n
  let int_of_id (Types.STID n) = n
  type t = [%import: Types.state_t
            [@with node_t := Node.t]
            [@with edge_t := Edge.t]
           ]
and atn_state_type_t = [%import: Types.atn_state_type_t]
[@@deriving yojson,located_yojson, show { with_path = false }]

let isDecisionState = Types.isDecisionState

  let dump pps st =
    Fmt.(pf pps {|  stateNumber: %a@.|} dump_state_id st.stateNumber)
    ; Fmt.(pf pps {|  stateType: %a@.|} pp_atn_state_type_t Node.(serialization_name st.node))
    ; Fmt.(pf pps {|  ruleIndex: %d@.|} st.ruleIndex)
    ; Fmt.(pf pps {|  epsilonOnlyTransitions: %a@.|}
             dump_pybool st.epsilonOnlyTransitions)
    ; Node.dump pps st.node
    ; Fmt.(pf pps {|  #transitions: %d@.|} (List.length st.transitions))
    ; st.transitions
      |> List.iteri
           (fun i e ->
             Fmt.(pf pps "  Edge %d@." i)
            ; Edge.dump pps e)
           
  let mk ?(nonGreedy=false) ?(transitions=[]) stateNumber (node, ruleIndex) =
    let stateType = Node.serialization_name node in
    let epsilonOnlyTransitions = transitions <> [] && List.for_all Edge.isEpsilon transitions in
    { stateNumber ; stateType ; node ; ruleIndex ; transitions ; epsilonOnlyTransitions }

  let mkRuleStartState ?stopState ?(isPrecedenceRule = false) () =
    Node.RuleStartState { stopState ; isPrecedenceRule }

  let mkBasicBlockStartState ?(decision = -1) ?(nonGreedy = false) ?endState () =
    Node.BasicBlockStartState { decision ; nonGreedy ; endState }

  let mkPlusBlockStartState ?(decision = -1) ?(nonGreedy = false) ?endState ?loopBackState () =
    Node.PlusBlockStartState { decision ; nonGreedy ; endState ; loopBackState }

  let mkStarBlockStartState ?(decision = -1) ?(nonGreedy = false) ?endState () =
    Node.StarBlockStartState { decision ; nonGreedy ; endState }

  let mkStarLoopEntryState ?(decision = -1) ?(nonGreedy = false) ?loopBackState ?isPrecedenceDecision () =
    Node.StarLoopEntryState { decision ; nonGreedy ; loopBackState ; isPrecedenceDecision }

  let mkPlusLoopbackState ?(decision = -1) ?(nonGreedy = false) () =
    Node.PlusLoopbackState { decision ; nonGreedy }

  let mkBlockEndState ?startState () =
    Node.BlockEndState { startState }

  let mkLoopEndState ?loopBackState () =
    Node.LoopEndState { loopBackState }

  let mkTokensStartState ?(decision = -1) ?(nonGreedy = false) () =
    Node.TokensStartState { decision ; nonGreedy }

  let addTransition st ?(index= -1) edge =
    st.transitions <- st.transitions @ [edge] ;
    
    st.epsilonOnlyTransitions <- List.for_all Edge.isEpsilon st.transitions

  type states_t = STATES of t Util.dynarray
  [@@deriving yojson,located_yojson, show]

  let nstates (STATES l) = Dynarray.length l
  let mk_states l = STATES (Dynarray.of_list (List.mapi (fun i x -> mk (mk_id i) x) l))
  let get_state t i =
    match (t,i) with
      (STATES t, Types.STID i) -> Dynarray.get t i

  let states_to_list (STATES t) = Dynarray.to_list t
  let iter f (STATES t) =
    Dynarray.iter f t

  let for_all f (STATES t) =
    Dynarray.for_all f t
end

module LexerAction = struct
  type t = [%import: Types.lexer_action_t
            [@with lexer_action_t := t]
           ]
[@@deriving yojson,located_yojson, show]

let dump pps = function
    LexerChannelAction { isPositionDependent ; channel } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType. CHANNEL: 0>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)
     
| LexerCustomAction { isPositionDependent ; ruleIndex ; actionIndex } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.CUSTOM: 1>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)
  ; Fmt.(pf pps "  ruleIndex: %d@." ruleIndex)
  ; Fmt.(pf pps "  actionIndex: %d@." actionIndex)


| LexerModeAction { isPositionDependent ; mode } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.MODE: 2>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)
  ; Fmt.(pf pps "  mode: %d@." mode)

| LexerMoreAction { isPositionDependent } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.MORE: 3>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)

| LexerPopModeAction { isPositionDependent } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.POP_MODE: 4>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)

| LexerPushModeAction { isPositionDependent ; mode } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.PUSH_MODE: 5>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)
  ; Fmt.(pf pps "  mode: %d@." mode)

| LexerSkipAction { isPositionDependent } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.SKIP: 6>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)

| LexerTypeAction { isPositionDependent ; type_ } ->
   ()
  ; Fmt.(pf pps "  actionType: <LexerActionType.TYPE: 7>@.")
  ; Fmt.(pf pps "  isPositionDependent: %a@." dump_pybool isPositionDependent)
  ; Fmt.(pf pps "  type: %d@." type_)

| x -> Fmt.(pf pps "#<unhandled< %a >>" pp x)

let rec toString = function
  LexerChannelAction { channel } -> Fmt.(str "channel(%d)" channel)
| LexerCustomAction { ruleIndex ; actionIndex } -> Fmt.(str "custom(%d:%d)" ruleIndex actionIndex)
| LexerModeAction { mode } -> Fmt.(str "mode(%d)" mode)
| LexerMoreAction _ -> "more"
| LexerPopModeAction _ -> "popMode"
| LexerPushModeAction { mode } -> Fmt.(str "pushMode(%d)" mode)
| LexerSkipAction _ -> "skip"
| LexerTypeAction { type_ } -> Fmt.(str "type(%d)" type_)
| LexerIndexedCustomAction { action ; offset } -> Fmt.(str "indexedcustom(%s:%d)" (toString action) offset)
| x -> Fmt.(failwithf "LexerModeAction.toString: #<unhandled< %a >>" pp x)

module LexerActionType = struct
  let _CHANNEL = 0    (* #The type of a {@link LexerChannelAction} action.*)
  let _CUSTOM = 1     (* #The type of a {@link LexerCustomAction} action. *)
  let _MODE = 2       (* #The type of a {@link LexerModeAction} action. *)
  let _MORE = 3       (* #The type of a {@link LexerMoreAction} action. *)
  let _POP_MODE = 4   (* #The type of a {@link LexerPopModeAction} action. *)
  let _PUSH_MODE = 5  (* #The type of a {@link LexerPushModeAction} action. *)
  let _SKIP = 6       (* #The type of a {@link LexerSkipAction} action. *)
  let _TYPE = 7       (* #The type of a {@link LexerTypeAction} action. *)
end

let mkLexerChannelAction ?(actionType = LexerActionType._CHANNEL) ?(isPositionDependent = false) ~channel () =
  LexerChannelAction { actionType ; isPositionDependent ; channel }

let mkLexerCustomAction ?(actionType = LexerActionType._CUSTOM) ~ruleIndex ~actionIndex () =
  LexerCustomAction { actionType ; isPositionDependent = true ; ruleIndex ; actionIndex  }

let mkLexerModeAction ?(actionType = LexerActionType._MODE) ?(isPositionDependent = false) ~mode () =
  LexerModeAction { actionType ; isPositionDependent ; mode  }

let mkLexerMoreAction ?(actionType = LexerActionType._MORE) ?(isPositionDependent = false) () =
  LexerMoreAction { actionType ; isPositionDependent  }

let mkLexerPopModeAction ?(actionType = LexerActionType._POP_MODE) ?(isPositionDependent = false) () =
  LexerPopModeAction { actionType ; isPositionDependent  }

let mkLexerPushModeAction ?(actionType = LexerActionType._PUSH_MODE) ?(isPositionDependent = false) ~mode () =
  LexerPushModeAction { actionType ; isPositionDependent ; mode  }

let mkLexerSkipAction ?(actionType = LexerActionType._SKIP) ?(isPositionDependent = false) () =
  LexerSkipAction { actionType ; isPositionDependent  }

let mkLexerTypeAction ?(actionType = LexerActionType._TYPE) ?(isPositionDependent = false) ~type_ () =
  LexerTypeAction { actionType ; isPositionDependent ; type_  }

end

type atn_type_t = [%import: Types.atn_type_t]
[@@deriving yojson,located_yojson, show { with_path = false }, eq]

let dump_atn_type_t pps t =
  let n = match t with LEXER -> 0 | PARSER -> 1 in
  Fmt.(pf pps "<ATNType.%a: %d>" pp_atn_type_t t n)

type atn_t = {
    grammarType : atn_type_t
  ; maxTokenType : int
  ; states : State.states_t
  ; ruleToStartState : state_id Util.dynarray
  ; ruleToTokenType : int Util.dynarray option
  ; ruleToStopState : state_id Util.dynarray
  ; modeToStartState : state_id Util.dynarray
  ; sets : IntervalSet.t Util.dynarray
  ; decisionToState : state_id Util.dynarray
  ; lexerActions : LexerAction.t Util.dynarray option
  }
[@@deriving yojson,located_yojson, show]

type t = atn_t [@@deriving yojson,located_yojson, show]

let dump pps atn =
  Fmt.(pf pps {|grammarType: %a@.|} dump_atn_type_t atn.grammarType)
  ; Fmt.(pf pps {|maxTokenType: %d@.|} atn.maxTokenType)
  ; Fmt.(pf pps {|#states: %d@.|} (State.nstates atn.states))
  ; atn.states
    |> State.iter
         (fun state ->
           Fmt.(pf pps {|State %a@.%a@.|}
                  dump_state_id state.stateNumber
                  State.dump state
           )
         )
  ; Fmt.(pf pps {|#sets: %d@.|} (Dynarray.length atn.sets))
  ; atn.sets
    |> Dynarray.iteri
         (fun i s ->
           Fmt.(pf pps {|Set %d: %a@.|} i IntervalSet.dump s))
  ; (match atn.lexerActions with
       None -> Fmt.(pf pps "No lexer actions")
     | Some x ->
        Fmt.(pf pps {|#lexerActions: %d@.|} (Dynarray.length x))
       ; x |> Dynarray.iteri
                (fun i a ->
                  Fmt.(pf pps {|LexerAction %d@.|} i)
                 ; LexerAction.dump pps a)
    )

let check_version = parser
  [< 'n >] ->
    if n <> _SERIALIZED_VERSION then
      Fmt.(failwithf "Wrong version %d (should be %d)" n _SERIALIZED_VERSION)
    else ()

let pa_ATNType = parser
    [< '0 >] -> LEXER
  | [< '1 >]-> PARSER
  | [< 'n >] -> Fmt.(failwithf "unrecognized ATN Type %d" n)

let readATN = parser
  [< ty = pa_ATNType ; 'maxTokenType >] -> (ty, maxTokenType)
    
let readSTID = parser [< 'n >] -> State.mk_id n

let readNode strm =
  if !debug then
    Fmt.(pf stderr "readState: pos=%d@." (Stream.count strm)) ;
  let open Node in
  (parser
  bp [< 'stype ;
   node = (match deser_state_type bp stype with
           INVALID_TYPE ->
            Fmt.(failwithf "pos %d: Invalid state found in deserialization" bp)
         | BASIC ->
            (parser [< 'ruleIndex >] ->
             let st = BasicState in
             (st, ruleIndex)
            )
         | RULE_START ->
            (parser [< 'ruleIndex >] ->
             let st = State.mkRuleStartState () in
             (st, ruleIndex)
            )
         | BLOCK_START ->
            (parser [< 'ruleIndex ; endStateNumber=readSTID >] ->
             let st = State.mkBasicBlockStartState ~endState:endStateNumber () in
             (st, ruleIndex)
            )
         | PLUS_BLOCK_START ->
            (parser [< 'ruleIndex ; endStateNumber=readSTID >] ->
             let st = State.mkPlusBlockStartState ~endState:endStateNumber () in
             (st, ruleIndex)
            )
         | STAR_BLOCK_START ->
            (parser [< 'ruleIndex ; endStateNumber=readSTID >] ->
             let st = State.mkStarBlockStartState ~endState:endStateNumber () in
             (st, ruleIndex)
            )
         | TOKEN_START ->
            (parser [< 'ruleIndex >] ->
             let st = State.mkTokensStartState () in
             (st, ruleIndex)
            )
         | RULE_STOP ->
            (parser [< 'ruleIndex >] ->
             let st = RuleStopState in
             (st, ruleIndex)
            )
         | BLOCK_END ->
            (parser [< 'ruleIndex >] ->
             let st = State.mkBlockEndState () in
             (st, ruleIndex)
            )
         | STAR_LOOP_BACK ->
            (parser [< 'ruleIndex >] ->
             let st = StarLoopbackState in
             (st, ruleIndex)
            )
         | STAR_LOOP_ENTRY ->
            (parser [< 'ruleIndex >] ->
             let st = State.mkStarLoopEntryState () in
             (st, ruleIndex)
            )
         | PLUS_LOOP_BACK ->
            (parser [< 'ruleIndex >] ->
             let st = State.mkPlusLoopbackState () in
             (st, ruleIndex)
            )
         | LOOP_END ->
            (parser [< 'ruleIndex ; loopbackStateNumber=readSTID >] ->
             let st = State.mkLoopEndState ~loopBackState:loopbackStateNumber () in
             (st, ruleIndex)
            )

        ) >] -> node) strm

let set_nonGreedy states stid newv =
  let st = State.get_state states stid in
  match st.node with
    (BasicState
     | RuleStartState _
    | RuleStopState
    | BlockEndState _
    | StarLoopbackState
    | LoopEndState _) ->
    Fmt.(failwithf "set_nonGreedy: state is not a DecisionState@ %a@."
         State.pp st)
| BasicBlockStartState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv
| PlusBlockStartState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv
| StarBlockStartState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv
| TokensStartState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv
| StarLoopEntryState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv
| PlusLoopbackState ({ nonGreedy=_ } as x) -> x.nonGreedy <- newv

let readStates strm =
  let loopEndStates = ref [] in
  let loopbackStateNumber = ref [] in
  if !debug then
    Fmt.(pf stderr "readStates: pos=%d@." (Stream.count strm)) ;
  let nstates = readInt strm in
  let nodes = plistn readNode nstates strm in
  let states = State.mk_states nodes in
  let numNonGreedyStates = readInt strm in
  for i = 0 to numNonGreedyStates-1 do
    let stateNumber = readSTID strm in
    set_nonGreedy states stateNumber true
  done ;
  let numPrecedenceStates = readInt strm in
  for i = 0 to numPrecedenceStates-1 do
    let stateNumber = readSTID strm in
    (match (State.get_state states stateNumber).node with
       RuleStartState n ->
       n.isPrecedenceRule <- true
     | _ -> Fmt.(failwithf "Error in readStates: stateNumber=%a was not RuleStartState"
                 pp_state_id stateNumber))
  done ;
  states

let readRules (grammarType, (states : State.states_t)) strm =
  if !debug then
    Fmt.(pf stderr "readRules: pos=%d@." (Stream.count strm)) ;
  let open State in
  let nrules = readInt strm in
  if !debug then
    Fmt.(pf stderr "readRules: nrules=%d@." nrules) ;
  let (ruleToStartState, ruleToTokenType_opt) =
    match grammarType with
    | PARSER ->
       let ruleToStartState = plistn readSTID nrules strm in
       (Dynarray.of_list ruleToStartState, None)
    | LEXER ->
       let pl = plistn (pa_pair readSTID readInt) nrules strm in
       let (ruleToStartState, ruleToTokenType) = split pl  in
       (Dynarray.of_list ruleToStartState, Some (Dynarray.of_list ruleToTokenType))
  in
  let ruleToStopState = Dynarray.make nrules (State.mk_id 0) in
    states
    |> State.iter
         (fun st ->
           match st.node with
             RuleStopState ->
             Dynarray.set ruleToStopState st.ruleIndex st.stateNumber ;
             (match (State.get_state states (Dynarray.get ruleToStartState st.ruleIndex)) with
                {node=RuleStartState n} ->
                 n.stopState <- Some st.stateNumber
              | st' ->
                 Fmt.(failwithf "readRules: state should have been RuleStartState, was@ %a@."
                      State.pp st'))
           | _ -> ()
         ) ;
    (ruleToStartState, ruleToTokenType_opt, ruleToStopState)

let readModes strm =
  if !debug then
    Fmt.(pf stderr "readModes: pos=%d@." (Stream.count strm)) ;
  let nmodes = readInt strm in
  let modeToStartState = plistn readSTID nmodes strm in
  Dynarray.of_list modeToStartState

let readSet strm =
  if !debug then
    Fmt.(pf stderr "readSet: pos=%d@." (Stream.count strm)) ;
  (parser
    [< n=readInt ; containsEof=readBool ;
     ranges=plistn (pa_pair readInt readInt) n >] ->
     let ranges = List.map (fun (a,b) -> (a,b+1)) ranges in
     let ranges =
       if containsEof then (-1,0)::ranges
       else ranges in
     let ranges = List.map (fun (start,stop) -> Range.mk ~start stop) ranges in
     let iset =
       IntervalSet.(List.fold_right IntervalSet.add ranges (mk())) in
     if !debug then
       Fmt.(pf stderr "readSet -> %a@." IntervalSet.dump iset) ;
     iset) strm

let readSets strm =
  if !debug then
    Fmt.(pf stderr "readSets: pos=%d@." (Stream.count strm)) ;
  let m = readInt strm in
  let l = plistn readSet m strm in
  Dynarray.of_list l


let edgeFactory ~bp ty src trg arg1 arg2 arg3 sets : Edge.t option =
  let target = trg in
  if ty = 0 then begin
      Fmt.(pf stderr "pos %d: edgeFactory: edge type = 0!" bp) ;
      None
    end
  else Some
  (match ty with
    1 -> Edge.mkEpsilonTransition ~target ()
  | 2 -> if arg3 <> 0 then
              Edge.mkRangeTransition ~target ~start:Token._EOF ~stop:arg2 ()
            else Edge.mkRangeTransition ~target  ~start:arg1  ~stop:arg2 ()
  | 3 -> Edge.mkRuleTransition ~ruleStart:(State.mk_id arg1) ~ruleIndex:arg2 ~precedence:arg3 ~followState:target ()
  | 4 -> Edge.mkPredicateTransition ~target ~ruleIndex:arg1 ~predIndex:arg2 ~isCtxDependent:(arg3 <> 0) ()
  | 5 -> if arg3 <> 0 then
           Edge.mkAtomTransition ~target ~label:Token._EOF ()
         else Edge.mkAtomTransition ~target ~label:arg1 ()
  | 6 -> Edge.mkActionTransition ~target ~ruleIndex:arg1 ~actionIndex:arg2 ~isCtxDependent:(arg3 <> 0) ()
  | 7 ->  Edge.mkSetTransition ~target ~set:(Dynarray.get sets arg1) ()
  | 8 -> Edge.mkNotSetTransition ~target ~set:(Dynarray.get sets arg1) ()
  | 9 -> Edge.mkWildcardTransition ~target ()
  | 10 ->  Edge.mkPrecedencePredicateTransition ~target ~precedence:arg1 ()
  )

let readEdges (states,ruleToStartState,ruleToStopState) sets strm =
  let nedges = readInt strm in
  let l = plistn (parser bp
   [< src = readSTID ;
     trg = readSTID ;
     ttype = readInt ;
     arg1 = readInt ;
     arg2 = readInt ;
     arg3 = readInt >] ->
                  (src, edgeFactory ~bp ttype src trg arg1 arg2 arg3 sets)) nedges strm in
  l |> List.iter (fun (src, edge) ->
           match edge with
             None -> ()
           | Some e ->
              State.addTransition (State.get_state states src) e
         ) ;
  states
  |> State.iter
       (fun st ->
         st.transitions
         |> List.iter
              (function
                 (Edge.RuleTransition rt) as e ->
                  let outermostPrecedenceReturn = -1 in
                  let outermostPrecedenceReturn =
                    if (match (State.get_state states (Dynarray.get ruleToStartState (State.get_state states (Edge.target e)).ruleIndex)) with
                          {node=RuleStartState n} -> n.isPrecedenceRule
                        | st' -> Fmt.(failwithf "readeEdges: state should have been RuleStartState, was@ %a@."
                                        State.pp st')) &&
                         rt.precedence = 0 then
                      (State.get_state states (Edge.target e)).ruleIndex
                    else outermostPrecedenceReturn in
                  let trans = Edge.mkEpsilonTransition ~target:rt.followState ~outermostPrecedenceReturn () in
                  State.addTransition (State.get_state states (Dynarray.get ruleToStopState (State.get_state states (Edge.target e)).ruleIndex)) trans

               | _ -> ()
              )
       ) ;

  states
  |> State.iter
       (fun state ->
         match state.node with
           (Node.BasicBlockStartState _
            | Node.PlusBlockStartState _
           | Node.StarBlockStartState _) ->
           let endState_id_opt =
             match state.node with
               Node.BasicBlockStartState n -> n.endState
             | Node.PlusBlockStartState n -> n.endState
             | Node.StarBlockStartState n -> n.endState
             | _ -> assert false in
           let endState_id = match endState_id_opt with
               None ->
                Fmt.(failwithf "state=%a: endState = None: %a"
                       pp_state_id state.stateNumber
                       State.pp state)
             | Some n -> n in
           let endState = State.get_state states endState_id in
           (match endState.node with
              Node.BlockEndState n ->
               if n.startState <> None then
                 Fmt.(failwithf "state=%a: startState <> None: %a"
                        pp_state_id endState.stateNumber
                        State.pp endState) ;
               n.startState <- Some state.stateNumber
              | _ ->
                 Fmt.(failwithf "state=%a: endState should have been BlockEndState, was =%a"
                        pp_state_id endState.stateNumber
                        State.pp endState)
           )

         | Node.PlusLoopbackState n ->
            state.transitions
            |> List.iter
                 (fun t ->
                   let target_id = Edge.target t in
                   let target = State.get_state states target_id in
                   match target.node with
                     Node.PlusBlockStartState t ->
                     t.loopBackState <- Some state.stateNumber
                   | _ -> ()
                 )

         | Node.StarLoopbackState ->
            state.transitions
            |> List.iter
                 (fun t ->
                   let target_id = Edge.target t in
                   let target = State.get_state states target_id in
                   match target.node with
                     Node.StarLoopEntryState t ->
                     t.loopBackState <- Some state.stateNumber
                   | _ -> ()
                 )

         | _ -> ()

       )

let readDecisions states strm =
  let ndecisions = readInt strm in
  let l = plistn readSTID ndecisions strm in
  let decisionToState = Dynarray.of_list l in
  decisionToState
  |> Dynarray.iteri
       (fun i stid ->
         let st = State.get_state states stid in
         match st.node with
           BasicBlockStartState t -> t.decision <- i
         | PlusBlockStartState t -> t.decision <- i
         | StarBlockStartState t -> t.decision <- i
         | StarLoopEntryState t -> t.decision <- i
         | PlusLoopbackState t -> t.decision <- i
         | TokensStartState t -> t.decision <- i

         | (BasicState
            | RuleStartState _
           | RuleStopState
           | BlockEndState _
           | StarLoopbackState
           | LoopEndState _) ->
            Fmt.(failwithf "decision %d names state %a, but it's %a"
                   i pp_state_id stid State.pp st)
       ) ;
  decisionToState

let lexerActionFactory actionType data1 data2 =
  let open LexerAction in
  match actionType with
    0 -> mkLexerChannelAction ~channel:data1 ()
   | 1 -> mkLexerCustomAction ~ruleIndex:data1 ~actionIndex:data2 ()
   | 2 -> mkLexerModeAction ~mode:data1 ()
   | 3 -> mkLexerMoreAction ()
   | 4 -> mkLexerPopModeAction ()
   | 5 -> mkLexerPushModeAction ~mode:data1 ()
   | 6 -> mkLexerSkipAction ()
   | 7 -> mkLexerTypeAction ~type_:data1 ()
   | _ -> Fmt.(failwithf "The specified lexer action type %d is not valid." actionType)

let readLexerActions grammarType strm =
  if grammarType = LEXER then
    let read1 = parser
      [< actionType = readInt ;
       data1 = readInt ;
       data2 = readInt >] ->
                lexerActionFactory actionType data1 data2 in
    let count = readInt strm in
    let l = plistn read1 count strm in
    Some (Dynarray.of_list l)
  else None

let markPrecedenceDecisions (states,ruleToStartState) =
  states
  |> State.iter
       (fun state ->
         match state.node with
           StarLoopEntryState n ->
            if (match (State.get_state states (Dynarray.get ruleToStartState state.ruleIndex)) with
                  {node=RuleStartState n} -> n.isPrecedenceRule
                | st' -> Fmt.(failwithf "markPrecedenceDecisions: state should be RuleStartState but is@ %a@."
                              State.pp st')) then
              let maybeLoopEndState_id = Edge.target (last state.transitions) in
              let maybeLoopEndState = State.get_state states maybeLoopEndState_id in
              (match maybeLoopEndState.node with
                 LoopEndState _ when maybeLoopEndState.epsilonOnlyTransitions ->
                  (match (State.get_state states (Edge.target (List.hd maybeLoopEndState.transitions))).node with
                     RuleStopState ->
                      n.isPrecedenceDecision <- Some true
                   | _ -> ())
               | _ -> ())
           | _ -> ()
       )

let deser1 = parser
  [< () = check_version ;
   (grammarType, maxTokenType) = readATN ;
   states = readStates ;
   (ruleToStartState, ruleToTokenType, ruleToStopState) = readRules (grammarType, states) ;
   modeToStartState = readModes ;
   sets = readSets ;
   () = readEdges (states,ruleToStartState,ruleToStopState) sets ;
   decisionToState = readDecisions states ;
   lexerActions = readLexerActions grammarType ;
   () = (fun _ -> markPrecedenceDecisions (states,ruleToStartState))
   >] ->
    {
      grammarType
    ; maxTokenType
    ; states
    ; ruleToStartState
    ; ruleToTokenType
    ; ruleToStopState
    ; modeToStartState
    ; sets
    ; decisionToState
    ; lexerActions
    }

let verifyATN atn =
  atn.states
  |> State.iter
       (fun state ->
         if not (state.epsilonOnlyTransitions || List.length state.transitions <= 1) then
           Fmt.(failwithf "state %a: epsilonOnlyTransition check: %a"
                  pp_state_id state.stateNumber State.pp state) ;
         (match state.node with
            PlusBlockStartState n ->
             if None = n.loopBackState then
               Fmt.(failwithf "state %a: loopBackState was None: %a"
                      pp_state_id state.stateNumber State.pp state)
             else ()

          | StarLoopEntryState n ->
             if None = n.loopBackState then
               Fmt.(failwithf "state %a: loopBackState was None: %a"
                      pp_state_id state.stateNumber State.pp state) ;
             if 2 <> List.length state.transitions then
               Fmt.(failwithf "state %a: len(transitions) = %d <> 2: %a"
                      pp_state_id state.stateNumber
                      (List.length state.transitions) 
                      State.pp state) ;
             let [e1; e2] = state.transitions in
             let st1' = State.get_state atn.states (Edge.target e1) in
             let st2' = State.get_state atn.states (Edge.target e2) in
             (match (st1', st2') with
                {node=StarBlockStartState _},{node=LoopEndState _} when not n.nonGreedy -> ()
              | {node=LoopEndState _},{node=StarBlockStartState _} when n.nonGreedy -> ()
              | _ ->
                 Fmt.(failwithf "state %a: @[(two) transitions from@ %a do not lead to appropriate state:@ %a,@ %a@]"
                        pp_state_id state.stateNumber
                        State.pp state
                        State.pp st1'
                        State.pp st2'))

          | StarLoopbackState ->
             if 1 <> List.length state.transitions then
               Fmt.(failwithf "state %a: StarLoopbackState #transitions <> 1: %a"
                      pp_state_id state.stateNumber
                      State.pp state) ;
             let e = List.hd state.transitions in
             let stid' = Edge.target e in
             let st' = State.get_state atn.states stid' in
             (match st'.node with
                StarLoopEntryState _ -> ()
              | _ ->
                 Fmt.(failwithf "state %a: transition from StarLoopbackState should be to StarLoopEntryState: %a -> %a"
                        pp_state_id state.stateNumber
                        State.pp state
                        State.pp st')
             )

          | LoopEndState n ->
             if None = n.loopBackState then
               Fmt.(failwithf "state %a: LoopEndState with loopBackState = None: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

          | RuleStartState n  ->
             if None = n.stopState then
               Fmt.(failwithf "state %a: RuleStartState with stopState = None: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

          | (BasicBlockStartState {endState}
             | PlusBlockStartState {endState}
            | StarBlockStartState {endState}) ->
             if None = endState then
               Fmt.(failwithf "state %a: *BlockStartState with endState = None: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

          | BlockEndState n ->
             if None = n.startState then
               Fmt.(failwithf "state %a: BlockEndState with startState = None: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

          | (BasicBlockStartState {decision}
             | PlusBlockStartState {decision}
            | StarBlockStartState {decision}
            | PlusLoopbackState {decision}
            | StarLoopEntryState {decision}
            | TokensStartState {decision}) ->
             if not (List.length state.transitions <= 1 || decision >= 0) then
               Fmt.(failwithf "state %a: *DecisionState with #transitions  > 1 || decision < 0: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

          | _ ->
             if not (List.length state.transitions <= 1 ||
                       (match state.node with RuleStopState -> true | _ -> false)) then
               Fmt.(failwithf "state %a: catch-all failed: %a"
                      pp_state_id state.stateNumber
                      State.pp state)

         )
       )

let deser ?(verify=true) interp =
  let strm = Stream.of_list interp.Raw.atn in
  let atn = deser1 strm in
  if verify then verifyATN atn ;
  if Dynarray.length atn.modeToStartState <> Dynarray.length interp.mode_names then
    Fmt.(failwithf "Atn.deser: mode array lengths did not match (modeToStartState) %d <> (mode_names) %d"
           (Dynarray.length atn.modeToStartState) (Dynarray.length interp.mode_names)) ;
  if Dynarray.length atn.ruleToStartState <> Dynarray.length interp.rule_names then
    Fmt.(failwithf "Atn.deser: rule array lengths did not match (ruleToStartState) %d <> (rule_names) %d"
           (Dynarray.length atn.ruleToStartState) (Dynarray.length interp.rule_names)) ;
  atn

module Full = struct
  type t = Interp.Raw.t * atn_t

  let mode_name_to_start_state (interp,atn) mode_name =
    let m = combine (Dynarray.to_list interp.Raw.mode_names) (Dynarray.to_list atn.modeToStartState) in
    match List.assoc_opt mode_name m with
      Some st -> st
    | None -> Fmt.(failwithf "mode_name_to_start_state: mode %s not found" mode_name)

  let rule_names (interp, atn) =
    Dynarray.to_list interp.Raw.rule_names

  let rule_name_to_start_state (interp,atn) rule_name =
    let m = combine (Dynarray.to_list interp.Raw.rule_names) (Dynarray.to_list atn.ruleToStartState) in
    match List.assoc_opt rule_name m with
      Some st -> st
    | None -> Fmt.(failwithf "rule_name_to_start_state: rule %s not found" rule_name)

  let token_type_to_literal_name (interp, atn) c =
    if c >= 0 && c < Dynarray.length interp.Raw.token_literal_names then
      Dynarray.get interp.token_literal_names c
    else None

  let token_type_to_symbolic_name (interp, atn) c =
    if c >= 0 && c < Dynarray.length interp.Raw.token_symbolic_names then
      Dynarray.get interp.token_symbolic_names c
    else None

end

module Printer = struct
  open Interp
  open State


  let getRuleName (g : Full.t) ruleIndex =
    let open Raw in
    let (raw, _) = g in
    Dynarray.get raw.rule_names ruleIndex

  let getStateString g st =
    let n = State.int_of_id st.stateNumber in
    match st.node with
      StarBlockStartState _ -> Fmt.(str "StarBlockStart_%d" n)
    | PlusBlockStartState _ -> Fmt.(str "PlusBlockStart_%d" n)
    | (BasicBlockStartState _
       | PlusBlockStartState _
      | StarBlockStartState _) -> Fmt.(str "BlockStart_%d" n)

    | BlockEndState _ -> Fmt.(str "BlockEnd_%d" n)
    | RuleStartState _ -> Fmt.(str "RuleStart_%s_%d" (getRuleName g st.ruleIndex) n)
    | RuleStopState _ -> Fmt.(str "RuleStop_%s_%d" (getRuleName g st.ruleIndex) n)
    | PlusLoopbackState _ -> Fmt.(str "PlusLoopBack_%d" n)
    | StarLoopbackState _ -> Fmt.(str "StarLoopBack_%d" n)
    | StarLoopEntryState _ -> Fmt.(str "StarLoopEntry_%d" n)
    | TokensStartState _ -> Fmt.(str "TSS%d" n)
    | LoopEndState _ -> Fmt.(str "LES%d" n)
    | BasicState -> Fmt.(str "BS%d" n)
    | _ -> Fmt.(str "s%d" n)

  let getANTLRCharLiteralForChar c =
    if c < _MIN_CHAR_VALUE || c > _MAX_CHAR_VALUE then
      "<INVALID>"
    else if 0x00 <= c && c <= 0xff && (Char.Ascii.is_print (Char.chr c) || Char.Ascii.is_white (Char.chr c)) then
      Fmt.(str "'%s'"  (Char.escaped (Char.chr c)))
    else Fmt.(str "'%a'" Dump.uchar (Uchar.of_int c))      

  let getTokenDisplayName g c =
    let (interp, atn) = g in
    if atn.grammarType = LEXER && c >= _MIN_CHAR_VALUE && c <= _MAX_CHAR_VALUE then
      getANTLRCharLiteralForChar c
    else if c = Token._EOF then
      "EOF"
    else if c = Token._INVALID_TYPE then
      "<INVALID>"
    else match (Full.token_type_to_literal_name g c, Full.token_type_to_symbolic_name g c) with
           (Some n, None) -> "'"^n^"'"
         | (None, Some n) -> n
         | (Some n1, Some n2) ->
            Fmt.(pf stderr "WARNING: getTokenDisplayName: %d maps to both literal ('%s') and symbolic (%s) names"
                   c n1 n2) ;
            "'"^n1^"'"
         | (None, None) -> string_of_int c

  let visitString (_,atn as g) s =
    let st = State.get_state atn.states s in
    Fmt.(str "visit %a; edges=%d [%a]"
           dump_state_id s
           (List.length st.transitions)
         (list ~sep:(const string " ") string)
         (st.transitions |> List.map (fun t ->
                                let target =
                                  begin
                                    match t with
                                      Edge.RuleTransition {followState} ->
                                       followState
                                    | _ ->
                                       Edge.target t
                                  end
                                in
                                (getStateString g (State.get_state atn.states target))
    )))

  let asString (interp, atn as g) startState =
    let is_lexer =
      match atn.grammarType with
        LEXER -> true | PARSER -> false in
    let marked = MHS.mk 23 in
    let work = ref [] in
    let buf = Buffer.create 23 in
    let work_remove () =
      match !work with
        [] -> failwith "no more work"
      | h::t -> work := t ; h in
    let work_isempty () = !work = [] in
    let work_add x =
      work := !work @ [x] in
 
    work_add startState ;
    while not (work_isempty()) do
      let s = work_remove() in
      if MHS.mem s marked then () else begin
      MHS.add s marked ;
      let st = State.get_state atn.states s in
      Fmt.(pf stdout "%s@." (visitString g s)) ;
      st.transitions
      |> List.iter (fun t ->
             begin
               match t with
                 Edge.RuleTransition {followState} ->
                  work_add followState
               | _ ->
                  work_add (Edge.target t)
             end ;
             match t with
               EpsilonTransition _ ->
               Buffer.add_string buf
                 Fmt.(str "%s->%s\n" (getStateString g st) (getStateString g (State.get_state atn.states (Edge.target t))))
             | RuleTransition {ruleIndex} ->
               Buffer.add_string buf
                Fmt.(str "%s-%s->%s\n"
                       (getStateString g st)
                       (getRuleName g ruleIndex)
                       (getStateString g (State.get_state atn.states (Edge.target t))))
             | ActionTransition _ ->
               Buffer.add_string buf
                Fmt.(str "%s-%s->%s\n"
                       (getStateString g st)
                       (Edge.toString t)
                       (getStateString g (State.get_state atn.states (Edge.target t))))
             | SetTransition {set} | NotSetTransition {set} ->
                let is_notset =
                  match t with
                    SetTransition _ -> false
                  | NotSetTransition _ -> true
                  | _ -> assert false in
                if is_lexer then
                  Buffer.add_string buf
                    Fmt.(str "%s-%s%s->%s\n"
                           (getStateString g st)
                           (if is_notset then "~" else "")
                           (Edge.toString t)
                           (getStateString g (State.get_state atn.states (Edge.target t))))
                else
                  Buffer.add_string buf
                    Fmt.(str "%s-%s%s->%s\n"
                           (getStateString g st)
                           (if is_notset then "~" else "")
                           (IntervalSet.toString set)
                           (getStateString g (State.get_state atn.states (Edge.target t))))

             | AtomTransition {label_} ->
                let label = getTokenDisplayName g label_ in
               Buffer.add_string buf
                 Fmt.(str "%s-%s->%s\n"
                        (getStateString g st)
                        label
                        (getStateString g (State.get_state atn.states (Edge.target t))))
             | _ ->
               Buffer.add_string buf
                 Fmt.(str "%s-%s->%s\n"
                        (getStateString g st)
                        (Edge.toString t)
                        (getStateString g (State.get_state atn.states (Edge.target t))))
           )
      end
    done ;
    Buffer.contents buf

end

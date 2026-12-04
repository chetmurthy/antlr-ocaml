(**pp -syntax camlp5o *)

module Raw = struct
type t = {
    token_literal_names : string option Dynarray.t
  ; token_symbolic_names : string option Dynarray.t
  ; rule_names : string Dynarray.t
  ; channel_names : string option Dynarray.t
  ; mode_names : string Dynarray.t
  ; atn : int list
  }
end

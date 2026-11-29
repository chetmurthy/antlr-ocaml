(**pp -syntax camlp5o -package pa_ppx_regexp,pa_ppx.utils,pa_ppx.deriving_plugins.std,pa_ppx.deriving_plugins.located_yojson,pa_ppx.deriving_plugins.yojson,pa_ppx.deriving_plugins.located_yojson,pa_ppx.import *)

type t = {
    intervals : Range.t list
  }
[@@deriving yojson,located_yojson, show]

let dump pps t =
  match t.intervals with
    [] -> Fmt.(pf pps "{}")
  | l -> Fmt.(pf pps "{%a}" (list ~sep:(const string ", ") Range.dump) l)

let mk () = { intervals = [] }

let ofList l = { intervals = l }

let add v t =
  let open Range in
  let rec addrec acc v = function
      [] -> (List.rev acc) @ [v]
    | (i::tl) as l ->
       match Range.compare v i with
         -1 ->
         (List.rev acc) @ (v :: i :: tl)
       | 1 ->
          addrec (i::acc) v tl
       | 0 ->
          let v = match Range.merge i v with
              Some v -> v
            | None -> assert false in
          addrec acc v tl
  in
  { intervals = addrec [] v t.intervals }

let addOne n t =
  let v = Range.mk ~start:n (n+1) in
  add v t

let contains l n =
  List.exists (fun r -> Range.contains r n) l.intervals


let uchar_pp pps uc =
  Fmt.(pf pps "%s" (Util.string_of_uchars [uc]))

let range_pp ?(elemAreChar=false) pps r =
  let open Range in
  match (r.start+1 = r.stop, elemAreChar) with
    (true, _) when r.start = -1 -> Fmt.(pf pps "<EOF>")
  | (true, true) ->
     Fmt.(pf pps "'%a'" uchar_pp (Uchar.of_int r.start))
  | (true, false) ->
     Fmt.(pf pps "%d" r.start)
  | (false, true) ->
    Fmt.(pf pps "'%a'..'%a'" uchar_pp (Uchar.of_int r.start) uchar_pp (Uchar.of_int (r.stop-1)))
  | (false, false) ->
    Fmt.(pf pps "%d..%d" r.start (r.stop-1))

let toString ?(elemAreChar=false) {intervals=l} =
  match l with
    [] -> "{}"
  | [x] when x.Range.start+1 = x.Range.stop -> Fmt.(str "%d" x.Range.start)
  | _ -> Fmt.(str "{%a}" (list ~sep:(const string ", ") (range_pp ~elemAreChar)) l)

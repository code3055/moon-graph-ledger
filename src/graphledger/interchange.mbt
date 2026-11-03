///|
/// JSONL interchange: each nonblank line has type=node or type=edge.
/// Edges may precede nodes. This MVP buffers records before validation.
pub fn parse_jsonl(text : String) -> Result[Graph, String] {
  let nodes : Array[Json] = []
  let edges : Array[Json] = []
  let mut line_number = 0
  for line in text.split("\n") {
    line_number += 1
    let line = line.trim(chars=" \t\r\u{FEFF}")
    if line == "" {
      continue
    }
    let record = @json.parse(line) catch {
      e => return Err("line " + line_number.to_string() + ": " + e.to_string())
    }
    match record {
      Json::Object(obj) =>
        match obj.get("type") {
          Some(Json::String("node")) => nodes.push(record)
          Some(Json::String("edge")) => edges.push(record)
          _ =>
            return Err(
              "line " + line_number.to_string() + ": type must be node or edge",
            )
        }
      _ => return Err("line " + line_number.to_string() + ": expected object")
    }
  }
  parse_graph(
    Json::object({ "nodes": Json::array(nodes), "edges": Json::array(edges) }).stringify(),
  )
}

///|
fn validate_fields(obj : Map[String, Json], fields : Array[String]) -> String? {
  for field in fields {
    match obj.get(field) {
      None | Some(Json::String(_)) => ()
      _ => return Some(field + " must be a string")
    }
  }
  match obj.get("properties") {
    None | Some(Json::Object(_)) => None
    _ => Some("properties must be an object")
  }
}

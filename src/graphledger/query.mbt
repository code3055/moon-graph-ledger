///|
/// Deterministic in-memory graph query. Empty text selectors are wildcards;
/// `limit == 0` returns all matches.
pub(all) struct GraphQuery {
  node_kind : String
  id_prefix : String
  label_contains : String
  edge_kind : String
  limit : Int
} derive(ToJson)

///|
pub extend GraphQuery with ToJson::{to_json}

///|
pub fn empty_query() -> GraphQuery {
  { node_kind: "", id_prefix: "", label_contains: "", edge_kind: "", limit: 0, }
}

///|
fn query_prefix(value : String, prefix : String) -> Bool {
  if prefix.length() > value.length() {
    return false
  }
  value[:prefix.length()] == prefix
}

///|
/// Select matching nodes and return their induced subgraph. Edges must satisfy
/// `edge_kind` when specified and both endpoints must be selected.
pub fn query_graph(graph : Graph, query : GraphQuery) -> Result[Graph, String] {
  if query.limit < 0 {
    return Err("query limit cannot be negative")
  }
  let matched : Array[Node] = []
  for node in graph.nodes {
    if query.node_kind != "" && node.kind != query.node_kind {
      continue
    }
    if query.id_prefix != "" && !query_prefix(node.id, query.id_prefix) {
      continue
    }
    if query.label_contains != "" && !node.label.contains(query.label_contains) {
      continue
    }
    matched.push(node)
  }
  matched.sort_by_key(n => n.id)
  if query.limit > 0 && matched.length() > query.limit {
    matched.truncate(query.limit)
  }
  let ids : Map[String, Bool] = Map([])
  for node in matched {
    ids[node.id] = true
  }
  let edges : Array[Edge] = []
  for edge in graph.edges {
    if ids.contains(edge.from) &&
      ids.contains(edge.to) &&
      (query.edge_kind == "" || query.edge_kind == edge.kind) {
      edges.push(edge)
    }
  }
  Ok(canonical_graph({ nodes: matched, edges, }))
}

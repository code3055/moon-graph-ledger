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
  order_nodes(matched)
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

///|
/// Difference between the reachable neighborhoods of two graph revisions.
pub(all) struct ImpactDelta {
  root : String
  direction : String
  added : Array[String]
  removed : Array[String]
  added_paths : Array[ImpactPath]
  before_fingerprint : String
  after_fingerprint : String
} derive(ToJson)

///|
pub extend ImpactDelta with ToJson::{to_json}

///|
/// Compare the dependency blast radius before and after a graph change.
/// A missing root on either side represents an empty reachable set, which
/// makes root creation and removal useful first-class regressions.
pub fn impact_delta(
  before : Graph,
  after : Graph,
  root : String,
  direction : String,
) -> Result[ImpactDelta, String] {
  if direction != "upstream" && direction != "downstream" {
    return Err("direction must be downstream or upstream")
  }
  let old_result = match find_node(before, root) {
    None => None
    Some(_) =>
      match impact(before, root, direction) {
        Ok(result) => Some(result)
        Err(error) => return Err(error)
      }
  }
  let new_result = match find_node(after, root) {
    None => None
    Some(_) =>
      match impact(after, root, direction) {
        Ok(result) => Some(result)
        Err(error) => return Err(error)
      }
  }
  if old_result is None && new_result is None {
    return Err("root is absent from both snapshots: " + root)
  }
  let old_ids : Map[String, Bool] = Map([])
  let new_ids : Map[String, Bool] = Map([])
  match old_result {
    Some(result) =>
      for path in result.paths {
        old_ids[path.node] = true
      }
    None => ()
  }
  match new_result {
    Some(result) =>
      for path in result.paths {
        new_ids[path.node] = true
      }
    None => ()
  }
  let added : Array[String] = []
  let removed : Array[String] = []
  let added_paths : Array[ImpactPath] = []
  for id, _ in new_ids {
    if !old_ids.contains(id) {
      added.push(id)
    }
  }
  for id, _ in old_ids {
    if !new_ids.contains(id) {
      removed.push(id)
    }
  }
  order_strings(added)
  order_strings(removed)
  match new_result {
    Some(result) =>
      for path in result.paths {
        if !old_ids.contains(path.node) {
          added_paths.push(path)
        }
      }
    None => ()
  }
  Ok({
    root,
    direction,
    added,
    removed,
    added_paths,
    before_fingerprint: fingerprint(before),
    after_fingerprint: fingerprint(after),
  })
}

///|
/// A successful three-way merge or a list of unresolved entity conflicts.
pub(all) enum MergeResult {
  Merged(Graph)
  Conflicted(Array[String])
} derive(ToJson)

///|
pub extend MergeResult with ToJson::{to_json}

///|
fn same_node(left : Node?, right : Node?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => node_json(a) == node_json(b)
    _ => false
  }
}

///|
fn same_edge(left : Edge?, right : Edge?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => edge_json(a) == edge_json(b)
    _ => false
  }
}

///|
/// Merge two graph edits against a common base. Independent entities merge
/// automatically; edits to the same ID conflict, including delete-vs-modify.
pub fn merge_graphs(base : Graph, left : Graph, right : Graph) -> MergeResult {
  let base = canonical_graph(base)
  let left = canonical_graph(left)
  let right = canonical_graph(right)
  let base_nodes : Map[String, Node] = Map([])
  let left_nodes : Map[String, Node] = Map([])
  let right_nodes : Map[String, Node] = Map([])
  let base_edges : Map[String, Edge] = Map([])
  let left_edges : Map[String, Edge] = Map([])
  let right_edges : Map[String, Edge] = Map([])
  for n in base.nodes {
    base_nodes[n.id] = n
  }
  for n in left.nodes {
    left_nodes[n.id] = n
  }
  for n in right.nodes {
    right_nodes[n.id] = n
  }
  for e in base.edges {
    base_edges[e.id] = e
  }
  for e in left.edges {
    left_edges[e.id] = e
  }
  for e in right.edges {
    right_edges[e.id] = e
  }
  let node_ids : Map[String, Bool] = Map([])
  for n in base.nodes {
    node_ids[n.id] = true
  }
  for n in left.nodes {
    node_ids[n.id] = true
  }
  for n in right.nodes {
    node_ids[n.id] = true
  }
  let edge_ids : Map[String, Bool] = Map([])
  for e in base.edges {
    edge_ids[e.id] = true
  }
  for e in left.edges {
    edge_ids[e.id] = true
  }
  for e in right.edges {
    edge_ids[e.id] = true
  }
  let sorted_nodes = node_ids.keys().to_array()
  let sorted_edges = edge_ids.keys().to_array()
  order_strings(sorted_nodes)
  order_strings(sorted_edges)
  let nodes : Array[Node] = []
  let edges : Array[Edge] = []
  let conflicts : Array[String] = []
  for id in sorted_nodes {
    let b = base_nodes.get(id)
    let l = left_nodes.get(id)
    let r = right_nodes.get(id)
    let chosen = if same_node(l, r) {
      l
    } else if same_node(l, b) {
      r
    } else if same_node(r, b) {
      l
    } else {
      conflicts.push("node:" + id)
      None
    }
    match chosen {
      Some(node) => nodes.push(node)
      None => ()
    }
  }
  let merged_node_ids : Map[String, Bool] = Map([])
  for node in nodes {
    merged_node_ids[node.id] = true
  }
  for id in sorted_edges {
    let b = base_edges.get(id)
    let l = left_edges.get(id)
    let r = right_edges.get(id)
    let chosen = if same_edge(l, r) {
      l
    } else if same_edge(l, b) {
      r
    } else if same_edge(r, b) {
      l
    } else {
      conflicts.push("edge:" + id)
      None
    }
    match chosen {
      Some(edge) =>
        if !merged_node_ids.contains(edge.from) ||
          !merged_node_ids.contains(edge.to) {
          conflicts.push(
            "edge:" + id + " has endpoint removed by merged node changes",
          )
        } else {
          edges.push(edge)
        }
      None => ()
    }
  }
  if conflicts.length() > 0 {
    Conflicted(conflicts)
  } else {
    Merged(canonical_graph({ nodes, edges, }))
  }
}

///|
/// The core number is the largest k for which a node belongs to the k-core.
pub(all) struct CoreNumber {
  node : String
  core : Int
} derive(ToJson)

///|
pub extend CoreNumber with ToJson::{to_json}

///|
pub(all) struct CoreReport {
  degeneracy : Int
  nodes : Array[CoreNumber]
} derive(ToJson)

///|
pub extend CoreReport with ToJson::{to_json}

///|
/// Compute undirected k-core numbers using degree buckets in O(V+E).
/// Directed edges are treated as undirected links; parallel edges retain
/// multiplicity, while self-loops contribute two to endpoint degree.
pub fn k_core(graph : Graph) -> CoreReport {
  let graph = canonical_graph(graph)
  let n = graph.nodes.length()
  if n == 0 {
    return { degeneracy: 0, nodes: [], }
  }
  let positions : Map[String, Int] = Map([])
  for i = 0; i < n; i = i + 1 {
    positions[graph.nodes[i].id] = i
  }
  let adjacency : Array[Array[Int]] = Array::makei(n, _ => [])
  let degree = Array::make(n, 0)
  for edge in graph.edges {
    let from = positions.get(edge.from).unwrap()
    let to = positions.get(edge.to).unwrap()
    adjacency[from].push(to)
    adjacency[to].push(from)
    degree[from] = degree[from] + 1
    degree[to] = degree[to] + 1
  }
  let mut max_degree = 0
  for d in degree {
    if d > max_degree {
      max_degree = d
    }
  }
  let bin = Array::make(max_degree + 1, 0)
  for d in degree {
    bin[d] = bin[d] + 1
  }
  let mut start = 0
  for d = 0; d <= max_degree; d = d + 1 {
    let count = bin[d]
    bin[d] = start
    start = start + count
  }
  let vertex = Array::make(n, 0)
  let position = Array::make(n, 0)
  for v = 0; v < n; v = v + 1 {
    position[v] = bin[degree[v]]
    vertex[position[v]] = v
    bin[degree[v]] = bin[degree[v]] + 1
  }
  for d = max_degree; d > 0; d = d - 1 {
    bin[d] = bin[d - 1]
  }
  bin[0] = 0
  for i = 0; i < n; i = i + 1 {
    let v = vertex[i]
    for u in adjacency[v] {
      if degree[u] > degree[v] {
        let du = degree[u]
        let pu = position[u]
        let pw = bin[du]
        let w = vertex[pw]
        if u != w {
          vertex[pu] = w
          vertex[pw] = u
          position[u] = pw
          position[w] = pu
        }
        bin[du] = bin[du] + 1
        degree[u] = degree[u] - 1
      }
    }
  }
  let mut degeneracy = 0
  let result = Array::makei(n, i => {
    let core = degree[i]
    if core > degeneracy {
      degeneracy = core
    }
    { node: graph.nodes[i].id, core, }
  })
  { degeneracy, nodes: result, }
}
